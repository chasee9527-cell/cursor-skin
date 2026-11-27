#!/usr/bin/env python3
"""Validate and build selected Windows packs and the unified macOS application."""
import argparse
import subprocess
import sys
from tool_utils import ROOT

def main():
    parser = argparse.ArgumentParser()
    group = parser.add_mutually_exclusive_group()
    group.add_argument("skin_id", nargs="?")
    group.add_argument("--all", action="store_true")
    parser.add_argument("--skip-mac", action="store_true")
    args = parser.parse_args()
    selected = args.skin_id or "--all"
    for script in ("validate_skin.py", "verify_sheet.py", "build_pack.py"):
        print(f"==> tools/{script} {selected}", flush=True)
        subprocess.run([sys.executable, str(ROOT / "tools" / script), selected], check=True)
    if not args.skip_mac:
        print("==> tools/build_mac_app.py", flush=True)
        subprocess.run([sys.executable, str(ROOT / "tools" / "build_mac_app.py")], check=True)
    print("Build complete.")

if __name__ == "__main__":
    main()
