"""Zero-dependency cross-platform SVG rasterizer & die-cut sticker cutout via headless Edge/Chrome.

Works out of the box on Windows 10/11 (using pre-installed Microsoft Edge), macOS, and Linux
with Python 3.9+ standard library only (no pip installs, no CoreSVG or C compiler required).
"""
import http.server
import json
import mimetypes
import os
import shutil
import socketserver
import subprocess
import sys
import tempfile
import threading
import urllib.parse
from pathlib import Path


def find_chromium_browser():
    """Locate an installed Chromium-based browser (Edge, Chrome, Brave, Chromium)."""
    env_bin = os.environ.get("CURSORSKIN_BROWSER")
    if env_bin and os.path.isfile(env_bin):
        return env_bin

    candidates = []
    if sys.platform == "win32":
        pf = os.environ.get("PROGRAMFILES", r"C:\Program Files")
        pf86 = os.environ.get("PROGRAMFILES(X86)", r"C:\Program Files (x86)")
        local = os.environ.get("LOCALAPPDATA", "")
        candidates.extend([
            os.path.join(pf86, "Microsoft", "Edge", "Application", "msedge.exe"),
            os.path.join(pf, "Microsoft", "Edge", "Application", "msedge.exe"),
            os.path.join(pf, "Google", "Chrome", "Application", "chrome.exe"),
            os.path.join(pf86, "Google", "Chrome", "Application", "chrome.exe"),
            os.path.join(local, "Google", "Chrome", "Application", "chrome.exe"),
            os.path.join(pf, "BraveSoftware", "Brave-Browser", "Application", "brave.exe"),
        ])
        for cmd in ("msedge", "chrome", "chromium", "brave"):
            hit = shutil.which(cmd)
            if hit:
                candidates.append(hit)
    elif sys.platform == "darwin":
        candidates.extend([
            "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
            "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
            "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser",
            "/Applications/Chromium.app/Contents/MacOS/Chromium",
        ])
        for cmd in ("msedge", "google-chrome", "chromium"):
            hit = shutil.which(cmd)
            if hit:
                candidates.append(hit)
    else:
        for cmd in ("microsoft-edge", "microsoft-edge-stable", "google-chrome", "google-chrome-stable", "chromium", "chromium-browser", "brave-browser"):
            hit = shutil.which(cmd)
            if hit:
                candidates.append(hit)

    for path in candidates:
        if path and os.path.isfile(path):
            return path
    return None


