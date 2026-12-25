import 'dart:convert';

class KaggleWorkerScript {
  /// Bulletproof self-contained Python agent worker for Kaggle GPU T4 x2.
  ///
  /// Fixes ALL common Kaggle container runtime errors:
  ///   1. libcudart.so.12 / libcublas.so.12 missing -> auto-discovers CUDA libs,
  ///      installs nvidia-cuda-runtime-cu12 + nvidia-cublas-cu12, adds all
  ///      nvidia/*/lib dirs to LD_LIBRARY_PATH, and verifies with `ldd`.
  ///   2. If llama-server still fails (driver mismatch, CUDA 13 conflict, OOM, etc.)
  ///      -> AUTOMATICALLY falls back to Ollama (self-contained CUDA bundle!).
  ///   3. Exact HF filename lookup + cached /kaggle/input zero-copy load.
  ///   4. Parses both structured `delta.tool_calls` AND fallback `<tool_call>` XML blocks.
  ///   5. Busy-aware idle watchdog + auto-commit + safe shutdown for both llama-server & Ollama.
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
"""UnGravity Autonomous Kaggle Worker v2 (Self-healing CUDA + Ollama fallback)"""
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
    "logs": [],
}
STATE_LOCK = threading.Lock()

def log(msg):
    line = f"[UnGravity {time.strftime('%H:%M:%S')}] {msg}"
    print(line, flush=True)
    with STATE_LOCK:
        STATE["logs"].append(line)
        if len(STATE["logs"]) > 200:
            STATE["logs"] = STATE["logs"][-200:]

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
    try:
        req = urllib.request.Request(
            f"https://ntfy.sh/{BEACON_TOPIC}",
            data=body,
            headers={"Content-Type": "text/plain"},
            method="POST",
        )
        urllib.request.urlopen(req, timeout=10)
    except Exception as e:
        log(f"Beacon warning ({event}): {e}")

def run_sh(cmd: str, check=True, timeout=600):
    log(f"\$ {cmd}")
    return subprocess.run(cmd, shell=True, check=check, timeout=timeout)

def collect_cuda_lib_dirs() -> list[str]:
    dirs = set()
    # Direct known locations
    for pattern in (
        "/tmp/llama",
        "/tmp/llama/**",
        "/usr/local/cuda*/lib64",
        "/usr/local/cuda*/targets/x86_64-linux/lib",
        "/usr/lib/x86_64-linux-gnu",
        "/opt/conda/lib",
        "/opt/conda/lib/python*/site-packages/nvidia/*/lib",
        "/usr/local/lib/python*/dist-packages/nvidia/*/lib",
        "/usr/local/lib/python*/site-packages/nvidia/*/lib",
    ):
        for p in glob.glob(pattern, recursive=("**" in pattern)):
            if os.path.isdir(p):
                dirs.add(p)
    # Site-packages nvidia/*/lib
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
    # Keep only dirs that contain at least one .so file to keep LD_LIBRARY_PATH tidy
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
    send_beacon("status", {"message": "Installing runtime packages..."})
    run_sh("pip install -q fastapi uvicorn httpx huggingface_hub hf_transfer")

    if not Path("/usr/local/bin/cloudflared").exists():
        run_sh(
            "curl -sSL https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64 "
            "-o /usr/local/bin/cloudflared && chmod +x /usr/local/bin/cloudflared"
        )

