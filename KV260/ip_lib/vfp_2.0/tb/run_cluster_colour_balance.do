# Run from the vfp_2.0/tb directory: vsim -c -do run_cluster_colour_balance.do
onerror {quit -code 1}
set src ../src
if {![file isdirectory colour_balance_work]} {vlib colour_balance_work}
vmap colour_balance_work colour_balance_work
foreach f {
    Include/constants_package.vhd
    float_and_fixed_pkg/fixed_float_types_c.vhd
    float_and_fixed_pkg/fixed_pkg_c.vhd
    float_and_fixed_pkg/float_pkg_c.vhd
    Include/vpf_records.vhd
    Include/ports_package.vhd
    Include/vfp_pkg.vhd
    Control/square_root.vhd
    color_segments/clustering_v2.vhd
} {
    vcom -93 -work colour_balance_work [file join $src $f]
}
vlog -sv -work colour_balance_work $src/color_segments/rgb_colour_balance.sv
vcom -93 -work colour_balance_work $src/color_segments/cluster_colour_balance.vhd
foreach k {1 2 3 4 5} {
    vcom -93 -work colour_balance_work $src/color_segments/color_k${k}_clustering.vhd
}
vcom -93 -work colour_balance_work tb_cluster_colour_ports.vhd
vlog -sv -work colour_balance_work tb_rgb_colour_balance.sv
vsim -voptargs=+acc -onfinish stop -gDIRECTED=1 colour_balance_work.tb_rgb_colour_balance
run -all
if {[examine -radix unsigned sim:/tb_rgb_colour_balance/passed] != 1} {quit -code 1}
quit -code 0
