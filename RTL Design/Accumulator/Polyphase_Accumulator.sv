// Standalone accumulator for the symmetric 243-tap, M=4 FIR.
// One independent seven-level tree per output lane.
// A vector accepted on edge 1 produces a registered result on edge 4.
module polyphase_accumulator
    import dsp_decimator_pkg::*;
    import dsp_architecture_pkg::sym_product_t;
#(
    parameter int INPUT_SAMPLES_PER_CYCLE =
        dsp_architecture_pkg::INPUT_SAMPLES_PER_CYCLE,
    localparam int SAMPLES_PER_BRANCH =
        INPUT_SAMPLES_PER_CYCLE / int'(DECIM_FACTOR)
)
(
    input wire clk,
    input wire rst,
    input wire in_valid,

    // Match the verified multiplier output groups.
    input wire sym_product_t Product_02
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS-1],
    input wire sym_product_t Product_1
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS/2-1],
    input wire sym_product_t Product_3
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS/2-1],
    input wire sym_product_t Product_Centre [0:SAMPLES_PER_BRANCH-1],

    output var accum_t Accumulated_Output [0:SAMPLES_PER_BRANCH-1],
    output wire out_valid
);
    timeunit 1ns;
    timeprecision 1ps;

    import dsp_architecture_pkg::*;

    localparam int PAIRS_02 = int'(BRANCH_TAPS);
    localparam int PAIRS_INTERNAL = PAIRS_02 / 2;

    // A synchronous reset discards all in-flight vectors.
    // Shift every cycle so an invalid input only inserts a bubble.
    logic [ACC_PIPELINE_STAGES-1:0] valid_pipe;

    always_ff @(posedge clk) begin
        if (rst)
            valid_pipe <= '0;
        else
            valid_pipe <= {valid_pipe[ACC_PIPELINE_STAGES-2:0], in_valid};
    end

    assign out_valid = valid_pipe[ACC_PIPELINE_STAGES-1];

    // Compare at full width before narrowing. All codes retain 15
    // fractional bits, so an in-range result needs no shift or rounding.
    function automatic accum_t saturate(input acc_l7_t sum);
        if (sum > acc_l7_t'(ACC_SAT_MAX))
            return ACC_SAT_MAX;
        else if (sum < acc_l7_t'(ACC_SAT_MIN))
            return ACC_SAT_MIN;
        else
            return accum_t'(sum);
    endfunction

    generate
        for (genvar j = 0; j < SAMPLES_PER_BRANCH; j++) begin : g_lane
            wire sym_product_t Products [0:ACC_PRODUCTS_PER_LANE-1];
            wire acc_l1_t Level_1 [0:ACC_L1_COUNT-1];
            wire acc_l2_t Level_2 [0:ACC_L2_COUNT-1];
            wire acc_l3_t Level_3 [0:ACC_L3_COUNT-1];
            wire acc_l4_t Level_4 [0:ACC_L4_COUNT-1];
            wire acc_l5_t Level_5 [0:ACC_L5_COUNT-1];
            wire acc_l6_t Level_6 [0:ACC_L6_COUNT-1];
            wire acc_l7_t Level_7;

            acc_l2_t Stage_1 [0:ACC_L2_COUNT-1];
            acc_l4_t Stage_2 [0:ACC_L4_COUNT-1];
            acc_l6_t Stage_3 [0:ACC_L6_COUNT-1];

            // Flatten within this lane only: 0..60, 61..90, 91..120, 121.
            for (genvar i = 0; i < PAIRS_02; i++) begin : g_phase02
                assign Products[i] = Product_02[j][i];
            end
            for (genvar i = 0; i < PAIRS_INTERNAL; i++) begin : g_internal
                assign Products[PAIRS_02+i] = Product_1[j][i];
                assign Products[PAIRS_02+PAIRS_INTERNAL+i] = Product_3[j][i];
            end
            assign Products[ACC_PRODUCTS_PER_LANE-1] = Product_Centre[j];

            // Stage 1: 122 -> 61 -> 31. Widen both operands before adding.
            for (genvar i = 0; i < ACC_L1_COUNT; i++) begin : g_level1
                assign Level_1[i] = acc_l1_t'(Products[2*i]) +
                                    acc_l1_t'(Products[2*i+1]);
            end
            for (genvar i = 0; i < ACC_L2_COUNT; i++) begin : g_level2
                if (2*i+1 < ACC_L1_COUNT) begin : g_pair
                    assign Level_2[i] = acc_l2_t'(Level_1[2*i]) +
                                        acc_l2_t'(Level_1[2*i+1]);
                end else begin : g_forward
                    assign Level_2[i] = acc_l2_t'(Level_1[2*i]);
                end
            end

            // Stage 2: 31 -> 16 -> 8. Forward the registered last sum.
            for (genvar i = 0; i < ACC_L3_COUNT; i++) begin : g_level3
                if (2*i+1 < ACC_L2_COUNT) begin : g_pair
                    assign Level_3[i] = acc_l3_t'(Stage_1[2*i]) +
                                        acc_l3_t'(Stage_1[2*i+1]);
                end else begin : g_forward
                    assign Level_3[i] = acc_l3_t'(Stage_1[2*i]);
                end
            end
            for (genvar i = 0; i < ACC_L4_COUNT; i++) begin : g_level4
                assign Level_4[i] = acc_l4_t'(Level_3[2*i]) +
                                    acc_l4_t'(Level_3[2*i+1]);
            end

            // Stage 3: 8 -> 4 -> 2.
            for (genvar i = 0; i < ACC_L5_COUNT; i++) begin : g_level5
                assign Level_5[i] = acc_l5_t'(Stage_2[2*i]) +
                                    acc_l5_t'(Stage_2[2*i+1]);
            end
            for (genvar i = 0; i < ACC_L6_COUNT; i++) begin : g_level6
                assign Level_6[i] = acc_l6_t'(Level_5[2*i]) +
                                    acc_l6_t'(Level_5[2*i+1]);
            end

            // Stage 4: 2 -> 1. Preserve Q17.15 until final saturation.
            assign Level_7 = acc_l7_t'(Stage_3[0]) + acc_l7_t'(Stage_3[1]);

            // All arithmetic registers advance together, including during
            // bubbles and reset. Only consume the output when out_valid is high.
            always_ff @(posedge clk) begin
                Stage_1 <= Level_2;
                Stage_2 <= Level_4;
                Stage_3 <= Level_6;
                Accumulated_Output[j] <= saturate(Level_7);
            end
        end
    endgenerate
endmodule
