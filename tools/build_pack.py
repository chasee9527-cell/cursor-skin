#!/usr/bin/env python3
"""
Extensible multi-platform cursor pack builder.
Usage:
  python3 tools/build_pack.py fang-black-cat [--win-sizes 32,48,64,96]
"""
import argparse, json, os, shutil, struct, subprocess, sys, tempfile, zlib
from tool_utils import ensure_helper, list_skin_ids

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SVG2PNG = os.path.join(ROOT, "tools", "svg2png")


def decode_png_rgba(path):
    """Pure stdlib RGBA PNG decoder returning (width, height, bytearray RGBA)."""
    with open(path, "rb") as f:
        data = f.read()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", f"Invalid PNG: {path}"
    pos = 8
    idat = bytearray()
    w = h = bd = ct = 0
    while pos < len(data):
        length = struct.unpack(">I", data[pos:pos + 4])[0]
        ctype = data[pos + 4:pos + 8]
        chunk = data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if ctype == b"IHDR":
            w, h, bd, ct = struct.unpack(">IIBB", chunk[:10])
        elif ctype == b"IDAT":
            idat.extend(chunk)
    assert bd == 8 and ct in (2, 6), f"Unsupported PNG format bd={bd} ct={ct}"
    raw = zlib.decompress(bytes(idat))
    bpp = 4 if ct == 6 else 3
    stride = w * bpp
    out = bytearray(h * stride)
    for y in range(h):
        ftype = raw[y * (stride + 1)]
        row = raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)]
        o = y * stride
        for x in range(stride):
            a = out[o + x - bpp] if x >= bpp else 0
            b = out[o - stride + x] if y > 0 else 0
            c = out[o - stride + x - bpp] if (y > 0 and x >= bpp) else 0
            val = row[x]
            if ftype == 1:
                val = (val + a) & 0xFF
            elif ftype == 2:
                val = (val + b) & 0xFF
            elif ftype == 3:
                val = (val + ((a + b) >> 1)) & 0xFF
            elif ftype == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                val = (val + pr) & 0xFF
            out[o + x] = val
    if bpp == 3:
        rgba = bytearray(w * h * 4)
        for i in range(w * h):
            rgba[i * 4:i * 4 + 3] = out[i * 3:i * 3 + 3]
            rgba[i * 4 + 3] = 255
        return w, h, rgba
    return w, h, out


