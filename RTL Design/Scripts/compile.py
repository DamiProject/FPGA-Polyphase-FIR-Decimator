"""Compile the decimator packages, RTL and testbenches using Questa."""

import shutil
import subprocess
from pathlib import Path

# Resolve paths from the script, independent of the terminal directory.
SCRIPTS = Path(__file__).resolve().parent
ROOT = SCRIPTS.parent
BUILD = ROOT / "build"
DESIGN_FILELIST = SCRIPTS / "Design.f"
TESTBENCH_FILELIST = SCRIPTS / "Testbench.f"


def run_command(*args):
    """Execute a Questa command and stop if it returns an error."""
    print("\nExecuting:", subprocess.list2cmdline(args), flush=True)
    subprocess.run(args, cwd=BUILD, check=True)


def validate_filelist(filelist):
    """Check the ordered source paths, relative to the simulator build directory."""
    if not filelist.is_file():
        raise FileNotFoundError(f"Questa filelist not found: {filelist}")

    sources = [
        line.strip()
        for line in filelist.read_text(encoding="utf-8").splitlines()
        if line.strip()
    ]
    if not sources:
        raise ValueError(f"Questa filelist is empty: {filelist}")

    for source in sources:
        source_path = (BUILD / source).resolve()
        if not source_path.is_file():
            raise FileNotFoundError(f"SystemVerilog source not found: {source_path}")


def main():
    for tool in ("vlib", "vlog"):
        if shutil.which(tool) is None:
            raise FileNotFoundError(f"Questa executable not found: {tool}")

    validate_filelist(DESIGN_FILELIST)
    validate_filelist(TESTBENCH_FILELIST)

    BUILD.mkdir(exist_ok=True)
    if not (BUILD / "work").is_dir():
        run_command("vlib", "work")

    # Questa resolves the -f source paths from BUILD (the command's cwd).
    run_command(
        "vlog", "-sv", "-work", "work",
        "-f", str(DESIGN_FILELIST),
        "-f", str(TESTBENCH_FILELIST),
    )
    print("\nSystemVerilog package & RTL compilation: PASS")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"\nSystemVerilog package compilation: FAIL\n{error}")
        raise SystemExit(1) from None
