"""Compile the decimator packages, RTL and testbenches using Questa."""

import shutil
import subprocess
from pathlib import Path

# Resolve paths relative to this script, not the terminal's current directory.
ROOT = Path(__file__).resolve().parent.parent

# Source directories
PACKAGES = ROOT / "Packages"
STANDALONE = ROOT / "Input" / "Standalone"
INTEGRATED = ROOT / "Input" / "Integrated"

# SystemVerilog packages
PACKAGE = PACKAGES / "dsp_decimator_pkg.sv"
ARCHITECTURE_PACKAGE = PACKAGES / "dsp_architecture_pkg.sv"

# Standalone RTL
COMMUTATOR = STANDALONE / "Polyphase_Commutator.sv"
DELAYLINE = STANDALONE / "Polyphase_Delay_Line.sv"

# Integrated RTL
INPUT_STAGE = INTEGRATED / "Polyphase_Input_Stage.sv"

# Standalone testbenches
TESTBENCH = STANDALONE / "TB_Polyphase_Commutator.sv"
DELAYLINE_TESTBENCH = STANDALONE / "TB_Polyphase_Delay_Line.sv"

# Integrated testbench
INPUT_STAGE_TESTBENCH = INTEGRATED / "TB_Polyphase_Input_Stage.sv"

# Generated compilation and simulation files
BUILD = ROOT / "build"



def run_command(*args):
    """Execute a Questa command and stop if it returns an error."""
    print("\nExecuting:", subprocess.list2cmdline(args), flush=True)
    subprocess.run(args, cwd=BUILD, check=True)


def main():
    # Verify that the tools and the generated package are available.
    for tool in ("vlib", "vlog"):
        if shutil.which(tool) is None:
            raise FileNotFoundError(f"Questa executable not found: {tool}")

    sources = (
        PACKAGE,
        ARCHITECTURE_PACKAGE,
        COMMUTATOR,
        DELAYLINE,
        INPUT_STAGE,
        TESTBENCH,
        DELAYLINE_TESTBENCH,
        INPUT_STAGE_TESTBENCH,
    )
    for source in sources:
        if not source.is_file():
            raise FileNotFoundError(f"SystemVerilog source not found: {source}")

    # Keep compiler-generated files separate from source files.
    BUILD.mkdir(exist_ok=True)

    # Create the Questa work library on the first run.
    if not (BUILD / "work").is_dir():
        run_command("vlib", "work")

    # Compile packages before dependent modules and testbenches.
    run_command("vlog", "-sv", "-work", "work", *(str(source) for source in sources))

    # Reached only if both commands succeeded.
    print("\nSystemVerilog package & RTL compilation: PASS")


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.CalledProcessError) as error:
        print(f"\nSystemVerilog package compilation: FAIL\n{error}")
        raise SystemExit(1) from None
