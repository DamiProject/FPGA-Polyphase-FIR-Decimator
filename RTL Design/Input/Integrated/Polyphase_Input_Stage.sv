// Integrate the independently verified commutator, delay line and pre-adder.
// No additional registers are introduced by this parent module.
module polyphase_input_stage
    import dsp_decimator_pkg::*;
    import dsp_architecture_pkg::preadd_t;
#(
    // Propagate the same lane-count parameter to all child instances.
    parameter int INPUT_SAMPLES_PER_CYCLE =
        dsp_architecture_pkg::INPUT_SAMPLES_PER_CYCLE,

    localparam int SAMPLES_PER_BRANCH =
        INPUT_SAMPLES_PER_CYCLE / DECIM_FACTOR
)
(
    input wire clk,
    input wire rst,
    input wire in_valid,

    // Chronologically ordered, simultaneous ADC input samples.
    input wire adc_sample_t adc_in
        [0:INPUT_SAMPLES_PER_CYCLE-1],

    // Retain the original output for input-window verification.
    // Position 0 contains the newest sample in each window.
    output wire adc_sample_t Input_Window
        [0:DECIM_FACTOR-1]
        [0:SAMPLES_PER_BRANCH-1]
        [0:BRANCH_TAPS-1],

    // Prepared samples for the future multiplication stage.
    output wire preadd_t Preadd_02
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS-1],
    output wire preadd_t Preadd_1
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS/2-1],
    output wire preadd_t Preadd_3
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS/2-1],
    output wire adc_sample_t Centre_Sample
        [0:SAMPLES_PER_BRANCH-1],

    // Qualifies both Input_Window and the prepared sample outputs.
    output wire out_valid
);

    timeunit 1ns;
    timeprecision 1ps;

    // =============================================
    // INTERNAL COMBINATIONAL CONNECTIONS
    // =============================================
    wire adc_sample_t phase_samples
        [0:DECIM_FACTOR-1]
        [0:SAMPLES_PER_BRANCH-1];

    // Delay-line valid qualifies the pre-adder inputs.
    wire window_valid;

    // =============================================
    // CHILD MODULE 1: POLYPHASE COMMUTATOR
    // =============================================
    polyphase_commutator #(
        .INPUT_SAMPLES_PER_CYCLE(INPUT_SAMPLES_PER_CYCLE)
    ) u_commutator (
        .adc_in    (adc_in),
        .phase_out (phase_samples)
    );

    // =============================================
    // CHILD MODULE 2: POLYPHASE DELAY LINE
    // =============================================
    // This child owns the history registers and reset qualification.
    polyphase_delay_line #(
        .INPUT_SAMPLES_PER_CYCLE(INPUT_SAMPLES_PER_CYCLE)
    ) u_delay_line (
        .clk          (clk),
        .rst          (rst),
        .in_valid     (in_valid),
        .phase_in     (phase_samples),
        .Input_Window (Input_Window),
        .out_valid    (window_valid)
    );

    // =============================================
    // CHILD MODULE 3: POLYPHASE PRE-ADDER
    // =============================================
    // No clock or reset: all pre-addition and valid propagation
    // are combinational. Input_Window is also exposed above.
    polyphase_pre_adder #(
        .INPUT_SAMPLES_PER_CYCLE(INPUT_SAMPLES_PER_CYCLE)
    ) u_pre_adder (
        .in_valid      (window_valid),
        .Input_Window  (Input_Window),
        .Preadd_02     (Preadd_02),
        .Preadd_1      (Preadd_1),
        .Preadd_3      (Preadd_3),
        .Centre_Sample (Centre_Sample),
        .out_valid     (out_valid)
    );

endmodule
