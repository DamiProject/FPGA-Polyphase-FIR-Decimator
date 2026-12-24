// Standalone accumulator verification. Run with one Questa seed (-sv_seed 1).
// The reference adds the four input groups directly in signed 64-bit arithmetic.
// It uses neither the DUT's internal tree nor its saturation function or limits.
module TB_Polyphase_Accumulator;

    timeunit 1ns;
    timeprecision 1ps;

    import dsp_decimator_pkg::*;
    import dsp_architecture_pkg::*;

    localparam realtime CLK_PERIOD_NS = 1.0e9 / CLK_FREQ_HZ;
    localparam int PAIRS_02 = int'(BRANCH_TAPS);
    localparam int PAIRS_INTERNAL = PAIRS_02 / 2;
    localparam int PRODUCT_MIN = -(1 << (SYM_PRODUCT_WL-1));
    localparam int PRODUCT_MAX =  (1 << (SYM_PRODUCT_WL-1)) - 1;

    // Independent contract: capture on edge 1, observe after edge 4.
    // Four-state arithmetic preserves unknowns until they can be reported.
    typedef logic signed [63:0] ref_code_t;
    localparam ref_code_t REF_MAX =  64'sd33_554_431;
    localparam ref_code_t REF_MIN = -64'sd33_554_432;
    localparam int EDGE_OFFSET = 4 - 1;
    localparam int MAX_ERROR_MESSAGES = 5;

    // =============================================
    // DUT INTERFACE AND INSTANTIATION
    // =============================================

    // The first transition is a falling edge so reset is driven before edge 1.
    logic clk = 1'b1;
    logic rst = 1'b1;
    logic in_valid = 1'b0;

    sym_product_t Product_02 [0:SAMPLES_PER_BRANCH-1][0:PAIRS_02-1];
    sym_product_t Product_1  [0:SAMPLES_PER_BRANCH-1][0:PAIRS_INTERNAL-1];
    sym_product_t Product_3  [0:SAMPLES_PER_BRANCH-1][0:PAIRS_INTERNAL-1];
    sym_product_t Product_Centre [0:SAMPLES_PER_BRANCH-1];

    wire accum_t Accumulated_Output [0:SAMPLES_PER_BRANCH-1];
    wire out_valid;

    polyphase_accumulator #(
        .INPUT_SAMPLES_PER_CYCLE(INPUT_SAMPLES_PER_CYCLE)
    ) dut (
        .clk                (clk),
        .rst                (rst),
        .in_valid           (in_valid),
        .Product_02         (Product_02),
        .Product_1          (Product_1),
        .Product_3          (Product_3),
        .Product_Centre     (Product_Centre),
        .Accumulated_Output (Accumulated_Output),
        .out_valid          (out_valid)
    );

    always #(CLK_PERIOD_NS / 2.0) clk = ~clk;

    // =============================================
    // DIRECTED AND CONSTRAINED-RANDOM PRODUCTS
    // =============================================

    typedef enum {
        STIM_ZERO, STIM_MAX, STIM_MIN, STIM_POS_LIMIT, STIM_NEG_LIMIT,
        STIM_CANCEL, STIM_WALK, STIM_LANE, STIM_BOUNDED, STIM_FULL
    } stimulus_t;

    task automatic fill_products(input sym_product_t value);
        foreach (Product_02[j,i])   Product_02[j][i] = value;
        foreach (Product_1[j,i])    Product_1[j][i]  = value;
        foreach (Product_3[j,i])    Product_3[j][i]  = value;
        foreach (Product_Centre[j]) Product_Centre[j] = value;
    endtask

    function automatic sym_product_t random_product(input stimulus_t stimulus);
        // Use the simulator's single random stream. Never reseed per draw.
        // Even 122 values of -262144 sum to an in-range code (-31981568).
        if (stimulus == STIM_BOUNDED)
            return sym_product_t'(int'($urandom_range(524_287, 0)) - 262_144);

        // Uniform draw across all 25-bit signed Product bit patterns.
        return sym_product_t'($urandom_range(33_554_431, 0));
    endfunction

    task automatic drive_products(input stimulus_t stimulus, input int arg);
        sym_product_t value;
        case (stimulus)
            STIM_ZERO: fill_products('0);
            STIM_MAX:  fill_products(sym_product_t'(PRODUCT_MAX));
            STIM_MIN:  fill_products(sym_product_t'(PRODUCT_MIN));

            // arg = -1, 0, +1 relative to the signed 26-bit boundary.
            // 2 * PRODUCT_MAX + 1 = REF_MAX and 2 * PRODUCT_MIN = REF_MIN.
            STIM_POS_LIMIT, STIM_NEG_LIMIT: begin
                fill_products('0);
                value = (stimulus == STIM_POS_LIMIT) ?
                        sym_product_t'(PRODUCT_MAX) : sym_product_t'(PRODUCT_MIN);
                foreach (Product_Centre[j]) begin
                    Product_02[j][0] = value;
                    Product_1[j][0]  = value;
                    Product_Centre[j] = sym_product_t'(
                        (stimulus == STIM_POS_LIMIT) ? (arg + 1) : arg);
                end
            end

            // Large opposite partial sums must cancel down to -1, 0 or +1.
            // Saturation at an intermediate level can destroy this residual.
            STIM_CANCEL: begin
                fill_products(sym_product_t'(-PRODUCT_MAX));
                foreach (Product_02[j,i])
                    Product_02[j][i] = sym_product_t'(PRODUCT_MAX);
                foreach (Product_Centre[j])
                    Product_Centre[j] = sym_product_t'(-PRODUCT_MAX + arg);
            end

            // Walk one nonzero Product through every position in every lane.
            // Each lane has a distinct tag so a lane swap changes the result.
            STIM_WALK: begin
                fill_products('0);
                foreach (Product_Centre[j]) begin
                    value = sym_product_t'(j + 1);
                    if (arg < PAIRS_02)
                        Product_02[j][arg] = value;
                    else if (arg < PAIRS_02 + PAIRS_INTERNAL)
                        Product_1[j][arg-PAIRS_02] = value;
                    else if (arg < PAIRS_02 + 2*PAIRS_INTERNAL)
                        Product_3[j][arg-PAIRS_02-PAIRS_INTERNAL] = value;
                    else
                        Product_Centre[j] = value;
                end
            end

            // Only lane arg is active. The final pair is forwarded twice.
            // Its sum needs 26 bits and must retain its sign at both levels.
            STIM_LANE: begin
                fill_products('0);
                Product_3[arg][PAIRS_INTERNAL-1] = sym_product_t'(PRODUCT_MIN);
                Product_Centre[arg] = sym_product_t'(-1);
            end

            STIM_BOUNDED, STIM_FULL: begin
                foreach (Product_02[j,i])
                    Product_02[j][i] = random_product(stimulus);
                foreach (Product_1[j,i])
                    Product_1[j][i] = random_product(stimulus);
                foreach (Product_3[j,i])
                    Product_3[j][i] = random_product(stimulus);
                foreach (Product_Centre[j])
                    Product_Centre[j] = random_product(stimulus);
            end

            default: $fatal(1, "ACCUMULATOR_TEST: FAIL - unknown stimulus");
        endcase
    endtask

    // =============================================
    // INDEPENDENT REFERENCE AND DUE-EDGE SCOREBOARD
    // =============================================

    function automatic ref_code_t reference_sum(input int j);
        ref_code_t sum;
        sum = ref_code_t'(Product_Centre[j]);
        for (int i = 0; i < PAIRS_02; i++)
            sum += ref_code_t'(Product_02[j][i]);
        for (int i = 0; i < PAIRS_INTERNAL; i++) begin
            sum += ref_code_t'(Product_1[j][i]);
            sum += ref_code_t'(Product_3[j][i]);
        end
        return sum;
    endfunction

    typedef struct {
        int due_edge;
        stimulus_t stimulus;
        ref_code_t sum [0:SAMPLES_PER_BRANCH-1];
    } expected_vector_t;

    expected_vector_t pending[$];

    int test_cycles = 0;
    int accepted_vectors = 0;
    int flushed_vectors = 0;
    int checked_vectors = 0;
    int valid_checks = 0;
    int data_checks = 0;
    int positive_clips = 0;
    int negative_clips = 0;
    int errors = 0;

    task automatic accept_vector(input stimulus_t stimulus);
        expected_vector_t item;
        item.due_edge = test_cycles + EDGE_OFFSET;
        item.stimulus = stimulus;
        foreach (item.sum[j]) begin
            item.sum[j] = reference_sum(j);
            if ($isunknown(item.sum[j]))
                $fatal(1, "ACCUMULATOR_TEST: FAIL - unknown input edge=%0d lane=%0d",
                       test_cycles, j);
        end
        pending.push_back(item);
        accepted_vectors++;
    endtask

    task automatic check_outputs;
        expected_vector_t item;
        bit expected_valid;
        ref_code_t expected;

        // Advance by clock edge, including bubbles. A missing out_valid must
        // never delay the reference or realign it with a late DUT result.
        expected_valid = 1'b0;
        if (pending.size() != 0)
            expected_valid = (pending[0].due_edge == test_cycles);

        valid_checks++;
        if (out_valid !== expected_valid) begin
            errors++;
            if (errors <= MAX_ERROR_MESSAGES)
                $error("Edge %0d: out_valid expected=%b actual=%b",
                       test_cycles, expected_valid, out_valid);
        end

        if (!expected_valid) return;
        item = pending.pop_front();
        if (out_valid !== 1'b1) return;

        checked_vectors++;
        foreach (item.sum[j]) begin
            // Clamp once, after the entire sum. Keep the reference at 64 bits.
            expected = item.sum[j];
            if (expected > REF_MAX) begin
                expected = REF_MAX;
                positive_clips++;
            end
            else if (expected < REF_MIN) begin
                expected = REF_MIN;
                negative_clips++;
            end

            data_checks++;
            if (ref_code_t'(Accumulated_Output[j]) !== expected) begin
                errors++;
                if (errors <= MAX_ERROR_MESSAGES)
                    $error("Edge %0d %s lane=%0d sum=%0d expected=%0d actual=%0d",
                           test_cycles, item.stimulus.name(), j, item.sum[j],
                           expected, Accumulated_Output[j]);
            end
        end
    endtask

    // =============================================
    // CLOCKING, RESET AND PIPELINE DRAIN
    // =============================================

    task automatic run_cycle(input bit reset_value, input bit valid_value,
                             input stimulus_t stimulus, input int arg = 0);
        logic previous_valid;

        @(negedge clk);
        previous_valid = out_valid;
        rst = reset_value;
        in_valid = valid_value;
        drive_products(stimulus, arg);

        // Changing inputs, including synchronous reset, must not immediately
        // change the registered valid output between rising edges.
        #1ps;
        if (test_cycles != 0 && out_valid !== previous_valid) begin
            errors++;
            if (errors <= MAX_ERROR_MESSAGES)
                $error("out_valid changed before rising edge %0d", test_cycles+1);
        end

        @(posedge clk);
        test_cycles++;
        if (reset_value) begin
            // Discard even a vector due on this edge. Never accept during reset.
            flushed_vectors += pending.size();
            pending.delete();
        end
        else if (valid_value)
            accept_vector(stimulus);

        // Sample after nonblocking assignments and continuous assignments settle.
        #1ps;
        check_outputs();
    endtask

    task automatic drain_pipeline;
        // Three edges finish pending work. One extra edge checks deassertion.
        repeat (EDGE_OFFSET + 1)
            run_cycle(0, 0, STIM_MIN);
        if (pending.size() != 0)
            $fatal(1, "ACCUMULATOR_TEST: FAIL - reference did not drain");
    endtask

    // =============================================
    // TEST SEQUENCE AND VERIFICATION SUMMARY
    // =============================================

    initial begin
        if (INPUT_SAMPLES_PER_CYCLE != 64 || SAMPLES_PER_BRANCH != 16 ||
            DECIM_FACTOR != 4 || FIR_TAPS != 243 || BRANCH_TAPS != 61 ||
            SYM_PRODUCT_WL != 25 || PRODUCT_FWL != 15 ||
            ACC_WL != 26 || ACC_FWL != 15 || ACC_PRODUCTS_PER_LANE != 122 ||
            ACC_PIPELINE_STAGES != 4 || ACC_INITIATION_INTERVAL != 1)
            $fatal(1, "ACCUMULATOR_TEST: FAIL - unsupported configuration");

        // Single valid pulse followed by nonzero invalid vectors.
        run_cycle(1, 0, STIM_ZERO);
        run_cycle(0, 1, STIM_LANE, 0);
        drain_pipeline();

        run_cycle(0, 1, STIM_ZERO);
        run_cycle(0, 1, STIM_MAX);
        run_cycle(0, 1, STIM_MIN);
        for (int delta = -1; delta <= 1; delta++) begin
            run_cycle(0, 1, STIM_POS_LIMIT, delta);
            run_cycle(0, 1, STIM_NEG_LIMIT, delta);
            run_cycle(0, 1, STIM_CANCEL,    delta);
        end

        for (int p = 0; p < ACC_PRODUCTS_PER_LANE; p++)
            run_cycle(0, 1, STIM_WALK, p);
        for (int j = 0; j < SAMPLES_PER_BRANCH; j++)
            run_cycle(0, 1, STIM_LANE, j);

        // 32 bounded and 32 full-range valid vectors with one- and two-cycle
        // gaps. Invalid vectors also change the data presented to the DUT.
        repeat (8) begin
            repeat (4) run_cycle(0, 1, STIM_BOUNDED);
            run_cycle(0, 0, STIM_FULL);
            repeat (4) run_cycle(0, 1, STIM_FULL);
            repeat (2) run_cycle(0, 0, STIM_BOUNDED);
        end

        // The first of four vectors is visible when reset is driven.
        // Reset must flush the other three and override asserted in_valid.
        for (int j = 0; j < 4; j++)
            run_cycle(0, 1, STIM_LANE, j);
        run_cycle(1, 1, STIM_MAX);
        run_cycle(0, 1, STIM_LANE, SAMPLES_PER_BRANCH-1);
        run_cycle(0, 1, STIM_NEG_LIMIT, 1);
        drain_pipeline();

        // Independent workload guard: 221 accepted - 3 flushed = 218 results.
        // 255 edges include 2 resets, 8 drain cycles and 24 other bubbles.
        if (test_cycles != 255 || valid_checks != 255 ||
            accepted_vectors != 221 || flushed_vectors != 3 ||
            checked_vectors != 218 || data_checks != 218*SAMPLES_PER_BRANCH ||
            positive_clips == 0 || negative_clips == 0 || pending.size() != 0) begin
            errors++;
            $error("Incomplete accumulator verification workload");
        end

        $display("Vectors: accepted=%0d flushed=%0d checked=%0d",
                 accepted_vectors, flushed_vectors, checked_vectors);
        $display("Checks: out_valid=%0d lane results=%0d errors=%0d",
                 valid_checks, data_checks, errors);
        $display("Expected saturations: positive=%0d negative=%0d",
                 positive_clips, negative_clips);

        if (errors != 0) $fatal(1, "ACCUMULATOR_TEST: FAIL");
        $display("ACCUMULATOR_TEST: PASS");
        $finish;
    end

endmodule
