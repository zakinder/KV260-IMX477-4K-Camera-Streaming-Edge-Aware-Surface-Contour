#include "Vdesigner10_fusion_axis.h"
#include <cstdint>
#include <cstdlib>
#include <fstream>
#include <iostream>
#include <iterator>
#include <stdexcept>
#include <string>
#include <vector>

static void require(bool ok, const std::string& message) {
    if (!ok) throw std::runtime_error(message);
}

static void write_rgb(std::ofstream& stream, unsigned value) {
    const char p[3] = {char(value >> 16), char(value >> 8), char(value)};
    stream.write(p, 3);
}

static unsigned advance_lfsr(unsigned state) {
    const unsigned bit = ((state >> 15) ^ (state >> 13) ^ (state >> 12) ^ (state >> 10)) & 1;
    return ((state << 1) & 65535u) | bit;
}

struct Held {
    bool waiting = false;
    uint64_t previous = 0;
    void check(bool valid, bool ready, unsigned pixel, bool user, bool last) {
        uint64_t current = (uint64_t(pixel) << 2) | (unsigned(user) << 1) | unsigned(last);
        require(!waiting || (valid && previous == current), "data or marker changed while stalled");
        waiting = valid && !ready;
        previous = current;
    }
};

int main(int argc, char** argv) {
    if (argc != 6 && (argc != 7 || std::string(argv[6]) != "--stalls")) {
        std::cerr << "capture width height input.rgb baseline.rgb output.rgb [--stalls]\n";
        return 2;
    }
    const size_t width = std::stoul(argv[1]), height = std::stoul(argv[2]);
    const size_t count = width * height;
    std::ifstream input(argv[3], std::ios::binary);
    require(input.good(), "open input");
    const std::vector<unsigned char> data{std::istreambuf_iterator<char>(input), {}};
    require(data.size() == count*3, "wrong input length");
    std::ofstream baseline(argv[4], std::ios::binary), result(argv[5], std::ios::binary);
    require(baseline.good() && result.good(), "open output");

    Vdesigner10_fusion_axis dut;
    auto rise = [&]() {
        dut.aclk = 1; dut.eval();
        dut.aclk = 0; dut.eval();
    };
    dut.aclk = 0; dut.aresetn = 0;
    dut.s_axis_tdata = 0; dut.s_axis_tvalid = 0; dut.s_axis_tuser = 0;
    dut.s_axis_tlast = 0; dut.s_axis_meter_only = 0; dut.m_axis_tready = 0;
    dut.eval();
    for (unsigned i = 0; i < 4; ++i) rise();
    dut.aresetn = 1;
    const bool stalls = argc == 7;
    unsigned source_state = 0x579b, sink_state = 0xace1;
    bool new_source = true, gap = false, ready = false;
    Held held_base, held_result;
    size_t sent = 0, nbase = 0, nout = 0, drained = 0;
    for (size_t cycles = 0; cycles < 20*count+1024*width+100000; ++cycles) {
        const size_t pos = sent % count;
        if (new_source && sent < 2*count) {
            source_state = advance_lfsr(source_state);
            gap = stalls && (source_state & 7) == 0;
            new_source = false;
        }
        dut.s_axis_tvalid = !gap && sent < 2*count;
        dut.s_axis_meter_only = sent < count;
        dut.s_axis_tuser = dut.s_axis_tvalid && pos == 0;
        dut.s_axis_tlast = dut.s_axis_tvalid && pos % width == width-1;
        dut.s_axis_tdata = (unsigned(data[3*pos]) << 22) |
                            (unsigned(data[3*pos+1]) << 12) |
                            (unsigned(data[3*pos+2]) << 2);
        dut.m_axis_tready = ready;
        dut.eval();
        held_base.check(dut.base_tvalid, dut.base_tready, dut.base_tdata,
                        dut.base_tuser, dut.base_tlast);
        held_result.check(dut.m_axis_tvalid, dut.m_axis_tready, dut.m_axis_tdata,
                          dut.m_axis_tuser, dut.m_axis_tlast);
        if (dut.s_axis_tready && dut.s_axis_tvalid) {
            ++sent;
            new_source = true;
        }
        gap = false;
        sink_state = advance_lfsr(sink_state);
        ready = !stalls || (sink_state & 6) != 0;
        if (dut.base_tvalid && dut.base_tready) {
            require(sent > count && nbase < count, "unexpected baseline beat");
            require(dut.base_tuser == (nbase == 0) &&
                    dut.base_tlast == (nbase % width == width-1), "baseline marker");
            write_rgb(baseline, dut.base_tdata);
            ++nbase;
        }
        if (dut.m_axis_tvalid && dut.m_axis_tready) {
            require(nout < count, "unexpected graded beat");
            require(dut.m_axis_tuser == (nout == 0) &&
                    dut.m_axis_tlast == (nout % width == width-1), "output marker");
            unsigned p = dut.m_axis_tdata;
            require((p & ((3u<<20)|(3u<<10)|3u)) == 0, "RGB10 padding");
            write_rgb(result, ((p >> 22) << 16) | (((p >> 12) & 255) << 8) | ((p >> 2) & 255));
            ++nout;
        }
        rise();
        if (nbase == count && nout == count && sent == 2*count && ++drained == 32) {
            baseline.close(); result.close(); dut.final();
            require(!baseline.fail() && !result.fail(), "output file error");
            std::cout << "PASS synthesized netlist input_beats=" << sent << " baseline_beats="
                      << nbase << " output_beats=" << nout << " cycles=" << cycles+1 << "\n";
            return 0;
        }
    }
    std::cerr << "timeout at " << sent << "/" << nbase << "/" << nout << "\n";
    return 1;
}
