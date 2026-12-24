// End-to-end MATLAB-to-RTL golden-vector verification.
// The original MATLAB ADC and golden output HEX files are the only
// stimulus and numerical reference. No FIR reference is calculated here.
module TB_Polyphase_Decimator_Golden;

    timeunit 1ns;
    timeprecision 1ps;

    import dsp_decimator_pkg::*;
    import dsp_architecture_pkg::*;

    localparam realtime CLK_PERIOD_NS = 1.0e9 / CLK_FREQ_HZ;

    // Independent verification contract for the frozen MATLAB record.
    localparam int REF_INPUT_LANES = 64;
    localparam int REF_OUTPUT_LANES = 16;
    localparam int REF_M = 4;
    localparam int REF_PHASE = 3;
    localparam int REF_ADC_SAMPLES = 131_072;
    localparam int REF_GOLDEN_SAMPLES = 32_768;
    localparam int REF_INPUT_VECTORS = 2_048;
    localparam int REF_OUTPUT_VECTORS = 2_048;

    // Record edges exclude the initial synchronous reset.
    // Input accepted on record edge 1 is valid after record edge 4.
    localparam int FIRST_OUTPUT_EDGE = 4;
    localparam int EDGE_OFFSET = FIRST_OUTPUT_EDGE - 1;
    localparam int DRAIN_CYCLES = EDGE_OFFSET + 1;
    // Observe an additional four idle edges after the required drain.
    localparam int POST_DRAIN_CYCLES = 4;
    localparam int EXPECTED_CYCLES =
        1 + REF_INPUT_VECTORS + DRAIN_CYCLES + POST_DRAIN_CYCLES;
    localparam int MAX_ERROR_MESSAGES = 10;

    localparam string ADC_FILE = "../TestVectors/adc_input.hex";
    localparam string GOLDEN_FILE = "../TestVectors/golden_output.hex";

    // =============================================
    // DUT INTERFACE AND INSTANTIATION
    // =============================================

    // Drive reset before the first sampled rising edge.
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
    // ORIGINAL MATLAB HEX RECORDS
    // =============================================

    adc_sample_t Matlab_ADC_Input [0:REF_ADC_SAMPLES-1];
    output_code_t Matlab_Golden_Output [0:REF_GOLDEN_SAMPLES-1];

    // Scan one HEX token before casting it to a signed RTL type.
    // A strict token reader detects malformed, short, extra or oversized
    // data instead of allowing $readmemh to truncate an oversized word.
    // The MATLAB files use two digits for Q8.0 and seven for Q11.15;
    // the unused upper two bits of each 28-bit printed output must be zero.
    task automatic read_hex_word(input int fd, input string path,
                                 input int index, input int hex_digits,
                                 input int word_width,
                                 output int unsigned raw_word);
        string token;
        int status;
        int unsigned digit;
        int ch;

        status = $fscanf(fd, "%s", token);
        if (status != 1)
            $fatal(1, "DECIMATOR_GOLDEN_TEST: FAIL - %s missing word at index %0d",
                   path, index);

        if (token.len() != hex_digits)
            $fatal(1, "DECIMATOR_GOLDEN_TEST: FAIL - %s incorrect HEX length at index %0d",
                   path, index);

        raw_word = 0;
        for (int i = 0; i < hex_digits; i++) begin
            ch = int'(token.getc(i));
            if (ch >= 48 && ch <= 57)         // ASCII 0-9
                digit = ch - 48;
            else if (ch >= 65 && ch <= 70)    // ASCII A-F
                digit = ch - 65 + 10;
            else if (ch >= 97 && ch <= 102)   // ASCII a-f
                digit = ch - 97 + 10;
            else
                $fatal(1, "DECIMATOR_GOLDEN_TEST: FAIL - %s invalid HEX word at index %0d",
                       path, index);
            raw_word = (raw_word << 4) | digit;
        end

        if ((raw_word >> word_width) != 0)
            $fatal(1, "DECIMATOR_GOLDEN_TEST: FAIL - %s word exceeds %0d bits at index %0d",
                   path, word_width, index);
    endtask

    task automatic check_end_of_file(input int fd, input string path,
                                     input int expected_words);
        string token;
        int status;
        status = $fscanf(fd, "%s", token);
        if (status == 1)
            $fatal(1, "DECIMATOR_GOLDEN_TEST: FAIL - %s contains extra data after %0d words",
                   path, expected_words);
        if (!$feof(fd))
            $fatal(1, "DECIMATOR_GOLDEN_TEST: FAIL - %s file read error", path);
        $fclose(fd);
    endtask

    task automatic load_reference;
        int fd;
        int unsigned raw_word;

        // Paths are relative to RTL_Handoff/build, as in the existing
        // simulation automation. Ignore normal whitespace (including CRLF).
        fd = $fopen(ADC_FILE, "r");
        if (fd == 0)
            $fatal(1, "DECIMATOR_GOLDEN_TEST: FAIL - cannot open %s", ADC_FILE);
        foreach (Matlab_ADC_Input[i]) begin
            read_hex_word(fd, ADC_FILE, i, 2, 8, raw_word);
            // Preserve the eight-bit two's-complement pattern.
            Matlab_ADC_Input[i] = adc_sample_t'(raw_word);
        end
        check_end_of_file(fd, ADC_FILE, REF_ADC_SAMPLES);

        fd = $fopen(GOLDEN_FILE, "r");
        if (fd == 0)
            $fatal(1, "DECIMATOR_GOLDEN_TEST: FAIL - cannot open %s", GOLDEN_FILE);
        foreach (Matlab_Golden_Output[i]) begin
            read_hex_word(fd, GOLDEN_FILE, i, 7, 26, raw_word);
            // Preserve the 26-bit signed integer code and 15 fractional bits.
            Matlab_Golden_Output[i] = output_code_t'(raw_word);
        end
        check_end_of_file(fd, GOLDEN_FILE, REF_GOLDEN_SAMPLES);

        $display("Loaded MATLAB samples: ADC=%0d golden=%0d",
                 REF_ADC_SAMPLES, REF_GOLDEN_SAMPLES);
    endtask

    // =============================================
    // SERIAL-TO-PARALLEL ADC STIMULUS
    // =============================================

    task automatic drive_adc(input bit valid_value, input int vector_id);
        if (valid_value) begin
            if (vector_id < 0 || vector_id >= REF_INPUT_VECTORS)
                $fatal(1, "DECIMATOR_GOLDEN_TEST: FAIL - ADC vector index out of range");

            // Vector v, lane i contains original MATLAB sample x[64*v+i].
            foreach (adc_in[i])
                adc_in[i] = Matlab_ADC_Input[REF_INPUT_LANES*vector_id+i];
        end
        else begin
            // Invalid cycles drain only the pipeline, not the FIR tail.
            foreach (adc_in[i]) adc_in[i] = '0;
        end
    endtask

    // =============================================
    // FIXED DUE-EDGE SCOREBOARD
    // =============================================

    int test_cycles = 0;
    int record_edge = 0;
    int reset_cycles = 0;
    int invalid_cycles = 0;
    int accepted_vectors = 0;
    int adc_samples_processed = 0;
    int observed_vectors = 0;
    int checked_vectors = 0;
    int valid_checks = 0;
    int stable_valid_checks = 0;
    int data_checks = 0;
    int numerical_mismatches = 0;
    int unknown_samples = 0;
    int unknown_valid_checks = 0;
    int missing_samples = 0;
    int extra_samples = 0;
    int positive_results = 0;
    int negative_results = 0;
    int zero_results = 0;
    int errors = 0;

    task automatic check_outputs;
        int vector_id;
        int m;
        int n;
        bit expected_valid;
        output_code_t expected;

        // Index by the scheduled clock edge, never by DUT out_valid.
        // Missing, early or late outputs must not realign the reference.
        vector_id = record_edge - FIRST_OUTPUT_EDGE;
        expected_valid = (vector_id >= 0 && vector_id < REF_OUTPUT_VECTORS);

        valid_checks++;
        if ($isunknown(out_valid))
            unknown_valid_checks++;
        if (out_valid === 1'b1)
            observed_vectors++;

        if (out_valid !== expected_valid) begin
            errors++;
            if (expected_valid)
                missing_samples += REF_OUTPUT_LANES;
            else if (out_valid === 1'b1)
                extra_samples += REF_OUTPUT_LANES;

            if (errors <= MAX_ERROR_MESSAGES)
                $error("Record edge %0d: out_valid expected=%b actual=%b",
                       record_edge, expected_valid, out_valid);
        end

        // No reference data exists outside the scheduled output window.
        if (!expected_valid || out_valid !== 1'b1) return;

        checked_vectors++;
        foreach (Decimated_Output[j]) begin
            // Lane j must match y[16*v+j], corresponding to the causal
            // FIR convolution ending at ADC sample x[4*m+3].
            m = REF_OUTPUT_LANES*vector_id+j;
            n = REF_M*m+REF_PHASE;
            expected = Matlab_Golden_Output[m];
            data_checks++;

            if ($isunknown(Decimated_Output[j])) begin
                unknown_samples++;
                errors++;
                if (errors <= MAX_ERROR_MESSAGES)
                    $error("Record edge %0d vector=%0d lane=%0d m=%0d n=%0d: unknown output %h",
                           record_edge, vector_id, j, m, n, Decimated_Output[j]);
            end
            else begin
                if (Decimated_Output[j] > 0)      positive_results++;
                else if (Decimated_Output[j] < 0) negative_results++;
                else                             zero_results++;

                // Case inequality: exact signed codes, no rescaling or tolerance.
                if (Decimated_Output[j] !== expected) begin
                    numerical_mismatches++;
                    errors++;
                    if (errors <= MAX_ERROR_MESSAGES)
                        $error("Record edge %0d vector=%0d lane=%0d m=%0d n=%0d expected=%0d (%h) actual=%0d (%h)",
                               record_edge, vector_id, j, m, n, expected, expected,
                               Decimated_Output[j], Decimated_Output[j]);
                end
            end
        end
    endtask

    // =============================================
    // CLOCKING, RESET AND PIPELINE DRAIN
    // =============================================

    task automatic run_cycle(input bit reset_value, input bit valid_value,
                             input int vector_id = 0);
        logic previous_valid;

        // Set up data and controls on the falling edge.
        @(negedge clk);
        previous_valid = out_valid;
        rst = reset_value;
        in_valid = valid_value;
        drive_adc(valid_value, vector_id);

        // Registered out_valid must not respond to changing inputs before
        // the next rising edge. Skip this check before the first reset.
        #1ps;
        if (test_cycles != 0) begin
            stable_valid_checks++;
            if (out_valid !== previous_valid) begin
                errors++;
                if (errors <= MAX_ERROR_MESSAGES)
                    $error("out_valid changed before monitored edge %0d", test_cycles+1);
            end
        end

        @(posedge clk);
        test_cycles++;
        if (rst === 1'b1) begin
            if (test_cycles != 1 || in_valid !== 1'b0)
                $fatal(1, "DECIMATOR_GOLDEN_TEST: FAIL - unexpected reset");
            reset_cycles++;
        end
        else begin
            record_edge++;
            if (rst !== 1'b0 || in_valid !== valid_value)
                $fatal(1, "DECIMATOR_GOLDEN_TEST: FAIL - unexpected input controls");

            if (in_valid === 1'b1) begin
                if (vector_id != accepted_vectors || record_edge != vector_id+1)
                    $fatal(1, "DECIMATOR_GOLDEN_TEST: FAIL - ADC vector ordering error");

                // Count only input samples presented at an acceptance edge.
                foreach (adc_in[i]) begin
                    if (adc_in[i] !== Matlab_ADC_Input[REF_INPUT_LANES*vector_id+i])
                        $fatal(1, "DECIMATOR_GOLDEN_TEST: FAIL - ADC vector=%0d lane=%0d data error",
                               vector_id, i);
                    adc_samples_processed++;
                end
                accepted_vectors++;
            end
            else
                invalid_cycles++;
        end

        // Observe results after nonblocking and continuous assignments settle.
        #1ps;
        check_outputs();
    endtask

    task automatic drain_pipeline;
        // Three pending vectors retire; the fourth edge checks deassertion.
        // Observe another four invalid edges to detect unexpected late results.
        repeat (DRAIN_CYCLES + POST_DRAIN_CYCLES)
            run_cycle(0, 0);
    endtask

    // =============================================
    // TEST SEQUENCE AND VERIFICATION SUMMARY
    // =============================================

    initial begin
        if (INPUT_SAMPLES_PER_CYCLE != REF_INPUT_LANES ||
            OUTPUT_SAMPLES_PER_CYCLE != REF_OUTPUT_LANES ||
            SAMPLES_PER_BRANCH != REF_OUTPUT_LANES ||
            int'(DECIM_FACTOR) != REF_M || int'(DECIM_PHASE) != REF_PHASE ||
            int'(FIR_TAPS) != 243 || int'(BRANCH_TAPS) != 61 ||
            int'(ADC_WL) != 8 || int'(ADC_FWL) != 0 ||
            int'(COEFF_WL) != 16 || int'(COEFF_FWL) != 15 ||
            PREADD_WL != 9 || SYM_PRODUCT_WL != 25 ||
            ACC_L7_WL != 32 || ACC_TREE_FWL != 15 ||
            int'(OUT_WL) != 26 || int'(OUT_FWL) != 15 ||
            ACC_PIPELINE_STAGES != 4 || ACC_INITIATION_INTERVAL != 1 ||
            CLK_FREQ_HZ != 156_250_000 ||
            REF_INPUT_VECTORS*REF_INPUT_LANES != REF_ADC_SAMPLES ||
            REF_OUTPUT_VECTORS*REF_OUTPUT_LANES != REF_GOLDEN_SAMPLES ||
            REF_ADC_SAMPLES != REF_M*REF_GOLDEN_SAMPLES)
            $fatal(1, "DECIMATOR_GOLDEN_TEST: FAIL - unsupported configuration");

        foreach (adc_in[i]) adc_in[i] = '0;
        load_reference();

        // Initialize FIR history and valid pipeline exactly once.
        run_cycle(1, 0);

        // Apply the original MATLAB record consecutively, with no gaps
        // or resets between vectors. Never append artificial valid samples.
        for (int v = 0; v < REF_INPUT_VECTORS; v++)
            run_cycle(0, 1, v);

        drain_pipeline();

        // Independent workload guards prevent a vacuous or partial pass.
        if (test_cycles != EXPECTED_CYCLES ||
            record_edge != EXPECTED_CYCLES-1 ||
            reset_cycles != 1 ||
            invalid_cycles != DRAIN_CYCLES+POST_DRAIN_CYCLES ||
            accepted_vectors != REF_INPUT_VECTORS ||
            adc_samples_processed != REF_ADC_SAMPLES ||
            observed_vectors != REF_OUTPUT_VECTORS ||
            checked_vectors != REF_OUTPUT_VECTORS ||
            valid_checks != EXPECTED_CYCLES ||
            stable_valid_checks != EXPECTED_CYCLES-1 ||
            data_checks != REF_GOLDEN_SAMPLES ||
            positive_results+negative_results+zero_results != REF_GOLDEN_SAMPLES ||
            missing_samples != 0 || extra_samples != 0 ||
            unknown_samples != 0 || unknown_valid_checks != 0 ||
            numerical_mismatches != 0) begin
            errors++;
            $error("Incomplete or incorrect golden-vector verification workload");
        end

        $display("Vectors: accepted=%0d observed=%0d checked=%0d",
                 accepted_vectors, observed_vectors, checked_vectors);
        $display("Samples: ADC processed=%0d golden compared=%0d",
                 adc_samples_processed, data_checks);
        $display("Checks: out_valid=%0d stable_valid=%0d errors=%0d",
                 valid_checks, stable_valid_checks, errors);
        $display("Output errors: mismatches=%0d missing=%0d extra=%0d unknown=%0d unknown_valid=%0d",
                 numerical_mismatches, missing_samples, extra_samples,
                 unknown_samples, unknown_valid_checks);
        $display("Signed results: positive=%0d negative=%0d zero=%0d",
                 positive_results, negative_results, zero_results);

        if (errors != 0) $fatal(1, "DECIMATOR_GOLDEN_TEST: FAIL");
        $display("DECIMATOR_GOLDEN_TEST: PASS");
        $finish;
    end

    // Bounded simulation: a stalled test sequence cannot run indefinitely.
    initial begin
        #((EXPECTED_CYCLES+2)*CLK_PERIOD_NS);
        $fatal(1, "DECIMATOR_GOLDEN_TEST: FAIL - verification watchdog expired");
    end

endmodule
