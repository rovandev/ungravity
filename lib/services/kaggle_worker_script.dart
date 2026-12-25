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

TOOLS_SCHEMA = [
    {"type": "function", "function": {"name": "list_files", "description": "List files and directories inside the workspace.", "parameters": {"type": "object", "properties": {"path": {"type": "string"}}}}},
    {"type": "function", "function": {"name": "read_file", "description": "Read a text file inside the workspace.", "parameters": {"type": "object", "properties": {"path": {"type": "string"}, "start_line": {"type": "integer"}, "end_line": {"type": "integer"}}, "required": ["path"]}}},
    {"type": "function", "function": {"name": "write_file", "description": "Create or overwrite a file in the workspace.", "parameters": {"type": "object", "properties": {"path": {"type": "string"}, "content": {"type": "string"}}, "required": ["path", "content"]}}},
    {"type": "function", "function": {"name": "patch_file", "description": "Replace an exact target snippet inside a file.", "parameters": {"type": "object", "properties": {"path": {"type": "string"}, "target": {"type": "string"}, "replacement": {"type": "string"}}, "required": ["path", "target", "replacement"]}}},
    {"type": "function", "function": {"name": "search_text", "description": "Search text across workspace files.", "parameters": {"type": "object", "properties": {"query": {"type": "string"}}, "required": ["query"]}}},
    {"type": "function", "function": {"name": "run_command", "description": "Run a bash command in /kaggle/working/project.", "parameters": {"type": "object", "properties": {"command": {"type": "string"}}, "required": ["command"]}}},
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
    try:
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
        if name == "search_text":
            q = str(args["query"])
            res = subprocess.run(["grep", "-rn", "--exclude-dir=.git", q, "."], cwd=str(WORKSPACE), capture_output=True, text=True, timeout=15)
            out = (res.stdout or "").strip()
            return (out[:10000] if out else f"No matches for '{q}'"), True, 0, 0
        if name == "run_command":
            res = subprocess.run(str(args["command"]), shell=True, cwd=str(WORKSPACE), capture_output=True, text=True, timeout=120)
            combined = (res.stdout or "") + (("\\n[stderr]\\n" + res.stderr) if res.stderr else "")
            if len(combined) > 16000:
                combined = combined[:16000] + "\\n... (truncated)"
            return f"exit_code={res.returncode}\\n{combined}".strip(), (res.returncode == 0), 0, 0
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
        max_steps = int(body.get("max_steps", 12))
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
                        payload = {"model": STATE["model_alias"], "messages": msgs, "tools": TOOLS_SCHEMA, "tool_choice": "auto", "temperature": temperature, "stream": True}
                        text_buf, tc_map = "", {}
                        async with client.stream("POST", f"{STATE['llm_base']}/chat/completions", json=payload) as resp:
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
                            yield sse({"type": "tool_result", "id": tc["id"], "name": tc["name"], "output": out[:8000], "ok": ok, "duration_ms": int((time.time() - t0) * 1000), "added": added, "removed": removed})
                            msgs.append({"role": "tool", "tool_call_id": tc["id"], "content": out})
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
