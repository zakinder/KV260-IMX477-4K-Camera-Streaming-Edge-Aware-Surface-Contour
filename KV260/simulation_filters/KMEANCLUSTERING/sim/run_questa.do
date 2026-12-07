# run.cmd launches Questa in a dedicated directory for this run. Invoking this
# script directly from the project root is also supported.
onerror {quit -code 1}
if {[info exists env(KMEANS_ROOT)]} {
    set project [file normalize $env(KMEANS_ROOT)]
    set compile_dir [pwd]
} else {
    set project [pwd]
    set compile_dir [file join $project build "questa_[clock microseconds]_[pid]"]
    file mkdir $compile_dir
}
cd $project
source sim/run_common.tcl
set options {}
if {[info exists env(KMEANS_SELECTION)] && $env(KMEANS_SELECTION) ne ""} {
    lappend options $env(KMEANS_SELECTION)
}
foreach {key flag} {KMEANS_INPUT --input KMEANS_PASSES --passes KMEANS_COLORS --colors} {
    if {[info exists env($key)] && $env($key) ne ""} {lappend options $flag $env($key)}
}
lassign [parse_options {*}$options] selection input passes colors
set sources [source_list]

cd $compile_dir
vmap -c
set env(MODELSIM) [file normalize modelsim.ini]
vlib work
vmap work [file normalize work]
foreach src $sources {vcom -2008 -work work [file join $project $src]}
proc simulate {unit params} {
    global compile_dir project
    cd $compile_dir
    vsim -onfinish stop -voptargs=+acc {*}$params work.$unit
    set ::BreakOnAssertion 2
    run -all
    if {[string trim [examine -radix binary sim:/$unit/test_passed] "'"] ne "1"} {
        error "$unit stopped before all checks passed"
    }
    quit -sim
    cd $project
}
cd $project
execute_selection $selection $input $passes $colors
quit -code 0
