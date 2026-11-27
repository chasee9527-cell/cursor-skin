#!/usr/bin/env python3
"""
Build the standalone, ad-hoc signed macOS manager with all validated skins.
Usage:
  python3 tools/build_mac_app.py
"""
import json, os, shutil, subprocess, sys, tempfile
from tool_utils import ensure_helper, is_macos, list_skin_ids
from validate_skin import validate

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SVG2PNG = os.path.join(ROOT, "tools", "svg2png")


def build_icns(hero_svg, icns_out):
    """Build standard Apple .icns (PNG chunks icp4..ic10) with zero external iconutil quirks."""
    import struct
    tmpdir = tempfile.mkdtemp(dir="/tmp", prefix="cursorskin_icns_")
    try:
        specs = [
            (b"icp4", "16.png", 16),
            (b"icp5", "32.png", 32),
            (b"icp6", "64.png", 64),
            (b"ic07", "128.png", 128),
            (b"ic08", "256.png", 256),
            (b"ic09", "512.png", 512),
            (b"ic10", "1024.png", 1024),
        ]
        jobs = [{"svg": hero_svg, "out": os.path.join(tmpdir, fn), "size": sz} for _, fn, sz in specs]
        jpath = os.path.join(tmpdir, "jobs.json")
        with open(jpath, "w") as tf:
            json.dump(jobs, tf)
        subprocess.run([SVG2PNG, jpath], check=True)

        body = bytearray()
        for ostype, fn, _ in specs:
            with open(os.path.join(tmpdir, fn), "rb") as f:
                png = f.read()
            body.extend(ostype)
            body.extend(struct.pack(">I", 8 + len(png)))
            body.extend(png)

        with open(icns_out, "wb") as out:
            out.write(b"icns")
            out.write(struct.pack(">I", 8 + len(body)))
            out.write(body)
    finally:
        shutil.rmtree(tmpdir, ignore_errors=True)


def build_mac_app():
    if not is_macos():
        raise SystemExit(
            "tools/build_mac_app.py requires macOS (AppKit/CoreSVG). "
            "On Windows/Linux, run `python tools/build_all.py <skin-id>` to build the Windows pack and importable macOS skin folder."
        )
    ids = list_skin_ids()
    if not ids:
        raise RuntimeError("No skins found")
    for skin_id in ids:
        errors = [issue for issue in validate(os.path.join(ROOT, "skins", skin_id), True) if issue["level"] == "error"]
        if errors:
            raise ValueError(f"Invalid skin {skin_id}: {errors}")
    ensure_helper("svg2png")
    skin_dir = os.path.join(ROOT, "skins", "xiao-zhui" if "xiao-zhui" in ids else ids[0])
    app_name = "CursorSkin"
    bundle_id = "com.cursorskin.manager"
    app_dir = os.path.join(ROOT, "dist", "macos", "CursorSkin.app")
    contents = os.path.join(app_dir, "Contents")
    macos_dir = os.path.join(contents, "MacOS")
    res_dir = os.path.join(contents, "Resources")

    if os.path.exists(app_dir):
        shutil.rmtree(app_dir)
    os.makedirs(macos_dir, exist_ok=True)
    os.makedirs(res_dir, exist_ok=True)

    # 1. Compile native AppKit binary
    bin_path = os.path.join(macos_dir, "CursorSkinApp")
    src_path = os.path.join(ROOT, "mac-app", "main.m")
    subprocess.run([
        "clang", "-O2", "-fobjc-arc", "-Wall", "-Wno-deprecated-declarations",
        "-framework", "Cocoa", "-framework", "Security",
        src_path, "-o", bin_path
    ], check=True)

    # 2. Bundle skin resources (skin.json + svg/*.svg only; exclude raw/model-sheet/docs)
    for skin_id in ids:
        shutil.copytree(
            os.path.join(ROOT, "skins", skin_id),
            os.path.join(res_dir, "skins", skin_id),
            ignore=shutil.ignore_patterns("raw", "model-sheet", "*.md", ".DS_Store"),
        )

    # 3. Generate high-res AppIcon.icns from the chosen skin's Arrow cursor SVG
    with open(os.path.join(skin_dir, "skin.json"), "r", encoding="utf-8") as f:
        hero_skin = json.load(f)
    arrow_cursor = next((c for c in hero_skin["cursors"] if c.get("winSlot") == "Arrow"), hero_skin["cursors"][0])
    icns_path = os.path.join(res_dir, "AppIcon.icns")
    build_icns(os.path.join(skin_dir, "svg", f"{arrow_cursor['file']}.svg"), icns_path)

    # 4. Write Info.plist + standard macOS PkgInfo (APPL????)
    plist = f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>CursorSkin 指针皮肤中心</string>
    <key>CFBundleExecutable</key>
    <string>CursorSkinApp</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>{bundle_id}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>{app_name}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleSignature</key>
    <string>????</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
"""
    with open(os.path.join(contents, "Info.plist"), "w", encoding="utf-8") as f:
        f.write(plist)
    with open(os.path.join(contents, "PkgInfo"), "wb") as f:
        f.write(b"APPL????")
    os.chmod(bin_path, 0o755)

    # 5. Ad-hoc codesign so macOS launches smoothly
    subprocess.run(["codesign", "--force", "--deep", "--sign", "-", app_dir], check=True)

    # 6. Compute size & create macOS-native ZIP via ditto (preserves UTF-8 names, +x bits, bundle metadata!)
    total = 0
    for dp, _, fns in os.walk(app_dir):
        for fn in fns:
            total += os.path.getsize(os.path.join(dp, fn))
    zip_path = os.path.join(ROOT, "dist", "macos", f"{app_name}-macOS.zip")
    if os.path.exists(zip_path):
        os.remove(zip_path)
    subprocess.run(["ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", app_dir, zip_path], check=True)
    print(f"macOS App ready: {app_dir}")
    print(f"  App bundle size: {total / 1024 / 1024:.2f} MB | ZIP: {os.path.getsize(zip_path) / 1024 / 1024:.2f} MB")


if __name__ == "__main__":
    if len(sys.argv) != 1:
        sys.exit("Usage: build_mac_app.py")
    build_mac_app()
