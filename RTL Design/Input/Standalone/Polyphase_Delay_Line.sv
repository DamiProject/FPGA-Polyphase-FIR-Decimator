module polyphase_delay_line
    import dsp_decimator_pkg::*;
#(
    // Number of coefficient positions in each branch.
    // Includes the padding position in Phase 3.
    // parameter int BRANCH_TAPS = 61,
    
    // FPGA architecture baseline: Candidate B
    parameter int INPUT_SAMPLES_PER_CYCLE = 64,

    // Number of parallel input samples per branch.
    localparam int SAMPLES_PER_BRANCH =
        INPUT_SAMPLES_PER_CYCLE / DECIM_FACTOR
)
(
    // =============================================
    // CLOCK AND CONTROL INPUTS
    // =============================================

    input wire clk,
    input wire rst,
    input wire in_valid,

    // =============================================
    // PARALLEL INPUT SAMPLES FROM THE COMMUTATOR
    // =============================================
    // Dimension 1: Polyphase branch
    // Dimension 2: Parallel input sample lane
    //
    // Candidate B: 4 x 16 signed ADC samples.

    input wire adc_sample_t phase_in
        [0:DECIM_FACTOR-1]
        [0:SAMPLES_PER_BRANCH-1],

    // =============================================
    // PARALLEL INPUT WINDOWS
    // =============================================
    // Dimension 1: Polyphase branch
    // Dimension 2: Parallel output lane
    // Dimension 3: Input sample position
    //
    // Position 0  = newest sample.
    // Position 60 = oldest required sample.
    //
    // Candidate B: 4 x 16 x 61 sample positions.

    output wire adc_sample_t Input_Window
        [0:DECIM_FACTOR-1]
        [0:SAMPLES_PER_BRANCH-1]
        [0:BRANCH_TAPS-1],

    // Indicates that the current input windows
    // correspond to a valid incoming input vector.

    output wire out_valid
);

    timeunit 1ns;
    timeprecision 1ps;

    // =============================================
    // DERIVED ARCHITECTURAL PARAMETERS
    // =============================================

    // One current sample is supplied by the input.
    // Only the remaining samples require storage.

    localparam int HISTORY_DEPTH =
        BRANCH_TAPS - 1;

    // Combined historical and newly received samples.

    localparam int WORKING_VECTOR_LENGTH =
        HISTORY_DEPTH + SAMPLES_PER_BRANCH;

    // =============================================
    // PERSISTENT HISTORICAL SAMPLE STORAGE
    // =============================================
    // Samples are arranged from oldest to newest.
    //
    // Candidate B:
    // History[k][0]  = oldest retained sample.
    // History[k][59] = newest retained sample.
    //
    // This array represents sequential storage.

    adc_sample_t History
        [0:DECIM_FACTOR-1]
        [0:HISTORY_DEPTH-1];

    // =============================================
    // COMBINATIONAL WORKING VECTOR
    // =============================================
    // Working_Vector = [History, New Input Samples]
    //
    // Candidate B:
    // Indices 0  - 59 = retained historical samples.
    // Indices 60 - 75 = newly received samples.
    //
    // This array represents combinational nets.

    wire adc_sample_t Working_Vector
        [0:DECIM_FACTOR-1]
        [0:WORKING_VECTOR_LENGTH-1];

    // =============================================
    // PARALLEL WORKING VECTOR CONSTRUCTION
    // =============================================

    generate

        // Construct one working vector per branch.

        for (genvar k = 0;
             k < DECIM_FACTOR;
             k++) begin : GEN_WORKING_BRANCH

            // Connect the historical samples to
            // the beginning of the working vector.

            for (genvar r = 0;
                 r < HISTORY_DEPTH;
                 r++) begin : GEN_HISTORY_CONNECTION

                assign Working_Vector[k][r] =
                    History[k][r];

            end

            // Connect the newly received samples
            // immediately after the historical ones.

            for (genvar j = 0;
                 j < SAMPLES_PER_BRANCH;
                 j++) begin : GEN_NEW_INPUT_CONNECTION

                assign Working_Vector
                    [k][HISTORY_DEPTH + j] =
                    phase_in[k][j];

            end

        end

    endgenerate

    // =============================================
    // PARALLEL INPUT WINDOW GENERATION
    // =============================================
    // Input_Window[k][j][i] =
    //     Working_Vector[k][HISTORY_DEPTH + j - i]
    //
    // All connections exist concurrently.
    // No clocked storage is introduced here.

    generate

        for (genvar k = 0;
             k < DECIM_FACTOR;
             k++) begin : GEN_WINDOW_BRANCH

            for (genvar j = 0;
                 j < SAMPLES_PER_BRANCH;
                 j++) begin : GEN_WINDOW_LANE

                for (genvar i = 0;
                     i < BRANCH_TAPS;
                     i++) begin : GEN_WINDOW_POSITION

                    assign Input_Window[k][j][i] =
                        Working_Vector
                        [k][HISTORY_DEPTH + j - i];

                end

            end

        end

    endgenerate

    // =============================================
    // SEQUENTIAL HISTORICAL STATE UPDATE
    // =============================================
    // Reset has priority over normal processing.
    //
    // History advances only when in_valid is high
    // at a rising clock edge.
    //
    // Candidate B:
    // Retain Working_Vector indices 16 through 75.

    always_ff @(posedge clk) begin

        if (rst) begin

            // Initialize every historical sample
            // in every branch to zero.

            for (int k = 0;
                 k < DECIM_FACTOR;
                 k++) begin

                for (int r = 0;
                     r < HISTORY_DEPTH;
                     r++) begin

                    History[k][r] <= '0;

                end

            end

        end

        else if (in_valid) begin

            // Discard the oldest group of samples
            // and retain the most recent history.

            for (int k = 0;
                 k < DECIM_FACTOR;
                 k++) begin

                for (int r = 0;
                     r < HISTORY_DEPTH;
                     r++) begin

                    History[k][r] <=
                        Working_Vector
                        [k][SAMPLES_PER_BRANCH + r];

                end

            end

        end

        // If neither reset nor in_valid is asserted,
        // the historical registers retain their state.

    end

    // =============================================
    // COMBINATIONAL OUTPUT VALIDITY
    // =============================================

    assign out_valid = in_valid & ~rst;

endmodule
