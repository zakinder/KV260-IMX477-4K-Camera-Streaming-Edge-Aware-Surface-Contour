# Start from the project directory, or use run.cmd from any directory.
onerror {quit -code 1}
set root [file normalize [pwd]]
set manifest_path [file join $root sim sources.txt]
if {![file isfile $manifest_path]} {
    error "Missing $manifest_path. Start Questa from the Filter_Num_8 project directory."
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

set pic [file join $root images PIC1.JPG]
if {[info exists env(FILTER8_INPUT)] && $env(FILTER8_INPUT) ne ""} {
    set pic [file normalize [file join $root $env(FILTER8_INPUT)]]
}
if {![file isfile $pic]} {
    error "Input JPEG not found: $pic"
}
set bmp [file join $root results [file rootname [file tail $pic]]_filtered.bmp]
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
lassign [jpeg_dimensions $pic] width height
vsim -onfinish exit -gG_WIDTH=$width -gG_HEIGHT=$height -gG_INPUT=$pic -gG_OUTPUT=$bmp work.tb_pic1
run -all
