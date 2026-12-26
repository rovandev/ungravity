import 'dart:convert';

class KaggleWorkerScript {
  /// Self-healing Python agent worker v3 for Kaggle GPU T4 x2.
  ///   - Exponential backoff retry on every network/install/download step
  ///   - Resumable HF download (hf_hub_download with resume + fallback curl -C -)
  ///   - Checks /kaggle/input/** first (instant zero-copy cached load)
  ///   - CUDA 12 runtime auto-repair + ldd check + automatic Ollama fallback
  ///   - Structured tool calling + XML `<tool_call>` fallback + diff line counts
  ///   - Busy-aware auto-stop watchdog + git auto-save + clean process teardown
  static String buildAgentWorker({
    required String repoId,
    required String filename,
    required int ctxLen,
    required int idleStopSec,
    required int maxRuntimeSec,
    required String sessionToken,
    required String beaconTopic,
    required String systemPrompt,
  }) {
    final safeRepo = jsonEncode(repoId);
    final safeFile = jsonEncode(filename);
    final safeToken = jsonEncode(sessionToken);
    final safeTopic = jsonEncode(beaconTopic);
    final safeSys = jsonEncode(systemPrompt);

    return '''#!/usr/bin/env python3
"""UnGravity Autonomous Kaggle Worker v3 (Resumable, Self-Healing CUDA + Ollama Fallback)"""
import asyncio, base64, glob, hashlib, json, os, re, shutil, site, subprocess, sys, threading, time, urllib.request
from pathlib import Path

REPO_ID = $safeRepo
MODEL_FILE = $safeFile
CTX_LEN = $ctxLen
IDLE_STOP_SEC = $idleStopSec
MAX_RUNTIME_SEC = $maxRuntimeSec
SESSION_TOKEN = $safeToken
BEACON_TOPIC = $safeTopic
DEFAULT_SYSTEM_PROMPT = $safeSys
WORKSPACE = Path("/kaggle/working/project")
WORKSPACE.mkdir(parents=True, exist_ok=True)
MODELS_DIR = Path("/tmp/ungravity_models")
MODELS_DIR.mkdir(parents=True, exist_ok=True)

STATE = {
    "start": time.time(),
    "last_ping": time.time(),
    "busy": 0,
    "phase": "booting",
    "cached": False,
    "engine": "llama-server",
    "model_path": "",
    "model_alias": "ungravity-coder",
    "llm_base": "http://127.0.0.1:8080/v1",
    "tunnel_url": "",
    "cancel_event": threading.Event(),
    "shutdown_requested": False,
    "backend_proc": None,
}
STATE_LOCK = threading.Lock()

def log(msg):
    print(f"[UnGravity {time.strftime('%H:%M:%S')}] {msg}", flush=True)

def xor_encrypt(plaintext: str, secret: str) -> str:
    data = plaintext.encode("utf-8")
    out = bytearray(len(data))
    block = b""
    counter = 0
    for i, b in enumerate(data):
        if i % 32 == 0:
            block = hashlib.sha256(f"{secret}:{counter}".encode("utf-8")).digest()
            counter += 1
        out[i] = b ^ block[i % 32]
    return base64.b64encode(bytes(out)).decode("ascii")

def send_beacon(event: str, extra: dict | None = None):
    payload = {
        "event": event,
        "ts": int(time.time()),
        "phase": STATE["phase"],
        "cached": STATE["cached"],
        "engine": STATE["engine"],
        "model": MODEL_FILE,
        "ctx_len": CTX_LEN,
    }
    if extra:
        payload.update(extra)
    sealed = xor_encrypt(json.dumps(payload), SESSION_TOKEN)
    body = json.dumps({"ug": 1, "d": sealed}).encode("utf-8")
    for attempt in range(3):
        try:
            req = urllib.request.Request(
                f"https://ntfy.sh/{BEACON_TOPIC}",
                data=body,
                headers={"Content-Type": "text/plain"},
                method="POST",
            )
            urllib.request.urlopen(req, timeout=10)
            return
        except Exception as e:
            if attempt == 2:
                log(f"Beacon warning ({event}): {e}")
            time.sleep(1.5)

def retry(label: str, fn, attempts: int = 4, delay: float = 3.0):
    last_err = None
    for i in range(1, attempts + 1):
        try:
            return fn()
        except Exception as e:
            last_err = e
            log(f"{label} failed (attempt {i}/{attempts}): {e}")
            if i < attempts:
                send_beacon("status", {"message": f"Retrying {label} ({i + 1}/{attempts})…"})
                time.sleep(delay * i)
    raise RuntimeError(f"{label} failed after {attempts} attempts: {last_err}")

def run_sh(cmd: str, check=True, timeout=600):
    log(f"\$ {cmd}")
    return subprocess.run(cmd, shell=True, check=check, timeout=timeout)

def collect_cuda_lib_dirs() -> list[str]:
    dirs = set()
    for pattern in (
        "/tmp/llama",
        "/tmp/llama/**",
        "/usr/local/cuda*/lib64",
        "/usr/local/cuda*/targets/x86_64-linux/lib",
        "/usr/lib/x86_64-linux-gnu",
        "/opt/conda/lib",
    ):
        for p in glob.glob(pattern, recursive=("**" in pattern)):
            if os.path.isdir(p):
                dirs.add(p)
    try:
        for sp in list(site.getsitepackages()) + [site.getusersitepackages()]:
            for libd in glob.glob(os.path.join(sp, "nvidia", "*", "lib")):
                if os.path.isdir(libd):
                    dirs.add(libd)
            for libd in glob.glob(os.path.join(sp, "torch", "lib")):
                if os.path.isdir(libd):
                    dirs.add(libd)
    except Exception:
        pass
    out = []
    for d in sorted(dirs):
        try:
            if any(f.endswith(".so") or ".so." in f for f in os.listdir(d)):
                out.append(d)
        except Exception:
            pass
    return out

def ensure_base_deps():
    STATE["phase"] = "booting"
    send_beacon("status", {"message": "Installing runtime dependencies…", "progress": 0.12})
    retry("pip deps", lambda: run_sh("pip install -q fastapi uvicorn httpx huggingface_hub hf_transfer"))

    if not Path("/usr/local/bin/cloudflared").exists():
        send_beacon("status", {"message": "Installing cloudflared…", "progress": 0.2})
        retry(
            "cloudflared",
            lambda: run_sh(
                "curl -fsSL --retry 3 https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64 "
                "-o /usr/local/bin/cloudflared && chmod +x /usr/local/bin/cloudflared"
            ),
        )

def ensure_llama_and_cuda() -> tuple[str, dict]:
    llama_dir = Path("/tmp/llama")
    llama_dir.mkdir(parents=True, exist_ok=True)
    llama_bin = llama_dir / "llama-server"

    if not llama_bin.exists():
        send_beacon("status", {"message": "Downloading CUDA llama-server…", "progress": 0.3})
        def fetch_llama():
            rel = json.loads(urllib.request.urlopen(
                "https://api.github.com/repos/ai-dock/llama.cpp-cuda/releases/latest", timeout=25
            ).read().decode())
            picked = None
            for pref in ("cuda-12.8", "cuda-12.6", "cuda-12.4", "cuda-12", "cuda-11"):
                for a in rel.get("assets", []):
                    n = a.get("name", "").lower()
                    if pref in n and ("amd64" in n or "x86_64" in n) and n.endswith(".tar.gz"):
                        picked = a["browser_download_url"]
                        break
                if picked:
                    break
            if not picked:
                raise RuntimeError("No compatible ai-dock/llama.cpp-cuda asset found.")
            run_sh(f'curl -fsSL --retry 3 "{picked}" | tar -xz -C /tmp/llama --strip-components=1')
            found = glob.glob("/tmp/llama/**/llama-server", recursive=True)
            if not found:
                raise RuntimeError("llama-server missing after extraction.")
            real_bin = Path(found[0])
            if real_bin != llama_bin:
                for item in real_bin.parent.iterdir():
                    dst = llama_dir / item.name
                    if not dst.exists() and item.is_file():
                        shutil.copy2(item, dst)
            run_sh("chmod +x /tmp/llama/llama-server")
        retry("llama.cpp download", fetch_llama, attempts=3)

    lib_dirs = collect_cuda_lib_dirs()
    env = os.environ.copy()
    env["LD_LIBRARY_PATH"] = ":".join(lib_dirs + ([env["LD_LIBRARY_PATH"]] if env.get("LD_LIBRARY_PATH") else []))

    def check_missing(run_env) -> list[str]:
        try:
            out = subprocess.check_output(["ldd", str(llama_bin)], env=run_env, text=True, stderr=subprocess.STDOUT)
            return [line.strip() for line in out.splitlines() if "not found" in line]
        except Exception:
            return []

    if check_missing(env):
        send_beacon("status", {"message": "Installing CUDA 12 runtime libraries…", "progress": 0.4})
        run_sh("pip install -q nvidia-cuda-runtime-cu12 nvidia-cublas-cu12 nvidia-cuda-nvrtc-cu12", check=False)
        for d in collect_cuda_lib_dirs():
            for name in os.listdir(d):
                if name.startswith(("libcudart.so", "libcublas.so", "libcublasLt.so", "libnvrtc.so")):
                    src = os.path.join(d, name)
                    dst = llama_dir / name
                    if not dst.exists() and os.path.isfile(src):
                        try:
                            os.symlink(src, dst)
                        except Exception:
                            pass
        lib_dirs = collect_cuda_lib_dirs()
        env["LD_LIBRARY_PATH"] = ":".join(lib_dirs + ([os.environ["LD_LIBRARY_PATH"]] if os.environ.get("LD_LIBRARY_PATH") else []))
        missing2 = check_missing(env)
        if missing2:
            raise RuntimeError("Missing CUDA libs: " + "; ".join(missing2))

    subprocess.run([str(llama_bin), "--version"], env=env, check=True, capture_output=True, text=True, timeout=15)
    log("llama-server CUDA check PASSED!")
    return str(llama_bin), env

def resumable_download(repo_id: str, filename: str, dest_dir: Path) -> str:
    """Resumes interrupted downloads seamlessly using curl -C - fallback + HF API."""
    dest_dir.mkdir(parents=True, exist_ok=True)
    target = dest_dir / os.path.basename(filename)
    # 1) Try hf_hub_download with fast hf_transfer first (supports resume natively)
    def try_hf():
        os.environ["HF_HUB_ENABLE_HF_TRANSFER"] = "1"
        from huggingface_hub import hf_hub_download
        return hf_hub_download(repo_id=repo_id, filename=filename, local_dir=str(dest_dir))
    try:
        return retry("HF download", try_hf, attempts=3, delay=4.0)
    except Exception as hf_err:
        log(f"hf_hub_download failed ({hf_err}), switching to resumable curl -C - ...")
        direct_url = f"https://huggingface.co/{repo_id}/resolve/main/{filename}?download=true"
        def try_curl():
            run_sh(f'curl -fL -C - --retry 5 --retry-delay 3 -o "{target}" "{direct_url}"', timeout=1800)
            if not target.exists() or target.stat().st_size < 100_000_000:
                raise RuntimeError("Downloaded model file is incomplete.")
            return str(target)
        return retry("curl resume download", try_curl, attempts=4, delay=5.0)

def resolve_model() -> str:
    STATE["phase"] = "loading_model"
    target_name = os.path.basename(MODEL_FILE)
    matches = glob.glob(f"/kaggle/input/**/{target_name}", recursive=True)
    if matches and os.path.getsize(matches[0]) > 100_000_000:
        STATE["cached"] = True
        log(f"Using cached model: {matches[0]}")
        send_beacon("status", {"message": f"Loaded cache: {target_name}", "progress": 0.65})
        return matches[0]
    STATE["cached"] = False
    send_beacon("status", {"message": f"Downloading {target_name} (resumable)…", "progress": 0.48})
    return resumable_download(REPO_ID, MODEL_FILE, MODELS_DIR)

def start_llama(llama_bin: str, llama_env: dict, model_path: str):
    STATE["phase"] = "loading_model"
    STATE["engine"] = "llama-server"
    STATE["model_path"] = model_path
    STATE["model_alias"] = "ungravity-coder"
    STATE["llm_base"] = "http://127.0.0.1:8080/v1"
    send_beacon("status", {"message": "Loading model onto Dual T4 (llama-server)…", "progress": 0.78})
    cmd = [
        llama_bin, "-m", model_path, "--host", "127.0.0.1", "--port", "8080",
        "-ngl", "99", "--tensor-split", "1,1", "-c", str(CTX_LEN),
        "--jinja", "--alias", "ungravity-coder",
    ]
    proc = subprocess.Popen(cmd, env=llama_env, stdout=open("/tmp/llama.log", "w"), stderr=subprocess.STDOUT)
    STATE["backend_proc"] = proc
    for _ in range(200):
        if proc.poll() is not None:
            tail = Path("/tmp/llama.log").read_text(errors="ignore")[-2000:]
            raise RuntimeError(f"llama-server exited early:\\n{tail}")
        try:
            with urllib.request.urlopen("http://127.0.0.1:8080/health", timeout=2) as r:
                if r.status == 200:
                    log("llama-server READY!")
                    return
        except Exception:
            pass
        time.sleep(1)
    raise RuntimeError("Timed out waiting for llama-server /health")

def start_ollama_fallback(model_path: str):
    STATE["phase"] = "loading_model"
    STATE["engine"] = "ollama"
    STATE["model_alias"] = "ungravity-coder"
    STATE["llm_base"] = "http://127.0.0.1:11434/v1"
    send_beacon("status", {"message": "Switching to Ollama (bundled CUDA)…", "progress": 0.75})
    if not shutil.which("ollama"):
        retry("install ollama", lambda: run_sh("curl -fsSL https://ollama.com/install.sh | sh"), attempts=3)
    oenv = os.environ.copy()
    oenv["OLLAMA_MODELS"] = "/tmp/ollama"
    oenv["OLLAMA_HOST"] = "127.0.0.1:11434"
    oenv["CUDA_VISIBLE_DEVICES"] = "0,1"
    oenv["OLLAMA_FLASH_ATTENTION"] = "1"
    oenv["OLLAMA_KV_CACHE_TYPE"] = "q8_0"
    oenv["OLLAMA_CONTEXT_LENGTH"] = str(CTX_LEN)
    proc = subprocess.Popen(["ollama", "serve"], env=oenv, stdout=open("/tmp/ollama.log", "w"), stderr=subprocess.STDOUT)
    STATE["backend_proc"] = proc
    for _ in range(45):
        try:
            with urllib.request.urlopen("http://127.0.0.1:11434/api/tags", timeout=2) as r:
                if r.status == 200:
                    break
        except Exception:
            pass
        time.sleep(1)
    else:
        tail = Path("/tmp/ollama.log").read_text(errors="ignore")[-1500:]
        raise RuntimeError(f"Ollama failed to start:\\n{tail}")
    modelfile = Path("/tmp/Modelfile")
    modelfile.write_text(f"FROM {model_path}\\nPARAMETER num_ctx {CTX_LEN}\\n")
    res = subprocess.run(["ollama", "create", "ungravity-coder", "-f", str(modelfile)], env=oenv, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"ollama create failed: {res.stderr[-1500:]}")
    try:
        urllib.request.urlopen(urllib.request.Request(
            "http://127.0.0.1:11434/api/generate",
            data=json.dumps({"model": "ungravity-coder", "prompt": "", "keep_alive": "2h"}).encode(),
            headers={"Content-Type": "application/json"},
            method="POST",
        ), timeout=120)
    except Exception:
        pass
    log("Ollama fallback READY!")

def gpu_telemetry():
    gpus = []
    try:
        out = subprocess.check_output(
            ["nvidia-smi", "--query-gpu=index,name,memory.used,memory.total,utilization.gpu,temperature.gpu", "--format=csv,noheader,nounits"],
            text=True, timeout=5
        )
        for line in out.strip().splitlines():
            parts = [p.strip() for p in line.split(",")]
            if len(parts) >= 6:
                gpus.append({
                    "index": int(parts[0]), "name": parts[1],
                    "mem_used_mb": int(float(parts[2])), "mem_total_mb": int(float(parts[3])),
                    "util_pct": int(float(parts[4])), "temp_c": int(float(parts[5])),
                })
    except Exception:
        pass
    return gpus

def safe_path(rel: str) -> Path:
    p = (WORKSPACE / rel.lstrip("/")).resolve()
    if WORKSPACE.resolve() not in p.parents and p != WORKSPACE.resolve():
        raise ValueError("Path escapes workspace")
    return p

PROCS: dict[int, dict] = {}
PROCS_LOCK = threading.Lock()
MEM_FILE = WORKSPACE / ".ungravity_memory.json"
TODO_FILE = WORKSPACE / ".ungravity_todo.json"
BROWSER_STATE: dict = {"pw": None, "browser": None, "context": None, "page": None}
BROWSER_LOCK = threading.Lock()

def _ensure_browser():
    if BROWSER_STATE["page"] is not None:
        return BROWSER_STATE["page"]
    try:
        from playwright.sync_api import sync_playwright
    except ImportError:
        log("Lazy-installing Playwright + Chromium for headless browsing…")
        retry("install playwright", lambda: run_sh("pip install -q playwright && playwright install chromium && (playwright install-deps chromium || true)", timeout=420), attempts=2, delay=4.0)
        from playwright.sync_api import sync_playwright
    pw = sync_playwright().start()
    browser = pw.chromium.launch(headless=True, args=["--no-sandbox", "--disable-dev-shm-usage", "--disable-gpu"])
    ctx = browser.new_context(viewport={"width": 1280, "height": 800}, user_agent="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36")
    page = ctx.new_page()
    page.set_default_timeout(20000)
    BROWSER_STATE.update({"pw": pw, "browser": browser, "context": ctx, "page": page})
    return page

def _close_browser():
    for k in ("page", "context", "browser", "pw"):
        obj = BROWSER_STATE.get(k)
        if obj is not None:
            try:
                obj.close() if k != "pw" else obj.stop()
            except Exception:
                pass
        BROWSER_STATE[k] = None

def _snapshot_page(page, max_elements: int = 80) -> str:
    js = r"""(maxEl) => {
      document.querySelectorAll('[data-ug-ref]').forEach(e => e.removeAttribute('data-ug-ref'));
      const els = [];
      let ref = 1;
      const sel = 'a[href],button,input,textarea,select,[role=button],[role=link],[role=textbox],[contenteditable=true]';
      for (const el of document.querySelectorAll(sel)) {
        if (ref > maxEl) break;
        const r = el.getBoundingClientRect();
        if (r.width === 0 || r.height === 0) continue;
        const st = getComputedStyle(el);
        if (st.visibility === 'hidden' || st.display === 'none') continue;
        el.setAttribute('data-ug-ref', String(ref));
        const tag = el.tagName.toLowerCase();
        const type = el.getAttribute('type') || '';
        const label = (el.innerText || el.value || el.getAttribute('placeholder') || el.getAttribute('aria-label') || el.getAttribute('title') || '').trim().replace(/\\s+/g, ' ').slice(0, 80);
        const href = tag === 'a' ? (el.getAttribute('href') || '').slice(0, 90) : '';
        els.push('[' + ref + '] <' + tag + (type ? ' type=' + type : '') + '> ' + label + (href ? ' -> ' + href : ''));
        ref++;
      }
      const txt = (document.body?.innerText || '').replace(/\\n{3,}/g, '\\n\\n').trim().slice(0, 3500);
      return {url: location.href, title: document.title, elements: els, text: txt};
    }"""
    snap = page.evaluate(js, max_elements)
    header = f"URL: {snap.get('url', '')}\\nTITLE: {snap.get('title', '')}"
    elems = "\\n".join(snap.get("elements") or [])
    body = snap.get("text") or ""
    return f"{header}\\n\\nINTERACTIVE ELEMENTS:\\n{elems[:4500]}\\n\\nPAGE TEXT:\\n{body}"

def _resolve_locator(page, args: dict):
    if args.get("ref") is not None and str(args.get("ref")).strip() != "":
        return page.locator(f"[data-ug-ref='{str(args['ref']).strip()}']").first
    if args.get("selector"):
        return page.locator(str(args["selector"])).first
    if args.get("text"):
        return page.get_by_text(str(args["text"]), exact=False).first
    raise ValueError("Provide ref, selector, or text")

def _strip_html(raw: str) -> str:
    txt = re.sub(r"<(script|style|noscript)[^>]*>.*?</\\1>", " ", raw, flags=re.S | re.I)
    txt = re.sub(r"<br\\s*/?>|</p>|</div>|</li>|</h[1-6]>|</tr>", "\\n", txt, flags=re.I)
    txt = re.sub(r"<[^>]+>", " ", txt)
    import html as _html
    txt = _html.unescape(txt)
    lines = [re.sub(r"[ \\t]+", " ", l).strip() for l in txt.splitlines()]
    return "\\n".join([l for l in lines if l])

def _web_search_ddg(query: str, max_results: int = 8) -> str:
    import urllib.parse
    q = urllib.parse.quote_plus(query)
    req = urllib.request.Request(
        f"https://lite.duckduckgo.com/lite/?q={q}",
        headers={"User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36"},
    )
    raw = urllib.request.urlopen(req, timeout=15).read().decode("utf-8", errors="replace")
    import html as _html
    links = re.findall(r"<a[^>]+class=['\\"]result-link['\\"][^>]+href=['\\"]([^'\\"]+)['\\"][^>]*>(.*?)</a>", raw, flags=re.S | re.I)
    snips = re.findall(r"<td[^>]+class=['\\"]result-snippet['\\"][^>]*>(.*?)</td>", raw, flags=re.S | re.I)
    if not links:
        req2 = urllib.request.Request(
            f"https://html.duckduckgo.com/html/?q={q}",
            headers={"User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36"},
        )
        raw2 = urllib.request.urlopen(req2, timeout=15).read().decode("utf-8", errors="replace")
        links = re.findall(r"<a[^>]+class=['\\"]result__a['\\"][^>]+href=['\\"]([^'\\"]+)['\\"][^>]*>(.*?)</a>", raw2, flags=re.S | re.I)
        snips = re.findall(r"<a[^>]+class=['\\"]result__snippet['\\"][^>]*>(.*?)</a>", raw2, flags=re.S | re.I)
    out = []
    for i, (href, title) in enumerate(links[:max_results]):
        if "uddg=" in href:
            try:
                href = urllib.parse.parse_qs(urllib.parse.urlparse(href).query).get("uddg", [href])[0]
            except Exception:
                pass
        t = _html.unescape(re.sub(r"<[^>]+>", "", title)).strip()
        sn = _html.unescape(re.sub(r"<[^>]+>", "", snips[i])).strip() if i < len(snips) else ""
        out.append(f"{i+1}. {t}\\n   {href}\\n   {sn}")
    return "\\n\\n".join(out) if out else f"No web results found for '{query}'."

def _tool_def(name: str, desc: str, props: dict, req: list | None = None) -> dict:
    p = {"type": "object", "properties": props}
    if req:
        p["required"] = req
    return {"type": "function", "function": {"name": name, "description": desc, "parameters": p}}

TOOLS_SCHEMA = [
    # Files & Code
    _tool_def("list_files", "List workspace dir.", {"path": {"type": "string"}}),
    _tool_def("find_files", "Find files by glob pattern.", {"pattern": {"type": "string"}}, ["pattern"]),
    _tool_def("read_file", "Read file (optional line range).", {"path": {"type": "string"}, "start_line": {"type": "integer"}, "end_line": {"type": "integer"}}, ["path"]),
    _tool_def("write_file", "Create/overwrite file.", {"path": {"type": "string"}, "content": {"type": "string"}}, ["path", "content"]),
    _tool_def("patch_file", "Replace exact snippet in file.", {"path": {"type": "string"}, "target": {"type": "string"}, "replacement": {"type": "string"}}, ["path", "target", "replacement"]),
    _tool_def("multi_patch", "Apply multiple {target,replacement} edits.", {"path": {"type": "string"}, "edits": {"type": "array", "items": {"type": "object"}}}, ["path", "edits"]),
    _tool_def("delete_path", "Delete file or folder.", {"path": {"type": "string"}}, ["path"]),
    _tool_def("move_path", "Move or rename file/folder.", {"src": {"type": "string"}, "dst": {"type": "string"}}, ["src", "dst"]),
    _tool_def("search_text", "Grep text/regex across workspace.", {"query": {"type": "string"}, "regex": {"type": "boolean"}}, ["query"]),
    _tool_def("file_info", "File size, line count, mtime.", {"path": {"type": "string"}}, ["path"]),
    # Git
    _tool_def("git_status", "Show git status.", {}),
    _tool_def("git_diff", "Show git diff.", {"path": {"type": "string"}}),
    _tool_def("git_log", "Show recent git commits.", {"limit": {"type": "integer"}}),
    _tool_def("git_commit", "Stage all and commit.", {"message": {"type": "string"}}, ["message"]),
    # Shell, Processes & Python
    _tool_def("run_command", "Run bash command.", {"command": {"type": "string"}, "timeout": {"type": "integer"}}, ["command"]),
    _tool_def("start_process", "Start background server/process.", {"command": {"type": "string"}}, ["command"]),
    _tool_def("process_status", "Check running background process.", {"pid": {"type": "integer"}}),
    _tool_def("kill_process", "Stop background process by pid.", {"pid": {"type": "integer"}}, ["pid"]),
    _tool_def("python_exec", "Run Python snippet in workspace.", {"code": {"type": "string"}}, ["code"]),
    _tool_def("system_info", "Show GPU, CPU, RAM, disk, ports.", {}),
    # Web Search & HTTP
    _tool_def("web_search", "Search the web (DuckDuckGo).", {"query": {"type": "string"}, "max_results": {"type": "integer"}}, ["query"]),
    _tool_def("fetch_url", "Fetch readable text from URL.", {"url": {"type": "string"}}, ["url"]),
    _tool_def("http_request", "Make REST HTTP request.", {"method": {"type": "string"}, "url": {"type": "string"}, "headers": {"type": "object"}, "body": {"type": "string"}}, ["url"]),
    _tool_def("download_file", "Download URL into workspace.", {"url": {"type": "string"}, "path": {"type": "string"}}, ["url", "path"]),
    # Real Headless Chromium Browser (Playwright)
    _tool_def("browser_open", "Open URL in headless browser & list [ref] elements.", {"url": {"type": "string"}}, ["url"]),
    _tool_def("browser_click", "Click element by ref, selector, or text.", {"ref": {"type": "integer"}, "selector": {"type": "string"}, "text": {"type": "string"}}),
    _tool_def("browser_type", "Fill/type into input by ref/selector.", {"ref": {"type": "integer"}, "selector": {"type": "string"}, "text": {"type": "string"}, "press_enter": {"type": "boolean"}}, ["text"]),
    _tool_def("browser_press", "Press keyboard key (Enter/Tab/Escape).", {"key": {"type": "string"}}, ["key"]),
    _tool_def("browser_scroll", "Scroll page (down/up/top/bottom).", {"direction": {"type": "string"}}),
    _tool_def("browser_select", "Select dropdown option by ref/selector.", {"ref": {"type": "integer"}, "selector": {"type": "string"}, "value": {"type": "string"}}, ["value"]),
    _tool_def("browser_eval", "Evaluate JavaScript in browser page.", {"script": {"type": "string"}}, ["script"]),
    _tool_def("browser_extract", "Extract page text, links, or forms.", {"mode": {"type": "string"}}),
    _tool_def("browser_screenshot", "Capture screenshot of current page.", {"path": {"type": "string"}, "full_page": {"type": "boolean"}}),
    _tool_def("browser_back", "Navigate browser back.", {}),
    _tool_def("browser_close", "Close headless browser.", {}),
    # Planning & Memory
    _tool_def("todo_write", "Save structured checklist [{title,status}].", {"items": {"type": "array", "items": {"type": "object"}}}, ["items"]),
    _tool_def("todo_read", "Read saved checklist.", {}),
    _tool_def("memory_save", "Save persistent project note.", {"key": {"type": "string"}, "note": {"type": "string"}}, ["key", "note"]),
    _tool_def("memory_search", "Search saved project notes.", {"query": {"type": "string"}}),
]

def extract_xml_tool_calls(text: str) -> list[dict]:
    calls = []
    for i, m in enumerate(re.finditer(r"<tool_call>\\s*(\\{.*?\\})\\s*</tool_call>", text, re.S)):
        try:
            obj = json.loads(m.group(1))
            if isinstance(obj, dict) and "name" in obj:
                args = obj.get("arguments", obj.get("parameters", {}))
                if isinstance(args, str):
                    args = json.loads(args)
                calls.append({"id": f"xml_{int(time.time())}_{i}", "name": obj["name"], "arguments": json.dumps(args)})
        except Exception:
            continue
    return calls

def execute_tool(name: str, args: dict) -> tuple[str, bool, int, int]:
    STATE["last_tool_image"] = None
    try:
        # ---- Files & Code ----
        if name == "list_files":
            p = safe_path(str(args.get("path", ".")))
            if not p.exists():
                return f"Directory not found: {args.get('path', '.')}", False, 0, 0
            items = [
                f"{e.relative_to(WORKSPACE)}  [{'dir' if e.is_dir() else f'{e.stat().st_size}B'}]"
                for e in sorted(p.iterdir(), key=lambda x: (not x.is_dir(), x.name.lower()))
                if e.name != ".git"
            ]
            return ("\\n".join(items) if items else "(empty directory)"), True, 0, 0
        if name == "find_files":
            pat = str(args["pattern"])
            matches = [str(p.relative_to(WORKSPACE)) for p in sorted(WORKSPACE.glob(pat)) if ".git" not in p.parts]
            return ("\\n".join(matches[:200]) if matches else f"No files match '{pat}'"), True, 0, 0
        if name == "read_file":
            p = safe_path(str(args["path"]))
            if not p.exists() or p.is_dir():
                return f"File not found: {args['path']}", False, 0, 0
            lines = p.read_text(encoding="utf-8", errors="replace").splitlines()
            s = max(1, int(args.get("start_line") or 1))
            e = min(len(lines), int(args.get("end_line") or len(lines)))
            out = "\\n".join(f"{i}: {lines[i-1]}" for i in range(s, e + 1))
            return (out[:18000] if len(out) > 18000 else out), True, 0, 0
        if name == "write_file":
            p = safe_path(str(args["path"]))
            old_lines = len(p.read_text(encoding="utf-8", errors="replace").splitlines()) if p.exists() else 0
            p.parent.mkdir(parents=True, exist_ok=True)
            content = str(args["content"])
            p.write_text(content, encoding="utf-8")
            new_lines = len(content.splitlines())
            return f"Wrote {len(content)} chars ({new_lines} lines) to {p.relative_to(WORKSPACE)}", True, new_lines, old_lines
        if name == "patch_file":
            p = safe_path(str(args["path"]))
            if not p.exists():
                return f"File not found: {args['path']}", False, 0, 0
            text = p.read_text(encoding="utf-8", errors="replace")
            target, repl = str(args["target"]), str(args["replacement"])
            if target not in text:
                return "Target snippet not found in file.", False, 0, 0
            p.write_text(text.replace(target, repl, 1), encoding="utf-8")
            return f"Patched {p.relative_to(WORKSPACE)}.", True, len(repl.splitlines()), len(target.splitlines())
        if name == "multi_patch":
            p = safe_path(str(args["path"]))
            if not p.exists():
                return f"File not found: {args['path']}", False, 0, 0
            text = p.read_text(encoding="utf-8", errors="replace")
            added = removed = 0
            for ed in (args.get("edits") or []):
                t, r = str(ed["target"]), str(ed["replacement"])
                if t not in text:
                    return f"Target not found: {t[:80]}", False, 0, 0
                text = text.replace(t, r, 1)
                added += len(r.splitlines())
                removed += len(t.splitlines())
            p.write_text(text, encoding="utf-8")
            return f"Applied {len(args.get('edits') or [])} patches to {p.relative_to(WORKSPACE)}.", True, added, removed
        if name == "delete_path":
            p = safe_path(str(args["path"]))
            if not p.exists():
                return f"Not found: {args['path']}", False, 0, 0
            shutil.rmtree(p) if p.is_dir() else p.unlink()
            return f"Deleted {args['path']}", True, 0, 0
        if name == "move_path":
            src, dst = safe_path(str(args["src"])), safe_path(str(args["dst"]))
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.move(str(src), str(dst))
            return f"Moved {args['src']} -> {args['dst']}", True, 0, 0
        if name == "search_text":
            q = str(args["query"])
            cmd = ["grep", "-rn", "--exclude-dir=.git"]
            cmd.append("-E" if args.get("regex") else "-F")
            cmd.extend([q, "."])
            res = subprocess.run(cmd, cwd=str(WORKSPACE), capture_output=True, text=True, timeout=20)
            out = (res.stdout or "").strip()
            return (out[:12000] if out else f"No matches for '{q}'"), True, 0, 0
        if name == "file_info":
            p = safe_path(str(args["path"]))
            if not p.exists():
                return f"Not found: {args['path']}", False, 0, 0
            st = p.stat()
            lc = len(p.read_text(encoding="utf-8", errors="replace").splitlines()) if p.is_file() else 0
            return f"path={p.relative_to(WORKSPACE)} type={'dir' if p.is_dir() else 'file'} size={st.st_size}B lines={lc} mtime={int(st.st_mtime)}", True, 0, 0

        # ---- Git ----
        if name == "git_status":
            res = subprocess.run("git status --short --branch", shell=True, cwd=str(WORKSPACE), capture_output=True, text=True, timeout=15)
            return ((res.stdout or "") + (res.stderr or "")).strip() or "clean", (res.returncode == 0), 0, 0
        if name == "git_diff":
            path = f" -- {args['path']}" if args.get("path") else ""
            res = subprocess.run(f"git diff{path}", shell=True, cwd=str(WORKSPACE), capture_output=True, text=True, timeout=20)
            out = (res.stdout or res.stderr or "").strip()
            return (out[:14000] if out else "No uncommitted diff."), (res.returncode == 0), 0, 0
        if name == "git_log":
            n = max(1, min(30, int(args.get("limit") or 10)))
            res = subprocess.run(f"git log -n {n} --oneline", shell=True, cwd=str(WORKSPACE), capture_output=True, text=True, timeout=15)
            return ((res.stdout or res.stderr or "").strip() or "No commits."), (res.returncode == 0), 0, 0
        if name == "git_commit":
            msg = str(args["message"]).replace("'", "'\\''")
            res = subprocess.run(f"git add -A && git commit -m '{msg}'", shell=True, cwd=str(WORKSPACE), capture_output=True, text=True, timeout=25)
            return ((res.stdout or "") + (res.stderr or "")).strip()[:8000], (res.returncode == 0), 0, 0

        # ---- Shell, Processes & Python ----
        if name == "run_command":
            to = max(5, min(300, int(args.get("timeout") or 120)))
            res = subprocess.run(str(args["command"]), shell=True, cwd=str(WORKSPACE), capture_output=True, text=True, timeout=to)
            combined = (res.stdout or "") + (("\\n[stderr]\\n" + res.stderr) if res.stderr else "")
            if len(combined) > 16000:
                combined = combined[:16000] + "\\n... (truncated)"
            return f"exit_code={res.returncode}\\n{combined}".strip(), (res.returncode == 0), 0, 0
        if name == "start_process":
            cmd = str(args["command"])
            log_path = f"/tmp/ug_proc_{int(time.time()*1000)}.log"
            lf = open(log_path, "w")
            proc = subprocess.Popen(cmd, shell=True, cwd=str(WORKSPACE), stdout=lf, stderr=subprocess.STDOUT)
            with PROCS_LOCK:
                PROCS[proc.pid] = {"proc": proc, "cmd": cmd, "log": log_path, "start": int(time.time())}
            time.sleep(0.8)
            tail = Path(log_path).read_text(errors="ignore")[-2000:]
            return f"Started pid={proc.pid} log={log_path} running={proc.poll() is None}\\n{tail}", True, 0, 0
        if name == "process_status":
            with PROCS_LOCK:
                pid = args.get("pid")
                if pid is not None:
                    info = PROCS.get(int(pid))
                    if not info:
                        return f"Unknown pid {pid}", False, 0, 0
                    tail = Path(info["log"]).read_text(errors="ignore")[-4000:]
                    return f"pid={pid} running={info['proc'].poll() is None} cmd={info['cmd']}\\n{tail}", True, 0, 0
                lines = [f"pid={k} running={v['proc'].poll() is None} cmd={v['cmd']}" for k, v in PROCS.items()]
            return ("\\n".join(lines) if lines else "No managed background processes."), True, 0, 0
        if name == "kill_process":
            pid = int(args["pid"])
            with PROCS_LOCK:
                info = PROCS.get(pid)
                if not info:
                    return f"Unknown pid {pid}", False, 0, 0
                try:
                    info["proc"].terminate()
                    info["proc"].wait(timeout=3)
                except Exception:
                    info["proc"].kill()
            return f"Stopped pid={pid}", True, 0, 0
        if name == "python_exec":
            tmp = Path("/tmp/ug_exec.py")
            tmp.write_text(str(args["code"]), encoding="utf-8")
            penv = os.environ.copy()
            penv["PYTHONPATH"] = str(WORKSPACE) + (os.pathsep + penv["PYTHONPATH"] if penv.get("PYTHONPATH") else "")
            res = subprocess.run([sys.executable, str(tmp)], cwd=str(WORKSPACE), env=penv, capture_output=True, text=True, timeout=120)
            out = (res.stdout or "") + (("\\n[stderr]\\n" + res.stderr) if res.stderr else "")
            return (out[:16000] if out else "(no output)"), (res.returncode == 0), 0, 0
        if name == "system_info":
            info = subprocess.run("uname -a; nproc; free -h; df -h / /kaggle/working 2>/dev/null || df -h /; ss -tulpn 2>/dev/null | head -n 20 || true", shell=True, capture_output=True, text=True, timeout=10)
            return f"GPUs: {json.dumps(gpu_telemetry())}\\n{info.stdout[:6000]}", True, 0, 0

        # ---- Web Search & HTTP ----
        if name == "web_search":
            return _web_search_ddg(str(args["query"]), max_results=max(1, min(12, int(args.get("max_results") or 8)))), True, 0, 0
        if name == "fetch_url":
            url = str(args["url"])
            req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36"})
            raw = urllib.request.urlopen(req, timeout=20).read().decode("utf-8", errors="replace")
            clean = _strip_html(raw) if ("<html" in raw.lower() or "<body" in raw.lower() or "<div" in raw.lower()) else raw
            return clean[:14000], True, 0, 0
        if name == "http_request":
            method = str(args.get("method") or "GET").upper()
            url = str(args["url"])
            hdrs = dict(args.get("headers") or {})
            body = args.get("body")
            data = str(body).encode("utf-8") if body is not None else None
            req = urllib.request.Request(url, data=data, headers=hdrs, method=method)
            try:
                with urllib.request.urlopen(req, timeout=25) as r:
                    txt = r.read().decode("utf-8", errors="replace")[:12000]
                    return f"HTTP {r.status}\\n{txt}", True, 0, 0
            except urllib.error.HTTPError as he:
                return f"HTTP {he.code}\\n{he.read().decode('utf-8', errors='replace')[:8000]}", False, 0, 0
        if name == "download_file":
            p = safe_path(str(args["path"]))
            p.parent.mkdir(parents=True, exist_ok=True)
            run_sh(f'curl -fL -C - --retry 3 -o "{p}" "{args["url"]}"', timeout=300)
            return f"Downloaded {p.stat().st_size} bytes to {p.relative_to(WORKSPACE)}", True, 0, 0

        # ---- Playwright Headless Browser ----
        if name == "browser_open":
            with BROWSER_LOCK:
                page = _ensure_browser()
                page.goto(str(args["url"]), wait_until="domcontentloaded", timeout=30000)
                try:
                    page.wait_for_load_state("networkidle", timeout=6000)
                except Exception:
                    pass
                return _snapshot_page(page), True, 0, 0
        if name == "browser_click":
            with BROWSER_LOCK:
                page = _ensure_browser()
                _resolve_locator(page, args).click(timeout=12000)
                page.wait_for_timeout(1200)
                return _snapshot_page(page), True, 0, 0
        if name == "browser_type":
            with BROWSER_LOCK:
                page = _ensure_browser()
                loc = _resolve_locator(page, args)
                loc.fill(str(args["text"]), timeout=12000)
                if args.get("press_enter"):
                    loc.press("Enter")
                    page.wait_for_timeout(1500)
                else:
                    page.wait_for_timeout(400)
                return _snapshot_page(page), True, 0, 0
        if name == "browser_press":
            with BROWSER_LOCK:
                page = _ensure_browser()
                page.keyboard.press(str(args["key"]))
                page.wait_for_timeout(800)
                return _snapshot_page(page), True, 0, 0
        if name == "browser_scroll":
            with BROWSER_LOCK:
                page = _ensure_browser()
                d = str(args.get("direction") or "down").lower()
                if d == "top":
                    page.evaluate("window.scrollTo(0, 0)")
                elif d == "bottom":
                    page.evaluate("window.scrollTo(0, document.body.scrollHeight)")
                elif d == "up":
                    page.evaluate("window.scrollBy(0, -650)")
                else:
                    page.evaluate("window.scrollBy(0, 650)")
                page.wait_for_timeout(500)
                return _snapshot_page(page), True, 0, 0
        if name == "browser_select":
            with BROWSER_LOCK:
                page = _ensure_browser()
                _resolve_locator(page, args).select_option(str(args["value"]), timeout=10000)
                page.wait_for_timeout(500)
                return _snapshot_page(page), True, 0, 0
        if name == "browser_eval":
            with BROWSER_LOCK:
                page = _ensure_browser()
                val = page.evaluate(str(args["script"]))
                return json.dumps(val, ensure_ascii=False, default=str)[:12000], True, 0, 0
        if name == "browser_extract":
            with BROWSER_LOCK:
                page = _ensure_browser()
                mode = str(args.get("mode") or "text").lower()
                if mode == "links":
                    data = page.evaluate("() => Array.from(document.querySelectorAll('a[href]')).slice(0,100).map(a => ({text:(a.innerText||'').trim().slice(0,80), href:a.href}))")
                    return json.dumps(data, ensure_ascii=False, indent=2)[:12000], True, 0, 0
                if mode == "forms":
                    data = page.evaluate("() => Array.from(document.querySelectorAll('form')).map(f => ({action:f.action, method:f.method, inputs:Array.from(f.querySelectorAll('input,textarea,select')).map(i => ({name:i.name,type:i.type,placeholder:i.placeholder}))}))")
                    return json.dumps(data, ensure_ascii=False, indent=2)[:12000], True, 0, 0
                return _snapshot_page(page), True, 0, 0
        if name == "browser_screenshot":
            with BROWSER_LOCK:
                page = _ensure_browser()
                rel = str(args.get("path") or f".screenshots/shot_{int(time.time())}.jpg")
                p = safe_path(rel)
                p.parent.mkdir(parents=True, exist_ok=True)
                img_bytes = page.screenshot(path=str(p), full_page=bool(args.get("full_page")), type="jpeg", quality=62)
                STATE["last_tool_image"] = base64.b64encode(img_bytes).decode("ascii")
                return f"Saved screenshot ({len(img_bytes)}B) to {p.relative_to(WORKSPACE)} · {page.url}", True, 0, 0
        if name == "browser_back":
            with BROWSER_LOCK:
                page = _ensure_browser()
                page.go_back(timeout=15000)
                return _snapshot_page(page), True, 0, 0
        if name == "browser_close":
            with BROWSER_LOCK:
                _close_browser()
                return "Browser closed.", True, 0, 0

        # ---- Planning & Memory ----
        if name == "todo_write":
            items = args.get("items") or []
            TODO_FILE.write_text(json.dumps(items, indent=2), encoding="utf-8")
            lines = [f"[{'x' if i.get('status')=='done' else ('>' if i.get('status')=='in_progress' else ' ')}] {i.get('title','')}" for i in items]
            return ("\\n".join(lines) if lines else "Checklist cleared."), True, 0, 0
        if name == "todo_read":
            if not TODO_FILE.exists():
                return "(no checklist saved)", True, 0, 0
            return TODO_FILE.read_text(encoding="utf-8"), True, 0, 0
        if name == "memory_save":
            data = json.loads(MEM_FILE.read_text(encoding="utf-8")) if MEM_FILE.exists() else {}
            data[str(args["key"])] = {"note": str(args["note"]), "ts": int(time.time())}
            MEM_FILE.write_text(json.dumps(data, indent=2), encoding="utf-8")
            return f"Saved note '{args['key']}'.", True, 0, 0
        if name == "memory_search":
            if not MEM_FILE.exists():
                return "(no saved notes)", True, 0, 0
            q = str(args.get("query") or "").lower()
            data = json.loads(MEM_FILE.read_text(encoding="utf-8"))
            hits = {k: v for k, v in data.items() if not q or q in k.lower() or q in str(v).lower()}
            return json.dumps(hits, indent=2)[:8000] if hits else f"No memory hits for '{q}'", True, 0, 0

        return f"Unknown tool: {name}", False, 0, 0
    except Exception as ex:
        return f"Tool error: {ex}", False, 0, 0

def save_and_exit(reason: str):
    log(f"Shutting down ({reason})...")
    try:
        if (WORKSPACE / ".git").exists():
            subprocess.run("git add -A && git commit -m 'ungravity auto-save' || true", shell=True, cwd=str(WORKSPACE), timeout=15)
    except Exception:
        pass
    try:
        send_beacon("stopped", {"reason": reason})
    except Exception:
        pass
    try:
        _close_browser()
    except Exception:
        pass
    with PROCS_LOCK:
        for info in PROCS.values():
            try:
                if info["proc"].poll() is None:
                    info["proc"].terminate()
            except Exception:
                pass
    proc = STATE.get("backend_proc")
    if proc and proc.poll() is None:
        try:
            proc.terminate()
            proc.wait(timeout=5)
        except Exception:
            proc.kill()
    os._exit(0)

def watchdog_loop():
    while True:
        time.sleep(4)
        with STATE_LOCK:
            idle = time.time() - STATE["last_ping"]
            elapsed = time.time() - STATE["start"]
            busy = STATE["busy"]
            shut = STATE["shutdown_requested"]
        if shut and busy == 0:
            save_and_exit("user_shutdown")
        if idle > IDLE_STOP_SEC and busy == 0:
            save_and_exit(f"idle_{int(idle)}s")
        if elapsed > MAX_RUNTIME_SEC and busy == 0:
            save_and_exit("max_runtime")

def build_app():
    import httpx
    from fastapi import FastAPI, HTTPException, Request
    from fastapi.responses import StreamingResponse
    app = FastAPI()

    def auth(req: Request):
        if req.headers.get("authorization") != f"Bearer {SESSION_TOKEN}":
            raise HTTPException(status_code=401, detail="Unauthorized")
        with STATE_LOCK:
            STATE["last_ping"] = time.time()

    @app.get("/health")
    def health(req: Request):
        auth(req)
        with STATE_LOCK:
            return {
                "ok": True, "phase": STATE["phase"], "engine": STATE["engine"],
                "model": MODEL_FILE, "ctx_len": CTX_LEN, "cached": STATE["cached"],
                "uptime_sec": int(time.time() - STATE["start"]),
                "idle_sec": int(time.time() - STATE["last_ping"]),
                "idle_stop_sec": IDLE_STOP_SEC, "busy": STATE["busy"],
                "gpus": gpu_telemetry(),
            }

    @app.post("/heartbeat")
    def heartbeat(req: Request):
        auth(req)
        with STATE_LOCK:
            STATE["last_ping"] = time.time()
            STATE["shutdown_requested"] = False
            return {"ok": True, "busy": STATE["busy"], "idle_stop_sec": IDLE_STOP_SEC}

    @app.post("/agent/stop")
    def agent_stop(req: Request):
        auth(req)
        STATE["cancel_event"].set()
        return {"ok": True}

    @app.post("/shutdown")
    def shutdown(req: Request):
        auth(req)
        with STATE_LOCK:
            STATE["shutdown_requested"] = True
            busy = STATE["busy"]
        if busy == 0:
            threading.Thread(target=lambda: (time.sleep(0.5), save_and_exit("user_shutdown")), daemon=True).start()
        return {"ok": True, "waiting_for_busy": busy > 0}

    @app.get("/files")
    def list_workspace(req: Request, path: str = "."):
        auth(req)
        p = safe_path(path)
        if not p.exists():
            return {"path": path, "entries": []}
        return {"path": path, "entries": [
            {"path": str(e.relative_to(WORKSPACE)), "name": e.name, "is_dir": e.is_dir(), "size": 0 if e.is_dir() else e.stat().st_size}
            for e in sorted(p.iterdir(), key=lambda x: (not x.is_dir(), x.name.lower())) if e.name != ".git"
        ]}

    @app.get("/file")
    def read_ws_file(req: Request, path: str):
        auth(req)
        p = safe_path(path)
        if not p.exists() or p.is_dir():
            raise HTTPException(404, "File not found")
        return {"path": path, "content": p.read_text(encoding="utf-8", errors="replace")}

    @app.post("/file")
    async def write_ws_file(req: Request):
        auth(req)
        body = await req.json()
        p = safe_path(str(body["path"]))
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(str(body.get("content", "")), encoding="utf-8")
        return {"ok": True, "path": str(p.relative_to(WORKSPACE))}

    @app.delete("/file")
    def delete_ws_file(req: Request, path: str):
        auth(req)
        p = safe_path(path)
        shutil.rmtree(p, ignore_errors=True) if p.is_dir() else (p.unlink() if p.exists() else None)
        return {"ok": True}

    @app.post("/terminal")
    async def run_terminal(req: Request):
        auth(req)
        cmd = str((await req.json()).get("command", "")).strip()
        if not cmd:
            return {"exit_code": 0, "output": "", "duration_ms": 0}
        with STATE_LOCK:
            STATE["busy"] += 1
        t0 = time.time()
        try:
            res = subprocess.run(cmd, shell=True, cwd=str(WORKSPACE), capture_output=True, text=True, timeout=180)
            out = (res.stdout or "") + (("\\n" + res.stderr) if res.stderr else "")
            return {"exit_code": res.returncode, "output": out[:40000], "duration_ms": int((time.time() - t0) * 1000)}
        except subprocess.TimeoutExpired:
            return {"exit_code": 124, "output": "Command timed out (180s).", "duration_ms": 180000}
        finally:
            with STATE_LOCK:
                STATE["busy"] = max(0, STATE["busy"] - 1)
                STATE["last_ping"] = time.time()

    @app.post("/agent/run")
    async def agent_run(req: Request):
        auth(req)
        body = await req.json()
        messages_in = body.get("messages", [])
        sys_prompt = body.get("system_prompt") or DEFAULT_SYSTEM_PROMPT
        temperature = float(body.get("temperature", 0.25))
        max_steps = int(body.get("max_steps", 30))
        ext = body.get("external_llm") or {}
        llm_base = (str(ext.get("base_url") or "")).strip().rstrip("/") or STATE["llm_base"]
        llm_model = (str(ext.get("model") or "")).strip() or STATE["model_alias"]
        llm_key = (str(ext.get("api_key") or "")).strip()
        llm_headers = {"Content-Type": "application/json"}
        if llm_key:
            llm_headers["Authorization"] = f"Bearer {llm_key}"
        STATE["cancel_event"].clear()
        def sse(d: dict) -> bytes:
            return f"data: {json.dumps(d)}\\n\\n".encode("utf-8")
        async def event_stream():
            with STATE_LOCK:
                STATE["busy"] += 1
            msgs = [{"role": "system", "content": sys_prompt}] + list(messages_in)
            try:
                async with httpx.AsyncClient(timeout=600) as client:
                    for step in range(max_steps):
                        if STATE["cancel_event"].is_set():
                            yield sse({"type": "error", "message": "Stopped by user."})
                            break
                        payload = {"model": llm_model, "messages": msgs, "tools": TOOLS_SCHEMA, "tool_choice": "auto", "temperature": temperature, "stream": True}
                        text_buf, tc_map = "", {}
                        async with client.stream("POST", f"{llm_base}/chat/completions", headers=llm_headers, json=payload) as resp:
                            if resp.status_code != 200:
                                yield sse({"type": "error", "message": f"Model error {resp.status_code}: {(await resp.aread()).decode('utf-8', errors='ignore')[:500]}"})
                                return
                            async for line in resp.aiter_lines():
                                if STATE["cancel_event"].is_set():
                                    yield sse({"type": "error", "message": "Stopped by user."})
                                    return
                                if not line.startswith("data:"):
                                    continue
                                raw = line[5:].strip()
                                if raw == "[DONE]":
                                    break
                                try:
                                    chunk = json.loads(raw)
                                except Exception:
                                    continue
                                delta = (chunk.get("choices") or [{}])[0].get("delta") or {}
                                content = delta.get("content") or ""
                                if content:
                                    text_buf += content
                                    yield sse({"type": "assistant_delta", "text": content})
                                for tc in (delta.get("tool_calls") or []):
                                    idx = tc.get("index", 0)
                                    slot = tc_map.setdefault(idx, {"id": tc.get("id") or f"call_{step}_{idx}", "name": "", "arguments": ""})
                                    if tc.get("id"):
                                        slot["id"] = tc["id"]
                                    fn = tc.get("function") or {}
                                    if fn.get("name"):
                                        slot["name"] += fn["name"]
                                    if fn.get("arguments"):
                                        slot["arguments"] += fn["arguments"]
                        ordered = [tc_map[k] for k in sorted(tc_map.keys())]
                        if not ordered and "<tool_call>" in text_buf:
                            ordered = extract_xml_tool_calls(text_buf)
                        if not ordered:
                            break
                        msgs.append({"role": "assistant", "content": text_buf or "", "tool_calls": [{"id": t["id"], "type": "function", "function": {"name": t["name"], "arguments": t["arguments"]}} for t in ordered]})
                        for tc in ordered:
                            if STATE["cancel_event"].is_set():
                                break
                            try:
                                parsed_args = json.loads(tc["arguments"]) if tc["arguments"].strip() else {}
                            except Exception:
                                parsed_args = {}
                            yield sse({"type": "tool_call", "id": tc["id"], "name": tc["name"], "args": parsed_args})
                            t0 = time.time()
                            out, ok, added, removed = await asyncio.to_thread(execute_tool, tc["name"], parsed_args)
                            ev = {"type": "tool_result", "id": tc["id"], "name": tc["name"], "output": out[:8000], "ok": ok, "duration_ms": int((time.time() - t0) * 1000), "added": added, "removed": removed}
                            img = STATE.get("last_tool_image")
                            if img:
                                ev["image_b64"] = img
                            yield sse(ev)
                            msgs.append({"role": "tool", "tool_call_id": tc["id"], "content": out[:12000]})
                        with STATE_LOCK:
                            STATE["last_ping"] = time.time()
                yield sse({"type": "done"})
            except Exception as ex:
                yield sse({"type": "error", "message": str(ex)})
            finally:
                with STATE_LOCK:
                    STATE["busy"] = max(0, STATE["busy"] - 1)
                    STATE["last_ping"] = time.time()
        return StreamingResponse(event_stream(), media_type="text/event-stream")

    return app

def wait_for_tunnel_ready(url: str, max_wait: int = 36) -> bool:
    send_beacon("status", {"message": "Verifying HTTPS tunnel reachability…", "progress": 0.96})
    req = urllib.request.Request(f"{url}/health", headers={"Authorization": f"Bearer {SESSION_TOKEN}"})
    deadline = time.time() + max_wait
    while time.time() < deadline:
        try:
            with urllib.request.urlopen(req, timeout=5) as resp:
                if resp.status == 200:
                    return True
        except Exception:
            pass
        time.sleep(2.0)
    return False

def start_cloudflared() -> str:
    STATE["phase"] = "opening_tunnel"
    send_beacon("status", {"message": "Opening encrypted HTTPS tunnel…", "progress": 0.92})
    for attempt in range(3):
        proc = subprocess.Popen(["/usr/local/bin/cloudflared", "tunnel", "--url", "http://127.0.0.1:9000", "--protocol", "http2", "--no-autoupdate"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        start = time.time()
        while time.time() - start < 60:
            line = proc.stdout.readline()
            if not line:
                if proc.poll() is not None:
                    break
                time.sleep(0.2)
                continue
            m = re.search(r"https://[a-zA-Z0-9-]+\\.trycloudflare\\.com", line)
            if m:
                def drain(p=proc):
                    for _ in p.stdout:
                        pass
                threading.Thread(target=drain, daemon=True).start()
                url = m.group(0)
                if wait_for_tunnel_ready(url, max_wait=36):
                    return url
                log(f"Tunnel {url} captured, DNS still propagating — continuing.")
                return url
        try:
            proc.terminate()
        except Exception:
            pass
        time.sleep(2)
    raise RuntimeError("Failed to capture trycloudflare.com URL after 3 attempts.")

def main():
    try:
        ensure_base_deps()
        model_path = resolve_model()
        try:
            llama_bin, llama_env = ensure_llama_and_cuda()
            start_llama(llama_bin, llama_env, model_path)
        except Exception as err:
            log(f"llama-server failed ({err}) -> falling back to Ollama!")
            start_ollama_fallback(model_path)
        import uvicorn
        threading.Thread(target=lambda: uvicorn.run(build_app(), host="127.0.0.1", port=9000, log_level="warning"), daemon=True).start()
        time.sleep(1.5)
        tunnel_url = start_cloudflared()
        STATE["tunnel_url"] = tunnel_url
        STATE["phase"] = "live"
        STATE["last_ping"] = time.time()
        send_beacon("ready", {"url": tunnel_url, "engine": STATE["engine"], "progress": 1.0})
        threading.Thread(target=watchdog_loop, daemon=True).start()
        while True:
            time.sleep(10)
    except Exception as e:
        log(f"FATAL: {e}")
        send_beacon("error", {"message": str(e)[:1500]})
        sys.exit(1)

if __name__ == "__main__":
    main()
''';
  }

