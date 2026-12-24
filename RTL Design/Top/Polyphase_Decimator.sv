// Integrate the independently verified Product Stage and Accumulator.
// Datapath: ADC samples -> Product Stage -> Accumulator -> Decimated Output.
// No additional arithmetic, registers or clock-cycle latency are introduced
// by this parent module.

module polyphase_decimator
    import dsp_decimator_pkg::*;
    import dsp_architecture_pkg::sym_product_t;
#(
    // Propagate the same lane-count parameter to both children.
    parameter int INPUT_SAMPLES_PER_CYCLE =
        dsp_architecture_pkg::INPUT_SAMPLES_PER_CYCLE,

    // Number of parallel decimated output lanes.
    localparam int SAMPLES_PER_BRANCH =
        INPUT_SAMPLES_PER_CYCLE / int'(DECIM_FACTOR)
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
    // Chronologically ordered, parallel Q8.0 ADC samples.
    input wire adc_sample_t adc_in
        [0:INPUT_SAMPLES_PER_CYCLE-1],

    // =============================================
    // DECIMATED OUTPUT SAMPLES
    // =============================================
    // Chronologically ordered, parallel Q11.15 output samples.
    output wire output_code_t Decimated_Output
        [0:SAMPLES_PER_BRANCH-1],

    // Qualifies all decimated output lanes.
    output wire out_valid
);
    timeunit 1ns;
    timeprecision 1ps;

    // =============================================
    // INTERNAL COMBINATIONAL CONNECTIONS
    // =============================================
    // Preserve the four signed Q10.15 Product groups.
    wire sym_product_t Product_02
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS-1];

    wire sym_product_t Product_1
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS/2-1];

    wire sym_product_t Product_3
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS/2-1];

    wire sym_product_t Product_Centre
        [0:SAMPLES_PER_BRANCH-1];

    // Product Stage output valid qualifies the Accumulator inputs.
    wire product_valid;

    // =============================================
    // CHILD MODULE 1: POLYPHASE PRODUCT STAGE
    // =============================================
    // Contains the commutator, delay line, pre-adder and multiplier.
    // The delay line maintains continuous sample history.
    polyphase_product_stage #(
        .INPUT_SAMPLES_PER_CYCLE(INPUT_SAMPLES_PER_CYCLE)
    ) u_product_stage (
        .clk            (clk),
        .rst            (rst),
        .in_valid       (in_valid),
        .adc_in         (adc_in),
        .Product_02     (Product_02),
        .Product_1      (Product_1),
        .Product_3      (Product_3),
        .Product_Centre (Product_Centre),
        .out_valid      (product_valid)
    );

    // =============================================
    // CHILD MODULE 2: POLYPHASE ACCUMULATOR
    // =============================================
    // Four registered processing stages, one result per output lane.
    // The Accumulator owns the valid pipeline and final saturation.
    polyphase_accumulator #(
        .INPUT_SAMPLES_PER_CYCLE(INPUT_SAMPLES_PER_CYCLE)
    ) u_accumulator (
        .clk                (clk),
        .rst                (rst),
        .in_valid           (product_valid),
        .Product_02         (Product_02),
        .Product_1          (Product_1),
        .Product_3          (Product_3),
        .Product_Centre     (Product_Centre),
        .Accumulated_Output (Decimated_Output),
        .out_valid          (out_valid)
    );

endmodule
