// End-to-end verification of commutator, delay line and pre-adder.
// Expected data is derived only from the chronological ADC sample queue.
module TB_Polyphase_Input_Stage;

    timeunit 1ns;
    timeprecision 1ps;

    import dsp_decimator_pkg::*;
    import dsp_architecture_pkg::*;

    localparam realtime CLK_PERIOD_NS = 1.0e9 / CLK_FREQ_HZ;
    localparam int EXPECTED_CYCLES = 14;
    localparam int EXPECTED_VECTORS = 10;
    localparam int WINDOWS_PER_VECTOR = DECIM_FACTOR * SAMPLES_PER_BRANCH;
    localparam int CHECKS_PER_VECTOR = WINDOWS_PER_VECTOR * BRANCH_TAPS;
    localparam int PAIRS_PER_LANE = FIR_TAPS / 2;
    localparam int PREADD_CHECKS_PER_VECTOR = SAMPLES_PER_BRANCH * PAIRS_PER_LANE;
    localparam int MAX_ERROR_MESSAGES = 20;

    // =============================================
    // DUT INTERFACE AND INSTANTIATION
    // =============================================
    logic clk = 1'b0;
    logic rst = 1'b0;
    logic in_valid = 1'b0;
    adc_sample_t adc_in [0:INPUT_SAMPLES_PER_CYCLE-1];

    wire adc_sample_t Input_Window
        [0:DECIM_FACTOR-1][0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS-1];
    wire preadd_t Preadd_02
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS-1];
    wire preadd_t Preadd_1
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS/2-1];
    wire preadd_t Preadd_3
        [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS/2-1];
    wire adc_sample_t Centre_Sample [0:SAMPLES_PER_BRANCH-1];
    wire out_valid;

    polyphase_input_stage #(
        .INPUT_SAMPLES_PER_CYCLE(INPUT_SAMPLES_PER_CYCLE)
    ) dut (
        .clk           (clk),
        .rst           (rst),
        .in_valid      (in_valid),
        .adc_in        (adc_in),
        .Input_Window  (Input_Window),
        .Preadd_02     (Preadd_02),
        .Preadd_1      (Preadd_1),
        .Preadd_3      (Preadd_3),
        .Centre_Sample (Centre_Sample),
        .out_valid     (out_valid)
    );

    always #(CLK_PERIOD_NS / 2.0) clk = ~clk;

    // =============================================
    // REFERENCE MODEL AND VERIFICATION COUNTERS
    // =============================================
    // Chronological samples since the last reset. A candidate valid
    // vector is appended before checking and accepted at the next edge.
    adc_sample_t adc_history[$];
    int accepted_vector_count = 0;

    // Cumulative counters are not cleared by DUT reset.
    int test_cycles = 0;
    int total_accepted_vectors = 0;
    int total_accepted_samples = 0;
    int windows_checked = 0;
    int sample_checks = 0;
    int preadd_checks = 0;
    int centre_checks = 0;
    int valid_checks = 0;
    int errors = 0;

    // =============================================
    // STIMULUS GENERATION (existing test sequence)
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
                foreach (adc_in[lane]) adc_in[lane] = '0;
            end
            STIM_ASCENDING: begin
                foreach (adc_in[lane])
                    adc_in[lane] = adc_sample_t'(-128 + lane);
                adc_in[INPUT_SAMPLES_PER_CYCLE-1] = adc_sample_t'(127);
            end
            STIM_DESCENDING: begin
                foreach (adc_in[lane])
                    adc_in[lane] = adc_sample_t'(127 - lane);
                adc_in[INPUT_SAMPLES_PER_CYCLE-1] = adc_sample_t'(-128);
            end
            STIM_RANDOM: begin
                // Questa -sv_seed controls the pseudorandom stream.
                foreach (adc_in[lane])
                    adc_in[lane] = adc_sample_t'($urandom_range(255, 0));
            end
        endcase
    endtask

    // =============================================
    // INDEPENDENT CHRONOLOGICAL SAMPLE LOOKUP
    // =============================================
    function automatic adc_sample_t reference_sample(input int sample_index);
        // Negative indices represent zero-initialized history.
        if (sample_index < 0)
            return '0;
        if (sample_index >= adc_history.size()) begin
            $display("INPUT_STAGE_TEST: FAIL");
            $fatal(1, "Reference index %0d exceeds queue size %0d",
                   sample_index, adc_history.size());
            return 'x;
        end
        return adc_history[sample_index];
    endfunction

    task automatic check_output_valid(input bit expected_valid);
        valid_checks++;
        if (out_valid !== expected_valid) begin
            errors++;
            if (errors <= MAX_ERROR_MESSAGES)
                $error("Cycle %0d: out_valid expected=%b actual=%b",
                       test_cycles, expected_valid, out_valid);
        end
    endtask

    // =============================================
    // EXISTING INDEPENDENT INPUT-WINDOW CHECK
    // =============================================
    task automatic check_input_windows;
        int sample_index;
        adc_sample_t expected_sample;

        for (int k = 0; k < DECIM_FACTOR; k++) begin
            for (int j = 0; j < SAMPLES_PER_BRANCH; j++) begin
                for (int i = 0; i < BRANCH_TAPS; i++) begin
                    // x[64*c + 4*j + 3 - k - 4*i]
                    // Signed index arithmetic preserves negative history indices.
                    sample_index = INPUT_SAMPLES_PER_CYCLE * accepted_vector_count
                                 + int'(DECIM_FACTOR) * j
                                 + int'(DECIM_PHASE)
                                 - k - int'(DECIM_FACTOR) * i;
                    expected_sample = reference_sample(sample_index);
                    sample_checks++;
                    if (Input_Window[k][j][i] !== expected_sample) begin
                        errors++;
                        if (errors <= MAX_ERROR_MESSAGES)
                            $error("Cycle %0d c=%0d k=%0d j=%0d i=%0d x_index=%0d expected=%0d actual=%0d",
                                   test_cycles, accepted_vector_count,
                                   k, j, i, sample_index,
                                   expected_sample, Input_Window[k][j][i]);
                    end
                end
                windows_checked++;
            end
        end
    endtask

    // =============================================
    // NEW INDEPENDENT PRE-ADDITION CHECK
    // =============================================
    // Original FIR tap index m, not a reversed polyphase index.
    // Expected sum = x[n-m] + x[n-(FIR_TAPS-1-m)].
    // A signed 32-bit int provides an independent, wider arithmetic model.
    task automatic check_pair(input int n, input int m,
                              input int lane, input preadd_t actual_sum);
        int expected_sum;
        expected_sum = int'(reference_sample(n-m))
                     + int'(reference_sample(n-(int'(FIR_TAPS)-1-m)));
        preadd_checks++;
        // Case inequality detects unknown or high-impedance outputs.
        if (int'(actual_sum) !== expected_sum) begin
            errors++;
            if (errors <= MAX_ERROR_MESSAGES)
                $error("Cycle %0d lane=%0d tap=%0d expected sum=%0d actual=%0d",
                       test_cycles, lane, m, expected_sum, actual_sum);
        end
    endtask

    task automatic check_preadd_outputs;
        int n;
        adc_sample_t expected_centre;
        for (int j = 0; j < SAMPLES_PER_BRANCH; j++) begin
            // Original chronological output sample time n_j.
            n = INPUT_SAMPLES_PER_CYCLE * accepted_vector_count
              + int'(DECIM_FACTOR) * j + int'(DECIM_PHASE);

            // The output interface represents each cross-branch pair
            // by its Phase 0 coefficient, including indices past the centre.
            for (int i = 0; i < BRANCH_TAPS; i++)
                check_pair(n, int'(DECIM_FACTOR)*i, j, Preadd_02[j][i]);

            // Phase 1 and Phase 3 use the first half of their taps.
            for (int i = 0; i < BRANCH_TAPS/2; i++) begin
                check_pair(n, int'(DECIM_FACTOR)*i+1, j, Preadd_1[j][i]);
                check_pair(n, int'(DECIM_FACTOR)*i+3, j, Preadd_3[j][i]);
            end

            // The centre tap has no distinct partner and is not doubled.
            expected_centre = reference_sample(n-int'(FIR_TAPS/2));
            centre_checks++;
            if (Centre_Sample[j] !== expected_centre) begin
                errors++;
                if (errors <= MAX_ERROR_MESSAGES)
                    $error("Cycle %0d lane=%0d centre expected=%0d actual=%0d",
                           test_cycles, j, expected_centre, Centre_Sample[j]);
            end
        end
    endtask

    // =============================================
    // EXECUTE ONE TEST CYCLE
    // =============================================
    task automatic run_cycle(input bit reset_value,
                             input bit valid_value,
                             input stimulus_t stimulus,
                             input string description);
        bit accept_vector;
        // Drive at falling edge, hold through the rising accepting edge.
        @(negedge clk);
        rst = reset_value;
        in_valid = valid_value;
        drive_adc(stimulus);
        test_cycles++;
        accept_vector = valid_value && !reset_value;
        if (accept_vector) begin
            foreach (adc_in[lane]) adc_history.push_back(adc_in[lane]);
        end

        // A simulation scheduling margin, not physical propagation delay.
        #1ps;
        check_output_valid(accept_vector);
        // Check before the delay line updates its history at the rising edge.
        if (accept_vector) begin
            check_input_windows();
            check_preadd_outputs();
        end

        @(posedge clk);
        if (reset_value) begin
            adc_history.delete();
            accepted_vector_count = 0;
        end
        else if (accept_vector) begin
            accepted_vector_count++;
            total_accepted_vectors++;
            total_accepted_samples += INPUT_SAMPLES_PER_CYCLE;
        end
        // Invalid cycles do not modify reference history or accepted count.
        #1ps;
        $display("Cycle %0d: %s | reset=%b valid=%b | queue=%0d | errors=%0d",
                 test_cycles, description, reset_value, valid_value,
                 adc_history.size(), errors);
    endtask

    // =============================================
    // TEST SEQUENCE AND FINAL RESULT
    // =============================================
    initial begin
        foreach (adc_in[lane]) adc_in[lane] = '0;
        $display("--- Expanded Polyphase Input Stage Functional Verification ---");
        $display("Clock period: %0.3f ns", CLK_PERIOD_NS);
        $display("Random stimulus uses the simulator's SystemVerilog seed.");

        run_cycle(1, 0, STIM_ZERO, "Initial reset");
        run_cycle(0, 1, STIM_ASCENDING, "Directed signed boundaries");
        repeat (3)
            run_cycle(0, 1, STIM_RANDOM, "Consecutive valid vector");
        repeat (2)
            run_cycle(0, 0, STIM_RANDOM, "Invalid input interruption");
        repeat (3)
            run_cycle(0, 1, STIM_RANDOM, "Valid vector after interruption");
        run_cycle(1, 1, STIM_RANDOM, "Mid-stream reset and priority");
        run_cycle(0, 1, STIM_DESCENDING, "Directed post-reset vector");
        repeat (2)
            run_cycle(0, 1, STIM_RANDOM, "Post-reset valid vector");

        // Guard against an incomplete run reporting PASS.
        if (test_cycles != EXPECTED_CYCLES ||
            total_accepted_vectors != EXPECTED_VECTORS ||
            total_accepted_samples != EXPECTED_VECTORS * INPUT_SAMPLES_PER_CYCLE ||
            windows_checked != EXPECTED_VECTORS * WINDOWS_PER_VECTOR ||
            sample_checks != EXPECTED_VECTORS * CHECKS_PER_VECTOR ||
            preadd_checks != EXPECTED_VECTORS * PREADD_CHECKS_PER_VECTOR ||
            centre_checks != EXPECTED_VECTORS * SAMPLES_PER_BRANCH ||
            valid_checks != EXPECTED_CYCLES) begin
            errors++;
            $error("Verification workload did not match the planned counts.");
        end

        $display("\n--- Integration Verification Summary ---");
        $display("Test cycles:                 %0d", test_cycles);
        $display("Accepted input vectors:      %0d", total_accepted_vectors);
        $display("Accepted ADC samples:        %0d", total_accepted_samples);
        $display("Input windows verified:      %0d", windows_checked);
        $display("Sample-position comparisons: %0d", sample_checks);
        $display("Pre-addition comparisons:    %0d", preadd_checks);
        $display("Centre-sample comparisons:   %0d", centre_checks);
        $display("Output-valid comparisons:    %0d", valid_checks);
        $display("Total functional comparisons:%0d", sample_checks + preadd_checks + centre_checks + valid_checks);
        $display("Verification errors:         %0d", errors);

        if (errors == 0) begin
            $display("INPUT_STAGE_TEST: PASS");
            $finish;
        end
        else begin
            $display("INPUT_STAGE_TEST: FAIL");
            $fatal(1, "Integration functional verification failed.");
        end
    end
endmodule
