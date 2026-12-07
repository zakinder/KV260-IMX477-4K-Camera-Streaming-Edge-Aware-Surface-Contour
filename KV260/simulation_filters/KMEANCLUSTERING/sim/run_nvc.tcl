source [file join [file dirname [info script]] run_common.tcl]
cd [file join [file dirname [info script]] ..]
if {[catch {lassign [parse_options {*}$argv] selection input passes colors} msg]} {
    puts stderr $msg
    exit 2
}
set nvc nvc
if {[info exists env(NVC)]} {set nvc $env(NVC)}
# Independent work libraries allow different filter runs to execute concurrently.
file mkdir build
set work [file join build "nvc-[join $selection -]-[clock microseconds]-[pid]"]
set options [list --std=2008 --ieee-warnings=off-at-0 -H 768m --work=work:$work]
proc simulate {unit params} {
    global nvc options
    exec $nvc {*}$options -e -O3 {*}$params $unit -r $unit --exit-severity=error >@stdout 2>@stderr
}
set failed [catch {
    exec $nvc {*}$options -a {*}[source_list] >@stdout 2>@stderr
    execute_selection $selection $input $passes $colors
} msg]
file delete -force -- $work
if {$failed} {puts stderr $msg; exit 1}