def make_dib_from_rgba(w, h, rgba):
    """Build a 32-bit BGRA DIB + 1-bit AND mask for Windows .cur compatibility (Win7/10/11)."""
    and_stride = ((w + 31) // 32) * 4
    xor_size = w * h * 4
    and_size = and_stride * h

    # BITMAPINFOHEADER (40 bytes)
    header = struct.pack(
        "<IiiHHIIiiII",
        40,              # biSize
        w,               # biWidth
        h * 2,           # biHeight (XOR + AND)
        1,               # biPlanes
        32,              # biBitCount
        0,               # biCompression = BI_RGB
        xor_size + and_size,
        0, 0, 0, 0,
    )

    xor_buf = bytearray(xor_size)
    and_buf = bytearray(and_size)

    for y in range(h):
        src_y = h - 1 - y  # bottom-up DIB
        row_out = y * w * 4
        and_row = y * and_stride
        for x in range(w):
            si = (src_y * w + x) * 4
            r, g, b, a = rgba[si], rgba[si + 1], rgba[si + 2], rgba[si + 3]
            di = row_out + x * 4
            xor_buf[di] = b
            xor_buf[di + 1] = g
            xor_buf[di + 2] = r
            xor_buf[di + 3] = a
            if a < 128:
                and_buf[and_row + (x >> 3)] |= (0x80 >> (x & 7))

    return header + bytes(xor_buf) + bytes(and_buf)


def build_cur_bytes(size_png_map, hotspot_256):
    """Build a multi-resolution Windows .cur binary from {size: png_path}."""
    entries = []
    images = []
    hx_norm = hotspot_256[0] / 256.0
    hy_norm = hotspot_256[1] / 256.0

    for sz in sorted(size_png_map.keys()):
        w, h, rgba = decode_png_rgba(size_png_map[sz])
        dib = make_dib_from_rgba(w, h, rgba)
        hx = max(0, min(w - 1, int(round(hx_norm * w))))
        hy = max(0, min(h - 1, int(round(hy_norm * h))))
        entries.append((w, h, hx, hy, len(dib)))
        images.append(dib)

    count = len(entries)
    out = bytearray(struct.pack("<HHH", 0, 2, count))  # type=2 for CUR
    offset = 6 + count * 16
    for w, h, hx, hy, length in entries:
        out.extend(struct.pack(
            "<BBBBHHII",
            0 if w >= 256 else w,
            0 if h >= 256 else h,
            0, 0,
            hx, hy,
            length,
            offset,
        ))
        offset += length
    for dib in images:
        out.extend(dib)
    return bytes(out)


def build_ani_bytes(frame_cur_list, frame_duration_ms):
    """Build a Windows RIFF ACON .ani binary from a list of .cur bytes."""
    n = len(frame_cur_list)
    jiffies = max(1, int(round(frame_duration_ms * 60.0 / 1000.0)))

    # anih chunk (36 bytes payload)
    anih_payload = struct.pack("<9I", 36, n, n, 0, 0, 0, 1, jiffies, 0x01)  # fl=AF_ICON
    anih_chunk = b"anih" + struct.pack("<I", len(anih_payload)) + anih_payload

    # LIST fram chunk
    fram_body = bytearray(b"fram")
    for cur_bytes in frame_cur_list:
        fram_body.extend(b"icon")
        fram_body.extend(struct.pack("<I", len(cur_bytes)))
        fram_body.extend(cur_bytes)
        if len(cur_bytes) % 2 == 1:
            fram_body.append(0)
    list_chunk = b"LIST" + struct.pack("<I", len(fram_body)) + bytes(fram_body)

    riff_body = b"ACON" + anih_chunk + list_chunk
    return b"RIFF" + struct.pack("<I", len(riff_body)) + riff_body


def generate_install_inf(skin):
    """Generate UTF-16LE Windows 10/11 right-click Install.inf for all 15 cursor slots."""
    name = skin["name"]
    by_slot = {c["winSlot"]: c["winFile"] for c in skin["cursors"]}
    # Windows Cursors Schemes comma-separated order (15 standard slots):
    # Arrow, Help, AppStarting, Wait, Crosshair, IBeam, NWPen, No, SizeNS, SizeWE, SizeNWSE, SizeNESW, SizeAll, UpArrow, Hand
    slot_vars = [
        ("Arrow", "pointer"),
        ("Help", "help"),
        ("AppStarting", "work"),
        ("Wait", "busy"),
        ("Crosshair", "cross"),
        ("IBeam", "text"),
        ("NWPen", "handwriting"),
        ("No", "unavailiable"),
        ("SizeNS", "vert"),
        ("SizeWE", "horz"),
        ("SizeNWSE", "dgn1"),
        ("SizeNESW", "dgn2"),
        ("SizeAll", "move"),
        ("UpArrow", "alternate"),
        ("Hand", "link"),
    ]
    scheme_list = ",".join(f"%10%\\%CUR_DIR%\\%{var}%" for _, var in slot_vars)
    copy_lines = "\n".join(by_slot[slot] for slot, _ in slot_vars)
    string_lines = "\n".join(f'{var} = "{by_slot[slot]}"' for slot, var in slot_vars)

    inf = f"""; {name} 鼠标指针一键安装文件（Windows 10 / 11）
; 使用方法：右键点击本文件 → 选择「安装」→ 打开控制面板「鼠标」→「指针」→ 方案选择「{name}」→ 点击「应用」

[Version]
signature="$CHICAGO$"

[DefaultInstall]
CopyFiles = Scheme.Cur
AddReg    = Scheme.Reg

[DestinationDirs]
Scheme.Cur = 10,"%CUR_DIR%"

[Scheme.Reg]
HKCU,"Control Panel\\Cursors\\Schemes","%SCHEME_NAME%",,"{scheme_list}"

[Scheme.Cur]
{copy_lines}

[Strings]
CUR_DIR     = "Cursors\\{name}"
SCHEME_NAME = "{name}"
{string_lines}
"""
    return inf


def generate_win7_guide(skin):
    name = skin["name"]
    lines = [
        f"==================================================",
        f"  {name} 鼠标指针套装 — 安装与大小调节说明",
        f"==================================================",
        "",
        "【Windows 10 / 11 一键安装】",
        "1. 解压整个文件夹到本地目录（不要直接在压缩包内右键）。",
        "2. 右键点击「Install.inf」→ 选择「安装」（Win11 需先点「显示更多选项」→「安装」）。",
        "3. 按 Win + R 输入 main.cpl 回车，切换到「指针」选项卡。",
        f"4. 在「方案」下拉框中选择「{name}」，点击「应用」→「确定」即可生效！",
        "",
        "【Windows 10 / 11 调节指针大小】",
        "本套装每个指针均内置 32 / 48 / 64 / 96px 多档高清分辨率：",
        "打开 系统设置 → 辅助功能 → 鼠标指针和触控 → 拖动「大小」滑块即可无损放大缩小。",
        "",
        "【Windows 7 手动替换教程】",
        f"1. 将本文件夹内全部 15 个 .cur / .ani 文件复制到 C:\\Windows\\Cursors\\{name}\\ 目录。",
        "2. 打开 控制面板 → 鼠标 → 指针。",
        "3. 依次双击下方对应状态，点击「浏览」选择对应文件，全部选完后点击「另存为」保存方案并「应用」：",
        "",
    ]
    for idx, c in enumerate(skin["cursors"], 1):
        lines.append(f"   {idx:02d}. {c['label']:<8}  →  {c['winFile']}   （{c['caption']}）")
    lines.append("")
    return "\n".join(lines)


def safe_output_stem(skin_name, skin_id, disambiguate=False):
    clean = skin_name.strip()
    if not clean or any(ch in clean for ch in '<>:"/\\|?*') or '..' in clean or clean in ('.', '..'):
        raise ValueError(f"Unsafe skin name for Windows pack output: {skin_name!r}")
    return f"{clean}-{skin_id}-Windows指针包" if disambiguate else f"{clean}-Windows指针包"


def build_skin(skin_id, win_sizes, disambiguate=False):
    ensure_helper("svg2png")
    skin_dir = os.path.join(ROOT, "skins", skin_id)
    with open(os.path.join(skin_dir, "skin.json"), "r", encoding="utf-8") as f:
        skin = json.load(f)

    svg_dir = os.path.join(skin_dir, "svg")
    cache_dir = os.path.join(ROOT, "dist", ".cache", skin_id)
    win_root = os.path.realpath(os.path.join(ROOT, "dist", "windows"))
    os.makedirs(win_root, exist_ok=True)
    stem = safe_output_stem(skin["name"], skin_id, disambiguate=disambiguate)
    win_out = os.path.realpath(os.path.join(win_root, stem))
    if os.path.dirname(win_out) != win_root:
        raise ValueError(f"Refusing to write outside dist/windows: {win_out}")
    os.makedirs(cache_dir, exist_ok=True)
    if os.path.exists(win_out):
        shutil.rmtree(win_out)
    os.makedirs(win_out, exist_ok=True)

    # 1. Batch render all needed SVGs at all Windows sizes + preview size (128, 256)
    all_sizes = sorted(set(win_sizes + [64, 128, 256]))
    jobs = []
    svg_names = set()
    for c in skin["cursors"]:
        svg_names.add(c["file"])
        for fr in c.get("frames", []):
            svg_names.add(fr)

    for sname in sorted(svg_names):
        svg_path = os.path.join(svg_dir, f"{sname}.svg")
        for sz in all_sizes:
            png_path = os.path.join(cache_dir, f"{sname}_{sz}.png")
            jobs.append({"svg": svg_path, "out": png_path, "size": sz})

    with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as tf:
        json.dump(jobs, tf)
        jpath = tf.name
    try:
        subprocess.run([SVG2PNG, jpath], check=True)
    finally:
        os.unlink(jpath)
    print(f"Rendered {len(jobs)} crisp RGBA PNGs via CoreSVG.")

    # 2. Pack Windows .cur and .ani files
    for c in skin["cursors"]:
        out_path = os.path.join(win_out, c["winFile"])
        if c.get("frames"):
            frame_curs = []
            for fr in c["frames"]:
                smap = {sz: os.path.join(cache_dir, f"{fr}_{sz}.png") for sz in win_sizes}
                frame_curs.append(build_cur_bytes(smap, c["hotspot"]))
            ani = build_ani_bytes(frame_curs, c.get("frameDurationMs", 180))
            with open(out_path, "wb") as f:
                f.write(ani)
        else:
            smap = {sz: os.path.join(cache_dir, f"{c['file']}_{sz}.png") for sz in win_sizes}
            cur = build_cur_bytes(smap, c["hotspot"])
            with open(out_path, "wb") as f:
                f.write(cur)

    # 3. Write Install.inf (UTF-16LE with BOM for zero Chinese mojibake on Windows) + Win7 guide
    inf_path = os.path.join(win_out, "Install.inf")
    with open(inf_path, "wb") as f:
        f.write(generate_install_inf(skin).replace("\n", "\r\n").encode("utf-16"))

    guide_path = os.path.join(win_out, "安装与Win7手动替换教程.txt")
    with open(guide_path, "w", encoding="utf-8-sig", newline="\r\n") as f:
        f.write(generate_win7_guide(skin))

    # Create zip archive too for easy sharing / size check
    zip_base = os.path.join(win_root, stem)
    zip_path = shutil.make_archive(zip_base, "zip", os.path.dirname(win_out), os.path.basename(win_out))

    raw_bytes = sum(os.path.getsize(os.path.join(win_out, fn)) for fn in os.listdir(win_out))
    zip_bytes = os.path.getsize(zip_path)
    print(f"Windows pack ready: {win_out}")
    print(f"  Uncompressed: {raw_bytes / 1024 / 1024:.2f} MB | ZIP: {zip_bytes / 1024 / 1024:.2f} MB")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    group = ap.add_mutually_exclusive_group(required=True)
    group.add_argument("skin_id", nargs="?")
    group.add_argument("--all", action="store_true")
    ap.add_argument("--win-sizes", default="32,48,64,96")
    args = ap.parse_args()
    sizes = [int(x.strip()) for x in args.win_sizes.split(",") if x.strip()]
    target_ids = list_skin_ids() if args.all else [args.skin_id]
    name_counts = {}
    for sid in target_ids:
        with open(os.path.join(ROOT, "skins", sid, "skin.json"), "r", encoding="utf-8") as f:
            nm = json.load(f)["name"].strip()
        name_counts[nm] = name_counts.get(nm, 0) + 1
    for skin_id in target_ids:
        with open(os.path.join(ROOT, "skins", skin_id, "skin.json"), "r", encoding="utf-8") as f:
            nm = json.load(f)["name"].strip()
        build_skin(skin_id, sizes, disambiguate=(name_counts[nm] > 1))
