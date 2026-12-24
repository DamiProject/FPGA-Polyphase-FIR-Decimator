module TB_Polyphase_Delay_Line;

    timeunit 1ns;
    timeprecision 1ps;

    import dsp_decimator_pkg::*;

    // =============================================
    // HARDWARE ARCHITECTURE PARAMETERS
    // =============================================

    localparam int INPUT_SAMPLES_PER_CYCLE = 64;

    localparam int SAMPLES_PER_BRANCH =
        INPUT_SAMPLES_PER_CYCLE / DECIM_FACTOR;

    // FPGA target clock frequency: 156.25 MHz.
    // realtime preserves the fractional time value.

    localparam realtime CLOCK_PERIOD = 6.4ns;


    // =============================================
    // TESTBENCH SIGNALS
    // =============================================

    logic clk = 1'b0;
    logic rst = 1'b0;
    logic in_valid = 1'b0;

    wire out_valid;

    // Parallel input stimulus driven by
    // the testbench.

    adc_sample_t phase_in
        [0:DECIM_FACTOR-1]
        [0:SAMPLES_PER_BRANCH-1];

    // Actual Input_Window samples produced
    // by the DUT.

    wire adc_sample_t Input_Window
        [0:DECIM_FACTOR-1]
        [0:SAMPLES_PER_BRANCH-1]
        [0:BRANCH_TAPS-1];


    // =============================================
    // INDEPENDENT REFERENCE MODEL
    // =============================================
    //
    // Unlike the DUT, the reference model stores
    // all 61 sample positions per branch.
    //
    // Position 0  = newest sample.
    // Position 60 = oldest sample.
    //
    // This follows the original MATLAB
    // sample-by-sample delay-line operation.

    adc_sample_t Reference_Delay_Line
        [0:DECIM_FACTOR-1]
        [0:BRANCH_TAPS-1];


    // =============================================
    // VERIFICATION COUNTERS
    // =============================================

    int total_cycles = 0;
    int accepted_vectors = 0;
    int sample_checks = 0;
    int valid_checks = 0;
    int errors = 0;


    // =============================================
    // DEVICE UNDER TEST
    // =============================================

    polyphase_delay_line DUT
    (
        .clk          (clk),
        .rst          (rst),
        .in_valid     (in_valid),
        .phase_in     (phase_in),
        .Input_Window (Input_Window),
        .out_valid    (out_valid)
    );


    // =============================================
    // CLOCK GENERATOR
    // =============================================
    //
    // Clock frequency: 156.25 MHz.
    // Clock period:    6.4 ns.
    // Half-period:     3.2 ns.

    always #(CLOCK_PERIOD / 2)
        clk = ~clk;


    // =============================================
    // TASK 1: RESET THE REFERENCE MODEL
    // =============================================

    task automatic Reset_Reference();

        // Clear every reference sample position
        // across all polyphase branches.

        for (int k = 0;
             k < DECIM_FACTOR;
             k++) begin

            for (int i = 0;
                 i < BRANCH_TAPS;
                 i++) begin

                Reference_Delay_Line[k][i] = '0;

            end

        end

    endtask


    // =============================================
    // TASK 2: GENERATE INPUT STIMULUS
    // =============================================
    //
    // Verification methodology:
    //
    // 1. Directed-random ADC sample generation Test.
    // 2. Directed signed ADC boundary testing.
    //
    // Randomization generates a new parallel
    // input vector for every invocation.

    task automatic Generate_Input();

        // Randomize the ADC stimulus object.
        //
        // randomize() returns 1 on success
        // and 0 on failure.
        
        foreach (phase_in[k,j]) begin
          
             phase_in[k][j] =
                  adc_sample_t'($urandom_range(255,0));
        end

        // -----------------------------------------
        // DIRECTED SIGNED ADC CORNER CASES
        // -----------------------------------------
        //
        // Explicitly exercise the minimum and
        // maximum signed 8-bit ADC values.

        // Phase 0, first parallel input lane.

        phase_in[0][0] =
            adc_sample_t'(-128);

        // Final phase, final parallel input lane.

        phase_in[DECIM_FACTOR-1]
                [SAMPLES_PER_BRANCH-1] =
            adc_sample_t'(127);

    endtask


    // =============================================
    // TASK 3: CHECK OUTPUT VALIDITY
    // =============================================

    task automatic Check_Valid(
        input bit expected_valid
    );

        valid_checks++;

        // Case inequality detects incorrect
        // values, including unexpected X or Z.

        if (out_valid !== expected_valid) begin

            errors++;

            $display(
                "VALID ERROR: time=%0t expected=%b actual=%b",
                $time,
                expected_valid,
                out_valid
            );

        end

    endtask


    // =============================================
    // TASK 4: VERIFY ALL INPUT WINDOWS
    // =============================================
    //
    // Independently process each branch
    // sample-by-sample, following the original
    // MATLAB reference algorithm.
    //
    // After inserting each new sample, compare
    // every reference sample position against
    // the corresponding parallel DUT window.
    //
    // Expected comparisons per accepted vector:
    //
    // 4 branches x 16 windows x 61 positions
    // = 3904 sample-position comparisons.

    task automatic Check_Input_Windows(
        input int vector_id
    );

        // Process each polyphase branch.

        for (int k = 0;
             k < DECIM_FACTOR;
             k++) begin

            // Process incoming samples individually
            // in chronological lane order.

            for (int j = 0;
                 j < SAMPLES_PER_BRANCH;
                 j++) begin


                // ---------------------------------
                // SHIFT REFERENCE SAMPLE HISTORY
                // ---------------------------------
                //
                // Shift backwards to avoid
                // overwriting samples before
                // transferring their values.
                //
                // Blocking assignments are
                // intentional because this is
                // a sequential reference algorithm,
                // not a hardware implementation.

                for (int i = BRANCH_TAPS-1;
                     i >= 1;
                     i--) begin

                    Reference_Delay_Line[k][i] =
                        Reference_Delay_Line[k][i-1];

                end


                // ---------------------------------
                // INSERT NEWEST INPUT SAMPLE
                // ---------------------------------

                Reference_Delay_Line[k][0] =
                    phase_in[k][j];


                // ---------------------------------
                // COMPARE ACTUAL AND EXPECTED
                // INPUT WINDOW SAMPLE POSITIONS
                // ---------------------------------

                for (int i = 0;
                     i < BRANCH_TAPS;
                     i++) begin

                    sample_checks++;

                    if (Input_Window[k][j][i] !==
                        Reference_Delay_Line[k][i]) begin

                        errors++;

                        $display(
                            "SAMPLE ERROR: vector=%0d branch=%0d lane=%0d position=%0d expected=%0d actual=%0d",
                            vector_id,
                            k,
                            j,
                            i,
                            $signed(
                                Reference_Delay_Line[k][i]
                            ),
                            $signed(
                                Input_Window[k][j][i]
                            )
                        );

                    end

                end

            end

        end

    endtask


    // =============================================
    // TASK 5: EXECUTE ONE TEST CYCLE
    // =============================================
    //
    // 1. Wait for the falling clock edge.
    // 2. Drive reset, valid and input stimulus.
    // 3. Allow combinational signals to settle.
    // 4. Verify output validity.
    // 5. Reset, update or retain the  reference state.
    // 6. Wait for the DUT's rising clock edge.
    //
    // Input_Window comparisons must occur before
    // the rising edge updates DUT history.

    task automatic Run_Cycle(
        input bit reset_request,
        input bit valid_request,
        input int vector_id
    );


        // -----------------------------------------
        // DRIVE TESTBENCH STIMULUS
        // -----------------------------------------

        @(negedge clk);

        rst = reset_request;
        in_valid = valid_request;

        // Generate constrained-random input samples.

        Generate_Input();

        total_cycles++;


        // -----------------------------------------
        // COMBINATIONAL SETTLING
        // -----------------------------------------
        //
        // Simulation delay only.
        // Does not represent measured FPGA latency.

        #1ns;


        // -----------------------------------------
        // VERIFY OUTPUT VALIDITY
        // -----------------------------------------

        Check_Valid(
            valid_request && !reset_request
        );


        // -----------------------------------------
        // RESET BEHAVIOUR
        // -----------------------------------------

        if (reset_request) begin

            // Prepare the expected zero-filled
            // reference state for subsequent
            // accepted input vectors.

            Reset_Reference();

            $display(
                "RESET: vector=%0d time=%0t",
                vector_id,
                $time
            );

        end


        // -----------------------------------------
        // VALID INPUT BEHAVIOUR
        // -----------------------------------------

        else if (valid_request) begin

            // Check windows using the previous
            // history and current input samples.

            Check_Input_Windows(vector_id);

            accepted_vectors++;

            $display(
                "ACCEPTED: vector=%0d time=%0t cumulative_checks=%0d",
                vector_id,
                $time,
                sample_checks
            );

        end


        // -----------------------------------------
        // INVALID INPUT BEHAVIOUR
        // -----------------------------------------

        else begin

            // Reference history remains unchanged.
            //
            // Randomized input samples are still
            // driven to the DUT, but they must
            // not enter its historical state.

            $display(
                "INVALID: vector=%0d history must hold",
                vector_id
            );

        end


        // -----------------------------------------
        // DUT SEQUENTIAL STATE UPDATE
        // -----------------------------------------

        @(posedge clk);

        // Allow nonblocking assignments to complete
        // before proceeding to the next test cycle.

        #1ps;

    endtask


    // =============================================
    // MAIN VERIFICATION SEQUENCE
    // =============================================

    initial begin

        // Display simulation time in nanoseconds
        // with picosecond resolution.

        $timeformat(-9, 3, " ns", 0);

        $display(
            "========================================"
        );

        $display(
            "PARALLEL DELAY-LINE VERIFICATION START"
        );

        $display(
            "========================================"
        );


        // -----------------------------------------
        // TEST 1: INITIAL RESET
        // -----------------------------------------

        Run_Cycle(1'b1, 1'b0, 0);


        // -----------------------------------------
        // TEST 2: INITIAL ZERO HISTORY,
        // INPUT WINDOW MAPPING AND STATE CONTINUITY
        // -----------------------------------------

        Run_Cycle(1'b0, 1'b1, 1);
        Run_Cycle(1'b0, 1'b1, 2);
        Run_Cycle(1'b0, 1'b1, 3);
        Run_Cycle(1'b0, 1'b1, 4);


        // -----------------------------------------
        // TEST 3: INVALID INPUT INTERRUPTIONS
        // -----------------------------------------
        //
        // Randomized input samples change,
        // but historical state must not advance.

        Run_Cycle(1'b0, 1'b0, 5);
        Run_Cycle(1'b0, 1'b0, 6);


        // -----------------------------------------
        // TEST 4: RESUME CONTINUOUS PROCESSING
        // -----------------------------------------
        //
        // Verify that the pre-interruption
        // historical state was preserved.

        Run_Cycle(1'b0, 1'b1, 7);
        Run_Cycle(1'b0, 1'b1, 8);
        Run_Cycle(1'b0, 1'b1, 9);
        Run_Cycle(1'b0, 1'b1, 10);


        // -----------------------------------------
        // TEST 5: MID-STREAM RESET
        // -----------------------------------------
        //
        // Assert reset and valid simultaneously.
        // Reset must take priority.

        Run_Cycle(1'b1, 1'b1, 11);


        // -----------------------------------------
        // TEST 6: RESTART AFTER RESET
        // -----------------------------------------
        //
        // Verify that previously retained samples
        // were removed by reset.

        Run_Cycle(1'b0, 1'b1, 12);
        Run_Cycle(1'b0, 1'b1, 13);


        // =========================================
        // FINAL VERIFICATION REPORT
        // =========================================

        $display(
            "========================================"
        );

        $display(
            "DELAY-LINE VERIFICATION SUMMARY"
        );

        $display(
            "Total test cycles     : %0d",
            total_cycles
        );

        $display(
            "Accepted input vectors: %0d",
            accepted_vectors
        );

        $display(
            "Sample-position checks: %0d",
            sample_checks
        );

        $display(
            "Output-valid checks   : %0d",
            valid_checks
        );

        $display(
            "Verification errors   : %0d",
            errors
        );

        $display(
            "Simulation duration   : %0t",
            $realtime
        );

        $display(
            "========================================"
        );


        // =========================================
        // VERIFICATION ACCEPTANCE CRITERIA
        // =========================================
        //
        // Verify both functional correctness
        // and completion of the intended test
        // sequence.

        if ((errors == 0) &&
            (accepted_vectors == 10) &&
            (total_cycles == 14) &&
            (valid_checks == 14) &&
            (sample_checks ==
                10 * DECIM_FACTOR *
                SAMPLES_PER_BRANCH * BRANCH_TAPS)) begin

            $display("DELAY_LINE_TEST: PASS");

            $finish;

        end

        else begin

            $display("DELAY_LINE_TEST: FAIL");

            $fatal(
                1,
                "Delay-line verification failed"
            );

        end

    end

endmodule
