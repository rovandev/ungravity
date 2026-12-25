# UnGravity

Autonomous Android coding agent powered by **Kaggle GPU T4 × 2 (32 GB VRAM)**.

- **Auto-Provisions & Auto-Starts:** Binds directly with your Kaggle account (`KGAT_` token or `kaggle.json`), pushes your private agent notebook via Kaggle's official API, and launches `llama-server` (`--jinja`, Dual-T4 tensor split) with an encrypted per-session tunnel.
- **Busy-Aware Auto-Stop:** Pings `/heartbeat` while the app is open. When you leave, the Kaggle watchdog waits for any in-flight response to finish, saves git changes (if initialized), and calls `os._exit(0)` so Kaggle stops billing GPU quota immediately.
- **4-Tab Workspace:**
  - **Agent:** Streaming Markdown, copyable code/diff blocks, collapsible live tool cards (`list_files`, `read_file`, `write_file`, `patch_file`, `search_text`, `run_command`), and animated 4-stage boot timeline.
  - **Files:** Live `/kaggle/working/project` file browser & editor (create, edit, save, delete).
  - **Console:** Remote bash shell + live Dual-T4 VRAM/Temp/Utilization telemetry & weekly GPU quota bar.
  - **Runtime:** Model picker (`Qwen3-Coder 30B-A3B` abliterated MoE, `Qwen3.8 27B` abliterated, or custom HF GGUF), context window (`8K–64K`), Auto-Wake / Auto-Stop controls, one-tap CPU Model Cache builder (0 GPU quota), and generated worker script inspector.

## Download

- **Direct Download (Android ARM64, 19.1 MB):** [Download UnGravity-arm64-v8a.apk](https://github.com/rovandev/ungravity/raw/main/releases/UnGravity-arm64-v8a.apk)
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
