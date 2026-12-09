// Each argument group is width, height, raw RGB8 input, raw RGB8 output.
// All groups run consecutively without resetting the DUT.
#include "Vaxis_chart_runtime.h"
#include <fstream>
#include <iostream>
#include <iterator>
#include <random>
#include <vector>

int main(int argc, char **argv) {
    if (argc < 5 || (argc-1)%4) return 2;
    Vaxis_chart_runtime dut;
    auto tick = [&] { dut.aclk=1; dut.eval(); dut.aclk=0; dut.eval(); };
    dut.aclk=0; dut.aresetn=0; dut.s_axis_tvalid=0; dut.eval(); tick();
    dut.aresetn=1;
    std::mt19937 random(401);
    for (int arg=1; arg<argc; arg+=4) {
        unsigned width=std::stoul(argv[arg]), height=std::stoul(argv[arg+1]);
        unsigned pixels=width*height, sent=0, received=0;
        std::ifstream input(argv[arg+2], std::ios::binary);
        std::vector<unsigned char> rgb(std::istreambuf_iterator<char>(input), {});
        std::ofstream output(argv[arg+3], std::ios::binary);
        if (!output || rgb.size()!=3ULL*pixels) return 2;
        dut.active_width=width; dut.active_height=height;
        for (uint64_t cycle=0; received<pixels; ++cycle) {
            if (cycle>1000ULL*(pixels+128)) return 3;
            dut.s_axis_tvalid=sent<pixels;
            dut.s_axis_tuser=sent==0; dut.s_axis_tlast=(sent%width)==width-1;
            if (sent<pixels)
                dut.s_axis_tdata=(uint32_t(rgb[3*sent])<<22) |
                                 (uint32_t(rgb[3*sent+1])<<12) | (rgb[3*sent+2]<<2);
            dut.m_axis_tready=(random()&7)!=0;
            dut.eval();
            if (dut.s_axis_tvalid && dut.s_axis_tready) ++sent;
            if (dut.m_axis_tvalid && dut.m_axis_tready) {
                if (dut.m_axis_tuser!=(received==0) || dut.m_axis_tlast!=(received%width==width-1)) return 4;
                for (int shift : {22,12,2}) output.put(char(dut.m_axis_tdata>>shift));
                ++received;
            }
            tick();
        }
        if (sent!=pixels || !output) return 5;
    }
}
