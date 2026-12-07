onerror {quit -code 1}
onbreak {quit -code 1}
if {![file exists work]} {vlib work}
foreach unit {rgb_cluster_pkg rgb_k_range_lut_pkg square_root dynamic_lut_remap rgb_cluster_core rgb_kmeans_cluster_engine} {
    vcom -2008 ../rtl/${unit}.vhd
}
vcom -2008 ../tb/tb_rgb_kmeans_cluster.vhd
vsim -onfinish stop work.tb_rgb_kmeans_cluster
set BreakOnAssertion 2
run 1 us
quit -code 0
