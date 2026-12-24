// Standalone multiplier verification using the original MATLAB HEX exports.
// Run from RTL_Handoff/build with one Questa simulation seed.
module TB_Polyphase_Multiplier;
    timeunit 1ns;
    timeprecision 1ps;
    import dsp_decimator_pkg::*;
    import dsp_architecture_pkg::*;

    localparam int PAIRS_INTERNAL = BRANCH_TAPS/2;
    localparam int CENTRE_TAP = (FIR_TAPS-1)/2;
    localparam int CHECKS_PER_VECTOR = SAMPLES_PER_BRANCH * (CENTRE_TAP+1);
    localparam int EXPECTED_VALID_VECTORS = 9;
    localparam int EXPECTED_VALID_CHECKS = 10;
    localparam int PREADD_MIN = -(1 << (PREADD_WL-1));
    localparam int PREADD_MAX = (1 << (PREADD_WL-1)) - 2;
    localparam int ADC_MIN = -(1 << (ADC_WL-1));
    localparam int ADC_MAX = (1 << (ADC_WL-1)) - 1;

    logic in_valid = 1'b0;
    preadd_t Preadd_02 [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS-1];
    preadd_t Preadd_1  [0:SAMPLES_PER_BRANCH-1][0:PAIRS_INTERNAL-1];
    preadd_t Preadd_3  [0:SAMPLES_PER_BRANCH-1][0:PAIRS_INTERNAL-1];
    adc_sample_t Centre_Sample [0:SAMPLES_PER_BRANCH-1];

    wire sym_product_t Product_02 [0:SAMPLES_PER_BRANCH-1][0:BRANCH_TAPS-1];
    wire sym_product_t Product_1  [0:SAMPLES_PER_BRANCH-1][0:PAIRS_INTERNAL-1];
    wire sym_product_t Product_3  [0:SAMPLES_PER_BRANCH-1][0:PAIRS_INTERNAL-1];
    wire sym_product_t Product_Centre [0:SAMPLES_PER_BRANCH-1];
    wire out_valid;

    polyphase_multiplier dut (
        .in_valid(in_valid),
        .Preadd_02(Preadd_02), .Preadd_1(Preadd_1),
        .Preadd_3(Preadd_3), .Centre_Sample(Centre_Sample),
        .Product_02(Product_02), .Product_1(Product_1),
        .Product_3(Product_3), .Product_Centre(Product_Centre),
        .out_valid(out_valid)
    );

    // Independent signed reference coefficients. Do not import the DUT's
    // generated coefficient package. Phase 2 is redundant by symmetry.
    coeff_t h0 [0:BRANCH_TAPS-1];
    coeff_t h1 [0:BRANCH_TAPS-1];
    coeff_t h3 [0:BRANCH_TAPS-1];

    int data_checks = 0, valid_checks = 0, vectors = 0, errors = 0;
    typedef enum {STIM_ZERO, STIM_MIN, STIM_MAX,
                  STIM_POS_ONE, STIM_NEG_ONE, STIM_RANDOM} stimulus_t;

    task automatic check_file(input string path);
        int fd;
        fd = $fopen(path, "r");
        if (fd == 0) $fatal(1, "Cannot open reference file: %s", path);
        $fclose(fd);
    endtask

    task automatic load_reference;
        check_file("../Coefficients/phase_0.hex");
        check_file("../Coefficients/phase_1.hex");
        check_file("../Coefficients/phase_3.hex");

        // Read the original MATLAB-exported bit patterns at simulation time.
        $readmemh("../Coefficients/phase_0.hex", h0);
        $readmemh("../Coefficients/phase_1.hex", h1);
        $readmemh("../Coefficients/phase_3.hex", h3);

        // Missing or unknown coefficients must never silently pass.
        foreach (h0[i])
            if ($isunknown(h0[i]) || $isunknown(h1[i]) || $isunknown(h3[i]))
                $fatal(1, "Missing or unknown reference coefficient at tap %0d", i);
    endtask

    // Use actual reachable pre-adder codes (-256 through +254) and
    // centre ADC codes (-128 through +127). No class randomization.
    function automatic int sample_code(input stimulus_t stimulus,
                                        input int lo, input int hi);
        case (stimulus)
            STIM_ZERO:    return 0;
            STIM_MIN:     return lo;
            STIM_MAX:     return hi;
            STIM_POS_ONE: return 1;
            STIM_NEG_ONE: return -1;
            STIM_RANDOM:  return lo + int'($urandom_range(hi-lo, 0));
            default:      return 0;
        endcase
    endfunction

    task automatic drive(input stimulus_t stimulus, input bit valid);
        // Each pseudorandom call produces a separately drawn input value.
        foreach (Preadd_02[j,i])
            Preadd_02[j][i] = preadd_t'(sample_code(stimulus, PREADD_MIN, PREADD_MAX));
        foreach (Preadd_1[j,i])
            Preadd_1[j][i] = preadd_t'(sample_code(stimulus, PREADD_MIN, PREADD_MAX));
        foreach (Preadd_3[j,i])
            Preadd_3[j][i] = preadd_t'(sample_code(stimulus, PREADD_MIN, PREADD_MAX));
        foreach (Centre_Sample[j])
            Centre_Sample[j] = adc_sample_t'(sample_code(stimulus, ADC_MIN, ADC_MAX));
        in_valid = valid;
    endtask

    // Compare in signed 64-bit arithmetic, without narrowing the reference
    // to the DUT width. Case inequality also rejects unexpected X/Z bits.
    task automatic check_product(input string group_name, input int j,
                                 input int i, input sym_product_t actual,
                                 input longint expected);
        data_checks++;
        if ($isunknown(actual) || longint'(actual) !== expected) begin
            errors++;
            if (errors <= 20)
                $error("%s lane=%0d tap=%0d expected=%0d actual=%0d",
                       group_name, j, i, expected, actual);
        end
    endtask

    task automatic apply_and_check(input stimulus_t stimulus, input bit valid);
        drive(stimulus, valid);
        #1ns; // Allow combinational settling; no clock edge is supplied.

        valid_checks++;
        if (out_valid !== valid) begin
            errors++;
            if (errors <= 20) $error("out_valid mismatch");
        end

        // Products on invalid input vectors are intentionally ignored.
        if (valid) begin
            vectors++;
            foreach (Product_02[j,i])
                check_product("Phase02", j, i, Product_02[j][i],
                              longint'(Preadd_02[j][i]) * longint'(h0[i]));
            foreach (Product_1[j,i])
                check_product("Phase1", j, i, Product_1[j][i],
                              longint'(Preadd_1[j][i]) * longint'(h1[i]));
            foreach (Product_3[j,i])
                check_product("Phase3", j, i, Product_3[j][i],
                              longint'(Preadd_3[j][i]) * longint'(h3[i]));
            foreach (Product_Centre[j])
                check_product("Centre", j, PAIRS_INTERNAL, Product_Centre[j],
                              longint'(Centre_Sample[j]) *
                              longint'(h1[PAIRS_INTERNAL]));
        end
    endtask

    initial begin
        // This verification targets our established numerical and FIR topology.
        if (DECIM_FACTOR != 4 || FIR_TAPS != 243 || BRANCH_TAPS != 61 ||
            ADC_WL != 8 || COEFF_WL != 16 || PREADD_WL != 9 ||
            SYM_PRODUCT_WL != 25 || INPUT_SAMPLES_PER_CYCLE % DECIM_FACTOR != 0)
            $fatal(1, "Unsupported multiplier configuration");

        load_reference();

        // Directed tests: zero, signed boundaries and coefficient identity.
        apply_and_check(STIM_ZERO,    1'b1);
        apply_and_check(STIM_MIN,     1'b1);
        apply_and_check(STIM_MAX,     1'b1);
        apply_and_check(STIM_POS_ONE, 1'b1);
        apply_and_check(STIM_NEG_ONE, 1'b1);
        apply_and_check(STIM_RANDOM,  1'b0); // Valid propagation only.

        // Independently vary all lanes and tap positions using one seed.
        repeat (4) apply_and_check(STIM_RANDOM, 1'b1);

        if (vectors != EXPECTED_VALID_VECTORS ||
            data_checks != EXPECTED_VALID_VECTORS * CHECKS_PER_VECTOR ||
            valid_checks != EXPECTED_VALID_CHECKS)
            $fatal(1, "Unexpected verification workload");

        $display("Valid input vectors:        %0d", vectors);
        $display("Product comparisons:        %0d", data_checks);
        $display("Output-valid comparisons:   %0d", valid_checks);
        $display("Total functional comparisons: %0d", data_checks+valid_checks);
        $display("Verification errors:         %0d", errors);
        if (errors != 0) $fatal(1, "MULTIPLIER_TEST: FAIL");
        $display("MULTIPLIER_TEST: PASS");
        $finish;
    end
endmodule
