# RTL Compilation and Verification Automation Scripts

This directory contains Python automation scripts for compiling and simulating the SystemVerilog packages, RTL design modules, and self-checking testbenches using Questa:

- **`compile.py`:** Validates tool availability (`vlib`, `vlog`), initializes an isolated `build/work` library, and compiles the SystemVerilog packages (`dsp_decimator_pkg.sv`, `dsp_architecture_pkg.sv`), standalone/integrated RTL modules, and testbenches in dependency order.
- **`simulate.py`:** Automates command-line (`vsim -c`) regression testing across individual or all registered testbenches (`commutator`, `delayline`, `inputstage`) with configurable randomization seeds (`--seed`), saving per-run simulation logs and verifying pass/fail status markers.
