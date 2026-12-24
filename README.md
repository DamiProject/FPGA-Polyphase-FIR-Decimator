# FPGA-Polyphase-FIR-Decimator

**Status: Under Active Development**

---

## Author

**Damilola Awotunde**

MEng, Communications & Signal Processing - Western University | [LinkedIn](https://www.linkedin.com/in/damilola-awotunde) 

---

## Overview 

This repository contains the digital design development of the **Type-I Polyphase FIR Decimator** present in the high-speed mixed-signal pipeline shown in Figure 1. Prior to RTL implementation, system-level analysis was done in MATLAB to establish a golden reference model and determine the fixed-point bit widths:

1. **Input Signal (x):** Q8.0 `(8-bit signed output from the ADC Encoder)`

2. **Filter Coefficients (h):** Q1.15

3. **Product (x.h):** Q9.15 (widens to Q10.15 in RTL after the symmetry-based pre-adder)

4. **Accumulator (Product):** Q11.15 `(includes 1 guard/headroom bit to prevent overflow)`

**Note:** All Q-formats follow signed two's-complement notation where the integer bit count includes the sign bit (e.g., `Q1.15` represents a 16-bit signed word with 1 sign bit and 15 fractional bits). 

The MATLAB golden reference and mixed-signal system analysis can be found in the  [System-Integration-ADC-Polyphase-Decimation-Filter](https://github.com/DamiProject/System-Integration-ADC-Polyphase-Decimation-Filter) repository.

<p align="center">
<img width="622" height="271" alt="ADC" src="https://github.com/user-attachments/assets/60790275-6ecc-45c1-9c09-52f8eb0f79c0" /><br><strong>Figure 1: Complete Mixed-Signal Chain Including The Polyphase FIR Decimator.</strong></p>


The implementation follows a complete FPGA design flow, taking the RTL design through synthesis, place-and-route, static timing analysis (STA), and bitstream generation.

## RTL Design and Verification (SystemVerilog)

The role of this decimator is to convert the high-speed mixed-signal pipeline into a multirate pipeline by downsampling the **10 GS/s ADC output** to **2.5 GS/s**, effectively reducing the mixed-signal pipeline's sampling rate. To meet this high-speed throughput and polyphase requirement, the RTL design architecture combines polyphase decomposition with super-sample rate (SSR) parallel processing to process multiple input samples per clock cycle. RTL verification uses a self-checking testbench paradigm to achieve functional verification across every module comprising the decimator and ensure exact bit-true matching against the MATLAB golden reference model. Figure 2 shows the RTL design datapath of the polyphase decimator.

### RTL Design Architecture Parameters

1. **FPGA Clock Frequency:** 156.25 MHz (To be confirmed during synthesis and STA)

2. **Initiation Interval:** 1 clock cycle

3. **Input Samples Per Clock Cycle:** 64 samples

4. **Output Samples Per Clock Cycle:** 16 samples

5. **Decimation Factor:** 4

6. **Decimation Phase:** 3

7. **Filter Coefficient Taps:** 243

8. **FIR Type:** Type-I odd, symmetric


<p align="center">
<img width="456" height="819" alt="RTL_Design_Architecture" src="https://github.com/user-attachments/assets/184e3fa8-aba4-4603-bc7c-d4b636d2bb09" /><br><strong>Figure 2: Complete Polyphase FIR Decimator RTL Datapath.</strong></p>


The subsequent sections detail each sub-module of the decimator architecture.

### Input-Stage Hierarchical Design and Verification 

To ensure the input signal reaching the Multiply-Accumulate (MAC) Unit is as intended, a hierarchical design approach is utilized where the top-level module instantiates the commutator, parallel delay-line, and pre-adder modules. Similarly, a top-level module testbench is used to drive stimulus into the instantiated modules for integration testing.

- **Commutator Module:** A counter-clockwise commutator implements the decimator's polyphase decomposition, partitioning the incoming sample stream across polyphase branches while preserving the **flip-and-slide** indexing required for discrete convolution. With a decimation phase of **3**, polyphase branch 0 starts with sample `x[3]` (routing subsequent samples counter-clockwise to branches 3, 2, and 1). To verify functional behaviour, a standalone or top-level self-checking testbench drives the commutator through directed-random testing and ensures the sample indices and decimation phase in each polyphase branch match those in the golden reference model.

- **Parallel Delay-Line Module:** This module stores, maintains, and distributes the polyphase input samples to the MAC unit using shift registers to capture historical samples from previous clock cycles, combining them with incoming parallel samples on the current clock cycle to make every filter tap window available simultaneously. To verify functional behaviour, a standalone or top-level self-checking testbench drives the delay line through directed-random testing and ensures the output sample indices across each polyphase branch match the golden reference model. Additionally, verification confirms that historical samples are only registered when the valid signal is asserted, synchronous reset takes priority over sample shifting, and data forwarded to the MAC unit is qualified by the valid signal.

- **Pre-Adder Module:** This module optimizes the downstream multiplier to a 49.79% reduction by exploiting the linear-phase symmetry relationship of the Type-I odd-length FIR filter by summing symmetric sample pairs before multiplication. The zero-padded position used for uniform `4 × 61` branch sizing in the parallel delay line is excluded here, preventing unnecessary hardware. Note that adding two `Q8.0` samples in the pre-adder introduces 1 bit of growth (`Q9.0`), which widens the subsequent multiplier output from the MATLAB reference `Q9.15` to `Q10.15` in RTL. To verify functional behaviour, a standalone or top-level self-checking testbench drives this module through directed-random testing to ensure only symmetric sample pairs are summed and no overflow occurs.

### Multiply-Accumulate (MAC) Unit Hierarchical Design and Verification

- **Parallel Multiplier Module:** With the multipliers reduced, the decimator uses a direct-form FIR architecture to perform convolution of the pre-added input samples and the polyphase filter coefficients, producing **`16 × 122` (`Q10.15`) products per cycle**. To verify functional behaviour, a standalone or top-level self-checking testbench drives this module through directed and constrained-random testing, comparing the RTL products against independently computed 64-bit signed reference products using the original MATLAB-exported filter coefficients. This ensures correct coefficient selection, signed multiplication, numerical accuracy, and valid-signal propagation.

- **Pipelined Accumulator Module:** This module utilizes 16 independent balanced binary adder trees (7 levels each) to sum the **`16 × 122` (`Q10.15`) products per cycle**. To reduce combinational propagation delay, the accumulator is pipelined across 4 register stages: the first 3 stages handle levels 1–6 (2 levels per register), and the 4th stage completes the final addition and applies saturation to produce the decimated `Q11.15` output. To verify functional behaviour, a standalone or top-level self-checking testbench uses directed and constrained-random testing to compare the RTL accumulator outputs against independent 64-bit signed reference sums, ensuring correct accumulation, sufficient intermediate bit-width growth from 25 to 32 bits, final output saturation to 26 bits, and correct pipeline latency and valid-signal propagation.