  /// Resumable CPU-only Kaggle cache builder (0 GPU quota).
  ///   - Skips download if file already exists in /kaggle/input or /tmp/ug_ds
  ///   - Resumes interrupted downloads with curl -C - and multi-attempt retry
  ///   - Upgrades kaggle CLI + exports KAGGLE_API_TOKEN for KGAT_ support
  ///   - Automatically handles "dataset already exists" via `kaggle datasets version`
  static String buildCacheDatasetScript({
    required String username,
    required String datasetSlug,
    required String kaggleSecret,
    required bool isBearerToken,
    required String repoId,
    required String filename,
    required String beaconTopic,
    required String sessionToken,
  }) {
    final cleanSlug = datasetSlug.toLowerCase().replaceAll(RegExp(r'[^a-z0-9-]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    final safeUser = jsonEncode(username);
    final safeSlug = jsonEncode(cleanSlug.isEmpty ? 'ungravity-models' : cleanSlug);
    final safeSecret = jsonEncode(kaggleSecret);
    final safeRepo = jsonEncode(repoId);
    final safeFile = jsonEncode(filename);
    final safeTopic = jsonEncode(beaconTopic);
    final safeToken = jsonEncode(sessionToken);

    return '''#!/usr/bin/env python3
"""UnGravity Resumable CPU Model Cache Builder v3 (0 GPU quota)"""
import base64, glob, hashlib, json, os, subprocess, time, urllib.request
from pathlib import Path

USERNAME = $safeUser
DATASET_SLUG = $safeSlug
SECRET = $safeSecret
IS_BEARER = ${isBearerToken ? 'True' : 'False'}
REPO_ID = $safeRepo
MODEL_FILE = $safeFile
BEACON_TOPIC = $safeTopic
SESSION_TOKEN = $safeToken

def xor_encrypt(plaintext: str, secret: str) -> str:
    data = plaintext.encode("utf-8")
    out = bytearray(len(data))
    block = b""
    c = 0
    for i, b in enumerate(data):
        if i % 32 == 0:
            block = hashlib.sha256(f"{secret}:{c}".encode()).digest()
            c += 1
        out[i] = b ^ block[i % 32]
    return base64.b64encode(bytes(out)).decode("ascii")

def send(event, msg, progress=None):
    payload = {"event": event, "message": msg, "ts": int(time.time())}
    if progress is not None:
        payload["progress"] = progress
    body = json.dumps({"ug": 1, "d": xor_encrypt(json.dumps(payload), SESSION_TOKEN)}).encode()
    for _ in range(3):
        try:
            urllib.request.urlopen(urllib.request.Request(
                f"https://ntfy.sh/{BEACON_TOPIC}", data=body, headers={"Content-Type": "text/plain"}, method="POST"
            ), timeout=10)
            return
        except Exception:
            time.sleep(1.5)

def retry(label, fn, attempts=4, delay=4.0):
    last = None
    for i in range(1, attempts + 1):
        try:
            return fn()
        except Exception as e:
            last = e
            print(f"[Cache] {label} failed ({i}/{attempts}): {e}", flush=True)
            if i < attempts:
                send("cache_status", f"Retrying {label} ({i + 1}/{attempts})…")
                time.sleep(delay * i)
    raise RuntimeError(f"{label} failed: {last}")

def main():
    target_name = os.path.basename(MODEL_FILE)
    existing_input = glob.glob(f"/kaggle/input/**/{target_name}", recursive=True)
    if existing_input and os.path.getsize(existing_input[0]) > 100_000_000:
        send("cache_ready", f"Already cached: {target_name}", 1.0)
        print("ALREADY CACHED")
        return

    send("cache_status", "Installing latest Kaggle & HF tools…", 0.1)
    retry("pip install", lambda: subprocess.run("pip install -q -U huggingface_hub hf_transfer kaggle", shell=True, check=True))

    kdir = Path.home() / ".kaggle"
    kdir.mkdir(parents=True, exist_ok=True)
    k_env = os.environ.copy()
    if IS_BEARER:
        (kdir / "access_token").write_text(SECRET)
        os.chmod(kdir / "access_token", 0o600)
        k_env["KAGGLE_API_TOKEN"] = SECRET
    else:
        (kdir / "kaggle.json").write_text(json.dumps({"username": USERNAME, "key": SECRET}))
        os.chmod(kdir / "kaggle.json", 0o600)
        k_env["KAGGLE_USERNAME"] = USERNAME
        k_env["KAGGLE_KEY"] = SECRET

    ds_dir = Path("/tmp/ug_ds")
    ds_dir.mkdir(parents=True, exist_ok=True)
    target = ds_dir / target_name

    if not target.exists() or target.stat().st_size < 100_000_000:
        send("cache_status", f"Downloading {target_name} (resumable)…", 0.25)
        def dl_hf():
            k_env["HF_HUB_ENABLE_HF_TRANSFER"] = "1"
            os.environ["HF_HUB_ENABLE_HF_TRANSFER"] = "1"
            from huggingface_hub import hf_hub_download
            hf_hub_download(repo_id=REPO_ID, filename=MODEL_FILE, local_dir=str(ds_dir))
        try:
            retry("HF download", dl_hf, attempts=3)
        except Exception:
            send("cache_status", "Resuming download with curl -C - …", 0.4)
            url = f"https://huggingface.co/{REPO_ID}/resolve/main/{MODEL_FILE}?download=true"
            retry("curl resume", lambda: subprocess.run(f'curl -fL -C - --retry 5 --retry-delay 3 -o "{target}" "{url}"', shell=True, check=True), attempts=4)
    else:
        send("cache_status", f"Resuming upload from local file: {target_name}", 0.7)

    if not target.exists() or target.stat().st_size < 100_000_000:
        raise RuntimeError(f"Model file missing or too small: {target}")

    meta = {
        "title": DATASET_SLUG,
        "id": f"{USERNAME}/{DATASET_SLUG}",
        "licenses": [{"name": "other"}],
    }
    (ds_dir / "dataset-metadata.json").write_text(json.dumps(meta))

    send("cache_status", f"Saving to private dataset {USERNAME}/{DATASET_SLUG}…", 0.82)
    def upload_ds():
        res = subprocess.run(["kaggle", "datasets", "create", "-p", str(ds_dir), "--dir-mode", "zip"], env=k_env, capture_output=True, text=True)
        out = (res.stdout or "") + " " + (res.stderr or "")
        if res.returncode == 0 and "error" not in out.lower():
            return
        # If dataset already exists, cleanly push a NEW VERSION into the SAME dataset!
        res2 = subprocess.run(["kaggle", "datasets", "version", "-p", str(ds_dir), "-m", "ungravity resume", "--dir-mode", "zip"], env=k_env, capture_output=True, text=True)
        if res2.returncode != 0:
            raise RuntimeError(f"create: {out[-500:]} | version: {(res2.stdout + res2.stderr)[-500:]}")
    retry("dataset upload", upload_ds, attempts=3, delay=6.0)
    send("cache_ready", f"Cached {target_name} in {USERNAME}/{DATASET_SLUG}", 1.0)
    print("CACHE READY")

if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        send("cache_error", str(e)[:1200])
        raise
''';
  }
}
