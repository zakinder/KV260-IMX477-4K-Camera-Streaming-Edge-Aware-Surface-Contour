# Apply to the board BD once, or re-run after upgrading the VFP IP.
set rev3_dir [file normalize [file dirname [info script]]]
set split_source [file join $rev3_dir rev3_pair_split.vhd]
if {![llength [get_files -quiet $split_source]]} {add_files -norecurse $split_source}
update_compile_order -fileset sources_1
set prev [current_bd_instance .]
set ps /PS_VIDEO
set rx $ps/RX_VIDEO
set dma $ps/V_DMA
set cpu $ps/TO_PS
set_property -dict [list CONFIG.FRAME_WIDTH 2048 CONFIG.FRAME_HEIGHT 1152] [get_bd_cells $rx/vfp_0]

if {![llength [get_bd_cells -quiet $dma/zz_rev3_dma]]} {
    current_bd_instance [get_bd_cells $dma]
    set vdma [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_vdma:6.3 zz_rev3_dma]
    set_property -dict [list CONFIG.c_num_fstores 2 CONFIG.c_addr_width 32 \
        CONFIG.c_m_axis_mm2s_tdata_width 64 \
        CONFIG.c_m_axi_mm2s_data_width 64 CONFIG.c_m_axi_s2mm_data_width 64 \
        CONFIG.c_use_mm2s_fsync 0 CONFIG.c_use_s2mm_fsync 2 CONFIG.c_s2mm_sof_enable 1 \
        CONFIG.c_flush_on_fsync 1 \
        CONFIG.c_mm2s_genlock_mode 0 CONFIG.c_s2mm_genlock_mode 0] $vdma
    set_property CONFIG.NUM_SI 5 [get_bd_cells axi_smc]
    foreach {port mode vlnv endpoint} {
        raw Slave axis S_AXIS_S2MM
        pairs Master axis M_AXIS_MM2S
        rev3_ctrl Slave aximm S_AXI_LITE
    } {
        create_bd_intf_pin -mode $mode -vlnv xilinx.com:interface:${vlnv}_rtl:1.0 $port
        connect_bd_intf_net [get_bd_intf_pins $port] [get_bd_intf_pins zz_rev3_dma/$endpoint]
    }
    foreach {port master} {S03_AXI M_AXI_S2MM S04_AXI M_AXI_MM2S} {
        connect_bd_intf_net [get_bd_intf_pins axi_smc/$port] [get_bd_intf_pins zz_rev3_dma/$master]
    }
    foreach pin {m_axi_mm2s_aclk m_axi_s2mm_aclk m_axis_mm2s_aclk s_axis_s2mm_aclk s_axi_lite_aclk} {
        connect_bd_net [get_bd_pins aclk] [get_bd_pins zz_rev3_dma/$pin]
    }
    connect_bd_net [get_bd_pins aresetn] [get_bd_pins zz_rev3_dma/axi_resetn]

    current_bd_instance [get_bd_cells $cpu]
    set_property CONFIG.NUM_MI 11 [get_bd_cells ps8_0_axi_periph]
    create_bd_intf_pin -mode Master -vlnv xilinx.com:interface:aximm_rtl:1.0 rev3_ctrl
    connect_bd_intf_net [get_bd_intf_pins rev3_ctrl] [get_bd_intf_pins ps8_0_axi_periph/M10_AXI]
    connect_bd_net [get_bd_pins pl_clk0] [get_bd_pins ps8_0_axi_periph/M10_ACLK]
    connect_bd_net [get_bd_pins peripheral_aresetn] [get_bd_pins ps8_0_axi_periph/M10_ARESETN]

    current_bd_instance [get_bd_cells $rx]
    set camera [get_bd_intf_pins vfp_0/ivideo]
    set old_net [get_bd_intf_nets -of_objects $camera]
    disconnect_bd_intf_net $old_net $camera
    create_bd_intf_pin -mode Master -vlnv xilinx.com:interface:axis_rtl:1.0 raw
    create_bd_intf_pin -mode Slave -vlnv xilinx.com:interface:axis_rtl:1.0 pairs
    connect_bd_intf_net [get_bd_intf_pins v_demosaic_0/m_axis_video] [get_bd_intf_pins raw]
    create_bd_cell -type module -reference rev3_pair_split rev3_pair_split_0
    foreach {src dst} {pairs rev3_pair_split_0/s_axis rev3_pair_split_0/camera vfp_0/ivideo rev3_pair_split_0/baseline vfp_0/baseline} {
        connect_bd_intf_net [get_bd_intf_pins $src] [get_bd_intf_pins $dst]
    }
    connect_bd_net [get_bd_pins aclk] [get_bd_pins rev3_pair_split_0/aclk]
    connect_bd_net [get_bd_pins aresetn] [get_bd_pins rev3_pair_split_0/aresetn]

    current_bd_instance [get_bd_cells $ps]
    foreach {src dst} {RX_VIDEO/raw V_DMA/raw V_DMA/pairs RX_VIDEO/pairs TO_PS/rev3_ctrl V_DMA/rev3_ctrl} {
        connect_bd_intf_net [get_bd_intf_pins $src] [get_bd_intf_pins $dst]
    }
    current_bd_instance /
    assign_bd_address -offset 0xA0200000 -range 64K -target_address_space [get_bd_addr_spaces $cpu/zynq_ultra_ps_e_0/Data] [get_bd_addr_segs $dma/zz_rev3_dma/S_AXI_LITE/Reg] -force
    foreach space {Data_MM2S Data_S2MM} {
        assign_bd_address -offset 0 -range 2G -target_address_space [get_bd_addr_spaces $dma/zz_rev3_dma/$space] [get_bd_addr_segs $cpu/zynq_ultra_ps_e_0/SAXIGP0/HPC0_DDR_LOW] -force
    }
}
current_bd_instance $prev
foreach bus {ivideo baseline} {
    if {![llength [get_bd_intf_nets -quiet -of_objects [get_bd_intf_pins $rx/vfp_0/$bus]]]} {
        error "Rev3 $bus input has no connection"
    }
}
