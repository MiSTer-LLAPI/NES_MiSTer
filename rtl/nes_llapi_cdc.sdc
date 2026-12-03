# SPDX-License-Identifier: GPL-2.0-or-later
# The platform SDC already places the source and core clocks in exclusive
# groups. Adapted from the GPL-2.0-or-later Coleco LLAPI mailbox constraints.
# Apply physical net bounds without relaxing any original clock/path
# checks. A fitted full-path, all-corner CDC audit is still required: a net
# bound alone does not include any inserted data mux or establish acceptance.
namespace eval ::nes_llapi_cdc {
    variable names [dict create]
    variable applied 0
    foreach_in_collection item [get_registers {*llapi_bridge*}] {
        set name [get_register_info $item -name]
        if {[regexp {(?:^|\|)(?:[^|:]+:)?llapi_bridge([12])\|([^|]+)$} $name -> port leaf]} {
            if {[dict exists $names $port/$leaf]} {
                error "NES LLAPI CDC: duplicate register $port/$leaf"
            }
            dict set names $port/$leaf $name
        }
    }
    proc exact {port leaf} {
        variable names
        if {![dict exists $names $port/$leaf]} {
            error "NES LLAPI CDC: missing register $port/$leaf"
        }
        set name [dict get $names $port/$leaf]
        # Substitute single-character wildcards only for literal bus brackets,
        # then validate the selected full name and uniqueness independently.
        set selected [get_registers [list [string map [list {[} ? {]} ?] $name]]]
        set actual {}
        foreach_in_collection item $selected {lappend actual [get_register_info $item -name]}
        if {[llength $actual] != 1 || [lindex $actual 0] ne $name} {
            error "NES LLAPI CDC: ambiguous selection for $name"
        }
        return $selected
    }
    proc bound {port from to} {
        variable applied
        set_net_delay -max 8.0 -from [exact $port $from] -to [exact $port $to]
        incr applied
    }
    foreach port {1 2} {
        for {set bit 0} {$bit < 112} {incr bit} {
            # Top four normalized button bits are permanently zero.
            if {$bit >= 28 && $bit <= 31} {continue}
            bound $port [format {holding[%d]} $bit] [format {dst_data[%d]} $bit]
        }
        bound $port {holding[112]} dst_valid
        bound $port request_level arrived_meta
        bound $port captured_level returned_meta
        # These stages must survive and retain ordinary same-clock timing.
        foreach leaf {arrived_sync returned_sync audit_parity} {exact $port $leaf}
    }
    if {$applied != 222} {error "NES LLAPI CDC: incomplete physical net coverage"}
}
