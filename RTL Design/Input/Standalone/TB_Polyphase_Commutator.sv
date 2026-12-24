
module TB_Polyphase_Commutator;

    timeunit 1ns;
    timeprecision 1ps;

    // Import the established numerical parameters.
    import dsp_decimator_pkg::*;

    // =====================================================
    // ARCHITECTURE PARAMETERS
    // =====================================================

    localparam int INPUT_SAMPLES_PER_CYCLE = 64;

    localparam int SAMPLES_PER_BRANCH =
        INPUT_SAMPLES_PER_CYCLE / DECIM_FACTOR;


    // =====================================================
    // TESTBENCH SIGNAL DECLARATIONS
    // =====================================================

    // Variables driven by the testbench.
    adc_sample_t adc_in
        [0:INPUT_SAMPLES_PER_CYCLE-1];

    // Nets driven by the DUT.
    wire adc_sample_t phase_out
        [0:DECIM_FACTOR-1]
        [0:SAMPLES_PER_BRANCH-1];

    // Verification counters.
    int checks = 0;
    int errors = 0;


    // =====================================================
    // DEVICE UNDER TEST (DUT)
    // =====================================================

    polyphase_commutator #(

        .INPUT_SAMPLES_PER_CYCLE(
            INPUT_SAMPLES_PER_CYCLE
        )

    ) DUT (

        .adc_in    (adc_in),
        .phase_out (phase_out)

    );


    // =====================================================
    // SAMPLE VERIFICATION TASK
    // =====================================================

    task automatic CheckSample(

        input int phase,
        input int lane,
        input adc_sample_t expected

    );

        checks++;

        // Case inequality also detects unknown X
        // and high-impedance Z values.
        if (phase_out[phase][lane] !== expected) begin

            errors++;

            $error(
                "Phase=%0d Lane=%0d Expected=%0d Actual=%0d",
                phase,
                lane,
                $signed(expected),
                $signed(phase_out[phase][lane])
            );

        end

    endtask


    // =====================================================
    // STIMULUS GENERATION AND FUNCTIONAL VERIFICATION
    // =====================================================

    initial begin

        $display("==================================");
        $display("Polyphase Commutator Verification");
        $display("==================================");

        // Four vectors cover all 256 signed ADC codes.
        for (int v = 0; v < 4; v++) begin

            // Generate 64 distinct ADC sample values.
            for (int n = 0;
                 n < INPUT_SAMPLES_PER_CYCLE;
                 n++) begin

                adc_in[n] = adc_sample_t'(
                    -128 + v*64 + n
                );

            end

            // Allow combinational signals to settle.
            #1ns;

            // Independently check the MATLAB mapping.
            for (int j = 0;
                 j < SAMPLES_PER_BRANCH;
                 j++) begin

                CheckSample(0, j, adc_in[4*j + 3]);
                CheckSample(1, j, adc_in[4*j + 2]);
                CheckSample(2, j, adc_in[4*j + 1]);
                CheckSample(3, j, adc_in[4*j + 0]);

            end

            $display(
                "Vector %0d checked: cumulative errors=%0d",
                v,
                errors
            );

            // Complete the 6.4 ns baseline interval.
            #5.4ns;

        end


        // =================================================
        // FINAL VERIFICATION REPORT
        // =================================================

        $display("==================================");
        $display("Total checks : %0d", checks);
        $display("Total errors : %0d", errors);

        if ((errors == 0) && (checks == 256)) begin

            $display("COMMUTATOR_TEST: PASS");
            $finish;

        end else begin

            $fatal(1, "COMMUTATOR_TEST: FAIL");

        end

    end

endmodule
