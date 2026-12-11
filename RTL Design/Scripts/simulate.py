"""Compile and simulate the polyphase decimator RTL."""

import argparse
import shutil
import subprocess
import sys

from pathlib import Path


# =============================================
# PROJECT PATHS
# =============================================

SCRIPTS = Path(__file__).resolve().parent
ROOT = SCRIPTS.parent
BUILD = ROOT / "build"
COMPILE_SCRIPT = SCRIPTS / "compile.py"


# =============================================
# REGISTERED TESTBENCHES
# =============================================

TESTBENCHES = {
    "commutator": {
        "module": "work.TB_Polyphase_Commutator",
        "marker": "COMMUTATOR_TEST"
    },

    "delayline": {
        "module": "work.TB_Polyphase_Delay_Line",
        "marker": "DELAY_LINE_TEST"
    },

    "inputstage": {
        "module": "work.TB_Polyphase_Input_Stage",
        "marker": "INPUT_STAGE_TEST"
    }
}


# =============================================
# SIMULATE ONE TESTBENCH
# =============================================

def run_simulation(test_name, seed):

    test = TESTBENCHES[test_name]

    print(f"\nRunning test: {test_name}")
    print(f"Random seed: {seed}", flush=True)

    # Construct the Questa simulation command.

    command = [
        "vsim",
        "-c",
        "-onfinish", "exit",
        "-sv_seed", str(seed),
        test["module"],
        "-do", "run -all; quit -f"
    ]

    print(
        "Executing:",
        subprocess.list2cmdline(command),
        flush=True
    )

    # Execute Questa and capture the transcript.

    result = subprocess.run(
        command,
        cwd=BUILD,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        errors="replace",
        timeout=60
    )

    # Display the simulation transcript.

    print(result.stdout)

    # Save the transcript for subsequent analysis
    # and reproducibility.

    log_file = BUILD / f"{test_name}_seed_{seed}.log"

    log_file.write_text(
        result.stdout,
        encoding="utf-8"
    )

    print(f"Simulation log: {log_file}")

    # Verify the simulator return code and
    # the self-checking testbench result.

    passed = (
        result.returncode == 0
        and f'{test["marker"]}: PASS' in result.stdout
        and f'{test["marker"]}: FAIL' not in result.stdout
    )

    if passed:
        print(f"{test_name.upper()} SIMULATION: PASS")

    else:
        print(f"{test_name.upper()} SIMULATION: FAIL")

    return passed


# =============================================
# MAIN REGRESSION WORKFLOW
# =============================================

def main():

    # Configure command-line arguments.

    parser = argparse.ArgumentParser(
        description="Polyphase decimator RTL verification"
    )

    parser.add_argument(
        "--test",
        choices=[*TESTBENCHES, "all"],
        default="all",
        help="Select the testbench to execute"
    )

    parser.add_argument(
        "--seed",
        type=int,
        default=1,
        help="SystemVerilog randomization seed"
    )

    args = parser.parse_args()

    # Confirm that Questa is available.

    if shutil.which("vsim") is None:

        raise FileNotFoundError(
            "Questa executable not found: vsim"
        )

    # Compile all RTL and testbench sources.
    # Stop if compilation fails.

    subprocess.run(
        [sys.executable, str(COMPILE_SCRIPT)],
        cwd=ROOT,
        check=True
    )

    # Select the required testbenches.

    if args.test == "all":
        selected_tests = list(TESTBENCHES)

    else:
        selected_tests = [args.test]

    # Execute each selected testbench.

    results = {}

    for test_name in selected_tests:

        results[test_name] = run_simulation(
            test_name,
            args.seed
        )

    # =========================================
    # REGRESSION SUMMARY
    # =========================================

    print("\n====================================")
    print("REGRESSION SUMMARY")
    print("====================================")

    for test_name, passed in results.items():

        status = "PASS" if passed else "FAIL"

        print(f"{test_name:15s}: {status}")

    print(f"Tests executed : {len(results)}")
    print(f"Tests passed   : {sum(results.values())}")
    print(f"Tests failed   : {len(results) - sum(results.values())}")

    print("====================================")

    if all(results.values()):

        print("REGRESSION: PASS")
        return 0

    print("REGRESSION: FAIL")
    return 1


# =============================================
# SCRIPT ENTRY POINT
# =============================================

if __name__ == "__main__":

    try:
        sys.exit(main())

    except (
        FileNotFoundError,
        subprocess.CalledProcessError,
        subprocess.TimeoutExpired
    ) as error:

        print(f"Verification automation failed: {error}")

        sys.exit(1)
