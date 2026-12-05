# Run the default board project from the repository root.
set repository [file dirname [file normalize [info script]]]
source [file join $repository versions 20261116-power-first-slow-fb project build.tcl]