def ensure_llama_and_cuda() -> tuple[str, dict]:
    llama_dir = Path("/tmp/llama")
    llama_dir.mkdir(parents=True, exist_ok=True)
    llama_bin = llama_dir / "llama-server"

    if not llama_bin.exists():
        send_beacon("status", {"message": "Fetching prebuilt CUDA llama-server..."})
        rel = json.loads(urllib.request.urlopen(
            "https://api.github.com/repos/ai-dock/llama.cpp-cuda/releases/latest", timeout=25
        ).read().decode())
        assets = rel.get("assets", [])
        picked = None
        for pref in ("cuda-12.8", "cuda-12.6", "cuda-12.4", "cuda-12", "cuda-11"):
            for a in assets:
                n = a.get("name", "").lower()
                if pref in n and ("amd64" in n or "x86_64" in n) and n.endswith(".tar.gz"):
                    picked = a["browser_download_url"]
                    break
            if picked:
                break
        if not picked:
            raise RuntimeError("No compatible ai-dock/llama.cpp-cuda asset found.")
        log(f"Downloading llama.cpp: {picked}")
        run_sh(f'curl -sSL "{picked}" | tar -xz -C /tmp/llama --strip-components=1')
        found = glob.glob("/tmp/llama/**/llama-server", recursive=True)
        if not found:
            raise RuntimeError("llama-server binary not found after extracting tarball.")
        real_bin = Path(found[0])
        if real_bin != llama_bin:
            # Copy binary AND keep sibling .so libraries in /tmp/llama
            for item in real_bin.parent.iterdir():
                dst = llama_dir / item.name
                if not dst.exists() and item.is_file():
                    shutil.copy2(item, dst)
        run_sh("chmod +x /tmp/llama/llama-server")

    # Ensure CUDA 12 runtime shared libraries (libcudart.so.12, libcublas.so.12, libcublasLt.so.12) exist
    lib_dirs = collect_cuda_lib_dirs()
    env = os.environ.copy()
    env["LD_LIBRARY_PATH"] = ":".join(lib_dirs + ([env["LD_LIBRARY_PATH"]] if env.get("LD_LIBRARY_PATH") else []))

    def check_missing_libs(run_env) -> list[str]:
        try:
            out = subprocess.check_output(["ldd", str(llama_bin)], env=run_env, text=True, stderr=subprocess.STDOUT)
            return [line.strip() for line in out.splitlines() if "not found" in line]
        except Exception as e:
            log(f"ldd warning: {e}")
            return []

    missing = check_missing_libs(env)
    if missing:
        log("Missing shared libraries detected: " + " | ".join(missing))
        send_beacon("status", {"message": "Installing CUDA 12 runtime libs (libcudart/cublas)..."})
        run_sh("pip install -q nvidia-cuda-runtime-cu12 nvidia-cublas-cu12 nvidia-cuda-nvrtc-cu12", check=False)
        # Re-scan all site-packages & symlink any lib*.so.12 into /tmp/llama for absolute safety
        lib_dirs = collect_cuda_lib_dirs()
        for d in lib_dirs:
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
        missing2 = check_missing_libs(env)
        if missing2:
            log("Still missing after cu12 pip install: " + " | ".join(missing2))
            raise RuntimeError("Missing CUDA libs: " + "; ".join(missing2))

    # Double-check binary runs cleanly (--version) before loading a 18 GB model
    subprocess.run([str(llama_bin), "--version"], env=env, check=True, capture_output=True, text=True, timeout=15)
    log("llama-server CUDA check PASSED!")
    return str(llama_bin), env

def resolve_model() -> str:
    STATE["phase"] = "loading_model"
    target_name = os.path.basename(MODEL_FILE)
    matches = glob.glob(f"/kaggle/input/**/{target_name}", recursive=True)
    if matches:
        STATE["cached"] = True
        log(f"Found cached model in /kaggle/input: {matches[0]}")
        send_beacon("status", {"message": f"Using cached model: {target_name}"})
        return matches[0]
    STATE["cached"] = False
    log(f"Downloading {REPO_ID}/{MODEL_FILE} via hf_transfer...")
    send_beacon("status", {"message": f"Downloading {target_name} from HF..."})
    os.environ["HF_HUB_ENABLE_HF_TRANSFER"] = "1"
    from huggingface_hub import hf_hub_download
    path = hf_hub_download(repo_id=REPO_ID, filename=MODEL_FILE, local_dir=str(MODELS_DIR))
    return path

