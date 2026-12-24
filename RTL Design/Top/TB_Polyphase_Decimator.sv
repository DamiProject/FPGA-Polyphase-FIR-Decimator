// End-to-end functional verification of the complete Polyphase FIR Decimator.
// Reference: chronological ADC history and the original MATLAB HEX coefficients.
// Perform conventional 243-tap multiply-accumulate operations in signed 64-bit
// arithmetic, independent of the DUT's polyphase, symmetry and adder-tree logic.
// Run with one reproducible Questa seed (-sv_seed 1).

module TB_Polyphase_Decimator;

    timeunit 1ns;
    timeprecision 1ps;

    import dsp_decimator_pkg::*;
    import dsp_architecture_pkg::*;

    localparam realtime CLK_PERIOD_NS = 1.0e9 / CLK_FREQ_HZ;

    // Independent verification contract for the established configuration.
    localparam int REF_INPUT_LANES = 64;
    localparam int REF_OUTPUT_LANES = 16;
    localparam int REF_M = 4;
    localparam int REF_PHASE = 3;
    localparam int REF_TAPS = 243;
    localparam int REF_BRANCH_TAPS = 61;
    // An input accepted on edge 1 must be visible after edge 4.
    localparam int EDGE_OFFSET = 4 - 1;
    localparam int MAX_ERROR_MESSAGES = 10;

    typedef logic signed [15:0] ref_coeff_t;
    typedef logic signed [63:0] ref_code_t;
    localparam ref_code_t REF_MAX = 64'sd33_554_431;
    localparam ref_code_t REF_MIN = -64'sd33_554_432;

    // =============================================
    // DUT INTERFACE AND INSTANTIATION
    // =============================================

    // Drive the initial reset before the first rising edge.
    logic clk = 1'b1;
    logic rst = 1'b1;
    logic in_valid = 1'b0;

    adc_sample_t adc_in [0:INPUT_SAMPLES_PER_CYCLE-1];
    wire output_code_t Decimated_Output [0:OUTPUT_SAMPLES_PER_CYCLE-1];
    wire out_valid;

    polyphase_decimator #(
        .INPUT_SAMPLES_PER_CYCLE(INPUT_SAMPLES_PER_CYCLE)
    ) dut (
        .clk              (clk),
        .rst              (rst),
        .in_valid         (in_valid),
        .adc_in           (adc_in),
        .Decimated_Output (Decimated_Output),
        .out_valid        (out_valid)
    );

    always #(CLK_PERIOD_NS / 2.0) clk = ~clk;

    // =============================================
    // ORIGINAL MATLAB COEFFICIENTS
    // =============================================

    ref_coeff_t h0 [0:REF_BRANCH_TAPS-1];
    ref_coeff_t h1 [0:REF_BRANCH_TAPS-1];
    ref_coeff_t h2 [0:REF_BRANCH_TAPS-1];
    ref_coeff_t h3 [0:REF_BRANCH_TAPS-1];
    ref_coeff_t h [0:REF_TAPS-1];

    task automatic check_file(input string path);
        int fd;
        fd = $fopen(path, "r");
        if (fd == 0)
            $fatal(1, "DECIMATOR_TEST: FAIL - cannot open %s", path);
        $fclose(fd);
    endtask

    task automatic load_reference;
        // Paths are relative to RTL_Handoff/build.
        check_file("../Coefficients/phase_0.hex");
        check_file("../Coefficients/phase_1.hex");
        check_file("../Coefficients/phase_2.hex");
        check_file("../Coefficients/phase_3.hex");

        // Do not use the DUT's symmetry-optimized coefficient package.
        $readmemh("../Coefficients/phase_0.hex", h0);
        $readmemh("../Coefficients/phase_1.hex", h1);
        $readmemh("../Coefficients/phase_2.hex", h2);
        $readmemh("../Coefficients/phase_3.hex", h3);

        foreach (h0[i]) begin
            if ($isunknown(h0[i]) || $isunknown(h1[i]) ||
                $isunknown(h2[i]) || $isunknown(h3[i]))
                $fatal(1, "DECIMATOR_TEST: FAIL - invalid coefficient index %0d", i);
        end
        if (h3[REF_BRANCH_TAPS-1] !== ref_coeff_t'(0))
            $fatal(1, "DECIMATOR_TEST: FAIL - incorrect Phase 3 padding");

        // Reconstruct the original chronological FIR coefficient sequence.
        // The last padded slot (prototype index 243) is not used.
        foreach (h[m]) begin
            case (m % REF_M)
                0: h[m] = h0[m / REF_M];
                1: h[m] = h1[m / REF_M];
                2: h[m] = h2[m / REF_M];
                3: h[m] = h3[m / REF_M];
                default: $fatal(1, "DECIMATOR_TEST: FAIL - invalid phase index");
            endcase
        end

        foreach (h[m]) begin
            if (h[m] !== h[REF_TAPS-1-m])
                $fatal(1, "DECIMATOR_TEST: FAIL - coefficient symmetry at tap %0d", m);
        end
    endtask

    // =============================================
    // DIRECTED AND CONSTRAINED-RANDOM ADC STIMULUS
    // =============================================

    typedef enum {
        STIM_ZERO, STIM_ASCENDING, STIM_DESCENDING,
        STIM_MAX, STIM_MIN, STIM_ALTERNATING,
        STIM_IMPULSE_POS, STIM_IMPULSE_NEG, STIM_RANDOM
    } stimulus_t;

    task automatic drive_adc(input stimulus_t stimulus, input int arg = 0);
        case (stimulus)
            STIM_ZERO, STIM_IMPULSE_POS, STIM_IMPULSE_NEG: begin
                foreach (adc_in[i]) adc_in[i] = '0;
                if (stimulus != STIM_ZERO) begin
                    if (arg < 0 || arg >= REF_INPUT_LANES)
                        $fatal(1, "DECIMATOR_TEST: FAIL - invalid impulse lane");
                    adc_in[arg] = (stimulus == STIM_IMPULSE_POS) ?
                                  adc_sample_t'(127) : adc_sample_t'(-128);
                end
            end

            STIM_ASCENDING: begin
                foreach (adc_in[i]) adc_in[i] = adc_sample_t'(-128 + i);
                adc_in[REF_INPUT_LANES-1] = adc_sample_t'(127);
            end

            STIM_DESCENDING: begin
                foreach (adc_in[i]) adc_in[i] = adc_sample_t'(127 - i);
                adc_in[REF_INPUT_LANES-1] = adc_sample_t'(-128);
            end

            STIM_MAX: foreach (adc_in[i]) adc_in[i] = adc_sample_t'(127);
            STIM_MIN: foreach (adc_in[i]) adc_in[i] = adc_sample_t'(-128);

            STIM_ALTERNATING: begin
                foreach (adc_in[i])
                    adc_in[i] = (i % 2 == 0) ?
                                adc_sample_t'(-128) : adc_sample_t'(127);
            end

            // Uniform random draw over all signed 8-bit ADC bit patterns.
            // The simulator's single seed controls the stream.
            STIM_RANDOM: begin
                foreach (adc_in[i])
                    adc_in[i] = adc_sample_t'($urandom_range(255, 0));
            end

            default: $fatal(1, "DECIMATOR_TEST: FAIL - unknown stimulus");
        endcase
    endtask

    // =============================================
    // INDEPENDENT CHRONOLOGICAL FIR REFERENCE
    // =============================================

    // Contains only accepted samples, in chronological order,
    // since the latest synchronous reset.
    adc_sample_t adc_history[$];

    function automatic adc_sample_t reference_sample(input int n);
        if (n < 0)
            return '0;

        if (n >= adc_history.size()) begin
            $fatal(1, "DECIMATOR_TEST: FAIL - reference index %0d out of range", n);
            return 'x;
        end
        return adc_history[n];
    endfunction

    function automatic ref_code_t reference_fir(input int n);
        ref_code_t sum;
        sum = '0;

        // Conventional FIR convolution, with no polyphase decomposition,
        // pre-addition, symmetry optimization or intermediate saturation.
        // Widen both operands explicitly before signed multiplication.
        for (int m = 0; m < REF_TAPS; m++)
            sum += ref_code_t'(reference_sample(n - m)) * ref_code_t'(h[m]);

        // All integer codes retain the 15 fractional coefficient bits.
        // Saturation is applied once, after the complete FIR sum.
        return sum;
    endfunction

    function automatic ref_code_t clamp_output(input ref_code_t sum);
        if (sum > REF_MAX)
            return REF_MAX;
        if (sum < REF_MIN)
            return REF_MIN;
        return sum;
    endfunction

    // =============================================
    // DUE-EDGE SCOREBOARD
    // =============================================

    typedef struct {
        int due_edge;
        int vector_id;
        int base_index;
        stimulus_t stimulus;
        ref_code_t expected [0:REF_OUTPUT_LANES-1];
    } expected_vector_t;

    expected_vector_t pending[$];

    int test_cycles = 0;
    int accepted_vectors = 0;
    int flushed_vectors = 0;
    int checked_vectors = 0;
    int reset_cycles = 0;
    int invalid_cycles = 0;
    int valid_checks = 0;
    int data_checks = 0;
    int stable_valid_checks = 0;
    int positive_results = 0;
    int negative_results = 0;
    int saturated_results = 0;
    int errors = 0;

    task automatic accept_vector(input stimulus_t stimulus);
        expected_vector_t item;
        int n;
        ref_code_t sum;

        // Capture the chronological base before appending this vector.
        item.base_index = adc_history.size();
        item.vector_id = accepted_vectors;
        item.due_edge = test_cycles + EDGE_OFFSET;
        item.stimulus = stimulus;

        foreach (adc_in[i]) begin
            if ($isunknown(adc_in[i]))
                $fatal(1, "DECIMATOR_TEST: FAIL - unknown ADC input lane %0d", i);
            adc_history.push_back(adc_in[i]);
        end

        // Lane j evaluates the original FIR at n = base + 4*j + 3.
        // Even though the whole vector has been appended, the causal FIR
        // accesses only the current sample at n and samples preceding it.
        foreach (item.expected[j]) begin
            n = item.base_index + REF_M*j + REF_PHASE;
            sum = reference_fir(n);
            if ($isunknown(sum))
                $fatal(1, "DECIMATOR_TEST: FAIL - unknown reference at n=%0d", n);
            item.expected[j] = clamp_output(sum);
            if (sum > REF_MAX || sum < REF_MIN)
                saturated_results++;
        end

        pending.push_back(item);
        accepted_vectors++;
    endtask

    task automatic check_outputs;
        expected_vector_t item;
        bit expected_valid;
        int n;

        // Compare validity against a fixed due edge, even during bubbles.
        // Never advance the scoreboard based on the DUT's out_valid.
        expected_valid = 1'b0;
        if (pending.size() != 0) begin
            if (pending[0].due_edge < test_cycles)
                $fatal(1, "DECIMATOR_TEST: FAIL - overdue reference vector");
            expected_valid = (pending[0].due_edge == test_cycles);
        end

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
        foreach (item.expected[j]) begin
            n = item.base_index + REF_M*j + REF_PHASE;
            data_checks++;

            if (item.expected[j] > 0) positive_results++;
            if (item.expected[j] < 0) negative_results++;

            // Compare exact signed integer codes, including unknown detection.
            if (ref_code_t'(Decimated_Output[j]) !== item.expected[j]) begin
                errors++;
                if (errors <= MAX_ERROR_MESSAGES)
                    $error("Edge %0d vector=%0d %s lane=%0d n=%0d expected=%0d actual=%0d",
                           test_cycles, item.vector_id, item.stimulus.name(),
                           j, n, item.expected[j], Decimated_Output[j]);
            end
        end
    endtask

    // =============================================
    // CLOCKING, RESET AND PIPELINE DRAIN
    // =============================================

    task automatic run_cycle(input bit reset_value, input bit valid_value,
                             input stimulus_t stimulus, input int arg = 0);
        logic previous_valid;

        // Set up stimulus away from the sampling edge.
        @(negedge clk);
        previous_valid = out_valid;
        rst = reset_value;
        in_valid = valid_value;
        drive_adc(stimulus, arg);

        // Registered output validity must not respond combinationally
        // to input valid, ADC data or assertion of synchronous reset.
        #1ps;
        if (test_cycles != 0) begin
            stable_valid_checks++;
            if (out_valid !== previous_valid) begin
                errors++;
                if (errors <= MAX_ERROR_MESSAGES)
                    $error("out_valid changed before rising edge %0d", test_cycles+1);
            end
        end

        @(posedge clk);
        test_cycles++;

        // Reset takes priority over asserted input valid and flushes even
        // a previously accepted vector that would be due on this edge.
        if (reset_value) begin
            reset_cycles++;
            flushed_vectors += pending.size();
            pending.delete();
            adc_history.delete();
        end
        else if (valid_value)
            accept_vector(stimulus);
        else
            invalid_cycles++;

        // Observe the DUT only after nonblocking and continuous assignments.
        #1ps;
        check_outputs();
    endtask

    task automatic drain_pipeline;
        // Three more rising edges complete pending results.
        // A fourth edge checks that out_valid has deasserted.
        // Invalid nonzero input data must never enter the FIR history.
        repeat (EDGE_OFFSET + 1)
            run_cycle(0, 0, STIM_MAX);
        if (pending.size() != 0)
            $fatal(1, "DECIMATOR_TEST: FAIL - pipeline did not drain");
    endtask

    // =============================================
    // TEST SEQUENCE AND VERIFICATION SUMMARY
    // =============================================

    initial begin
        if (INPUT_SAMPLES_PER_CYCLE != REF_INPUT_LANES ||
            OUTPUT_SAMPLES_PER_CYCLE != REF_OUTPUT_LANES ||
            SAMPLES_PER_BRANCH != REF_OUTPUT_LANES ||
            int'(DECIM_FACTOR) != REF_M ||
            int'(DECIM_PHASE) != REF_PHASE ||
            int'(FIR_TAPS) != REF_TAPS ||
            int'(BRANCH_TAPS) != REF_BRANCH_TAPS ||
            int'(ADC_WL) != 8 || int'(ADC_FWL) != 0 ||
            int'(COEFF_WL) != 16 || int'(COEFF_FWL) != 15 ||
            int'(OUT_WL) != 26 || int'(OUT_FWL) != 15 ||
            ACC_PIPELINE_STAGES != 4 || ACC_INITIATION_INTERVAL != 1)
            $fatal(1, "DECIMATOR_TEST: FAIL - unsupported configuration");

        foreach (adc_in[i]) adc_in[i] = '0;
        load_reference();

        // Reset priority with nonzero ADC data and asserted in_valid.
        run_cycle(1, 1, STIM_MAX);

        // A single valid vector, impulse at the last ADC lane.
        // Drain the hardware pipeline, then resume with four zero vectors
        // to check continuous FIR history and its response across the gap.
        run_cycle(0, 1, STIM_IMPULSE_POS, REF_INPUT_LANES-1);
        drain_pipeline();
        repeat (4) run_cycle(0, 1, STIM_ZERO);

        // One independently separated negative impulse in each input phase.
        // Four zero vectors after each pulse observe the entire FIR tail.
        for (int phase = 0; phase < REF_M; phase++) begin
            run_cycle(0, 1, STIM_IMPULSE_NEG, phase);
            repeat (4) run_cycle(0, 1, STIM_ZERO);
        end

        // Distinct lane patterns and signed 8-bit boundary values.
        run_cycle(0, 1, STIM_ASCENDING);
        run_cycle(0, 1, STIM_DESCENDING);
        run_cycle(0, 1, STIM_MAX);
        run_cycle(0, 1, STIM_MIN);
        run_cycle(0, 1, STIM_ALTERNATING);

        // 64 random valid vectors, with one- and two-cycle invalid gaps.
        // Invalid inputs are also randomized to expose history corruption.
        repeat (8) begin
            repeat (4) run_cycle(0, 1, STIM_RANDOM);
            run_cycle(0, 0, STIM_RANDOM);
            repeat (4) run_cycle(0, 1, STIM_RANDOM);
            repeat (2) run_cycle(0, 0, STIM_RANDOM);
        end

        // Isolate the reset-flush test from earlier in-flight vectors.
        drain_pipeline();
        run_cycle(0, 1, STIM_ASCENDING);
        run_cycle(0, 1, STIM_RANDOM);
        run_cycle(0, 1, STIM_MIN);
        run_cycle(0, 1, STIM_DESCENDING);

        // First vector is visible; the remaining three must be discarded.
        run_cycle(1, 1, STIM_MAX);

        // Post-reset history begins at zero; no earlier samples may leak.
        run_cycle(0, 1, STIM_DESCENDING);
        repeat (4) run_cycle(0, 1, STIM_RANDOM);
        drain_pipeline();

        // Independent workload guard: 103 accepted - 3 flushed = 100 results.
        // 141 edges = 103 accepted + 36 invalid + 2 reset cycles.
        if (test_cycles != 141 || accepted_vectors != 103 ||
            flushed_vectors != 3 || checked_vectors != 100 ||
            reset_cycles != 2 || invalid_cycles != 36 ||
            valid_checks != 141 || stable_valid_checks != 140 ||
            data_checks != 1600 || positive_results == 0 ||
            negative_results == 0 || pending.size() != 0 ||
            saturated_results != 0) begin
            errors++;
            $error("Incomplete or unexpected decimator verification workload");
        end

        $display("Vectors: accepted=%0d flushed=%0d checked=%0d",
                 accepted_vectors, flushed_vectors, checked_vectors);
        $display("Cycles: total=%0d invalid=%0d reset=%0d",
                 test_cycles, invalid_cycles, reset_cycles);
        $display("Checks: out_valid=%0d stable_valid=%0d lane results=%0d errors=%0d",
                 valid_checks, stable_valid_checks, data_checks, errors);
        $display("Signed results: positive=%0d negative=%0d reference saturations=%0d",
                 positive_results, negative_results, saturated_results);

        if (errors != 0) $fatal(1, "DECIMATOR_TEST: FAIL");
        $display("DECIMATOR_TEST: PASS");
        $finish;
    end

endmodule
