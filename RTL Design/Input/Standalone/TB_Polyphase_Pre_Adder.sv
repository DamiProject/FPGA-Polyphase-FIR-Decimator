// Standalone verification: original FIR tap order is the reference.
// No class-based randomization or DUT internal signals are used.
module TB_Polyphase_Pre_Adder;
    timeunit 1ns;
    timeprecision 1ps;
    import dsp_decimator_pkg::*;
    import dsp_architecture_pkg::*;

    localparam int PAIRS_INTERNAL = BRANCH_TAPS/2;
    localparam int CENTRE_TAP = (FIR_TAPS-1)/2;
    localparam int CHECKS_PER_VECTOR = SAMPLES_PER_BRANCH * (CENTRE_TAP+1);
    localparam int EXPECTED_VALID_VECTORS = 9;
    localparam int EXPECTED_VALID_CHECKS = 10;

    logic in_valid = 1'b0;
    adc_sample_t Input_Window
        [0:DECIM_FACTOR-1][0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS-1];
    wire preadd_t Preadd_02 [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS-1];
    wire preadd_t Preadd_1 [0:SAMPLES_PER_BRANCH-1][0:PAIRS_INTERNAL-1];
    wire preadd_t Preadd_3 [0:SAMPLES_PER_BRANCH-1][0:PAIRS_INTERNAL-1];
    wire adc_sample_t Centre_Sample [0:SAMPLES_PER_BRANCH-1];
    wire out_valid;

    polyphase_pre_adder dut (
        .in_valid(in_valid), .Input_Window(Input_Window),
        .Preadd_02(Preadd_02), .Preadd_1(Preadd_1), .Preadd_3(Preadd_3),
        .Centre_Sample(Centre_Sample), .out_valid(out_valid)
    );

    // x[j][m] uses original FIR tap order, newest sample at m=0.
    // The extra slot m=243 represents the rectangular interface padding.
    adc_sample_t x [0:SAMPLES_PER_BRANCH-1][0:DECIM_FACTOR*BRANCH_TAPS-1];
    int data_checks = 0, valid_checks = 0, vectors = 0, errors = 0;
    typedef enum {STIM_ZERO, STIM_MIN, STIM_MAX, STIM_MIXED,
                  STIM_PADDING, STIM_RANDOM} stimulus_t;

    task automatic drive(input stimulus_t stimulus, input bit valid);
        foreach (x[j,m]) begin
            case (stimulus)
                STIM_ZERO: x[j][m] = '0;
                STIM_MIN: x[j][m] = adc_sample_t'(-128);
                STIM_MAX: x[j][m] = adc_sample_t'(127);
                STIM_MIXED: x[j][m] = (m < CENTRE_TAP) ?
                    adc_sample_t'(-128) : adc_sample_t'(127);
                // A nonzero padding sample must never reach any output.
                STIM_PADDING: x[j][m] = (m == FIR_TAPS) ?
                    adc_sample_t'(-128) : adc_sample_t'(0);
                STIM_RANDOM: x[j][m] = adc_sample_t'($urandom_range(255,0));
            endcase
        end
        // Convert the original tap ordering to the DUT interface.
        foreach (Input_Window[k,j,i])
            Input_Window[k][j][i] = x[j][DECIM_FACTOR*i+k];
        in_valid = valid;
    endtask

    // Independent integer reference: original tap m and mirror N-1-m.
    // int' sign-extends the signed ADC code; the sum cannot overflow int.
    function automatic int expected_pair(input int j, input int m);
        return int'(x[j][m]) + int'(x[j][FIR_TAPS-1-m]);
    endfunction

    task automatic check_data(input string path, input int j, input int i,
                              input int actual, input int expected);
        data_checks++;
        if (actual !== expected) begin
            errors++;
            if (errors <= 20)
                $error("%s lane=%0d position=%0d expected=%0d actual=%0d",
                       path, j, i, expected, actual);
        end
    endtask

    task automatic apply_and_check(input stimulus_t stimulus, input bit valid);
        drive(stimulus, valid);
        #1ns; // Allow combinational propagation before sampling.
        valid_checks++;
        if (out_valid !== valid) begin
            errors++;
            if (errors <= 20) $error("out_valid mismatch");
        end
        if (valid) begin
            vectors++;
            for (int j = 0; j < SAMPLES_PER_BRANCH; j++) begin
                for (int i = 0; i < BRANCH_TAPS; i++)
                    check_data("Phase02", j, i, int'(Preadd_02[j][i]),
                               expected_pair(j, DECIM_FACTOR*i));
                for (int i = 0; i < PAIRS_INTERNAL; i++) begin
                    check_data("Phase1", j, i, int'(Preadd_1[j][i]),
                               expected_pair(j, DECIM_FACTOR*i+1));
                    check_data("Phase3", j, i, int'(Preadd_3[j][i]),
                               expected_pair(j, DECIM_FACTOR*i+3));
                end
                check_data("Centre", j, CENTRE_TAP, int'(Centre_Sample[j]),
                           int'(x[j][CENTRE_TAP]));
            end
        end
    endtask

    initial begin
        // This implementation deliberately targets the verified 243-tap M=4 topology.
        if (DECIM_FACTOR != 4 || FIR_TAPS != 243 || BRANCH_TAPS != 61 ||
            $bits(adc_sample_t) != 8 || PREADD_WL != 9 ||
            INPUT_SAMPLES_PER_CYCLE % DECIM_FACTOR != 0)
            $fatal(1, "Unsupported pre-adder configuration");

        apply_and_check(STIM_ZERO, 1'b1);
        apply_and_check(STIM_MIN, 1'b1); // -256
        apply_and_check(STIM_MAX, 1'b1); // +254
        apply_and_check(STIM_MIXED, 1'b1); // -1
        apply_and_check(STIM_PADDING, 1'b1);
        apply_and_check(STIM_RANDOM, 1'b0); // Invalid cycle: only valid is checked.
        repeat (4) apply_and_check(STIM_RANDOM, 1'b1);

        if (vectors != EXPECTED_VALID_VECTORS ||
            data_checks != EXPECTED_VALID_VECTORS*CHECKS_PER_VECTOR ||
            valid_checks != EXPECTED_VALID_CHECKS)
            $fatal(1, "Unexpected verification workload");

        $display("Valid input vectors: %0d", vectors);
        $display("Pre-addition / centre comparisons: %0d", data_checks);
        $display("Output-valid comparisons: %0d", valid_checks);
        $display("Verification errors: %0d", errors);
        if (errors != 0) $fatal(1, "PRE_ADDER_TEST: FAIL");
        $display("PRE_ADDER_TEST: PASS");
        $finish;
    end
endmodule
