create_clock -name clk -period 20.000 [get_ports {clk}]
derive_clock_uncertainty

# Only the initial RX sampling stage sees the serial input.
set_false_path -from [get_ports {uart_rx}] -to [get_registers {*|rx_meta}]
set_false_path -from [get_ports {flap_n}] -to [get_registers {*flap_meta}]

# The push button drives the asynchronous clear of the two reset stages.
set_false_path -from [get_ports {reset_n}] -to [get_registers {reset_meta reset_sync}]

# TX is sampled by the adapter using its own UART clock.
set_false_path -to [get_ports {uart_tx}]

# The onboard LEDs have no external clock.
set_false_path -to [get_ports {leds[*]}]

# VGA is an analog output with no external timing reference.
set_false_path -to [get_ports {vga_*}]
