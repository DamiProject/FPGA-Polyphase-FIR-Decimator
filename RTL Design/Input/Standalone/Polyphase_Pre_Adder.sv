// Combinational pre-addition for the symmetric 243-tap, M=4 FIR.
// The four-branch coefficient topology is fixed; lane count is configurable.
module polyphase_pre_adder
    import dsp_decimator_pkg::*;
    import dsp_architecture_pkg::preadd_t;
#(
    parameter int INPUT_SAMPLES_PER_CYCLE =
        dsp_architecture_pkg::INPUT_SAMPLES_PER_CYCLE,
    localparam int SAMPLES_PER_BRANCH =
        INPUT_SAMPLES_PER_CYCLE / DECIM_FACTOR
)
(
    input wire in_valid,
    input wire adc_sample_t Input_Window
        [0:DECIM_FACTOR-1][0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS-1],

    // Phase 0 coefficients represent the cross-branch pairs.
    output wire preadd_t Preadd_02
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS-1],
    // Each internally symmetric branch has 30 pairs.
    output wire preadd_t Preadd_1
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS/2-1],
    output wire preadd_t Preadd_3
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS/2-1],
    // Centre sample bypasses the pre-adder without a width change.
    output wire adc_sample_t Centre_Sample [0:SAMPLES_PER_BRANCH-1],
    output wire out_valid
);
    timeunit 1ns;
    timeprecision 1ps;

    // No local state: valid qualifies the current combinational results.
    // Upstream input-stage valid already accounts for reset.
    assign out_valid = in_valid;

    // Each generate iteration creates separate parallel hardware.
    generate
        for (genvar j = 0; j < SAMPLES_PER_BRANCH; j++) begin : g_lane

            // Cross-branch symmetry: h0[i] = h2[60-i].
            for (genvar i = 0; i < BRANCH_TAPS; i++) begin : g_phase02
                assign Preadd_02[j][i] =
                    preadd_t'(Input_Window[0][j][i]) +
                    preadd_t'(Input_Window[2][j][BRANCH_TAPS-1-i]);
            end

            // Internal symmetry: h1[i] = h1[60-i].
            // Phase 3 has only 60 actual coefficients: h3[i] = h3[59-i].
            for (genvar i = 0; i < BRANCH_TAPS/2; i++) begin : g_internal
                assign Preadd_1[j][i] =
                    preadd_t'(Input_Window[1][j][i]) +
                    preadd_t'(Input_Window[1][j][BRANCH_TAPS-1-i]);
                assign Preadd_3[j][i] =
                    preadd_t'(Input_Window[3][j][i]) +
                    preadd_t'(Input_Window[3][j][BRANCH_TAPS-2-i]);
            end

            // Original h[121] = h1[30]: no symmetric partner.
            assign Centre_Sample[j] = Input_Window[1][j][BRANCH_TAPS/2];
        end
    endgenerate
endmodule
