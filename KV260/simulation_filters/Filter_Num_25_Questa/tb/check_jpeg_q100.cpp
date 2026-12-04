#include "Vmatte_jpeg_q100.h"
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iterator>
#include <random>
#include <vector>

using Bytes = std::vector<uint8_t>;

static Bytes read_file(const char* filename) {
    std::ifstream input(filename, std::ios::binary);
    return Bytes(std::istreambuf_iterator<char>(input), {});
}

static unsigned rgb(const Bytes& frame, int pixel) {
    const auto i = 3 * pixel;
    return (frame[i] << 16) | (frame[i + 1] << 8) | frame[i + 2];
}

int main(int argc, char** argv) {
    if (argc != 5) return 2;
    const int width = std::atoi(argv[1]), height = std::atoi(argv[2]);
    const int frame = width * height, pixels = 3 * frame;
    const Bytes input = read_file(argv[3]), expected = read_file(argv[4]);
    if (input.size() != unsigned(3 * pixels) || expected.size() != input.size()) return 2;

    Vmatte_jpeg_q100 dut;
    std::mt19937 random(39132);
    dut.aclk = 0;
    dut.aresetn = 0;
    dut.s_valid = 0;
    dut.m_ready = 0;
    dut.s_profile = 1;
    dut.eval();
    dut.aclk = 1;
    dut.eval();
    dut.aclk = 0;
    dut.eval();
    dut.aresetn = 1;

    int sent = 0, received = 0;
    unsigned previous_rgb = 0, previous_flags = 0;
    bool stalled = false, presenting = false;
    for (int cycle = 0; cycle < 2000 + 512 * pixels; ++cycle) {
        dut.aclk = 0;
        if (sent < pixels) {
            if (!presenting) presenting = random() % 4 != 0;
            dut.s_rgb = rgb(input, sent);
            dut.s_profile = sent / frame == 1 ? 2 : 1;
            dut.s_user = sent % frame == 0;
            dut.s_last = sent % width == width - 1;
        }
        dut.s_valid = sent < pixels && presenting;
        dut.m_ready = random() % 4 != 0;
        dut.eval();

        const unsigned flags = (dut.m_profile << 2) | (dut.m_user << 1) | dut.m_last;
        if (stalled && (!dut.m_valid || dut.m_rgb != previous_rgb || flags != previous_flags)) {
            std::fprintf(stderr, "Output changed under backpressure at pixel %d\n", received);
            return 1;
        }
        if (dut.m_valid && dut.m_ready) {
            const unsigned profile = received / frame == 1 ? 2 : 1;
            const unsigned sof = received % frame == 0, eol = received % width == width - 1;
            const unsigned expected_flags = (profile << 2) | (sof << 1) | eol;
            if (received >= pixels) return 1;
            if (flags != expected_flags || dut.m_rgb != rgb(expected, received)) {
                std::fprintf(stderr, "Pixel %d RGB/flags %06x/%x, expected %06x/%x\n",
                             received, dut.m_rgb, flags, rgb(expected, received), expected_flags);
                return 1;
            }
            ++received;
        }
        stalled = dut.m_valid && !dut.m_ready;
        previous_flags = flags;
        previous_rgb = dut.m_rgb;
        if (dut.s_valid && dut.s_ready) {
            ++sent;
            presenting = false;
        }
        dut.aclk = 1;
        dut.eval();
        if (received == pixels) {
            std::printf("PASS %dx%d, %d pixels in %d clocks including stalls\n",
                        width, height, received, cycle + 1);
            return 0;
        }
    }
    std::fprintf(stderr, "Timeout at input pixel %d and output pixel %d\n", sent, received);
    return 1;
}
