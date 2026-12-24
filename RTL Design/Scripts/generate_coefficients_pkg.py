"""Generate fixed SystemVerilog FIR coefficients from MATLAB HEX exports."""

import csv
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
COEFFICIENTS = ROOT / "Coefficients"
OUTPUT = ROOT / "Packages" / "dsp_coefficients_pkg.sv"

# This generator targets the established 243-tap, M=4, Q1.15 topology.
NUM_PHASES = 4
BRANCH_TAPS = 61
FIR_TAPS = 243
COEFF_WL = 16
COEFF_FWL = 15


def read_phase(phase):
    """Read exactly 61 four-digit hexadecimal coefficient words."""
    path = COEFFICIENTS / f"phase_{phase}.hex"
    words = path.read_text(encoding="utf-8-sig").splitlines()
    if len(words) != BRANCH_TAPS:
        raise ValueError(f"{path.name}: expected {BRANCH_TAPS} entries")

    if any(re.fullmatch(r"[0-9A-Fa-f]{4}", word) is None for word in words):
        raise ValueError(f"{path.name}: invalid 16-bit HEX word")

    # Keep the original two's-complement bit patterns as unsigned codes.
    return [int(word, 16) for word in words]


def signed_code(word):
    """Interpret a 16-bit HEX word as a signed two's-complement integer."""
    return word - (1 << COEFF_WL) if word >= (1 << (COEFF_WL - 1)) else word


def validate_phases(phases):
    """Validate symmetry, phase ordering and the rectangular padding slot."""
    h0, h1, h2, h3 = phases

    if h0 != h2[::-1]:
        raise ValueError("Phase 0 / Phase 2 symmetry mismatch")
    if h1 != h1[::-1]:
        raise ValueError("Phase 1 symmetry mismatch")
    if h3[:-1] != h3[:-1][::-1]:
        raise ValueError("Phase 3 symmetry mismatch")
    if h3[-1] != 0:
        raise ValueError("Phase 3 padding must be zero")


def validate_csv(phases):
    """When available, independently cross-check the MATLAB CSV export."""
    path = COEFFICIENTS / "coefficients.csv"
    if not path.is_file():
        return "CSV unavailable; HEX validation only"

    seen = set()
    with path.open(encoding="utf-8-sig", newline="") as source:
        for row in csv.DictReader(source):
            phase, tap = int(row["Phase"]), int(row["Tap"])
            key = (phase, tap)
            if not (0 <= phase < NUM_PHASES and 0 <= tap < BRANCH_TAPS):
                raise ValueError(f"CSV index out of range: {key}")
            if key in seen:
                raise ValueError(f"Duplicate CSV entry: {key}")

            word = phases[phase][tap]
            code = signed_code(word)
            index = NUM_PHASES * tap + phase
            padding = int(index >= FIR_TAPS)

            if (
                int(row["PrototypeIndex"]) != index
                or int(row["IsPadding"]) != padding
                or int(row["SignedCode"]) != code
                or row["HexWord"].upper() != f"{word:04X}"
                or not abs(float(row["RealCoefficient"]) -
                           code / (1 << COEFF_FWL)) <= 1e-15
            ):
                raise ValueError(f"CSV mismatch at phase {phase}, tap {tap}")
            seen.add(key)

    if len(seen) != NUM_PHASES * BRANCH_TAPS:
        raise ValueError("CSV coefficient records are incomplete")
    return f"CSV cross-check: {len(seen)} records matched"


def sv_literal(word):
    """Preserve the exact bits in a signed 16-bit SystemVerilog literal."""
    return f"{COEFF_WL}'sh{word:04X}"


def sv_array(name, dimension, words):
    """Format a constant array using an unpacked-array assignment pattern."""
    lines = []
    for start in range(0, len(words), 8):
        line = ", ".join(sv_literal(word) for word in words[start:start + 8])
        lines.append("        " + line)
    entries = ",\n".join(lines)
    return f"    localparam coeff_t {name} [0:{dimension}-1] = '{{\n{entries}\n    }};"


def generate_package(phases):
    """Retain one coefficient per symmetric pair plus the centre coefficient."""
    h0, h1, _, h3 = phases
    half = BRANCH_TAPS // 2

    # Keep actual zero-valued coefficients; omit only redundant pairs/padding.
    declarations = [
        sv_array("COEFF_02", "BRANCH_TAPS", h0),
        sv_array("COEFF_1", "BRANCH_TAPS/2", h1[:half]),
        sv_array("COEFF_3", "BRANCH_TAPS/2", h3[:half]),
        f"    localparam coeff_t COEFF_CENTRE = {sv_literal(h1[half])};",
    ]
    return (
        "// Generated from MATLAB HEX exports. Do not edit manually.\n"
        "package dsp_coefficients_pkg;\n"
        "    import dsp_decimator_pkg::coeff_t;\n"
        "    import dsp_decimator_pkg::BRANCH_TAPS;\n\n"
        + "\n\n".join(declarations)
        + "\n\nendpackage : dsp_coefficients_pkg\n"
    )


def main():
    phases = [read_phase(phase) for phase in range(NUM_PHASES)]
    validate_phases(phases)
    csv_result = validate_csv(phases)

    # Write the package only after all coefficient checks pass.
    OUTPUT.write_text(generate_package(phases), encoding="utf-8")
    print(csv_result)
    print("Coefficient package generation: PASS (122 retained positions)")
    print(f"Output: {OUTPUT.name}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError) as error:
        raise SystemExit(f"Coefficient package generation: FAIL\n{error}") from None
