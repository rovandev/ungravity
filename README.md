# UnGravity

Autonomous Android coding agent powered by **Kaggle GPU T4 × 2 (32 GB VRAM)**.

- **Auto-Provisions & Auto-Starts:** Binds directly with your Kaggle account (`KGAT_` token or `kaggle.json`), pushes your private agent notebook via Kaggle's official API, and launches `llama-server` (`--jinja`, Dual-T4 tensor split) with an encrypted per-session tunnel.
- **Same-Notebook Resume & Auto-Retry (v3.0.0):** Persists numeric Kaggle `kernelId` and in-flight job pointers so retries for both the GPU agent and the CPU cache builder **always update the same notebook** and re-attach/resume where they left off instead of throwing slug conflict errors. Includes exponential-backoff retries, resumable Hugging Face downloads (`hf_hub_download` + `curl -fL -C -`), and automatic `datasets version` fallback when updating your private cache dataset.
- **Self-Healing Runtime:** Auto-repairs missing `libcudart.so.12` on Kaggle images (`nvidia-cuda-runtime-cu12`, `nvidia-cublas-cu12`, `nvidia-cuda-nvrtc-cu12` + `ldd` check), automatically falls back to `ollama` if `llama-server` cannot start, and supports structured tool calling plus XML `<tool_call>` fallback.
- **Busy-Aware Auto-Stop:** Pings `/heartbeat` while the app is open. When you leave, the Kaggle watchdog waits for any in-flight response to finish, saves git changes (if initialized), and calls `os._exit(0)` so Kaggle stops billing GPU quota immediately.
- **Exact Antigravity Obsidian UI (Every Screen):**
  - **Agent & Drawer:** Pitch-obsidian `#0A0B0E` canvas, slide-out session drawer with multi-session history, minimal top bar, streaming Markdown, inline code chips, single-line expandable tool rows with `+A -R` diff counts, `N files changed` review bar, and floating rounded dark composer pill.
  - **Files:** Flat hairline-divided `/kaggle/working/project` file browser & full-bleed monospace editor.
  - **Console & Telemetry:** Underline-tabbed (`Shell` / `Telemetry`) remote bash stream with floating command capsule, live Dual-T4 VRAM/temp/utilization bars, engine/source status, and weekly GPU quota.
  - **Runtime & Settings:** Flat grouped rows with bottom-sheet pickers for model preset (`Qwen3-Coder 30B-A3B` abliterated MoE, `Qwen3.8 27B` abliterated, or custom HF GGUF), context window (`8K–64K`), system prompt, auto-lifecycle toggles, idle grace period, max runtime, resumable CPU model cache builder, worker script inspector, and manual tunnel override.

## Download

- **Direct Download (Android ARM64, ~19 MB):** [Download UnGravity-arm64-v8a.apk](https://github.com/rovandev/ungravity/raw/main/releases/UnGravity-arm64-v8a.apk)
- **Releases Page:** [GitHub Releases](https://github.com/rovandev/ungravity/releases/latest)

## Quick Setup (Android)

1. Download and install **`UnGravity.apk`** (allow *Install from unknown sources* if prompted).
2. Open [kaggle.com/settings](https://www.kaggle.com/settings) and confirm your **phone number is verified** (unlocks free `GPU T4 x2` + Internet).
3. Under **API Tokens**, click **Generate New Token** (`KGAT_...`) or download a legacy `kaggle.json`.
4. Open **UnGravity**, enter your Kaggle username + token, and tap **Verify & Bind Kaggle**.
5. *(Recommended, once)* Tap **Pre-cache Model on CPU (0 GPU quota)** to save the GGUF model to your private `<username>/ungravity-models` Kaggle Dataset for ~45-second future startups.
6. Tap **Wake UnGravity GPU** and start coding!

## Build from Source

```bash
flutter pub get
flutter test
flutter build apk --release
```

APK output: `build/app/outputs/flutter-apk/app-release.apk`.

## Notes

- Credentials are stored locally on your device using Android encrypted storage (`flutter_secure_storage`).
- Tunnel discovery uses a random per-session `ntfy.sh` topic whose payload is SHA-256 stream-masked with the session Bearer token.
- Remember to keep your Kaggle usage personal and within Kaggle's Terms of Service.
