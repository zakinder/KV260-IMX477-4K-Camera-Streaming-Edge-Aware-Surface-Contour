# Add the synthesizable filter to the current Vivado project.
# Run: source {/path/to/Designer10_Fusion/add_sources.tcl}
apply {{root} {
    set src_set [get_filesets sources_1]
    set sources {}
    foreach manifest {base_files.f rev6_files.f external_files.f fusion_files.f} {
        set fd [open [file join $root $manifest] r]
        set lines [split [read $fd] "\n"]
        close $fd
        foreach line $lines {
            set relative [string trim $line]
            if {$relative eq "" || [string index $relative 0] eq "#"} { continue }
            set path [file normalize [file join $root $relative]]
            if {![file isfile $path]} { error "Missing VHDL source $path" }
            lappend sources $path
        }
    }
    add_files -norecurse -fileset $src_set $sources
    set_property FILE_TYPE {VHDL 2008} [get_files $sources]
    update_compile_order -fileset $src_set
    puts "Added [llength $sources] VHDL sources for designer10_fusion_axis."
}} [file dirname [file normalize [info script]]]
