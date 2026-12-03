"""Store complete JPEG frames in a timestamped Motion JPEG video."""
import io
import queue
import threading
import time
from datetime import datetime
from fractions import Fraction
from pathlib import Path

from PIL import Image

VIDEO_DIR = Path(__file__).resolve().parents[1] / "VIDEOS"
CLOCK = Fraction(1, 1000)


class RecordingSupportError(RuntimeError):
    """The recording dependency needs installation or upgrade."""


class Recording:
    def __init__(self, events, directory=VIDEO_DIR):
        try:
            import av
        except ImportError as exc:
            raise RecordingSupportError("PyAV is missing or could not load.") from exc
        if not hasattr(av.container.OutputContainer, "add_mux_stream"):
            raise RecordingSupportError("The installed PyAV version needs an update.")
        self.av = av
        directory.mkdir(parents=True, exist_ok=True)
        name = datetime.now().strftime("KV260_%Y%m%d_%H%M%S_%f")
        self.path = directory / (name + ".mkv")
        self.events = events
        self.frames = queue.Queue(maxsize=12)
        self.dropped = 0
        self.finished = threading.Event()
        self.worker = threading.Thread(target=self._write, name="Camera Studio recorder")
        self.worker.start()

    def submit(self, jpeg):
        if not self.finished.is_set():
            try:
                self.frames.put_nowait((time.monotonic_ns(), jpeg))
            except queue.Full:
                self.dropped += 1

    def close(self):
        self.finished.set()
        self.worker.join()

    def _write(self):
        container = None
        count = 0
        last_pts = -1
        temporary = self.path.with_suffix(".partial")
        try:
            while not self.finished.is_set() or not self.frames.empty():
                try:
                    stamp, jpeg = self.frames.get(timeout=0.1)
                except queue.Empty:
                    continue
                if container is None:
                    with Image.open(io.BytesIO(jpeg)) as image:
                        width, height = image.size
                    container = self.av.open(str(temporary), "w", format="matroska")
                    stream = container.add_mux_stream("mjpeg", width=width, height=height, time_base=CLOCK)
                    start = stamp
                packet = self.av.Packet(jpeg)
                packet.stream = stream
                packet.time_base = CLOCK
                packet.pts = packet.dts = max(last_pts + 1, (stamp - start) // 1_000_000)
                packet.is_keyframe = True
                last_pts = packet.pts
                container.mux(packet)
                count += 1
            if container is None:
                message = "Recording stopped before a complete frame arrived."
            else:
                container.close()
                container = None
                temporary.replace(self.path)
                message = f"Saved VIDEOS/{self.path.name} ({count} frames, {self.dropped} skipped by recorder)."
            self.events.put(("recording_done", self, message))
        except Exception as exc:
            self.events.put(("recording_done", self, f"Recording failed: {exc}"))
        finally:
            self.finished.set()
            if container is not None:
                container.close()
