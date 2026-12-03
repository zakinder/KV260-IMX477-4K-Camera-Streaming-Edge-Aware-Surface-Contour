# Start from the project directory, or use run.cmd from any directory.
onerror {quit -code 1}
set root [file normalize [pwd]]
set manifest_path [file join $root sim sources.txt]
if {![file isfile $manifest_path]} {
    error "Missing $manifest_path. Start Questa from the Filter_Num_8 project directory."
}

set pic [file join $root images PIC2.JPG]
if {[info exists env(FILTER8_INPUT)] && $env(FILTER8_INPUT) ne ""} {
    set pic [file normalize [file join $root $env(FILTER8_INPUT)]]
}
if {![file isfile $pic]} {
    error "Input JPEG not found: $pic"
}
set bmp [file join $root results [file rootname [file tail $pic]].bmp]
set build [file join $root build questa]
file mkdir $build
file mkdir [file dirname $bmp]
cd $build
if {![file exists work]} {vlib work}
vmap work [file join $build work]
set manifest [open $manifest_path r]
while {[gets $manifest path] >= 0} {
    if {[string trim $path] ne ""} {vcom -2008 -work work [file join $root $path]}
}
close $manifest
puts "Input JPEG: $pic"
puts "Output BMP: $bmp"
vsim -onfinish exit -gG_INPUT=$pic -gG_OUTPUT=$bmp work.tb_pic1
run -all
