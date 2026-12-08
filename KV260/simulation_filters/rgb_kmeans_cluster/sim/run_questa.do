# From the extracted project in Windows CMD: vsim -c -do sim/run_questa.do
onerror {quit -code 1}
if {![file exists sim/sources.txt]} {
    set root [file normalize [file join [file dirname [info script]] ..]]
    cd $root
}
if {![file exists sim/sources.txt]} {
    echo "Start Questa from the extracted rgb_kmeans_cluster folder."
    quit -code 1
}
file mkdir build results
set lib [file normalize build/questa]
if {![file isdirectory $lib]} {vlib $lib}
vmap work $lib
set fd [open sim/sources.txt r]
set sources [split [string trim [read $fd]] "\n"]
close $fd
foreach src $sources {
    vcom -2008 -work work [string trim $src]
}
proc stream_byte {fd} {
    if {[binary scan [read $fd 1] c value] != 1} {error "Truncated JPEG header"}
    return [expr {$value & 255}]
}

proc jpeg_dimensions {name} {
    set fd [open $name rb]
    if {[stream_byte $fd] != 255 || [stream_byte $fd] != 216} {close $fd; error "Invalid JPEG header"}
    while {[stream_byte $fd] == 255} {
        set tag [stream_byte $fd]
        while {$tag == 255} {set tag [stream_byte $fd]}
        if {$tag == 217 || $tag == 218} {break}
        set length [expr {256*[stream_byte $fd]+[stream_byte $fd]}]
        if {$length < 2} {break}
        if {$tag == 192} {
            set bits [stream_byte $fd]
            set height [expr {256*[stream_byte $fd]+[stream_byte $fd]}]
            set width [expr {256*[stream_byte $fd]+[stream_byte $fd]}]
            close $fd
            if {$bits != 8 || $width < 1 || $height < 1} {error "Unsupported JPEG dimensions or precision"}
            return [list $width $height]
        }
        seek $fd [expr {$length-2}] current
    }
    close $fd
    error "Expected an 8-bit baseline JPEG"
}

set lut {}
if {[info exists 2]} {set lut [set 2]}
set input images/PIC1.JPG
if {[info exists 1]} {set input [set 1]}
set is_bmp [string equal -nocase [file extension $input] ".bmp"]
if {$is_bmp} {
    set fd [open $input rb]
    set header [read $fd 54]
    close $fd
    if {[string length $header] != 54 || [string range $header 0 1] ne "BM"} {
        error "Invalid BMP header"
    }
    binary scan $header @18ii width signed_height
    set height [expr {abs($signed_height)}]
    if {$width < 1 || $height < 1} {error "Invalid BMP dimensions"}
} else {
    lassign [jpeg_dimensions $input] width height
}
set output [file join results "[file rootname [file tail $input]]_filtered.bmp"]
set bench tb_surface_image
set options {}
if {!$is_bmp} {
    set fixture [file join build "[file rootname [file tail $input]]_decoded.bmp"]
    lappend options -gG_DECODED_BMP=$fixture
}
if {$lut ne ""} {set bench tb_image; lappend options -gG_LUT=$lut}
if {$bench eq "tb_surface_image" && [info exists ::env(PIC_EXACT_FILL)]} {
    set exact $::env(PIC_EXACT_FILL)
    if {$exact ni {true false}} {error "PIC_EXACT_FILL must be true or false"}
    lappend options -gG_EXACT_FILL=$exact
    if {$exact eq "false"} {set output [file join results "[file rootname [file tail $input]]_bounded.bmp"]}
}
vsim -onfinish stop -voptargs=+acc -gG_GAPS=false {*}$options -gG_INPUT=$input -gG_OUTPUT=$output -gG_WIDTH=$width -gG_HEIGHT=$height work.$bench
set BreakOnAssertion 2
set load_start [clock milliseconds]
run 1 ns
set stream_start [clock milliseconds]
run -all
echo "Image loading (including fixture write on JPEG runs): [expr {$stream_start-$load_start}] ms"
echo "RTL simulation and output: [expr {[clock milliseconds]-$stream_start}] ms"
if {[string trim [examine -radix binary sim:/$bench/test_passed] "'"] ne "1"} {
    echo "FAIL: testbench did not complete"
    quit -code 1
}
if {!$is_bmp} {echo "Exact decoded input for repeat runs: $fixture"}
echo "PASS: $output"
quit -code 0

