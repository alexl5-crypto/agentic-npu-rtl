create_clock -name primary -period 2.500000000000 [get_ports clk]
set_clock_uncertainty 0.10 [get_clocks primary]
set_input_delay 0.25 -clock [get_clocks primary] [get_ports -filter {DIRECTION == IN && NAME != clk}]
set_output_delay 0.25 -clock [get_clocks primary] [get_ports -filter {DIRECTION == OUT}]
