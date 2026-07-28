// PLL wrapper: 50 MHz in → 25 MHz out for VGA pixel clock.
// Uses Altera altpll megafunction (works in Quartus Prime Lite on Cyclone V).
// Quartus automatically selects internal VCO M/N to satisfy the Cyclone V
// VCO range (600–1600 MHz) while achieving the requested 1:2 ratio.
module vga_pll (
    input  logic clk50,
    output logic clk25,
    output logic locked
);
    altpll #(
        .intended_device_family ("Cyclone V"),
        .lpm_type               ("altpll"),
        .operation_mode         ("NORMAL"),
        .inclk0_input_frequency (20000),   // 50 MHz → period = 20 000 ps
        .clk0_multiply_by       (1),
        .clk0_divide_by         (2),       // output = 50 × 1/2 = 25 MHz
        .clk0_duty_cycle        (50),
        .clk0_phase_shift       ("0")
    ) u (
        .inclk          ({1'b0, clk50}),
        .clk            ({4'b0, clk25}),
        .locked         (locked),
        // required tie-offs
        .areset         (1'b0),
        .pfdena         (1'b1),
        .clkena         ({6{1'b1}}),
        .extclkena      ({4{1'b1}}),
        .fbin           (1'b1),
        .clkswitch      (1'b0),
        .scanclk        (1'b0),
        .scandata        (1'b0),
        .scanclkena     (1'b1),
        .phasestep      (1'b1),
        .phaseupdown    (1'b1),
        .phasecounterselect (4'b0)
    );
endmodule
