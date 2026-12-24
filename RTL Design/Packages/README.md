# SystemVerilog Parameter Packages

This directory contains the SystemVerilog packages that centralize compile-time parameters and type definitions across the decimator design and testbenches:

- **dsp_decimator_pkg.sv:** Stores parameters derived from the MATLAB golden reference model, including fixed-point Q-format bit widths (input, coefficient, product, and accumulator widths), and decimation factor.
- **dsp_architecture_pkg.sv:** Stores FPGA architectural parameters driven by throughput and timing requirements, including the number of parallel samples processed per clock cycle (super-sample rate factor) and datapath structural dimensions.
- **dsp_coefficients_pkg.sv:** Contains MATLAB-derived filter coefficient constants.
