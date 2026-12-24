// Standalone combinational multiplier for the symmetric 243-tap, M=4 FIR.
// Each output lane receives its own pre-adder data and shares the fixed
// coefficient constants. No clock, reset or local state is required.
module polyphase_multiplier
    import dsp_decimator_pkg::*;
    import dsp_architecture_pkg::preadd_t;
    import dsp_architecture_pkg::sym_product_t;
#(
    parameter int INPUT_SAMPLES_PER_CYCLE =
        dsp_architecture_pkg::INPUT_SAMPLES_PER_CYCLE,
    localparam int SAMPLES_PER_BRANCH =
        INPUT_SAMPLES_PER_CYCLE / DECIM_FACTOR
)
(
    input wire in_valid,

    // Match the output interfaces of the verified pre-adder.
    input wire preadd_t Preadd_02
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS-1],
    input wire preadd_t Preadd_1
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS/2-1],
    input wire preadd_t Preadd_3
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS/2-1],
    input wire adc_sample_t Centre_Sample [0:SAMPLES_PER_BRANCH-1],

    // Preserve full precision and use a common signed Product width.
    output wire sym_product_t Product_02
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS-1],
    output wire sym_product_t Product_1
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS/2-1],
    output wire sym_product_t Product_3
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS/2-1],
    output wire sym_product_t Product_Centre [0:SAMPLES_PER_BRANCH-1],
    output wire out_valid
);
    timeunit 1ns;
    timeprecision 1ps;

    // MATLAB-derived signed coefficient constants.
    import dsp_coefficients_pkg::*;

    // Combinational data path: invalid Products are ignored downstream.
    assign out_valid = in_valid;

    generate
        for (genvar j = 0; j < SAMPLES_PER_BRANCH; j++) begin : g_lane
            wire product_t Centre_Product;

            // Cross-branch pairs: h0[i] = h2[60-i].
            // Signed 9-bit Preadd x signed 16-bit coefficient = 25-bit Product.
            for (genvar i = 0; i < BRANCH_TAPS; i++) begin : g_phase02
                assign Product_02[j][i] = Preadd_02[j][i] * COEFF_02[i];
            end

            // Internally symmetric phase 1 and phase 3.
            // Phase 3 padding is already excluded by the pre-adder and package.
            for (genvar i = 0; i < BRANCH_TAPS/2; i++) begin : g_internal
                assign Product_1[j][i] = Preadd_1[j][i] * COEFF_1[i];
                assign Product_3[j][i] = Preadd_3[j][i] * COEFF_3[i];
            end

            // Centre sample has no symmetric partner: 8 x 16 = 24 bits.
            // Explicitly sign-extend this result to the common 25-bit width.
            assign Centre_Product = Centre_Sample[j] * COEFF_CENTRE;
            assign Product_Centre[j] = sym_product_t'(Centre_Product);

        end
    endgenerate
endmodule