def start_llama(llama_bin: str, llama_env: dict, model_path: str):
    STATE["phase"] = "loading_model"
    STATE["engine"] = "llama-server"
    STATE["model_path"] = model_path
    STATE["model_alias"] = "ungravity-coder"
    STATE["llm_base"] = "http://127.0.0.1:8080/v1"
    send_beacon("status", {"message": "Loading model on Dual T4 (llama-server)..."})

    cmd = [
        llama_bin,
        "-m", model_path,
        "--host", "127.0.0.1",
        "--port", "8080",
        "-ngl", "99",
        "--tensor-split", "1,1",
        "-c", str(CTX_LEN),
        "--jinja",
        "--alias", "ungravity-coder",
    ]
    log("Starting llama-server: " + " ".join(cmd))
    proc = subprocess.Popen(cmd, env=llama_env, stdout=open("/tmp/llama.log", "w"), stderr=subprocess.STDOUT)
    STATE["backend_proc"] = proc

    for _ in range(180):
        if proc.poll() is not None:
            tail = Path("/tmp/llama.log").read_text(errors="ignore")[-2000:]
            raise RuntimeError(f"llama-server exited early:\\n{tail}")
        try:
            with urllib.request.urlopen("http://127.0.0.1:8080/health", timeout=2) as r:
                if r.status == 200:
                    log("llama-server is READY!")
                    return
        except Exception:
            pass
        time.sleep(1)
    raise RuntimeError("Timed out waiting for llama-server /health")

def start_ollama_fallback(model_path: str):
    """Self-contained CUDA fallback — bundles its own CUDA runtime libs."""
    STATE["phase"] = "loading_model"
    STATE["engine"] = "ollama"
    STATE["model_alias"] = "ungravity-coder"
    STATE["llm_base"] = "http://127.0.0.1:11434/v1"
    send_beacon("status", {"message": "Switching to Ollama engine (bundled CUDA)..."})
    log("Falling back to Ollama...")

    if not shutil.which("ollama"):
        run_sh("curl -fsSL https://ollama.com/install.sh | sh")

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

    send_beacon("status", {"message": "Importing GGUF into Ollama (Dual T4)..."})
    modelfile = Path("/tmp/Modelfile")
    modelfile.write_text(f"FROM {model_path}\\nPARAMETER num_ctx {CTX_LEN}\\n")
    res = subprocess.run(["ollama", "create", "ungravity-coder", "-f", str(modelfile)], env=oenv, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"ollama create failed: {res.stderr[-1500:]}")
    # Warm up model onto VRAM so first chat is snappy
    try:
        req = urllib.request.Request(
            "http://127.0.0.1:11434/api/generate",
            data=json.dumps({"model": "ungravity-coder", "prompt": "", "keep_alive": "2h"}).encode(),
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        urllib.request.urlopen(req, timeout=120)
    except Exception:
        pass
    log("Ollama fallback is READY!")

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
                    "index": int(parts[0]),
                    "name": parts[1],
                    "mem_used_mb": int(float(parts[2])),
                    "mem_total_mb": int(float(parts[3])),
                    "util_pct": int(float(parts[4])),
                    "temp_c": int(float(parts[5])),
                })
    except Exception:
        pass
    return gpus

def safe_path(rel: str) -> Path:
    p = (WORKSPACE / rel.lstrip("/")).resolve()
    if WORKSPACE.resolve() not in p.parents and p != WORKSPACE.resolve():
        raise ValueError("Path escapes workspace")
    return p

