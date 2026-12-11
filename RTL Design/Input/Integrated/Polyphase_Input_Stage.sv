// Integrate the verified commutator and delay-line modules.
// No additional registers or arithmetic are introduced here.
module polyphase_input_stage
    import dsp_decimator_pkg::*;
#(
    // Default to Candidate B. The parent propagates this
    // same parameter value to both child instances.
    parameter int INPUT_SAMPLES_PER_CYCLE =
        dsp_architecture_pkg::INPUT_SAMPLES_PER_CYCLE,

    // Derive the interface dimension from the actual module
    // parameter, including any override at instantiation.
    localparam int SAMPLES_PER_BRANCH =
        INPUT_SAMPLES_PER_CYCLE / DECIM_FACTOR
)
(
    // Clock and control signals for the delay line.
    input wire clk,
    input wire rst,
    input wire in_valid,

    // Chronologically ordered, simultaneous ADC input samples.
    input wire adc_sample_t adc_in
        [0:INPUT_SAMPLES_PER_CYCLE-1],

    // Parallel input windows: branch, lane, sample position.
    // Position 0 contains the newest sample for each window.
    output wire adc_sample_t Input_Window
        [0:DECIM_FACTOR-1]
        [0:SAMPLES_PER_BRANCH-1]
        [0:BRANCH_TAPS-1],

    // Indicates whether the current input windows are valid.
    output wire out_valid
);

    timeunit 1ns;
    timeprecision 1ps;

    // =============================================
    // INTERNAL COMBINATIONAL CONNECTION
    // =============================================
    // The commutator drives this net; the delay line reads it.
    // Candidate B: 4 branches x 16 signed 8-bit samples.
    wire adc_sample_t phase_samples
        [0:DECIM_FACTOR-1]
        [0:SAMPLES_PER_BRANCH-1];

    // =============================================
    // CHILD MODULE 1: POLYPHASE COMMUTATOR
    // =============================================
    // Route the incoming ADC samples to their branches.
    // No clock, reset or valid signals are needed here.
    polyphase_commutator #(
        .INPUT_SAMPLES_PER_CYCLE(INPUT_SAMPLES_PER_CYCLE)
    ) u_commutator (
        .adc_in    (adc_in),
        .phase_out (phase_samples)
    );

    // =============================================
    // CHILD MODULE 2: POLYPHASE DELAY LINE
    // =============================================
    // Construct the parallel input windows using the incoming
    // branch samples and the internally retained history.
    // The child owns all history registers and valid logic.
    polyphase_delay_line #(
        .INPUT_SAMPLES_PER_CYCLE(INPUT_SAMPLES_PER_CYCLE)
    ) u_delay_line (
        .clk          (clk),
        .rst          (rst),
        .in_valid     (in_valid),
        .phase_in     (phase_samples),
        .Input_Window (Input_Window),
        .out_valid    (out_valid)
    );

endmodule
