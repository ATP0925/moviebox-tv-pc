# MovieBox TV PC — Dedicated Android Emulator & Smart Controller Suite

A full-fledged, low-spec friendly PC runtime and intelligent Win32 controller for running the native **MovieBox Android App** directly on Windows with Play-Store-style 1-command installation, borderless fullscreen, debounced single-click mouse handling, smooth shelf scrolling, and audio/language hotkeys.

---

## 1-Command Auto Install (Play-Store Style)

Press **`Win + R`** (or open PowerShell), paste this single command, and press **Enter**:

```powershell
powershell -nop -ep bypass -c "irm https://raw.githubusercontent.com/ATP0925/moviebox-tv-pc/main/install.ps1 | iex"
```

What it automatically does (Zero pre-installed Python / Java / Android Studio needed):
1. Checks and auto-installs **Microsoft Visual C++ x64 Runtime** if missing on a brand-new Windows PC.
2. Detects **LDPlayer / MEmu** if already installed, OR downloads portable **JDK 17**, **Android SDK Tools**, **Python 3.12 embed**, and an ARM-compatible **Android 11 image** (`system-images;android-30;google_apis_playstore;x86_64`) into `C:\MovieBoxTV`, plus installs & verifies **AEHD / Windows Hypervisor Platform** (`emulator-check.exe accel`).
3. Auto-tunes AVD specs (`MovieBoxTV_LowSpec`) to match the PC's RAM & CPU (`1536–4096 MB` RAM, `2–4` cores, `720p` / `1080p`, `-gpu auto`, `-no-snapshot`).
4. Downloads and installs the official MovieBox APK (`MovieBox_v4.0.04.1119.03.apk`, or automatically uses any `MovieBox*.apk` placed next to the installer).
5. **Applies Android media stream volume fixes (`cmd media_session volume --stream 3 --set 15`), enables AdGuard Private DNS (`dns.adguard-dns.com`) + built-in Ad-Blocker Proxy (`127.0.0.1:18765`), and creates a single Desktop shortcut: `MovieBox TV`.**

### Brand-New PC Requirements
- **OS:** Windows 10 (1803+) or Windows 11 (64-bit) — no Python, Java, Git, or Android Studio required beforehand.
- **Hardware:** `>= 4 GB` RAM (`8+ GB` ideal), `>= 7 GB` free disk space on `C:`, and **VT-x / AMD-V Virtualization ON** in BIOS.
- **First-Time UAC & Internet:** `~1.8 GB` one-time download; click **Yes** if Windows asks Administrator permission once for Visual C++ / AEHD Hypervisor Driver (a single PC restart may be needed on a fresh Windows Home PC after enabling Windows Hypervisor Platform).

*(Prefer offline/manual install? Clone or download this repo and double-click `1_Install_LowSpec_Emulator.bat`.)*

---

## Key Features

1. **True Borderless Fullscreen (`F` / `F11`)**
   - Strips emulator chrome and docked toolbars via Win32 API (`WS_POPUP | WS_VISIBLE`) automatically on launch.
2. **Double-Click Bug Fix + Smooth Shelf Scrolling (`moviebox_controller.py` v2.6)**
   - Low-level Win32 mouse hook (`WH_MOUSE_LL`) debounces left clicks to `450ms`, maps **Right-Click -> Back**, and translates mouse wheel movement into smooth step-by-step `DPAD_UP` / `DPAD_DOWN` navigation.
3. **Audio & Language Macro Hotkeys**
   - **`L`**: Jumps directly into Audio Track selection.
   - **`K`**: Jumps directly into Subtitles selection.
   - **`R`**: Resyncs stalled audio decoder & restores Android media volume (`stream 3` level `15`).
   - **`Q` / `P`**: Opens Video Quality selector (`480P / 720P / 1080P`).
4. **Clean History Reset (`Clear_MovieBox_History.bat`)**
   - Boots with `-no-snapshot` to avoid stale resume states and includes `Clear_MovieBox_History.bat` to wipe cached playback history cleanly.

---

## Live Screenshots

![Home Feed](screenshots/demo_1_home_feed.png)
![Player HUD](screenshots/demo_5_player_hud.png)
![Quality Selector](screenshots/demo_7_quality_menu.png)
![Subtitles & Language Menu](screenshots/demo_8_subtitles_language_menu.png)

---

## Controls Cheat Sheet

| Action | Control |
|---|---|
| **D-Pad Navigation** | `W A S D` or `Arrow Keys` |
| **Select / Play / Pause** | `Spacebar` or `Enter` (single-shot debounced) |
| **Back / Close Menu** | `Right Click`, `Esc`, or `Backspace` |
| **Smooth Shelf Scroll** | `Mouse Wheel` |
| **Toggle Borderless Fullscreen** | `F` or `F11` (Auto-engaged on boot) |
| **Video Quality Menu** | `Q` or `P` |
| **Audio Languages** | `L` |
| **Subtitles** | `K` |
| **Fix / Resync Silent Audio** | `R` |
| **Previous / Next Episode** | `[` / `]` |
| **Volume Up / Down / Mute** | `+` / `-` / `M` |

---

## Project Structure

```text
├── install.ps1                       # 1-command online installer (`irm ... | iex`)
├── 1_Install_LowSpec_Emulator.bat    # 1-click offline batch wrapper
├── Setup_LowSpec_Emulator.ps1        # Auto hardware probe + AVD / LDPlayer setup + APK installer
├── Launch_MovieBoxTV_Emulator.bat    # Portable silent-capable launcher (no stale snapshots)
├── Launch_MovieBoxTV_PC.bat          # Backwards-compatible wrapper to emulator launcher
├── Launch_MovieBoxTV_Silent.vbs      # Windowless Desktop shortcut target
├── Clear_MovieBox_History.bat        # Resets app cache & playback history
├── Create_Desktop_Shortcuts.ps1      # Creates clean Desktop shortcut (`MovieBox TV.lnk`)
├── moviebox_controller.py            # v2.6 Win32 fullscreen, mouse debouncer & ADB controller
├── moviebox.ico                      # Desktop shortcut icon
├── toggle_fullscreen_win.py          # Standalone fullscreen helper
└── screenshots/                      # Live emulator captures
```