# ── Agent Tools ──
TOOLS_SCHEMA = [
    {
        "type": "function",
        "function": {
            "name": "list_files",
            "description": "List files and directories inside the workspace.",
            "parameters": {"type": "object", "properties": {"path": {"type": "string", "description": "Relative path (default '.')"}}},
        },
    },
    {
        "type": "function",
        "function": {
            "name": "read_file",
            "description": "Read a text file inside the workspace.",
            "parameters": {
                "type": "object",
                "properties": {"path": {"type": "string"}, "start_line": {"type": "integer"}, "end_line": {"type": "integer"}},
                "required": ["path"],
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "write_file",
            "description": "Create or overwrite a file in the workspace.",
            "parameters": {
                "type": "object",
                "properties": {"path": {"type": "string"}, "content": {"type": "string"}},
                "required": ["path", "content"],
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "patch_file",
            "description": "Replace an exact target snippet inside a file with new content.",
            "parameters": {
                "type": "object",
                "properties": {"path": {"type": "string"}, "target": {"type": "string"}, "replacement": {"type": "string"}},
                "required": ["path", "target", "replacement"],
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "search_text",
            "description": "Search for a text pattern across workspace files.",
            "parameters": {"type": "object", "properties": {"query": {"type": "string"}}, "required": ["query"]},
        },
    },
    {
        "type": "function",
        "function": {
            "name": "run_command",
            "description": "Run a shell command inside /kaggle/working/project.",
            "parameters": {"type": "object", "properties": {"command": {"type": "string"}}, "required": ["command"]},
        },
    },
]

def extract_xml_tool_calls(text: str) -> list[dict]:
    """Fallback parser if a GGUF template prints <tool_call>{...}</tool_call> as text."""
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
    """Returns (output, ok, lines_added, lines_removed)."""
    try:
        if name == "list_files":
            p = safe_path(str(args.get("path", ".")))
            if not p.exists():
                return f"Directory not found: {args.get('path', '.')}", False, 0, 0
            items = []
            for entry in sorted(p.iterdir(), key=lambda x: (not x.is_dir(), x.name.lower())):
                if entry.name == ".git":
                    continue
                kind = "dir" if entry.is_dir() else f"{entry.stat().st_size}B"
                items.append(f"{entry.relative_to(WORKSPACE)}  [{kind}]")
            return ("\\n".join(items) if items else "(empty directory)"), True, 0, 0

        if name == "read_file":
            p = safe_path(str(args["path"]))
            if not p.exists() or p.is_dir():
                return f"File not found: {args['path']}", False, 0, 0
            lines = p.read_text(encoding="utf-8", errors="replace").splitlines()
            s = max(1, int(args.get("start_line") or 1))
            e = min(len(lines), int(args.get("end_line") or len(lines)))
            sliced = [f"{i}: {lines[i-1]}" for i in range(s, e + 1)]
            out = "\\n".join(sliced)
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
            target = str(args["target"])
            replacement = str(args["replacement"])
            if target not in text:
                return "Target snippet not found in file.", False, 0, 0
            p.write_text(text.replace(target, replacement, 1), encoding="utf-8")
            return f"Patched {p.relative_to(WORKSPACE)}.", True, len(replacement.splitlines()), len(target.splitlines())

        if name == "search_text":
            q = str(args["query"])
            res = subprocess.run(["grep", "-rn", "--exclude-dir=.git", q, "."], cwd=str(WORKSPACE), capture_output=True, text=True, timeout=15)
            out = (res.stdout or "").strip()
            return (out[:10000] if out else f"No matches for '{q}'"), True, 0, 0

        if name == "run_command":
            cmd = str(args["command"])
            res = subprocess.run(cmd, shell=True, cwd=str(WORKSPACE), capture_output=True, text=True, timeout=120)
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
            idle = int(time.time() - STATE["last_ping"])
            uptime = int(time.time() - STATE["start"])
            busy = STATE["busy"]
        return {
            "ok": True,
            "phase": STATE["phase"],
            "engine": STATE["engine"],
            "model": MODEL_FILE,
            "ctx_len": CTX_LEN,
            "cached": STATE["cached"],
            "uptime_sec": uptime,
            "idle_sec": idle,
            "idle_stop_sec": IDLE_STOP_SEC,
            "busy": busy,
            "gpus": gpu_telemetry(),
        }

    @app.post("/heartbeat")
    def heartbeat(req: Request):
        auth(req)
        with STATE_LOCK:
            STATE["last_ping"] = time.time()
            STATE["shutdown_requested"] = False
            busy = STATE["busy"]
        return {"ok": True, "busy": busy, "idle_stop_sec": IDLE_STOP_SEC}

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
        entries = []
        for entry in sorted(p.iterdir(), key=lambda x: (not x.is_dir(), x.name.lower())):
            if entry.name == ".git":
                continue
            entries.append({
                "path": str(entry.relative_to(WORKSPACE)),
                "name": entry.name,
                "is_dir": entry.is_dir(),
                "size": 0 if entry.is_dir() else entry.stat().st_size,
            })
        return {"path": path, "entries": entries}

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
        if p.is_dir():
            shutil.rmtree(p, ignore_errors=True)
        elif p.exists():
            p.unlink()
        return {"ok": True}

    @app.post("/terminal")
    async def run_terminal(req: Request):
        auth(req)
        body = await req.json()
        cmd = str(body.get("command", "")).strip()
        if not cmd:
            return {"exit_code": 0, "output": "", "duration_ms": 0}
        with STATE_LOCK:
            STATE["busy"] += 1
        t0 = time.time()
        try:
            res = subprocess.run(cmd, shell=True, cwd=str(WORKSPACE), capture_output=True, text=True, timeout=180)
            out = (res.stdout or "") + (("\\n" + res.stderr) if res.stderr else "")
            return {
                "exit_code": res.returncode,
                "output": out[:40000],
                "duration_ms": int((time.time() - t0) * 1000),
            }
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
        user_messages = body.get("messages", [])
        sys_prompt = body.get("system_prompt") or DEFAULT_SYSTEM_PROMPT
        temperature = float(body.get("temperature", 0.25))
        max_steps = int(body.get("max_steps", 12))
        STATE["cancel_event"].clear()

        def sse(data: dict) -> bytes:
            return f"data: {json.dumps(data)}\\n\\n".encode("utf-8")

        async def event_stream():
            with STATE_LOCK:
                STATE["busy"] += 1
            messages = [{"role": "system", "content": sys_prompt}] + list(user_messages)
            try:
                async with httpx.AsyncClient(timeout=600) as client:
                    for step in range(max_steps):
                        if STATE["cancel_event"].is_set():
                            yield sse({"type": "error", "message": "Stopped by user."})
                            break

                        payload = {
                            "model": STATE["model_alias"],
                            "messages": messages,
                            "tools": TOOLS_SCHEMA,
                            "tool_choice": "auto",
                            "temperature": temperature,
                            "stream": True,
                        }
                        text_buf = ""
                        tool_calls_map: dict[int, dict] = {}

                        endpoint = f"{STATE['llm_base']}/chat/completions"
                        async with client.stream("POST", endpoint, json=payload) as resp:
                            if resp.status_code != 200:
                                err_txt = (await resp.aread()).decode("utf-8", errors="ignore")
                                yield sse({"type": "error", "message": f"Model error {resp.status_code}: {err_txt[:500]}"})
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
                                    slot = tool_calls_map.setdefault(idx, {"id": tc.get("id") or f"call_{step}_{idx}", "name": "", "arguments": ""})
                                    if tc.get("id"):
                                        slot["id"] = tc["id"]
                                    fn = tc.get("function") or {}
                                    if fn.get("name"):
                                        slot["name"] += fn["name"]
                                    if fn.get("arguments"):
                                        slot["arguments"] += fn["arguments"]

                        ordered = [tool_calls_map[k] for k in sorted(tool_calls_map.keys())]
                        if not ordered and "<tool_call>" in text_buf:
                            ordered = extract_xml_tool_calls(text_buf)

                        if not ordered:
                            break

                        messages.append({
                            "role": "assistant",
                            "content": text_buf or "",
                            "tool_calls": [
                                {"id": tc["id"], "type": "function", "function": {"name": tc["name"], "arguments": tc["arguments"]}}
                                for tc in ordered
                            ],
                        })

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
                            dur = int((time.time() - t0) * 1000)
                            yield sse({
                                "type": "tool_result",
                                "id": tc["id"],
                                "name": tc["name"],
                                "output": out[:8000],
                                "ok": ok,
                                "duration_ms": dur,
                                "added": added,
                                "removed": removed,
                            })
                            messages.append({"role": "tool", "tool_call_id": tc["id"], "content": out})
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

def start_cloudflared() -> str:
    STATE["phase"] = "opening_tunnel"
    send_beacon("status", {"message": "Opening encrypted HTTPS tunnel..."})
    for attempt in range(2):
        proc = subprocess.Popen(
            ["/usr/local/bin/cloudflared", "tunnel", "--url", "http://127.0.0.1:9000", "--no-autoupdate"],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
        )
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
                return m.group(0)
        log(f"cloudflared attempt {attempt + 1} timed out, retrying...")
        try:
            proc.terminate()
        except Exception:
            pass
    raise RuntimeError("Failed to capture trycloudflare.com URL after 2 attempts.")

def main():
    try:
        ensure_base_deps()
        model_path = resolve_model()

        # Primary: llama-server (with automatic CUDA 12 lib repair & ldd verification)
        # Fallback: Ollama (self-contained bundled CUDA runtime)
        try:
            llama_bin, llama_env = ensure_llama_and_cuda()
            start_llama(llama_bin, llama_env, model_path)
        except Exception as llama_err:
            log(f"llama-server failed ({llama_err}) -> trying Ollama fallback!")
            start_ollama_fallback(model_path)

        app = build_app()
        import uvicorn
        threading.Thread(
            target=lambda: uvicorn.run(app, host="127.0.0.1", port=9000, log_level="warning"),
            daemon=True,
        ).start()
        time.sleep(1.5)

        tunnel_url = start_cloudflared()
        STATE["tunnel_url"] = tunnel_url
        STATE["phase"] = "live"
        STATE["last_ping"] = time.time()
        log(f"READY ({STATE['engine']})! Tunnel URL: {tunnel_url}")
        send_beacon("ready", {"url": tunnel_url, "engine": STATE["engine"]})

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

  /// Generates a CPU-only Kaggle script (0 GPU quota) that caches the GGUF into a private dataset.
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
    final safeUser = jsonEncode(username);
    final safeSlug = jsonEncode(datasetSlug);
    final safeSecret = jsonEncode(kaggleSecret);
    final safeRepo = jsonEncode(repoId);
    final safeFile = jsonEncode(filename);
    final safeTopic = jsonEncode(beaconTopic);
    final safeToken = jsonEncode(sessionToken);

    return '''#!/usr/bin/env python3
"""UnGravity One-Time CPU Model Cache Builder (0 GPU quota used)"""
import base64, hashlib, json, os, subprocess, time, urllib.request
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

def send(event, msg):
    payload = {"event": event, "message": msg, "ts": int(time.time())}
    body = json.dumps({"ug": 1, "d": xor_encrypt(json.dumps(payload), SESSION_TOKEN)}).encode()
    try:
        urllib.request.urlopen(urllib.request.Request(
            f"https://ntfy.sh/{BEACON_TOPIC}", data=body, headers={"Content-Type": "text/plain"}, method="POST"
        ), timeout=10)
    except Exception:
        pass

def main():
    send("cache_status", "Installing huggingface_hub + hf_transfer + kaggle...")
    subprocess.run("pip install -q huggingface_hub hf_transfer kaggle", shell=True, check=True)

    kdir = Path.home() / ".kaggle"
    kdir.mkdir(parents=True, exist_ok=True)
    if IS_BEARER:
        (kdir / "access_token").write_text(SECRET)
        os.chmod(kdir / "access_token", 0o600)
    else:
        (kdir / "kaggle.json").write_text(json.dumps({"username": USERNAME, "key": SECRET}))
        os.chmod(kdir / "kaggle.json", 0o600)

    os.environ["HF_HUB_ENABLE_HF_TRANSFER"] = "1"
    ds_dir = Path("/tmp/ug_ds")
    ds_dir.mkdir(parents=True, exist_ok=True)

    send("cache_status", f"Downloading {MODEL_FILE} from Hugging Face...")
    from huggingface_hub import hf_hub_download
    hf_hub_download(repo_id=REPO_ID, filename=MODEL_FILE, local_dir=str(ds_dir))

    meta = {
        "title": DATASET_SLUG,
        "id": f"{USERNAME}/{DATASET_SLUG}",
        "licenses": [{"name": "other"}],
    }
    (ds_dir / "dataset-metadata.json").write_text(json.dumps(meta))

    send("cache_status", f"Uploading private dataset {USERNAME}/{DATASET_SLUG}...")
    res = subprocess.run(["kaggle", "datasets", "create", "-p", str(ds_dir)], capture_output=True, text=True)
    if res.returncode != 0:
        res2 = subprocess.run(["kaggle", "datasets", "version", "-p", str(ds_dir), "-m", "ungravity update"], capture_output=True, text=True)
        if res2.returncode != 0:
            raise RuntimeError(f"Dataset upload failed: {res.stderr} | {res2.stderr}")
    send("cache_ready", f"Cached {MODEL_FILE} into {USERNAME}/{DATASET_SLUG}!")
    print("CACHE READY")

if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        send("cache_error", str(e))
        raise
''';
  }
}