RENDER_HTML = r"""<!DOCTYPE html>
<html>
<head><meta charset="utf-8"></head>
<body>
<script>
async function loadImage(url) {
  return new Promise((resolve, reject) => {
    const img = new Image();
    img.onload = () => resolve(img);
    img.onerror = () => reject(new Error('Failed to load image: ' + url));
    img.src = url;
  });
}

async function runRenderJobs(jobs) {
  for (let i = 0; i < jobs.length; i++) {
    const job = jobs[i];
    const w = job.width || job.size || 256;
    const h = job.height || job.size || 256;
    const img = await loadImage('/asset/' + i);
    const canvas = document.createElement('canvas');
    canvas.width = w;
    canvas.height = h;
    const ctx = canvas.getContext('2d');
    ctx.imageSmoothingEnabled = true;
    ctx.imageSmoothingQuality = 'high';
    if (job.bg) {
      ctx.fillStyle = job.bg;
      ctx.fillRect(0, 0, w, h);
    } else {
      ctx.clearRect(0, 0, w, h);
    }
    ctx.drawImage(img, 0, 0, w, h);
    const blob = await new Promise(res => canvas.toBlob(res, 'image/png'));
    const resp = await fetch('/output/' + i, { method: 'POST', body: blob });
    if (!resp.ok) throw new Error('Failed to upload output ' + i);
  }
}

function parseHex(hex) {
  const clean = (hex || 'BDD6EE').replace(/^#/, '');
  const v = parseInt(clean, 16) || 0xBDD6EE;
  return [(v >> 16) & 255, (v >> 8) & 255, v & 255];
}

function isNearWhite(r, g, b, thresh) {
  const mn = Math.min(r, g, b);
  const mx = Math.max(r, g, b);
  return mn >= thresh && (mx - mn) <= 22;
}

// Felzenszwalb-Huttenlocher 1D squared Euclidean distance transform
function edt1d(f, n, d, v, z) {
  let k = 0;
  v[0] = 0;
  z[0] = -1e20;
  z[1] = 1e20;
  for (let q = 1; q < n; q++) {
    let s;
    while (true) {
      const r = v[k];
      s = ((f[q] + q * q) - (f[r] + r * r)) / (2 * (q - r));
      if (s <= z[k]) {
        k--;
      } else {
        break;
      }
    }
    k++;
    v[k] = q;
    z[k] = s;
    z[k + 1] = 1e20;
  }
  k = 0;
  for (let q = 0; q < n; q++) {
    while (z[k + 1] < q) k++;
    const dx = q - v[k];
    d[q] = dx * dx + f[v[k]];
  }
}

function edt2d(mask, w, h) {
  const INF = 1e12;
  const grid = new Float64Array(w * h);
  for (let i = 0; i < w * h; i++) grid[i] = mask[i] ? 0 : INF;
  const maxDim = Math.max(w, h);
  const f = new Float64Array(maxDim);
  const d = new Float64Array(maxDim);
  const v = new Int32Array(maxDim);
  const z = new Float64Array(maxDim + 1);

  for (let x = 0; x < w; x++) {
    for (let y = 0; y < h; y++) f[y] = grid[y * w + x];
    edt1d(f, h, d, v, z);
    for (let y = 0; y < h; y++) grid[y * w + x] = d[y];
  }
  for (let y = 0; y < h; y++) {
    const row = y * w;
    for (let x = 0; x < w; x++) f[x] = grid[row + x];
    edt1d(f, w, d, v, z);
    for (let x = 0; x < w; x++) grid[row + x] = Math.sqrt(d[x]);
  }
  return grid;
}

async function runCutoutJobs(jobs) {
  for (let i = 0; i < jobs.length; i++) {
    const job = jobs[i];
    const img = await loadImage('/asset/' + i);
    const crop = job.crop || [0, 0, 1, 1];
    const sx = Math.round(crop[0] * img.naturalWidth);
    const sy = Math.round(crop[1] * img.naturalHeight);
    const sw = Math.max(1, Math.round(crop[2] * img.naturalWidth));
    const sh = Math.max(1, Math.round(crop[3] * img.naturalHeight));

    const srcCanvas = document.createElement('canvas');
    srcCanvas.width = sw;
    srcCanvas.height = sh;
    const sctx = srcCanvas.getContext('2d', { willReadFrequently: true });
    sctx.drawImage(img, sx, sy, sw, sh, 0, 0, sw, sh);
    const srcImgData = sctx.getImageData(0, 0, sw, sh);
    const data = srcImgData.data;

    const thresh = job.thresh ?? 236;
    const bg = new Uint8Array(sw * sh);
    const qx = new Int32Array(sw * sh);
    const qy = new Int32Array(sw * sh);
    let qh = 0, qt = 0;

    function enq(x, y) {
      if (x < 0 || x >= sw || y < 0 || y >= sh) return;
      const idx = y * sw + x;
      if (bg[idx]) return;
      const p = idx * 4;
      if (data[p + 3] < 20 || isNearWhite(data[p], data[p + 1], data[p + 2], thresh)) {
        bg[idx] = 1;
        qx[qt] = x;
        qy[qt] = y;
        qt++;
      }
    }

    for (let x = 0; x < sw; x++) { enq(x, 0); enq(x, sh - 1); }
    for (let y = 0; y < sh; y++) { enq(0, y); enq(sw - 1, y); }
    for (const seed of (job.seeds || [])) {
      enq(Math.round(seed[0] * (sw - 1)), Math.round(seed[1] * (sh - 1)));
    }
    while (qh < qt) {
      const x = qx[qh], y = qy[qh];
      qh++;
      enq(x + 1, y); enq(x - 1, y); enq(x, y + 1); enq(x, y - 1);
    }

    // Soft edge feathering + tight foreground bounding box
    let minX = sw, minY = sh, maxX = -1, maxY = -1;
    for (let y = 0; y < sh; y++) {
      for (let x = 0; x < sw; x++) {
        const idx = y * sw + x;
        const p = idx * 4;
        if (bg[idx]) {
          data[p] = 0; data[p + 1] = 0; data[p + 2] = 0; data[p + 3] = 0;
        } else {
          // Gently clean near-white fringe pixels directly touching background
          const touchesBg = (x > 0 && bg[idx - 1]) || (x + 1 < sw && bg[idx + 1]) ||
                            (y > 0 && bg[idx - sw]) || (y + 1 < sh && bg[idx + sw]);
          if (touchesBg && isNearWhite(data[p], data[p + 1], data[p + 2], Math.max(200, thresh - 22))) {
            data[p + 3] = Math.min(data[p + 3], 64);
          }
          if (data[p + 3] > 20) {
            if (x < minX) minX = x;
            if (x > maxX) maxX = x;
            if (y < minY) minY = y;
            if (y > maxY) maxY = y;
          }
        }
      }
    }
    sctx.putImageData(srcImgData, 0, 0);

    const outSize = job.size || 512;
    const outCanvas = document.createElement('canvas');
    outCanvas.width = outSize;
    outCanvas.height = outSize;
    const octx = outCanvas.getContext('2d', { willReadFrequently: true });
    octx.clearRect(0, 0, outSize, outSize);

    if (maxX >= minX && maxY >= minY) {
      const fw = maxX - minX + 1;
      const fh = maxY - minY + 1;
      const box = job.box || [16, 16, 224, 224];
      const scaleToOut = outSize / 256.0;
      const bx = box[0] * scaleToOut;
      const by = box[1] * scaleToOut;
      const bw = box[2] * scaleToOut;
      const bh = box[3] * scaleToOut;
      const s = Math.min(bw / fw, bh / fh);
      const dw = fw * s;
      const dh = fh * s;
      const dx = bx + (bw - dw) * 0.5;
      const dy = by + (bh - dh) * 0.5;

      octx.imageSmoothingEnabled = true;
      octx.imageSmoothingQuality = 'high';
      octx.drawImage(srcCanvas, minX, minY, fw, fh, dx, dy, dw, dh);

      if (!job.no_halo) {
        const fgData = octx.getImageData(0, 0, outSize, outSize);
        const fpx = fgData.data;
        const solid = new Uint8Array(outSize * outSize);
        for (let k = 0; k < outSize * outSize; k++) {
          if (fpx[k * 4 + 3] >= 120) solid[k] = 1;
        }
        const dist = edt2d(solid, outSize, outSize);
        const whiteR = (job.white_r ?? 9.5) * (outSize / 512.0);
        const rimR = (job.rim_r ?? 12.2) * (outSize / 512.0);
        const [rimR8, rimG8, rimB8] = parseHex(job.rim_hex || 'BDD6EE');

        const outImg = octx.createImageData(outSize, outSize);
        const opx = outImg.data;
        for (let k = 0; k < outSize * outSize; k++) {
          const d = dist[k];
          const p = k * 4;
          let br = 0, bg8 = 0, bb = 0, ba = 0;
          if (d <= rimR + 1.0) {
            const outerA = Math.max(0, Math.min(1, rimR + 0.7 - d));
            const whiteMix = Math.max(0, Math.min(1, whiteR + 0.6 - d));
            br = Math.round(rimR8 * (1 - whiteMix) + 255 * whiteMix);
            bg8 = Math.round(rimG8 * (1 - whiteMix) + 255 * whiteMix);
            bb = Math.round(rimB8 * (1 - whiteMix) + 255 * whiteMix);
            ba = outerA;
          }
          const fa = fpx[p + 3] / 255.0;
          const outA = fa + ba * (1 - fa);
          if (outA > 0.001) {
            opx[p] = Math.round((fpx[p] * fa + br * ba * (1 - fa)) / outA);
            opx[p + 1] = Math.round((fpx[p + 1] * fa + bg8 * ba * (1 - fa)) / outA);
            opx[p + 2] = Math.round((fpx[p + 2] * fa + bb * ba * (1 - fa)) / outA);
            opx[p + 3] = Math.round(outA * 255);
          }
        }
        octx.putImageData(outImg, 0, 0);
      }
    }

    const blob = await new Promise(res => outCanvas.toBlob(res, 'image/png'));
    const resp = await fetch('/output/' + i, { method: 'POST', body: blob });
    if (!resp.ok) throw new Error('Failed to upload cutout output ' + i);
  }
}

(async () => {
  try {
    const cfg = await (await fetch('/jobs.json')).json();
    if (cfg.mode === 'render') await runRenderJobs(cfg.jobs);
    else if (cfg.mode === 'cutout') await runCutoutJobs(cfg.jobs);
    else throw new Error('Unknown mode: ' + cfg.mode);
    await fetch('/done', { method: 'POST', body: 'ok' });
  } catch (err) {
    await fetch('/error', { method: 'POST', body: String(err && err.stack || err) });
  }
})();
</script>
</body>
</html>
"""


