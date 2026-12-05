#include "Vdesigner10_grade_axis.h"
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <vector>
int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    constexpr uint32_t count = 1u << 24;
    std::ifstream f("all_rgb8_expected.bin", std::ios::binary);
    std::vector<uint8_t> exp(3*count);
    f.read(reinterpret_cast<char *>(exp.data()), exp.size());
    if (!f || f.peek() != std::ifstream::traits_type::eof()) return 2;
    Vdesigner10_grade_axis dut;
    dut.aresetn=0;
    dut.m_axis_tready=0;
    dut.aclk=0;
    dut.eval();
    dut.aclk=1;
    dut.eval();
    dut.aclk=0;
    dut.aresetn=1;
    uint32_t sent=0, seen=0, held=0;
    bool stalled=false;
    for (uint32_t c=0; seen<count && c<2*count; ++c) {
        dut.aclk=0;
        dut.m_axis_tready=(c & 127)<109;
        dut.s_axis_tvalid=sent<count;
        dut.s_axis_tdata=sent;
        dut.s_axis_tuser=(sent % 4096)==0;
        dut.s_axis_tlast=(sent % 64)==63;
        dut.eval();
        if (dut.s_axis_tvalid && dut.s_axis_tready) ++sent;
        uint32_t data=dut.m_axis_tdata;
        uint32_t payload=(uint32_t(dut.m_axis_tuser)<<25) | (uint32_t(dut.m_axis_tlast)<<24) | data;
        if (stalled && (!dut.m_axis_tvalid || payload!=held)) return 3;
        stalled=dut.m_axis_tvalid && !dut.m_axis_tready;
        held=payload;
        if (dut.m_axis_tvalid && dut.m_axis_tready) {
            uint32_t expected=(uint32_t(exp[3*seen])<<16) | (uint32_t(exp[3*seen+1])<<8) | exp[3*seen+2];
            if (data!=expected || dut.m_axis_tuser!=((seen%4096)==0) || dut.m_axis_tlast!=((seen%64)==63)) {
                std::printf("FAIL input %06x expected %06x got %06x\n",seen,expected,data);
                return 1;
            }
            ++seen;
        }
        dut.aclk=1;
        dut.eval();
    }
    if (seen!=count || sent!=count) return 4;
    std::printf("PASS synthesized designer10_grade_axis: %u/%u RGB8 colors match Python; user/last and stall checks passed.\n",seen,count);
    return 0;
}
