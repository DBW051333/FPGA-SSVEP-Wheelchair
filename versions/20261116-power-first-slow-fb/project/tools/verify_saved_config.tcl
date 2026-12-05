# Verify that the saved process config (impl/fusion_process_config.json)
# alone drives the flow after open_project, with no set_option calls.
open_project {C:/Users/DING/Desktop/Qiansai/SSVEP_Parallel_Statistics_20261103/project/fusion.gprj}
foreach opt {verilog_std top_module output_base_name include_path} {
    if {[catch {set v [get_option -$opt]} err]} {
        if {[catch {set v [get_option $opt]} err2]} {
            puts "OPT $opt = <unreadable: $err / $err2>"
        } else {
            puts "OPT $opt = $v"
        }
    } else {
        puts "OPT $opt = $v"
    }
}
if {[catch {run syn} err]} {
    puts "RUN_SYNTHESIS_FAILED: $err"
} else {
    puts "RUN_SYNTHESIS_OK"
}
exit