def _run_browser_pipeline(mode, jobs, timeout_sec=120):
    browser = find_chromium_browser()
    if not browser:
        raise RuntimeError(
            "No Chromium-based browser found (Edge/Chrome/Chromium). "
            "Install Microsoft Edge or Google Chrome, or set CURSORSKIN_BROWSER to its executable path."
        )

    done_event = threading.Event()
    errors = []
    completed = [0]

    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, fmt, *args):
            pass

        def do_GET(self):
            path = urllib.parse.urlparse(self.path).path
            if path == "/worker.html":
                body = RENDER_HTML.encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
                return
            if path == "/jobs.json":
                payload = json.dumps({"mode": mode, "jobs": jobs}).encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "application/json; charset=utf-8")
                self.send_header("Content-Length", str(len(payload)))
                self.end_headers()
                self.wfile.write(payload)
                return
            if path.startswith("/asset/"):
                idx = int(path.split("/")[-1])
                src = jobs[idx]["svg"] if mode == "render" else jobs[idx]["src"]
                data = Path(src).read_bytes()
                ctype = "image/svg+xml" if str(src).lower().endswith(".svg") else (mimetypes.guess_type(src)[0] or "application/octet-stream")
                self.send_response(200)
                self.send_header("Content-Type", ctype)
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
                return
            self.send_error(404)

        def do_POST(self):
            path = urllib.parse.urlparse(self.path).path
            length = int(self.headers.get("Content-Length", "0"))
            body = self.rfile.read(length) if length > 0 else b""
            if path.startswith("/output/"):
                idx = int(path.split("/")[-1])
                out_path = Path(jobs[idx]["out"])
                out_path.parent.mkdir(parents=True, exist_ok=True)
                out_path.write_bytes(body)
                completed[0] += 1
                self.send_response(200)
                self.end_headers()
                return
            if path == "/done":
                self.send_response(200)
                self.end_headers()
                done_event.set()
                return
            if path == "/error":
                errors.append(body.decode("utf-8", errors="replace"))
                self.send_response(200)
                self.end_headers()
                done_event.set()
                return
            self.send_error(404)

    class ReusableTCPServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
        allow_reuse_address = True
        daemon_threads = True

    server = ReusableTCPServer(("127.0.0.1", 0), Handler)
    port = server.server_address[1]
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()

    profile_dir = tempfile.mkdtemp(prefix="cursorskin_browser_")
    url = f"http://127.0.0.1:{port}/worker.html"
    cmd = [
        browser,
        "--headless=new",
        "--disable-gpu",
        "--no-first-run",
        "--no-default-browser-check",
        "--disable-extensions",
        "--disable-background-networking",
        f"--user-data-dir={profile_dir}",
        url,
    ]
    proc = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    try:
        finished = done_event.wait(timeout=timeout_sec)
        if not finished:
            stderr_tail = ""
            try:
                proc.terminate()
                _, err_b = proc.communicate(timeout=3)
                stderr_tail = err_b.decode("utf-8", errors="replace")[-500:]
            except Exception:
                pass
            raise TimeoutError(f"Headless browser timed out after {timeout_sec}s ({completed[0]}/{len(jobs)} done). {stderr_tail}")
        if errors:
            raise RuntimeError(f"Browser worker failed: {errors[0]}")
        if completed[0] != len(jobs):
            raise RuntimeError(f"Expected {len(jobs)} outputs, got {completed[0]}")
    finally:
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait(timeout=3)
        server.shutdown()
        server.server_close()
        shutil.rmtree(profile_dir, ignore_errors=True)


def render_svg_jobs_via_browser(jobs):
    _run_browser_pipeline("render", jobs)


def cutout_jobs_via_browser(jobs):
    _run_browser_pipeline("cutout", jobs)
