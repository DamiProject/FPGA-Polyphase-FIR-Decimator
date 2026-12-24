/*
 * Polyphase_Product_Stage.sv
 *
 * Integrates the independently verified polyphase input stage
 * and symmetry-optimized multiplier.
 *
 * Datapath:
 * ADC samples -> Input Stage -> Multiplier -> Products
 *
 * No additional arithmetic, registers or clock-cycle latency
 * are introduced by this parent module.
 */

module polyphase_product_stage
    import dsp_decimator_pkg::*;
    import dsp_architecture_pkg::preadd_t;
    import dsp_architecture_pkg::sym_product_t;
#(
    // Propagate the same lane-count parameter to both children.
    parameter int INPUT_SAMPLES_PER_CYCLE =
        dsp_architecture_pkg::INPUT_SAMPLES_PER_CYCLE,

    // Number of parallel decimated output lanes.
    localparam int SAMPLES_PER_BRANCH =
        INPUT_SAMPLES_PER_CYCLE / DECIM_FACTOR
)
(
    // =============================================
    // CONTROL INPUTS
    // =============================================
    input wire clk,
    input wire rst,
    input wire in_valid,

    // =============================================
    // ADC INPUT SAMPLES
    // =============================================
    // Chronologically ordered, parallel ADC samples.
    input wire adc_sample_t adc_in
        [0:INPUT_SAMPLES_PER_CYCLE-1],

    // =============================================
    // SYMMETRY-OPTIMIZED PRODUCT OUTPUTS
    // =============================================
    // All Products use the common signed Q10.15 format.

    // Cross-branch symmetry: phases 0 and 2.
    output wire sym_product_t Product_02
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS-1],

    // Internal symmetry: phase 1.
    output wire sym_product_t Product_1
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS/2-1],

    // Internal symmetry: phase 3.
    output wire sym_product_t Product_3
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS/2-1],

    // Product associated with the unpaired centre sample.
    output wire sym_product_t Product_Centre
        [0:SAMPLES_PER_BRANCH-1],

    // Qualifies all four Product output groups.
    output wire out_valid
);

    timeunit 1ns;
    timeprecision 1ps;

    // =============================================
    // INTERNAL COMBINATIONAL CONNECTIONS
    // =============================================

    // Retain the input-stage window internally.
    // This signal is not required by the multiplier.
    wire adc_sample_t Input_Window
        [0:DECIM_FACTOR-1]
        [0:SAMPLES_PER_BRANCH-1]
        [0:BRANCH_TAPS-1];

    // Signed Q9.0 pre-adder outputs.
    wire preadd_t Preadd_02
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS-1];

    wire preadd_t Preadd_1
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS/2-1];

    wire preadd_t Preadd_3
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS/2-1];

    // Signed Q8.0 unpaired centre sample.
    wire adc_sample_t Centre_Sample
        [0:SAMPLES_PER_BRANCH-1];

    // Input-stage output valid qualifies multiplier inputs.
    wire preadd_valid;

    // =============================================
    // CHILD MODULE 1: POLYPHASE INPUT STAGE
    // =============================================
    // Contains the commutator, delay line and pre-adder.
    // The delay line maintains continuous sample history.

    polyphase_input_stage #(
        .INPUT_SAMPLES_PER_CYCLE(INPUT_SAMPLES_PER_CYCLE)
    ) u_input_stage (
        .clk           (clk),
        .rst           (rst),
        .in_valid      (in_valid),
        .adc_in        (adc_in),
        .Input_Window  (Input_Window),
        .Preadd_02     (Preadd_02),
        .Preadd_1      (Preadd_1),
        .Preadd_3      (Preadd_3),
        .Centre_Sample (Centre_Sample),
        .out_valid     (preadd_valid)
    );

    // =============================================
    // CHILD MODULE 2: POLYPHASE MULTIPLIER
    // =============================================
    // Combinational multiplication using the existing
    // MATLAB-derived coefficient constants.
    // No clock, reset or additional state is required.

    polyphase_multiplier #(
        .INPUT_SAMPLES_PER_CYCLE(INPUT_SAMPLES_PER_CYCLE)
    ) u_multiplier (
        .in_valid       (preadd_valid),
        .Preadd_02      (Preadd_02),
        .Preadd_1       (Preadd_1),
        .Preadd_3       (Preadd_3),
        .Centre_Sample  (Centre_Sample),
        .Product_02     (Product_02),
        .Product_1      (Product_1),
        .Product_3      (Product_3),
        .Product_Centre (Product_Centre),
        .out_valid      (out_valid)
    );

endmodule
