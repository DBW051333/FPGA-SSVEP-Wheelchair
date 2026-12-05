create_clock -name clk50 -period 20 [get_ports {clk}]
create_generated_clock -name ref27 -source [get_ports {clk}] -multiply_by 27 -divide_by 50 [get_pins {refpll/core/PLL_inst/CLKOUT0}]
create_clock -name serial_source -period 2.693602694 [get_pins {pll/core/PLL_inst/CLKOUT1}]
create_generated_clock -name serial -source [get_pins {pll/core/PLL_inst/CLKOUT1}] -divide_by 1 [get_pins {serial_gate/CLKOUT}]
create_generated_clock -name pixel -source [get_pins {serial_gate/CLKOUT}] -divide_by 5 [get_pins {pixel_div/CLKOUT}]
set_false_path -from [get_ports {rst_n}]
set_false_path -from [get_ports {key_n[*]}] -to [get_cells {*sync1*}]
# Dedicated four-stage pixel reset synchronizer: asynchronous assertion,
# release propagates through four pixel-clock flip-flops before reaching logic.
set_false_path -to [get_pins {reset_sync*/CLEAR}]
# DHCE has an internal four-stage falling-edge enable synchronizer.
set_false_path -to [get_pins {serial_gate/CEN}]
# startup_shift[0] releases RESET while DHCE is disabled. startup_shift[3]
# requests HCLK enable three 50 MHz periods (60 ns) later. This excludes only
# the inactive-clock recovery checks, not any serializer data path.
set_false_path -to [get_pins {tx/l*/ser/RESET pixel_div/RESETN}]


# External TTL UART is asynchronous; only the first receive synchronizer is excluded.
set_false_path -from [get_ports {receiver_rx}] -to [get_cells {*frontend/serial_rx/rx1*}]
# Reset assertion is asynchronous; four 50MHz stages synchronize release.
set_false_path -to [get_pins {system_reset_sync*/CLEAR}]
