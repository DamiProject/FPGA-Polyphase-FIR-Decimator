// Generated from MATLAB HEX exports. Do not edit manually.
package dsp_coefficients_pkg;
    import dsp_decimator_pkg::coeff_t;
    import dsp_decimator_pkg::BRANCH_TAPS;

    localparam coeff_t COEFF_02 [0:BRANCH_TAPS-1] = '{
        16'sh0002, 16'shFFFD, 16'sh0004, 16'shFFFA, 16'sh0007, 16'shFFF8, 16'sh0009, 16'shFFF8,
        16'sh0006, 16'shFFFE, 16'shFFFC, 16'sh000D, 16'shFFE8, 16'sh0026, 16'shFFC9, 16'sh004A,
        16'shFFA1, 16'sh0074, 16'shFF77, 16'sh009C, 16'shFF55, 16'sh00B5, 16'shFF4B, 16'sh00AA,
        16'shFF71, 16'sh005D, 16'shFFF7, 16'shFF7A, 16'sh0194, 16'shFBC3, 16'sh1B6B, 16'sh0AD8,
        16'shFAD1, 16'sh037F, 16'shFD66, 16'sh0200, 16'shFE75, 16'sh012C, 16'shFF23, 16'sh009C,
        16'shFF9B, 16'sh0038, 16'shFFEB, 16'shFFFA, 16'sh0019, 16'shFFDA, 16'sh002D, 16'shFFD0,
        16'sh002F, 16'shFFD5, 16'sh0026, 16'shFFE0, 16'sh001A, 16'shFFEC, 16'sh000E, 16'shFFF6,
        16'sh0006, 16'shFFFD, 16'sh0001, 16'sh0000, 16'sh0000
    };

    localparam coeff_t COEFF_1 [0:BRANCH_TAPS/2-1] = '{
        16'sh0001, 16'shFFFE, 16'sh0004, 16'shFFFA, 16'sh0009, 16'shFFF4, 16'sh000F, 16'shFFEE,
        16'sh0015, 16'shFFEA, 16'sh0016, 16'shFFED, 16'sh000D, 16'shFFFC, 16'shFFF7, 16'sh001C,
        16'shFFCE, 16'sh004E, 16'shFF92, 16'sh0092, 16'shFF46, 16'sh00E4, 16'shFEF1, 16'sh013A,
        16'shFE9D, 16'sh0189, 16'shFE55, 16'sh01C6, 16'shFE25, 16'sh01E7
    };

    localparam coeff_t COEFF_3 [0:BRANCH_TAPS/2-1] = '{
        16'shFFFE, 16'sh0002, 16'shFFFD, 16'sh0002, 16'shFFFF, 16'shFFFF, 16'sh0005, 16'shFFF6,
        16'sh0011, 16'shFFE7, 16'sh0023, 16'shFFD2, 16'sh003A, 16'shFFBB, 16'sh0050, 16'shFFA7,
        16'sh005E, 16'shFFA2, 16'sh0057, 16'shFFB8, 16'sh002E, 16'shFFF8, 16'shFFD2, 16'sh0079,
        16'shFF22, 16'sh016A, 16'shFDC7, 16'sh0391, 16'shF985, 16'sh1444
    };

    localparam coeff_t COEFF_CENTRE = 16'sh1E14;

endpackage : dsp_coefficients_pkg
