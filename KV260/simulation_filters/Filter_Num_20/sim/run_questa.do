onerror {quit -code 2}
onbreak {quit -code 2}
do sim/compile.do
file mkdir results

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

set inputs {}
if {![info exists env(FILTER20_INPUT)]} {
    set inputs [list images/PIC1.JPG]
} elseif {$env(FILTER20_INPUT) eq "--all"} {
    for {set i 1} {$i <= 12} {incr i} {
        set files [glob -nocomplain -directory images [format {PIC%d.[jJ][pP][gG]} $i]]
        if {[llength $files] != 1} {error "Expected one JPEG for PIC$i in images"}
        lappend inputs [lindex $files 0]
    }
} else {
    set inputs [list $env(FILTER20_INPUT)]
}
foreach input $inputs {
    lassign [jpeg_dimensions $input] width height
    set output [file join results "[file rootname [file tail $input]]_filtered.bmp"]
    set partial ${output}.partial
    puts "Simulating $input ($width x $height) -> $output"
    vsim -onfinish stop -voptargs=+acc -gG_INPUT=$input -gG_OUTPUT=$partial \
        -gG_WIDTH=$width -gG_HEIGHT=$height work.tb_matte_jpeg
    set BreakOnAssertion 2
    run -all
    if {[string trim [examine -radix binary sim:/tb_matte_jpeg/test_passed] "'"] ne "1"} {
        error "The testbench did not finish $input"
    }
    quit -sim
    set expected [expr {54 + ((3*$width + 3)/4)*4*$height}]
    if {[file size $partial] != $expected} {error "Incomplete BMP for $input"}
    file rename -force $partial $output
    puts "Wrote $output"
}
puts "Completed [llength $inputs] image(s)."
quit -code 0
