# Run from Filter_Num_20. The launchers set the project working directory.
set lib [file normalize build/questa]
file mkdir build
if {![file isdirectory $lib]} {vlib $lib}
vmap work $lib
set fd [open sim/sources.txt r]
set sources [split [string trim [read $fd]] "\n"]
close $fd
foreach src $sources {vcom -2008 -work work [string trim $src]}
