"""Run standalone fixtures, plus image-dependent fixtures when research inputs are supplied."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

TESTS = Path(__file__).resolve().parent
ROOT = TESTS.parents[1]
FRAME = {"alpha5_frames", "bot_names", "bot_respawn", "bot_weapon_preferences", "conquest_goals", "doorways", "gameplay_frames", "operations_spawn",
         "respawn_observer", "runtime_log_sampling", "vehicle_claims", "vehicle_side_routes",
         "mortar_dispersion", "tactical_grenades", "field_repair", "combat_observer"}
NO_INPUT = {"alpha5_frames", "core_scheduling", "defender_relief_load", "player_priority", "repair_scenarios", "vehicle_routes",
            "stage2a", "test5", "solo_performance"}
STANDALONE_ENGINE = {"respawn_engine", "combat_engine", "elite_player_engine"}
PE_ONLY = STANDALONE_ENGINE | {"conquest_score"}


def main(image=None, offline_pe=None):
    tests = sorted(TESTS.glob("*.c"))
    if image is None:
        print(f"No research images supplied. Running {len(NO_INPUT)} standalone fixtures. "
              f"{len(tests) - len(NO_INPUT)} require BF1_TEST_RVA and BF1_TEST_OFFLINE_PE.", flush=True)
        tests = [TESTS / (name + ".c") for name in sorted(NO_INPUT)]
    with tempfile.TemporaryDirectory(prefix="bf1-native-") as directory:
        for src in tests:
            exe = Path(directory) / (src.stem + ".exe")
            asm = [] if src.stem in STANDALONE_ENGINE else ["proxy/repair.S"]
            if src.stem in FRAME:
                asm.append("proxy/tests/gameplay_frame.S")
            subprocess.run(["gcc", "-O2", "-Iproxy", src, *asm, "-o", exe], cwd=ROOT, check=True)
            args = [image, offline_pe] if src.stem in {"combat_observer", "doorways"} else (
                [] if src.stem in NO_INPUT else [offline_pe if src.stem in PE_ONLY else image])
            print(src.stem, flush=True)
            subprocess.run([exe, *args], cwd=ROOT, check=True)
    print(f"{len(tests)}/{len(tests)} native fixtures passed")


if __name__ == "__main__":
    inputs = sys.argv[1:] or [os.environ[k] for k in ("BF1_TEST_RVA", "BF1_TEST_OFFLINE_PE") if k in os.environ]
    if len(inputs) not in (0, 2):
        sys.exit("usage: py -3 proxy/tests/run_native.py [STOCK_MOD_RVA_IMAGE OFFLINE_RUNTIME_PE]")
    main(*(Path(arg).resolve(strict=True) for arg in inputs))
