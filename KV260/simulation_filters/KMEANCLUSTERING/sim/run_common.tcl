# Shared by the Questa and NVC front ends. All paths are relative to the project.
proc usage {} {
    return "Options: --Filter1 | --Filter2 | --Filter3 | --Filter4 | --FilterAll | --surface-portrait | --surface-portrait-legacy | --live | --feedback-portrait | --feedback-rank | --check-features; --input <BMP>; --passes <positive integer>; --colors <1..30>."
}

proc parse_options {args} {
    set selection 1
    set input images/PIC1_reference_balanced_2048x1152.bmp
    set passes 5
    set colors ""
    while {[llength $args]} {
        set option [string tolower [lindex $args 0]]
        set args [lrange $args 1 end]
        switch -regexp -- $option {
            {^--filter[1-4]$} {set selection [string index $option end]}
            {^--(filterall|all)$} {set selection {1 2 3 4}}
            {^--feedback-(portrait|rank|resize)$} {set selection [string range $option 2 end]}
            {^--surface-portrait(-legacy)?$} {set selection [string range $option 2 end]}
            {^--live$} {set selection live}
            {^--check-features$} {set selection features}
            {^--(passes|input|colors)$} {
                if {![llength $args]} {error "Missing value for $option"}
                set value [lindex $args 0]
                set args [lrange $args 1 end]
                switch -- $option {
                    --passes {set passes $value}
                    --colors {set colors $value}
                    --input {set input $value}
                }
            }
            {^run$} {}
            default {error "Unknown option $option. [usage]"}
        }
    }
    if {![string is integer -strict $passes] || $passes < 1} {
        error "--passes must be a positive integer"
    }
    if {$colors ne "" && (![string is integer -strict $colors] || $colors < 1 || $colors > 30)} {
        error "--colors must be in 1..30"
    }
    return [list $selection $input $passes $colors]
}

proc bmp_dimensions {path} {
    set fd [open $path rb]
    set header [read $fd 54]
    close $fd
    # i = signed little-endian 32-bit integer, s = signed little-endian 16-bit.
    if {[string length $header] != 54 || [string range $header 0 1] ne "BM"} {
        error "Invalid or truncated BMP: $path"
    }
    binary scan $header @10iiii offset dib width height
    binary scan $header @26ssi planes bits compression
    if {$offset != 54 || $dib != 40 || $planes != 1 || $bits != 24 || $compression != 0 ||
        $width < 1 || $height == 0} {error "Expected an uncompressed 24-bit Windows BMP: $path"}
    return [list $width [expr {abs($height)}]]
}

proc source_list {} {
    set fd [open sim/sources.txt]
    set files [split [string trim [read $fd]] "\n"]
    close $fd
    return $files
}

proc execute_selection {selection input passes colors} {
    file mkdir results
    if {$selection eq "features"} {
        simulate tb_kmeans_features {}
        simulate tb_surface_route {}
        simulate tb_surface_global {}
        simulate tb_feedback_cut {}
        return
    }
    lassign [bmp_dimensions $input] width height
    if {[string match feedback-* $selection]} {
        set mode [string range $selection 9 end]
        set stem [file rootname [file tail $input]]
        if {$stem eq "PIC1_reference_balanced_2048x1152"} {set stem PIC1}
        set dest [file normalize [file join results feedback]]
        file mkdir $dest
        set ranked [expr {$mode eq "rank" ? "true" : "false"}]
        simulate tb_feedback [list "-gG_INPUT=[file normalize $input]" "-gG_OUTPUT=[file join $dest ${stem}_${mode}_frame]"             "-gW=$width" "-gH=$height" "-gRANK_MODE=$ranked" "-gTEST_RESIZE=[expr {$mode eq "resize" ? "true" : "false"}]"]
        return
    }
    set stem [file rootname [file tail $input]]
    if {$stem eq "PIC1_reference_balanced_2048x1152"} {set stem PIC1}
    if {$selection eq "surface-portrait" || $selection eq "surface-portrait-legacy"} {
        set legacy [expr {$selection eq "surface-portrait-legacy" ? "true" : "false"}]
        set suffix [expr {$legacy eq "true" ? "SurfacePortraitLegacy" : "SurfacePortrait"}]
        simulate tb_surface_portrait [list "-gG_INPUT=[file normalize $input]" "-gG_OUTPUT=[file normalize [file join results ${stem}_${suffix}.bmp]]" "-gW=$width" "-gH=$height" "-gLEGACY_PORTRAIT=$legacy"]
        return
    }
    if {$selection eq "live"} {
        simulate tb_live_cluster [list "-gG_INPUT=[file normalize $input]" "-gG_OUTPUT=[file normalize [file join results ${stem}_LiveCluster.bmp]]" "-gW=$width" "-gH=$height"]
        return
    }
    foreach id $selection {
        set output [file join results "${stem}_Filter${id}.bmp"]
        set temp "${output}.[clock microseconds].[pid].tmp"
        puts "Filter$id: $input ($width x $height), $passes passes"
        set params [list "-gG_INPUT=[file normalize $input]" "-gG_OUTPUT=[file normalize $temp]" "-gW=$width" "-gH=$height" \
                    "-gFILTER_ID=$id" "-gPASSES=$passes"]
        if {$colors ne ""} {lappend params "-gK=$colors"}
        simulate tb_kmeans $params
        set expected [expr {54 + ((3*$width+3)/4)*4*$height}]
        if {![file exists $temp] || [file size $temp] != $expected} {
            error "Testbench did not write the full $width x $height BMP"
        }
        file rename -force $temp $output
        if {$id == 1} {file copy -force $output [file join results "${stem}_filtered.bmp"]}
        puts "Saved $output"
    }
}
