# Keep each complete QKV engine in one SLR. This only constrains placement.
# The top-level interface and routing retain the original tool settings.
proc qkv_engine_name {index} {
    return [format {g_eng[%d].u_engine} $index]
}

proc qkv_engine_pblock {index} {
    return [format {qkv_engine_%d} $index]
}

proc qkv_constrain_engine_placement {} {
    set engines [get_cells -quiet -hierarchical -regexp {^g_eng\[[0-9]+\]\.u_engine$}]
    if {[llength $engines] != 3 || [llength [get_slrs -quiet]] != 3} {
        error "QKV placement expected exactly three engine hierarchies and three SLRs"
    }
    for {set index 0} {$index < 3} {incr index} {
        set engine_name [qkv_engine_name $index]
        set engine [filter $engines [format {NAME == "%s"} $engine_name]]
        set slr [get_slrs -quiet [format "SLR%d" $index]]
        if {[llength $engine] != 1 || [llength $slr] != 1} {
            error "QKV placement object missing for $engine_name"
        }
        set slr_sites [get_sites -quiet -of_objects $slr]
        set slr_dsp_sites [get_sites -quiet -of_objects $slr -filter {SITE_TYPE == DSP48E2}]
        if {[llength $slr_sites] == 0 || [llength $slr_dsp_sites] < 1536} {
            error "QKV placement SLR site map is incomplete for $slr"
        }
        set pblock [create_pblock [qkv_engine_pblock $index]]
        resize_pblock $pblock -add $slr_sites
        add_cells_to_pblock $pblock $engine
        set_property IS_SOFT false $pblock

        set pblock_dsp_sites [get_sites -quiet -of_objects $pblock -filter {SITE_TYPE == DSP48E2}]
        if {[lsort $pblock_dsp_sites] ne [lsort $slr_dsp_sites]} {
            error "QKV pblock DSP site map does not match $slr"
        }
        set members [get_cells -quiet -of_objects $pblock]
        if {[lsearch -exact $members $engine_name] == -1} {
            error "QKV pblock $pblock did not bind hierarchy $engine_name"
        }
        if {[get_property IS_SOFT $pblock] || [get_property CONTAIN_ROUTING $pblock]} {
            error "QKV pblock $pblock is not a hard placement-only constraint"
        }
        puts "QKV_SLR_BOUND engine=$engine_name slr=$slr sites=[llength $slr_sites] dsp_sites=[llength $slr_dsp_sites] hard=1 contain_routing=0"
    }
}

proc qkv_check_engine_placement {} {
    set resources [get_cells -quiet -hierarchical -filter {REF_NAME == DSP48E2 || REF_NAME == RAMB18E2}]
    for {set index 0} {$index < 3} {incr index} {
        set engine_name [qkv_engine_name $index]
        set slr [get_slrs [format "SLR%d" $index]]
        set allowed_sites {}
        foreach site [get_sites -quiet -of_objects $slr] {
            dict set allowed_sites $site 1
        }
        set dsp_count 0
        set bram_count 0
        foreach cell $resources {
            if {[string first "${engine_name}/" $cell] != 0} {
                continue
            }
            set loc [get_property LOC $cell]
            if {![dict exists $allowed_sites $loc]} {
                error "QKV constrained resource $cell is outside $slr at $loc"
            }
            if {[get_property REF_NAME $cell] eq "DSP48E2"} {
                incr dsp_count
            } else {
                incr bram_count
            }
        }
        if {$dsp_count != 1536 || $bram_count != 80} {
            error "QKV resource check for $engine_name got DSP=$dsp_count BRAM=$bram_count"
        }
        puts "QKV_SLR_PLACED engine=$engine_name slr=$slr dsp=$dsp_count ramb18=$bram_count"
    }
}
