#!/usr/bin/env python3
"""One-command master build for any cursor skin: Windows pack + macOS App + 15-grid verification sheet."""
import os, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
skin_id = sys.argv[1] if len(sys.argv) > 1 else "fang-black-cat"

for script in ["verify_sheet.py", "build_pack.py", "build_mac_app.py"]:
    print(f"\n==> Running tools/{script} {skin_id}")
    subprocess.run([sys.executable, os.path.join(ROOT, "tools", script), skin_id], check=True)

print(f"\nAll artifacts built cleanly for skin '{skin_id}'!")
