// End-to-end verification of the polyphase Product stage.
//
// Independent reference inputs:
//   1. Chronological ADC sample queue.
//   2. Original MATLAB HEX coefficient exports.
//
// Expected Products are calculated using conventional
// FIR tap multiplication and signed 64-bit arithmetic.
// No intermediate DUT signals are used by the reference.

module TB_Polyphase_Product_Stage;

    timeunit 1ns;
    timeprecision 1ps;

    import dsp_decimator_pkg::*;
    import dsp_architecture_pkg::*;

    localparam realtime CLK_PERIOD_NS = 1.0e9 / CLK_FREQ_HZ;

    localparam int PAIRS_INTERNAL = BRANCH_TAPS / 2;
    localparam int CENTRE_TAP = (FIR_TAPS - 1) / 2;

    localparam int CHECKS_PER_VECTOR =
        SAMPLES_PER_BRANCH * (CENTRE_TAP + 1);

    localparam int EXPECTED_CYCLES = 14;
    localparam int EXPECTED_VECTORS = 10;
    localparam int MAX_ERROR_MESSAGES = 20;

    // =============================================
    // DUT INTERFACE AND INSTANTIATION
    // =============================================

    logic clk = 1'b0;
    logic rst = 1'b0;
    logic in_valid = 1'b0;

    adc_sample_t adc_in
        [0:INPUT_SAMPLES_PER_CYCLE-1];

    wire sym_product_t Product_02
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS-1];

    wire sym_product_t Product_1
        [0:SAMPLES_PER_BRANCH-1][0:PAIRS_INTERNAL-1];

    wire sym_product_t Product_3
        [0:SAMPLES_PER_BRANCH-1][0:PAIRS_INTERNAL-1];

    wire sym_product_t Product_Centre
        [0:SAMPLES_PER_BRANCH-1];

    wire out_valid;

    polyphase_product_stage #(
        .INPUT_SAMPLES_PER_CYCLE(INPUT_SAMPLES_PER_CYCLE)
    ) dut (
        .clk            (clk),
        .rst            (rst),
        .in_valid       (in_valid),
        .adc_in         (adc_in),
        .Product_02     (Product_02),
        .Product_1      (Product_1),
        .Product_3      (Product_3),
        .Product_Centre  (Product_Centre),
        .out_valid      (out_valid)
    );

    // Analytical target clock: 156.25 MHz.
    always #(CLK_PERIOD_NS / 2.0) clk = ~clk;

    // =============================================
    // INDEPENDENT REFERENCE DATA
    // =============================================

    // Original MATLAB polyphase coefficient exports.
    coeff_t h0 [0:BRANCH_TAPS-1];
    coeff_t h1 [0:BRANCH_TAPS-1];
    coeff_t h2 [0:BRANCH_TAPS-1];
    coeff_t h3 [0:BRANCH_TAPS-1];

    // Reconstructed original FIR coefficient sequence.
    // Excludes the Phase 3 padding coefficient.
    coeff_t h [0:FIR_TAPS-1];

    // Chronological ADC samples since the latest reset.
    adc_sample_t adc_history[$];

    int accepted_vector_count = 0;

    // Cumulative verification counters.
    int test_cycles = 0;
    int total_accepted_vectors = 0;
    int total_accepted_samples = 0;

    int product_checks = 0;
    int valid_checks = 0;
    int errors = 0;

    // =============================================
    // LOAD ORIGINAL MATLAB COEFFICIENT FILES
    // =============================================

    task automatic check_file(input string path);
        int fd;

        fd = $fopen(path, "r");

        if (fd == 0)
            $fatal(1, "Cannot open reference file: %s", path);

        $fclose(fd);
    endtask

    task automatic load_reference;

        // Paths are relative to RTL_Handoff/build.
        check_file("../Coefficients/phase_0.hex");
        check_file("../Coefficients/phase_1.hex");
        check_file("../Coefficients/phase_2.hex");
        check_file("../Coefficients/phase_3.hex");

        // Independent of dsp_coefficients_pkg.
        $readmemh("../Coefficients/phase_0.hex", h0);
        $readmemh("../Coefficients/phase_1.hex", h1);
        $readmemh("../Coefficients/phase_2.hex", h2);
        $readmemh("../Coefficients/phase_3.hex", h3);

        // Reject missing or unknown coefficient values.
        foreach (h0[i]) begin
            if ($isunknown(h0[i]) ||
                $isunknown(h1[i]) ||
                $isunknown(h2[i]) ||
                $isunknown(h3[i]))

                $fatal(1,
                    "Missing or unknown coefficient at index %0d", i);
        end

        // Confirm the unused Phase 3 padding position.
        if (h3[BRANCH_TAPS-1] !== coeff_t'(0))
            $fatal(1, "Incorrect Phase 3 padding coefficient");

        // Reconstruct h[m] using:
        // Phase = m % DECIM_FACTOR
        // Branch coefficient index = m / DECIM_FACTOR
        foreach (h[m]) begin

            case (m % DECIM_FACTOR)
                0: h[m] = h0[m / DECIM_FACTOR];
                1: h[m] = h1[m / DECIM_FACTOR];
                2: h[m] = h2[m / DECIM_FACTOR];
                3: h[m] = h3[m / DECIM_FACTOR];
            endcase

        end

        // Confirm the symmetry required by the optimized DUT.
        foreach (h[m]) begin

            if (h[m] !== h[FIR_TAPS-1-m])
                $fatal(1,
                    "Reference coefficient symmetry failure at tap %0d",
                    m);

        end

        $display("MATLAB reference coefficients loaded: %0d",
                 FIR_TAPS);

    endtask

    // =============================================
    // ADC STIMULUS GENERATION
    // =============================================

    typedef enum {
        STIM_ZERO,
        STIM_ASCENDING,
        STIM_DESCENDING,
        STIM_RANDOM
    } stimulus_t;

    task automatic drive_adc(input stimulus_t stimulus);

        case (stimulus)

            STIM_ZERO: begin

                foreach (adc_in[lane])
                    adc_in[lane] = '0;

            end

            STIM_ASCENDING: begin

                foreach (adc_in[lane])
                    adc_in[lane] = adc_sample_t'(-128 + lane);

                adc_in[INPUT_SAMPLES_PER_CYCLE-1] =
                    adc_sample_t'(127);

            end

            STIM_DESCENDING: begin

                foreach (adc_in[lane])
                    adc_in[lane] = adc_sample_t'(127 - lane);

                adc_in[INPUT_SAMPLES_PER_CYCLE-1] =
                    adc_sample_t'(-128);

            end

            STIM_RANDOM: begin

                // Questa -sv_seed controls the pseudorandom stream.
                foreach (adc_in[lane])
                    adc_in[lane] =
                        adc_sample_t'($urandom_range(255, 0));

            end

        endcase

    endtask

    // =============================================
    // INDEPENDENT CHRONOLOGICAL SAMPLE LOOKUP
    // =============================================

    function automatic adc_sample_t reference_sample(
        input int sample_index
    );

        // Samples preceding the latest reset are zero.
        if (sample_index < 0)
            return '0;

        // A positive out-of-range index indicates
        // an error in the reference model.
        if (sample_index >= adc_history.size()) begin

            $fatal(1,
                "Reference index %0d exceeds queue size %0d",
                sample_index, adc_history.size());

            return 'x;

        end

        return adc_history[sample_index];

    endfunction

    // =============================================
    // INDEPENDENT SYMMETRIC PAIR CALCULATION
    // =============================================

    function automatic longint reference_pair_product(
        input int n,
        input int m
    );

        int partner;

        longint x_a;
        longint x_b;
        longint h_a;
        longint h_b;

        // Original symmetrical FIR tap position.
        partner = int'(FIR_TAPS) - 1 - m;

        // Obtain samples directly from chronological history.
        x_a = longint'(reference_sample(n - m));
        x_b = longint'(reference_sample(n - partner));

        // Obtain both original MATLAB coefficients.
        h_a = longint'(h[m]);
        h_b = longint'(h[partner]);

        // Conventional multiply-then-add reference.
        // Do not reproduce the DUT pre-addition architecture.
        return (x_a * h_a) + (x_b * h_b);

    endfunction

    // =============================================
    // PRODUCT COMPARISON
    // =============================================

    task automatic check_product(
        input string group_name,
        input int lane,
        input int tap,
        input sym_product_t actual,
        input longint expected
    );

        product_checks++;

        // Sign-extend the actual Product to 64 bits.
        // Do not truncate the independent reference.
        if ($isunknown(actual) ||
            longint'(actual) !== expected) begin

            errors++;

            if (errors <= MAX_ERROR_MESSAGES)

                $error(
                    "Cycle %0d %s lane=%0d tap=%0d expected=%0d actual=%0d",
                    test_cycles, group_name, lane, tap,
                    expected, actual);

        end

    endtask

    // =============================================
    // CHECK ALL PRODUCT GROUPS
    // =============================================

    task automatic check_products;

        int n;
        int m;

        longint expected_centre;

        for (int j = 0; j < SAMPLES_PER_BRANCH; j++) begin

            // Original chronological output sample index.
            // n = 64*c + 4*j + 3
            n = INPUT_SAMPLES_PER_CYCLE * accepted_vector_count
              + int'(DECIM_FACTOR) * j
              + int'(DECIM_PHASE);

            // Phase 0 and Phase 2 symmetrical pairs.
            for (int i = 0; i < BRANCH_TAPS; i++) begin

                m = int'(DECIM_FACTOR) * i;

                check_product(
                    "Phase02", j, i,
                    Product_02[j][i],
                    reference_pair_product(n, m)
                );

            end

            // Phase 1 and Phase 3 internal symmetry.
            for (int i = 0; i < PAIRS_INTERNAL; i++) begin

                m = int'(DECIM_FACTOR) * i + 1;

                check_product(
                    "Phase1", j, i,
                    Product_1[j][i],
                    reference_pair_product(n, m)
                );

                m = int'(DECIM_FACTOR) * i + 3;

                check_product(
                    "Phase3", j, i,
                    Product_3[j][i],
                    reference_pair_product(n, m)
                );

            end

            // The centre tap has no distinct symmetrical partner.
            expected_centre =
                longint'(reference_sample(n - CENTRE_TAP)) *
                longint'(h[CENTRE_TAP]);

            check_product(
                "Centre", j, CENTRE_TAP,
                Product_Centre[j],
                expected_centre
            );

        end

    endtask

    // =============================================
    // VALID SIGNAL VERIFICATION
    // =============================================

    task automatic check_output_valid(
        input bit expected_valid
    );

        valid_checks++;

        if (out_valid !== expected_valid) begin

            errors++;

            if (errors <= MAX_ERROR_MESSAGES)

                $error(
                    "Cycle %0d: out_valid expected=%b actual=%b",
                    test_cycles, expected_valid, out_valid);

        end

    endtask

    // =============================================
    // EXECUTE ONE TEST CYCLE
    // =============================================

    task automatic run_cycle(
        input bit reset_value,
        input bit valid_value,
        input stimulus_t stimulus,
        input string description
    );

        bit accept_vector;

        // Drive inputs at the falling edge.
        @(negedge clk);

        rst = reset_value;
        in_valid = valid_value;

        drive_adc(stimulus);

        test_cycles++;

        // Reset has priority over valid.
        accept_vector = valid_value && !reset_value;

        // Append the candidate ADC vector to the
        // chronological reference queue.
        if (accept_vector) begin

            foreach (adc_in[lane])
                adc_history.push_back(adc_in[lane]);

        end

        // Simulation scheduling margin.
        // This does not represent physical propagation delay.
        #1ps;

        check_output_valid(accept_vector);

        // Products are checked before the accepting rising edge
        // updates the DUT's historical sample registers.
        if (accept_vector)
            check_products();

        @(posedge clk);

        if (reset_value) begin

            // Restart chronological indexing after reset.
            adc_history.delete();
            accepted_vector_count = 0;

        end
        else if (accept_vector) begin

            accepted_vector_count++;

            total_accepted_vectors++;

            total_accepted_samples +=
                INPUT_SAMPLES_PER_CYCLE;

        end

        // Invalid cycles leave reference history unchanged.
        #1ps;

        $display(
            "Cycle %0d: %s | reset=%b valid=%b | queue=%0d | errors=%0d",
            test_cycles, description,
            reset_value, valid_value,
            adc_history.size(), errors);

    endtask

    // =============================================
    // TEST SEQUENCE AND FINAL RESULTS
    // =============================================

    initial begin

        // Confirm the intended verification configuration.
        if (DECIM_FACTOR != 4 ||
            DECIM_PHASE != 3 ||
            FIR_TAPS != 243 ||
            BRANCH_TAPS != 61 ||
            INPUT_SAMPLES_PER_CYCLE != 64 ||
            SAMPLES_PER_BRANCH != 16 ||
            ADC_WL != 8 ||
            COEFF_WL != 16 ||
            SYM_PRODUCT_WL != 25)

            $fatal(1, "Unsupported Product stage configuration");

        foreach (adc_in[lane])
            adc_in[lane] = '0;

        $display("--- Polyphase Product Stage Verification ---");
        $display("Clock period: %0.3f ns", CLK_PERIOD_NS);

        load_reference();

        // Initial reset and directed signed boundaries.
        run_cycle(1, 0, STIM_ZERO, "Initial reset");

        run_cycle(0, 1, STIM_ASCENDING,
                  "Directed signed boundaries");

        // Consecutive accepted vectors.
        repeat (3)
            run_cycle(0, 1, STIM_RANDOM,
                      "Consecutive valid vector");

        // Invalid cycles must not advance sample history.
        repeat (2)
            run_cycle(0, 0, STIM_RANDOM,
                      "Invalid input interruption");

        // Verify continuous history following interruption.
        repeat (3)
            run_cycle(0, 1, STIM_RANDOM,
                      "Valid vector after interruption");

        // Reset must take priority over an asserted in_valid.
        run_cycle(1, 1, STIM_RANDOM,
                  "Mid-stream reset and priority");

        // Verify zero-initialized history following reset.
        run_cycle(0, 1, STIM_DESCENDING,
                  "Directed post-reset vector");

        repeat (2)
            run_cycle(0, 1, STIM_RANDOM,
                      "Post-reset valid vector");

        // =============================================
        // VERIFICATION WORKLOAD GUARD
        // =============================================

        // Prevent an incomplete test from reporting PASS.
        if (test_cycles != EXPECTED_CYCLES ||
            total_accepted_vectors != EXPECTED_VECTORS ||
            total_accepted_samples !=
                EXPECTED_VECTORS * INPUT_SAMPLES_PER_CYCLE ||
            product_checks !=
                EXPECTED_VECTORS * CHECKS_PER_VECTOR ||
            valid_checks != EXPECTED_CYCLES) begin

            errors++;

            $error("Verification workload did not match planned counts.");

        end

        // =============================================
        // VERIFICATION SUMMARY
        // =============================================

        $display("\n--- Product Stage Verification Summary ---");

        $display("Test cycles:                 %0d", test_cycles);

        $display("Accepted input vectors:      %0d",
                 total_accepted_vectors);

        $display("Accepted ADC samples:        %0d",
                 total_accepted_samples);

        $display("Product comparisons:         %0d", product_checks);

        $display("Output-valid comparisons:    %0d", valid_checks);

        $display("Total functional comparisons:%0d",
                 product_checks + valid_checks);

        $display("Verification errors:         %0d", errors);

        if (errors == 0) begin

            $display("PRODUCT_STAGE_TEST: PASS");
            $finish;

        end
        else begin

            $display("PRODUCT_STAGE_TEST: FAIL");
            $fatal(1, "Product stage verification failed.");

        end

    end

endmodule
