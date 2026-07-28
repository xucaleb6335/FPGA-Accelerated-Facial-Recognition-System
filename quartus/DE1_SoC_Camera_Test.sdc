create_clock -name CLOCK_50 -period 20.000 [get_ports CLOCK_50]
create_clock -name TD_CLK27 -period 37.037 [get_ports TD_CLK27]
# derive_pll_clocks registers the 25 MHz output of vga_pll as a generated clock
derive_pll_clocks
derive_clock_uncertainty
# LEDs / HEX / I2C are slow — don't let Fitter chase them
set_false_path -to   [get_ports {LEDR[*] HEX0[*] HEX1[*] HEX2[*] HEX3[*] HEX4[*] HEX5[*]}]
set_false_path -from [get_ports {KEY[*] SW[*]}]
set_false_path -to   [get_ports {FPGA_I2C_SCLK TD_RESET_N}]
set_false_path -from [get_ports {TD_DATA[*]}]
# VGA DAC outputs — driven combinatorially from 25 MHz domain, not timing-critical
set_false_path -to   [get_ports {VGA_R[*] VGA_G[*] VGA_B[*] VGA_HS VGA_VS VGA_BLANK_N VGA_SYNC_N VGA_CLK}]