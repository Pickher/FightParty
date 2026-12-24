"""Rebuild the Protoss recruit portraits from game models."""
import argparse
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
# Blender runs -P files without adding their directory to the Python import path.
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))
from protoss_finishes import MODEL_UNITS

OUT = HERE.parents[2] / "assets/ui/recruits"
UNITS = tuple(sorted(MODEL_UNITS))


def export(unit, output=OUT):
    """Rebuild one portrait from its current authoritative source."""
    rebuild([unit], output)


def rebuild(units, output=OUT):
    for unit in units:
        if unit not in UNITS:
            raise ValueError(f"Unknown Protoss portrait: {unit}")

    output = Path(output).resolve()
    if "bpy" not in sys.modules:
        subprocess.run(
            ["blender", "-b", "-t", "3", "--python-exit-code", "1", "-P",
             str(Path(__file__).resolve()), "--", "--output", str(output), *units],
            check=True,
        )
        return
    sys.path.insert(0, str(HERE.parent))
    from render_recruit_models import render_many

    render_many(units, output)


if __name__ == "__main__":
    if "bpy" in sys.modules:
        selection = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    else:
        selection = sys.argv[1:]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("units", nargs="*", help="Unit IDs (default: all Protoss units)")
    parser.add_argument("--output", type=Path, default=OUT, help="Directory for the 256 px PNGs")
    args = parser.parse_args(selection)
    rebuild(args.units or UNITS, args.output)
