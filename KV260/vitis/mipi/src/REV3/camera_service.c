/* S2MM captures continuously into a parked store. Switch parking and wait
 * for a complete frame in the new store before handing the old one to PS.
 * MM2S replays one paired frame under VFP backpressure. */
#include "camera_service.h"
#include "../LWIP/lwip_app.h"
#include "../config.h"
#include "baseline.h"
#include "xil_cache.h"
#include "xil_io.h"
#include "xparameters.h"
#include <stdio.h>

#ifdef XPAR_PS_VIDEO_V_DMA_ZZ_REV3_DMA_BASEADDR
int rev3_capture_available(void) {
    return 1;
}
#define DMA XPAR_PS_VIDEO_V_DMA_ZZ_REV3_DMA_BASEADDR
enum {
    READ_CR = 0,
    READ_SR = 4,
    PARK = 0x28,
    WRITE_CR = 0x30,
    WRITE_SR = 0x34,
    READ_SIZE = 0x50,
    WRITE_SIZE = 0xa0,
    RUN = 1,
    RESET = 4,
    HALTED = 1,
    ONE_FRAME = 0x10011,
    FRAME_IRQ = 0x1000,
    ERRORS = 0x89f0
};
static uint32_t capture[2][VIDEO1_ROWS * VIDEO1_COLUMNS] __attribute__((aligned(64)));
static uint64_t playback[VIDEO1_ROWS * VIDEO1_COLUMNS] __attribute__((aligned(64)));
static unsigned active_store;
static int started, switching, transmitted, busy;

static uint32_t rd(unsigned reg) {
    return Xil_In32(DMA + reg);
}
static void wr(unsigned reg, uint32_t data) {
    Xil_Out32(DMA + reg, data);
}
static int reset_channel(unsigned reg) {
    wr(reg, RESET);
    for (unsigned i = 0; i < 1000000; i++)
        if (!(rd(reg) & RESET))
            return 1;
    return 0;
}
static void geometry(unsigned size, unsigned stride) {
    wr(size + 8, stride);
    wr(size + 4, stride);
    wr(size, VIDEO1_ROWS); /* VSIZE commits all prior channel settings. */
}
static int start_writer(void) {
    if (!reset_channel(WRITE_CR))
        return 0;
    active_store = 0;
    switching = 0;
    wr(PARK, 0);
    wr(WRITE_SR, FRAME_IRQ | ERRORS);
    wr(WRITE_CR, (1U << 16) | FRAME_IRQ | RUN);
    wr(WRITE_SIZE + 12, (uint32_t)(UINTPTR)capture[0]);
    wr(WRITE_SIZE + 16, (uint32_t)(UINTPTR)capture[1]);
    geometry(WRITE_SIZE, VIDEO1_COLUMNS * 4);
    return 1;
}
int rev3_capture_start(void) {
    started = 0;
    if (!reset_channel(READ_CR))
        return 0;
    Xil_DCacheFlushRange((UINTPTR)capture, sizeof capture);
    transmitted = 0;
    if (!start_writer())
        return 0;
    started = 1;
    return 1;
}
void rev3_camera_poll(void) {
    if (!started || busy)
        return;
    unsigned status = rd(WRITE_SR);
    if ((status & 0x70U) || (rd(READ_SR) & ERRORS)) {
        printf("Rev3 DMA error: S2MM=%08lx MM2S=%08lx\r\n", (unsigned long)status,
               (unsigned long)rd(READ_SR));
        /* Never publish a partial source frame. */
        started = 0;
        return;
    }
    if (status & ERRORS) {
        /* Discard an incomplete input frame and reacquire camera SOF. */
        started = start_writer();
        return;
    }
    if (transmitted && (!(rd(READ_SR) & HALTED) || (rd(READ_CR) & RUN)))
        return;
    if (!switching) {
        if (!(status & FRAME_IRQ))
            return;
        wr(WRITE_SR, FRAME_IRQ);
        wr(PARK, (active_store ^ 1U) << 8);
        switching = 1;
        return;
    }
    if (((rd(PARK) >> 24) & 31U) == active_store)
        return;
    if (switching == 1) {
        wr(WRITE_SR, FRAME_IRQ);
        switching = 2;
        return;
    }
    if (!(status & FRAME_IRQ))
        return;
    busy = 1;
    Xil_DCacheInvalidateRange((UINTPTR)capture[active_store], sizeof capture[0]);
    rev3_make_pairs(capture[active_store], playback, lwip_stream_poll);
    Xil_DCacheFlushRange((UINTPTR)playback, sizeof playback);
    wr(READ_SR, FRAME_IRQ | ERRORS);
    wr(READ_CR, ONE_FRAME);
    wr(READ_SIZE + 12, (uint32_t)(UINTPTR)playback);
    wr(READ_SIZE + 16, (uint32_t)(UINTPTR)playback);
    geometry(READ_SIZE, VIDEO1_COLUMNS * 8);
    transmitted = 1;
    active_store ^= 1U;
    switching = 0;
    busy = 0;
}

#else
int rev3_capture_available(void) {
    return 0;
}

int rev3_capture_start(void) {
    return 0;
}

void rev3_camera_poll(void) {
    /* The exported hardware has no Rev3 DMA to service. */
}
#endif
