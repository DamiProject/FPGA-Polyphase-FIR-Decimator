// End-to-end functional verification of the polyphase input stage.
// The reference model uses chronological ADC samples, not DUT internals.
module TB_Polyphase_Input_Stage;

    timeunit 1ns;
    timeprecision 1ps;

    import dsp_decimator_pkg::*;
    import dsp_architecture_pkg::*;

    // The clock delay is expressed in ns because timeunit is 1ns.
    localparam realtime CLK_PERIOD_NS = 1.0e9 / CLK_FREQ_HZ;

    // Planned test workload; also checked at the end of simulation.
    localparam int EXPECTED_CYCLES = 14;
    localparam int EXPECTED_VECTORS = 10;
    localparam int WINDOWS_PER_VECTOR = DECIM_FACTOR * SAMPLES_PER_BRANCH;
    localparam int CHECKS_PER_VECTOR = WINDOWS_PER_VECTOR * BRANCH_TAPS;
    localparam int MAX_ERROR_MESSAGES = 20;

    // =============================================
    // DUT INTERFACE AND INSTANTIATION
    // =============================================

    logic clk = 1'b0;
    logic rst = 1'b0;
    logic in_valid = 1'b0;

    adc_sample_t adc_in [0:INPUT_SAMPLES_PER_CYCLE-1];

    wire adc_sample_t Input_Window
        [0:DECIM_FACTOR-1]
        [0:SAMPLES_PER_BRANCH-1]
        [0:BRANCH_TAPS-1];

    wire out_valid;

    polyphase_input_stage #(
        .INPUT_SAMPLES_PER_CYCLE(INPUT_SAMPLES_PER_CYCLE)
    ) dut (
        .clk          (clk),
        .rst          (rst),
        .in_valid     (in_valid),
        .adc_in       (adc_in),
        .Input_Window (Input_Window),
        .out_valid    (out_valid)
    );

    always #(CLK_PERIOD_NS / 2.0) clk = ~clk;

    // =============================================
    // REFERENCE MODEL AND VERIFICATION COUNTERS
    // =============================================

    // Unbounded testbench queue: chronological samples since reset.
    // The current valid candidate is appended before comparison and
    // becomes accepted at the next rising edge. No DUT internals are read.
    adc_sample_t adc_history[$];

    // Zero-based index of the next accepted vector since reset.
    // Keep this signed for use in the reference index calculation.
    int accepted_vector_count = 0;

    // Cumulative counters are NOT cleared by a DUT reset.
    int test_cycles = 0;
    int total_accepted_vectors = 0;
    int total_accepted_samples = 0;
    int windows_checked = 0;
    int sample_checks = 0;
    int valid_checks = 0;
    int errors = 0;

    // =============================================
    // STIMULUS GENERATION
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
                // Distinct ordered samples reveal lane/branch swaps.
                // Explicitly exercise both signed 8-bit boundaries.
                foreach (adc_in[lane])
                    adc_in[lane] = adc_sample_t'(-128 + lane);
                adc_in[INPUT_SAMPLES_PER_CYCLE-1] = adc_sample_t'(127);
            end

            STIM_DESCENDING: begin
                // A different directed pattern immediately after reset.
                foreach (adc_in[lane])
                    adc_in[lane] = adc_sample_t'(127 - lane);
                adc_in[INPUT_SAMPLES_PER_CYCLE-1] = adc_sample_t'(-128);
            end

            STIM_RANDOM: begin
                // Questa -sv_seed controls the random stream.
                // Casting all 256 possible codes to adc_sample_t
                // preserves the full signed range, -128 through +127.
                foreach (adc_in[lane])
                    adc_in[lane] = adc_sample_t'($urandom_range(255, 0));
            end
        endcase
    endtask

    // =============================================
    // OUTPUT-VALID CHECK
    // =============================================

    task automatic check_output_valid(input bit expected_valid);
        valid_checks++;

        // Case inequality detects unknown/high-impedance values too.
        if (out_valid !== expected_valid) begin
            errors++;
            if (errors <= MAX_ERROR_MESSAGES)
                $error("Cycle %0d: out_valid expected=%b actual=%b",
                       test_cycles, expected_valid, out_valid);
        end
    endtask

    // =============================================
    // INDEPENDENT INPUT-WINDOW CHECK
    // =============================================

    task automatic check_input_windows;
        int sample_index;
        adc_sample_t expected_sample;

        for (int k = 0; k < DECIM_FACTOR; k++) begin
            for (int j = 0; j < SAMPLES_PER_BRANCH; j++) begin
                for (int i = 0; i < BRANCH_TAPS; i++) begin

                    // x[64*c + 4*j + 3 - k - 4*i]
                    // DECIM_FACTOR and DECIM_PHASE are unsigned in
                    // the MATLAB package. Cast them to signed int
                    // to preserve signed arithmetic for negative indices.
                    sample_index = INPUT_SAMPLES_PER_CYCLE * accepted_vector_count
                                 + int'(DECIM_FACTOR) * j
                                 + int'(DECIM_PHASE)
                                 - k
                                 - int'(DECIM_FACTOR) * i;

                    // Negative indices represent pre-reset zero history.
                    if (sample_index < 0)
                        expected_sample = '0;
                    else begin
                        // An upper-bound violation indicates a reference
                        // model error, not a valid zero-history position.
                        if (sample_index >= adc_history.size()) begin
                            $display("INPUT_STAGE_TEST: FAIL");
                            $fatal(1, "Reference index %0d exceeds queue size %0d",
                                   sample_index, adc_history.size());
                        end
                        expected_sample = adc_history[sample_index];
                    end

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
    // EXECUTE ONE TEST CYCLE
    // =============================================

    task automatic run_cycle(
        input bit reset_value,
        input bit valid_value,
        input stimulus_t stimulus,
        input string description
    );
        bit accept_vector;

        // Drive at the falling edge, away from the DUT's rising-edge
        // historical state update. Hold inputs through the next edge.
        @(negedge clk);
        rst = reset_value;
        in_valid = valid_value;
        drive_adc(stimulus);
        test_cycles++;
        accept_vector = valid_value && !reset_value;

        // The current vector is needed for the combinational expected
        // windows. Append it only if it will be accepted at the next edge.
        if (accept_vector) begin
            foreach (adc_in[lane])
                adc_history.push_back(adc_in[lane]);
        end

        // Allow combinational routing/window/valid signals to settle.
        // 1 ps is a simulation scheduling margin, NOT an FPGA timing claim.
        #1ps;
        check_output_valid(accept_vector);

        // Window contents are meaningful only when the interface is valid.
        // Check BEFORE the rising edge changes the DUT history.
        if (accept_vector)
            check_input_windows();

        // Commit the reference state at the same accepting edge as the DUT.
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
        // Invalid cycles leave reference history and vector index unchanged.

        // Allow the DUT's nonblocking history assignments to complete.
        #1ps;
        $display("Cycle %0d: %s | reset=%b valid=%b | queue=%0d | errors=%0d",
                 test_cycles, description, reset_value, valid_value,
                 adc_history.size(), errors);
    endtask

    // =============================================
    // TEST SEQUENCE AND FINAL RESULT
    // =============================================

    initial begin
        // Initialize external input samples before the first test cycle.
        foreach (adc_in[lane]) adc_in[lane] = '0;

        $display("--- Polyphase Input Stage Functional Verification ---");
        $display("Clock period: %0.3f ns", CLK_PERIOD_NS);
        $display("Random stimulus uses the simulator's SystemVerilog seed.");

        // Cycle 1: establish known DUT and reference history.
        run_cycle(1, 0, STIM_ZERO, "Initial reset");

        // Cycles 2-5: initial zero history, boundaries, ordering and fill.
        run_cycle(0, 1, STIM_ASCENDING, "Directed signed boundaries");
        repeat (3)
            run_cycle(0, 1, STIM_RANDOM, "Consecutive valid vector");

        // Cycles 6-7: non-accepted random data must not alter history.
        repeat (2)
            run_cycle(0, 0, STIM_RANDOM, "Invalid input interruption");

        // Cycles 8-10: resume and exercise removal of obsolete samples.
        repeat (3)
            run_cycle(0, 1, STIM_RANDOM, "Valid vector after interruption");

        // Cycle 11: reset must win even though input-valid is asserted.
        run_cycle(1, 1, STIM_RANDOM, "Mid-stream reset and priority");

        // Cycles 12-14: history must restart from zero, then accumulate.
        run_cycle(0, 1, STIM_DESCENDING, "Directed post-reset vector");
        repeat (2)
            run_cycle(0, 1, STIM_RANDOM, "Post-reset valid vector");

        // Guard against an incomplete run reporting PASS.
        if (test_cycles != EXPECTED_CYCLES ||
            total_accepted_vectors != EXPECTED_VECTORS ||
            total_accepted_samples != EXPECTED_VECTORS * INPUT_SAMPLES_PER_CYCLE ||
            windows_checked != EXPECTED_VECTORS * WINDOWS_PER_VECTOR ||
            sample_checks != EXPECTED_VECTORS * CHECKS_PER_VECTOR ||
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
        $display("Output-valid comparisons:    %0d", valid_checks);
        $display("Total functional comparisons:%0d", sample_checks + valid_checks);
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
