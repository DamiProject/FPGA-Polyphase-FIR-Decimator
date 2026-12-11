# FPGA-Polyphase-FIR-Decimator

**Status: Under Active Development**

---

## Author

**Damilola Awotunde**

MEng, Communications & Signal Processing - Western University | [LinkedIn](https://www.linkedin.com/in/damilola-awotunde) 

---

## Overview 

This repository contains the digital design development of the **Type-I Polyphase FIR Decimator** present in the high-speed mixed-signal pipeline shown in Figure 1. Prior to RTL implementation, system-level analysis was done in MATLAB to establish a golden reference model and determine the fixed-point bit widths:

**1. Input Signal (x):** Q8.0 `(8-bit signed output from the ADC Encoder)`

**2. Filter Coefficients (h):** Q1.15

**3. Product (x.h):** Q9.15

**4. Accumulator (Product):** Q11.15 `(includes 1 guard/headroom bit to prevent overflow)`

**Note:** All Q-formats follow signed two's-complement notation where the integer bit count includes the sign bit (e.g., `Q1.15` represents a 16-bit signed word with 1 sign bit and 15 fractional bits). 

The MATLAB golden reference and mixed-signal system analysis can be found in the  [System-Integration-ADC-Polyphase-Decimation-Filter](https://github.com/DamiProject/System-Integration-ADC-Polyphase-Decimation-Filter) repository.

<p align="center">
<img width="622" height="271" alt="ADC" src="https://github.com/user-attachments/assets/60790275-6ecc-45c1-9c09-52f8eb0f79c0" /><br><strong>Figure 1: Complete Mixed-Signal Chain Including The Polyphase FIR Decimator.</strong></p>

The implementation follows a complete FPGA design flow, taking the RTL design through synthesis, place-and-route, static timing analysis (STA), and bitstream generation.

## RTL Design and Verification (SystemVerilog)

The role of this decimator is to convert the high-speed mixed-signal pipeline a multirate signal processing chain by downsampling the **10 GS/s ADC output** to **2.5 GS/s**. To meet this high-speed throughput and polyphase requirement, the RTL design architecture combines polyphase decomposition with super-sample rate (SSR) parallel processing to process multiple input samples per clock cycle. RTL verification uses a self-checking testbench paradigm to achieve functional verification across every module comprising the decimator and ensure exact bit-true matching against the MATLAB golden reference model.

The subsequent sections detail each sub-module of the decimator architecture.

### Input Signal Hierarchical Design and Verification 

To ensure the input signal reaching the Multiply-Accumulate (MAC) Unit is as intended, a hierarchical design approach is utilized where the top-level module instantiates the commutator and parallel delay-line modules. Similarly, a top-level module testbench is used to drive stimulus into the instantiated modules for integration testing.

- **Commutator Module:** A counter-clockwise commutator is designed to provide the decimator's polyphase architecture and preserve the **flip-and-slide** indexing required for discrete convolution. To perform functional behaviour, a standalone or top-level self-checking testbench drives the commutator and ensures the sample index in each polyphase branch is the same as the one present in the golden reference model polyphase branches through directed-random testing.

- **Parallel Delay-Line Architecture:** This module stores, maintains, and distributes the polyphase input samples to the MAC unit using shift registers to capture historical samples from previous clock cycles, combining them with incoming parallel samples on the current clock cycle to make every filter tap window available simultaneously. To verify functional behavior, a standalone or top-level self-checking testbench drives the delay line through directed-random testing and ensures the output sample indices across each polyphase branch match the golden reference model. Additionally, verification confirms that historical samples are only registered when the valid signal is asserted, synchronous reset takes priority over sample shifting, and data is forwarded to the MAC unit only when the valid signal is active.
