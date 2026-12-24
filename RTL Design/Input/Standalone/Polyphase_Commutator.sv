
module polyphase_commutator #(

    // FPGA architecture baseline: Candidate B
    parameter int INPUT_SAMPLES_PER_CYCLE = 64

)(

    // 64 simultaneous signed 8-bit ADC samples.
    input wire dsp_decimator_pkg::adc_sample_t
        adc_in [0:INPUT_SAMPLES_PER_CYCLE-1],

    // Four parallel polyphase output buses.
    // Each branch receives 16 signed 8-bit samples.
    output wire dsp_decimator_pkg::adc_sample_t
        phase_out
        [0:dsp_decimator_pkg::DECIM_FACTOR-1]
        [0:(INPUT_SAMPLES_PER_CYCLE /
            dsp_decimator_pkg::DECIM_FACTOR)-1]

);

    // Import the established numerical design parameters.
    import dsp_decimator_pkg::*;

    // Number of simultaneous samples delivered to each branch.
    localparam int SAMPLES_PER_BRANCH =
        INPUT_SAMPLES_PER_CYCLE / DECIM_FACTOR;


    // =====================================================
    // PARALLEL POLYPHASE COMMUTATOR
    // =====================================================
    //
    // MATLAB-equivalent sample routing:
    //
    // Input index = M*j + (M-1) - k
    //
    // k : Polyphase branch index
    // j : Parallel sample lane within each branch
    // M : Decimation factor
    //
    // Requires INPUT_SAMPLES_PER_CYCLE to be divisible by M.
    //
    // The generate loops establish permanent hardware
    // connections during elaboration.
    // No sequential switching or storage is required.
    // =====================================================

    genvar k, j;

    generate

        // Generate the four polyphase branches.
        for (k = 0;
             k < DECIM_FACTOR;
             k = k + 1) begin : GEN_PHASE

            // Generate the parallel lanes within each branch.
            for (j = 0;
                 j < SAMPLES_PER_BRANCH;
                 j = j + 1) begin : GEN_LANE

                // Route the corresponding ADC sample.
                assign phase_out[k][j] =
                    adc_in[
                        DECIM_FACTOR*j
                        + (DECIM_FACTOR-1)
                        - k
                    ];

            end

        end

    endgenerate

endmodule
