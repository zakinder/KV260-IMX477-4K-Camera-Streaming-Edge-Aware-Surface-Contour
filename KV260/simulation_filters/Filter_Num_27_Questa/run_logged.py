"""Mirror simulator output to the Windows launch window and its transcript."""
import subprocess
import sys
from pathlib import Path


def main():
    root = Path(__file__).resolve().parent
    command = [sys.executable, "-u", str(root / "sim" / "run_images.py"), *sys.argv[1:]]
    with (root / "transcript.log").open("ab") as log:
        with subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as run:
            for line in run.stdout:
                log.write(line)
                log.flush()
                sys.stdout.buffer.write(line)
                sys.stdout.buffer.flush()
            return run.wait()


if __name__ == "__main__":
    sys.exit(main())
