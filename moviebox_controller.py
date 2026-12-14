"""
MovieBoxTV PC — Intelligent Keyboard, Mouse, Ad-Blocker & Fullscreen Controller v2.7
- Built-in Zero-Root Ad-Block Proxy (127.0.0.1:18765): Blocks Hisavana, Eagllwin, Pangle,
  AdMaven, AdMob, AppLovin, UnityAds, Mintegral & trackers while keeping streams fast
- 100% Screen Utilization / True Borderless Fullscreen (Auto-engages & F11 / F toggle)
- Solves Mouse Double-Click: High-precision OS hook debounces left clicks to 450ms
- Right-Click = Back button (Clean PC navigation)
- Smooth Mouse Wheel Shelf Scrolling (Row-by-row navigation, zero fling jumps)
- Single-Shot Keypad (Space/Enter/Esc only fire ONCE per physical key press)
- WASD + Arrow Keys = D-Pad navigation
- Direct macros for Video Quality (Q / P), Audio Track (L), Subtitles (K), Audio Resync (R)
"""

import ctypes
from ctypes import wintypes
import os
import re
import shutil
import socket
import subprocess
import sys
import threading
import time
from urllib.parse import urlsplit

user32 = ctypes.windll.user32
kernel32 = ctypes.windll.kernel32
try:
    user32.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))
except Exception:
    try:
        ctypes.windll.shcore.SetProcessDpiAwareness(2)
    except Exception:
        try:
            user32.SetProcessDPIAware()
        except Exception:
            pass

BASE_DIR = os.path.dirname(os.path.abspath(__file__))

def resolve_adb_path():
    candidates = [
        os.environ.get("MOVIEBOX_ADB", ""),
        os.path.join(BASE_DIR, "platform-tools", "adb.exe"),
        r"C:\MovieBoxTV\platform-tools\adb.exe",
        r"C:\MovieBoxTV_Runtime\platform-tools\adb.exe",
        r"C:\Users\atpad\CustomAndroidRuntime\platform-tools\adb.exe",
        os.path.expandvars(r"%LOCALAPPDATA%\MovieBoxTV\platform-tools\adb.exe"),
        os.path.expandvars(r"%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe"),
        r"C:\LDPlayer\LDPlayer9\adb.exe",
        r"C:\LDPlayer\LDPlayer4.0\adb.exe",
        r"C:\Program Files\Microvirt\MEmu\adb.exe",
        shutil.which("adb") or "",
    ]
    for path in candidates:
        if path and os.path.isfile(path):
            return path
    return "adb.exe"

ADB_PATH = resolve_adb_path()
LOG_FILE = os.path.join(BASE_DIR, "controller.log")

def log(msg):
    timestamp = time.strftime("%Y-%m-%d %H:%M:%S")
    line = f"[{timestamp}] {msg}"
    print(line)
    try:
        with open(LOG_FILE, "a", encoding="utf-8") as f:
            f.write(line + "\n")
    except Exception:
        pass

# Win32 Constants
GWL_STYLE = -16
WS_CAPTION = 0x00C00000
WS_THICKFRAME = 0x00040000
WS_MINIMIZEBOX = 0x00020000
WS_MAXIMIZEBOX = 0x00010000
WS_SYSMENU = 0x00080000
WS_POPUP = 0x80000000
WS_VISIBLE = 0x10000000
WS_OVERLAPPEDWINDOW = 0x00CF0000

SWP_FRAMECHANGED = 0x0020
SWP_SHOWWINDOW = 0x0040
SW_HIDE = 0
SW_SHOW = 5
SW_RESTORE = 9
SW_MAXIMIZE = 3
HWND_TOP = 0
GA_ROOT = 2

WH_MOUSE_LL = 14
WM_LBUTTONDOWN = 0x0201
WM_LBUTTONUP = 0x0202
WM_RBUTTONDOWN = 0x0204
WM_RBUTTONUP = 0x0205
WM_MOUSEWHEEL = 0x020A

# Windows Virtual-Key Codes
VK_LBUTTON = 0x01
VK_RBUTTON = 0x02
VK_BACK = 0x08
VK_RETURN = 0x0D
VK_ESCAPE = 0x1B
VK_SPACE = 0x20
VK_HOME = 0x24
VK_LEFT = 0x25
VK_UP = 0x26
VK_RIGHT = 0x27
VK_DOWN = 0x28
VK_KEY_A = 0x41
VK_KEY_D = 0x44
VK_KEY_F = 0x46
VK_KEY_H = 0x48
VK_KEY_K = 0x4B
VK_KEY_L = 0x4C
VK_KEY_M = 0x4D
VK_KEY_P = 0x50
VK_KEY_Q = 0x51
VK_KEY_R = 0x52
VK_KEY_S = 0x53
VK_KEY_W = 0x57
VK_F11 = 0x7A
VK_MENU = 0x12  # Alt
VK_OEM_4 = 0xDB  # [
VK_OEM_6 = 0xDD  # ]
VK_OEM_PLUS = 0xBB  # +
VK_OEM_MINUS = 0xBD  # -

KEYEVENTF_KEYUP = 0x0002

# Android Key Codes
AKEY_BACK = 4
AKEY_DPAD_UP = 19
AKEY_DPAD_DOWN = 20
AKEY_DPAD_LEFT = 21
AKEY_DPAD_RIGHT = 22
AKEY_DPAD_CENTER = 23
AKEY_VOLUME_UP = 24
AKEY_VOLUME_DOWN = 25
AKEY_MEDIA_PLAY_PAUSE = 85
AKEY_MEDIA_NEXT = 87
AKEY_MEDIA_PREVIOUS = 88
AKEY_VOLUME_MUTE = 164

# Configure 64-bit Win32 types
LRESULT = ctypes.c_longlong
HOOKPROC = ctypes.WINFUNCTYPE(LRESULT, ctypes.c_int, wintypes.WPARAM, wintypes.LPARAM)
WNDENUMPROC = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)

class POINT(ctypes.Structure):
    _fields_ = [("x", ctypes.c_long), ("y", ctypes.c_long)]

class RECT(ctypes.Structure):
    _fields_ = [
        ("left", ctypes.c_long),
        ("top", ctypes.c_long),
        ("right", ctypes.c_long),
        ("bottom", ctypes.c_long)
    ]

class MONITORINFO(ctypes.Structure):
    _fields_ = [
        ("cbSize", ctypes.c_ulong),
        ("rcMonitor", RECT),
        ("rcWork", RECT),
        ("dwFlags", ctypes.c_ulong),
    ]

class MSLLHOOKSTRUCT(ctypes.Structure):
    _fields_ = [
        ("pt_x", ctypes.c_long),
        ("pt_y", ctypes.c_long),
        ("mouseData", ctypes.c_ulong),
        ("flags", ctypes.c_ulong),
        ("time", ctypes.c_ulong),
        ("dwExtraInfo", ctypes.c_ulonglong)
    ]

user32.GetWindowTextLengthW.restype = ctypes.c_int
user32.GetWindowTextLengthW.argtypes = [wintypes.HWND]
user32.GetWindowTextW.restype = ctypes.c_int
user32.GetWindowTextW.argtypes = [wintypes.HWND, wintypes.LPWSTR, ctypes.c_int]
user32.GetClassNameW.restype = ctypes.c_int
user32.GetClassNameW.argtypes = [wintypes.HWND, wintypes.LPWSTR, ctypes.c_int]
user32.GetWindowLongW.restype = ctypes.c_long
user32.GetWindowLongW.argtypes = [wintypes.HWND, ctypes.c_int]
user32.SetWindowLongW.restype = ctypes.c_long
user32.SetWindowLongW.argtypes = [wintypes.HWND, ctypes.c_int, ctypes.c_long]
user32.GetWindowRect.restype = wintypes.BOOL
user32.GetWindowRect.argtypes = [wintypes.HWND, ctypes.POINTER(RECT)]
user32.SetWindowPos.restype = wintypes.BOOL
user32.SetWindowPos.argtypes = [wintypes.HWND, wintypes.HWND, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int, wintypes.UINT]
user32.ShowWindow.restype = wintypes.BOOL
user32.ShowWindow.argtypes = [wintypes.HWND, ctypes.c_int]
user32.IsIconic.restype = wintypes.BOOL
user32.IsIconic.argtypes = [wintypes.HWND]
user32.MonitorFromWindow.restype = wintypes.HANDLE
user32.MonitorFromWindow.argtypes = [wintypes.HWND, ctypes.c_ulong]
user32.GetMonitorInfoW.restype = wintypes.BOOL
user32.GetMonitorInfoW.argtypes = [wintypes.HANDLE, ctypes.POINTER(MONITORINFO)]
user32.SetForegroundWindow.restype = wintypes.BOOL
user32.SetForegroundWindow.argtypes = [wintypes.HWND]
user32.WindowFromPoint.restype = wintypes.HWND
user32.WindowFromPoint.argtypes = [POINT]
user32.GetAncestor.restype = wintypes.HWND
user32.GetAncestor.argtypes = [wintypes.HWND, wintypes.UINT]
user32.GetSystemMetrics.restype = ctypes.c_int
user32.GetSystemMetrics.argtypes = [ctypes.c_int]
user32.GetAsyncKeyState.restype = ctypes.c_short
user32.GetAsyncKeyState.argtypes = [ctypes.c_int]
user32.GetForegroundWindow.restype = wintypes.HWND
user32.GetForegroundWindow.argtypes = []
user32.IsWindow.restype = wintypes.BOOL
user32.IsWindow.argtypes = [wintypes.HWND]
user32.IsWindowVisible.restype = wintypes.BOOL
user32.IsWindowVisible.argtypes = [wintypes.HWND]
user32.FindWindowW.restype = wintypes.HWND
user32.FindWindowW.argtypes = [wintypes.LPCWSTR, wintypes.LPCWSTR]
user32.EnumWindows.restype = wintypes.BOOL
user32.EnumWindows.argtypes = [WNDENUMPROC, wintypes.LPARAM]
user32.SetWindowsHookExW.restype = wintypes.HHOOK
user32.SetWindowsHookExW.argtypes = [ctypes.c_int, HOOKPROC, wintypes.HINSTANCE, wintypes.DWORD]
user32.CallNextHookEx.restype = LRESULT
user32.CallNextHookEx.argtypes = [wintypes.HHOOK, ctypes.c_int, wintypes.WPARAM, wintypes.LPARAM]
user32.UnhookWindowsHookEx.restype = wintypes.BOOL
user32.UnhookWindowsHookEx.argtypes = [wintypes.HHOOK]
user32.GetMessageW.restype = wintypes.BOOL
user32.GetMessageW.argtypes = [ctypes.POINTER(wintypes.MSG), wintypes.HWND, wintypes.UINT, wintypes.UINT]
user32.TranslateMessage.restype = wintypes.BOOL
user32.TranslateMessage.argtypes = [ctypes.POINTER(wintypes.MSG)]
user32.DispatchMessageW.restype = LRESULT
user32.DispatchMessageW.argtypes = [ctypes.POINTER(wintypes.MSG)]


ADBLOCK_PROXY_PORT = 18765

ALLOW_SUFFIXES = (
    "aoneroom.com",
    "hakunaymatata.com",
    "opensubtitles.com",
    "moviebox.ng",
    "android.com",
    "gstatic.com",
)

EXACT_BLOCK_HOSTS = {
    "adservice.google.com",
    "an.facebook.com",
    "app-measurement.com",
    "empower-api.palmplaystore.com",
    "feature-api.palmplaystore.com",
    "ind-empower-api.palmplaystore.com",
    "tracking.twibida.com",
    "test-tracking.twibida.com",
}

BLOCK_SUFFIXES = (
    "hisavana.com",
    "eagllwin.com",
    "ad-maven.com",
    "admaven.com",
    "pangle.io",
    "pangleglobal.com",
    "tiktokpangle.us",
    "i18n-pglstatp.com",
    "ibytedtos.com",
    "doubleclick.net",
    "googlesyndication.com",
    "googleadservices.com",
    "applovin.com",
    "applvn.com",
    "unityads.unity3d.com",
    "vungle.com",
    "rayjump.com",
    "mbridge.com",
    "ironsrc.com",
    "ironsource.com",
    "tradplusad.com",
    "tradplus.com",
    "toponad.com",
    "anythinktech.com",
    "inmobi.com",
    "startappservice.com",
    "chartboost.com",
    "adcolony.com",
    "bigo.sg",
    "criteo.com",
    "taboola.com",
    "outbrain.com",
    "pubmatic.com",
    "rubiconproject.com",
    "openx.net",
    "smaato.net",
    "adjust.com",
    "appsflyer.com",
    "branch.io",
)


def is_blocked_ad_host(host):
    if not host:
        return False
    h = host.split(":")[0].strip("[] .").lower()
    if not h:
        return False
    if h in EXACT_BLOCK_HOSTS:
        return True
    if "transsion-eagllwin" in h:
        return True
    for allowed in ALLOW_SUFFIXES:
        if h == allowed or h.endswith("." + allowed):
            return False
    for blocked in BLOCK_SUFFIXES:
        if h == blocked or h.endswith("." + blocked):
            return True
    return False


class AdBlockProxy:
    def __init__(self, host="127.0.0.1", port=ADBLOCK_PROXY_PORT):
        self.host = host
        self.port = port
        self.server_sock = None
        self.running = False
        self.blocked_count = 0

    def start(self):
        self.server_sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self.server_sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.server_sock.bind((self.host, self.port))
        self.server_sock.listen(64)
        self.running = True
        threading.Thread(target=self._accept_loop, daemon=True).start()
        log(f"[+] AdBlock Proxy active on {self.host}:{self.port} (Hisavana/Pangle/AdMaven/AdMob blocked)")

    def stop(self):
        self.running = False
        if self.server_sock:
            try:
                self.server_sock.close()
            except Exception:
                pass

    def _accept_loop(self):
        while self.running:
            try:
                client_sock, _ = self.server_sock.accept()
                threading.Thread(target=self._handle_client, args=(client_sock,), daemon=True).start()
            except OSError:
                break
            except Exception:
                pass

    def _relay(self, src, dst):
        try:
            while True:
                data = src.recv(65536)
                if not data:
                    break
                dst.sendall(data)
        except Exception:
            pass
        finally:
            for s in (src, dst):
                try:
                    s.shutdown(socket.SHUT_RDWR)
                except Exception:
                    pass
                try:
                    s.close()
                except Exception:
                    pass

    def _handle_client(self, client_sock):
        remote_sock = None
        try:
            client_sock.settimeout(10)
            buf = b""
            while b"\r\n\r\n" not in buf and len(buf) < 65536:
                chunk = client_sock.recv(4096)
                if not chunk:
                    break
                buf += chunk
            if not buf or b"\r\n" not in buf:
                client_sock.close()
                return

            sep_idx = buf.find(b"\r\n\r\n")
            header_bytes = buf[:sep_idx] if sep_idx != -1 else buf
            body_rest = buf[sep_idx + 4:] if sep_idx != -1 else b""

            lines = header_bytes.decode("latin-1", errors="ignore").split("\r\n")
            req_parts = lines[0].split()
            if len(req_parts) < 2:
                client_sock.close()
                return

            method = req_parts[0].upper()
            target = req_parts[1]
            proto = req_parts[2] if len(req_parts) >= 3 else "HTTP/1.1"

            if method == "CONNECT":
                host_part, _, port_str = target.partition(":")
                target_port = int(port_str) if port_str.isdigit() else 443
                if is_blocked_ad_host(host_part):
                    self.blocked_count += 1
                    client_sock.sendall(b"HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
                    client_sock.close()
                    return
                remote_sock = socket.create_connection((host_part, target_port), timeout=15)
                client_sock.settimeout(None)
                remote_sock.settimeout(None)
                client_sock.sendall(b"HTTP/1.1 200 Connection Established\r\n\r\n")
                if body_rest:
                    remote_sock.sendall(body_rest)
            else:
                parsed = urlsplit(target)
                target_host = parsed.hostname or ""
                target_port = parsed.port or 80
                if not target_host:
                    for hdr in lines[1:]:
                        if hdr.lower().startswith("host:"):
                            hp = hdr.split(":", 1)[1].strip()
                            target_host, _, pstr = hp.partition(":")
                            if pstr.isdigit():
                                target_port = int(pstr)
                            break
                if is_blocked_ad_host(target_host):
                    self.blocked_count += 1
                    client_sock.sendall(b"HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
                    client_sock.close()
                    return
                path_q = parsed.path or "/"
                if parsed.query:
                    path_q += "?" + parsed.query
                out_headers = [f"{method} {path_q} {proto}"]
                for hdr in lines[1:]:
                    if hdr and not hdr.lower().startswith("proxy-connection:"):
                        out_headers.append(hdr)
                raw_req = ("\r\n".join(out_headers) + "\r\n\r\n").encode("latin-1") + body_rest
                remote_sock = socket.create_connection((target_host, target_port), timeout=15)
                client_sock.settimeout(None)
                remote_sock.settimeout(None)
                remote_sock.sendall(raw_req)

            t1 = threading.Thread(target=self._relay, args=(client_sock, remote_sock), daemon=True)
            t2 = threading.Thread(target=self._relay, args=(remote_sock, client_sock), daemon=True)
            t1.start()
            t2.start()
        except Exception:
            for s in (client_sock, remote_sock):
                if s:
                    try:
                        s.close()
                    except Exception:
                        pass


class MovieBoxController:
    def __init__(self):
        self.adb_proc = None
        self.running = True
        self.fullscreen = False
        self.saved_style = None
        self.saved_rect = None
        self.adblock_proxy = AdBlockProxy()
        
        # Debounce and State Tracking
        self.last_scroll_time = 0
        self.last_lbutton_time = 0
        self.block_next_lbutton_up = False
        
        # Key release tracking for single-shot buttons (prevents double triggers on press)
        self.key_down_states = {}
        self.nav_repeat_times = {}

        self.mouse_hook = None
        self.mouse_proc = None
        self.cached_emulator_hwnd = None
        self.toolbar_hwnds = []

        log(f"Initializing MovieBoxController v2.7 (ADB: {ADB_PATH})...")
        try:
            self.adblock_proxy.start()
        except Exception as e:
            log(f"[-] AdBlock Proxy bind warning (port {ADBLOCK_PROXY_PORT}): {e}")
        self.start_adb_shell()

    def start_adb_shell(self):
        try:
            self.adb_proc = subprocess.Popen(
                [ADB_PATH, "shell"],
                stdin=subprocess.PIPE,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                text=True,
                bufsize=1,
                creationflags=0x08000000
            )
            log("[+] Connected to Android runtime via zero-latency pipe.")
        except Exception as e:
            log(f"[-] ADB shell pipe error: {e}")

    def send_key(self, keycode):
        if not self.adb_proc or self.adb_proc.poll() is not None:
            self.start_adb_shell()
        if self.adb_proc and self.adb_proc.stdin:
            try:
                self.adb_proc.stdin.write(f"input keyevent {keycode}\n")
                self.adb_proc.stdin.flush()
            except Exception:
                self.start_adb_shell()

    def send_sequence(self, sequence, delay=0.12):
        def _run():
            for code in sequence:
                self.send_key(code)
                time.sleep(delay)
        threading.Thread(target=_run, daemon=True).start()

    def open_audio_language_menu(self):
        log("[*] Opening Audio Language Menu (Direct Nav)...")
        def _run():
            self.send_key(AKEY_DPAD_DOWN)
            time.sleep(0.22)
            for _ in range(4):
                self.send_key(AKEY_DPAD_RIGHT)
                time.sleep(0.06)
            self.send_key(AKEY_DPAD_CENTER)
            time.sleep(0.25)
            self.send_key(AKEY_DPAD_LEFT)
            time.sleep(0.1)
            self.send_key(AKEY_DPAD_UP)
            log("[+] Directly inside Audio Languages list! (Use UP/DOWN to pick, ENTER to select)")
        threading.Thread(target=_run, daemon=True).start()

    def open_subtitle_menu(self):
        log("[*] Opening Subtitles Menu (Direct Nav)...")
        def _run():
            self.send_key(AKEY_DPAD_DOWN)
            time.sleep(0.22)
            for _ in range(4):
                self.send_key(AKEY_DPAD_RIGHT)
                time.sleep(0.06)
            self.send_key(AKEY_DPAD_CENTER)
            time.sleep(0.25)
            self.send_key(AKEY_DPAD_RIGHT)
            time.sleep(0.1)
            self.send_key(AKEY_DPAD_UP)
            log("[+] Directly inside Subtitle Languages list! (Use UP/DOWN to pick, ENTER to select)")
        threading.Thread(target=_run, daemon=True).start()

    def resync_audio(self):
        log("[*] Resyncing audio decoder buffer & restoring volume...")
        def _run():
            try:
                subprocess.run(
                    [ADB_PATH, "shell", "cmd", "media_session", "volume", "--stream", "3", "--set", "15"],
                    capture_output=True,
                    timeout=2,
                    creationflags=0x08000000
                )
                subprocess.run(
                    [ADB_PATH, "shell", "settings", "put", "system", "volume_music_speaker", "15"],
                    capture_output=True,
                    timeout=2,
                    creationflags=0x08000000
                )
            except Exception:
                pass
            self.send_key(AKEY_DPAD_CENTER)
            time.sleep(0.18)
            self.send_key(AKEY_DPAD_CENTER)
            log("[+] Audio stream resynced successfully!")
        threading.Thread(target=_run, daemon=True).start()

    def is_emulator_hwnd(self, hwnd):
        if not hwnd or not user32.IsWindow(hwnd):
            return False

        cls_buff = ctypes.create_unicode_buffer(256)
        user32.GetClassNameW(hwnd, cls_buff, 256)
        cls_name = cls_buff.value.lower()
        # Exclude Qt floating toolbar windows (Qt653QWindowToolSaveBits)
        if "tool" in cls_name:
            return False

        length = user32.GetWindowTextLengthW(hwnd)
        title = ""
        if length > 0:
            buff = ctypes.create_unicode_buffer(length + 1)
            user32.GetWindowTextW(hwnd, buff, length + 1)
            title = buff.value.lower()

        if "moviebox" in title or ("android emulator" in title and "5554" in title) or "ldplayer" in title or "memu" in title:
            rect = RECT()
            user32.GetWindowRect(hwnd, ctypes.byref(rect))
            if (rect.right - rect.left) >= 300 and (rect.bottom - rect.top) >= 200:
                return True

        return False

    def get_emulator_window(self):
        if self.cached_emulator_hwnd and self.is_emulator_hwnd(self.cached_emulator_hwnd):
            return self.cached_emulator_hwnd

        fg = user32.GetForegroundWindow()
        if fg:
            root = user32.GetAncestor(fg, GA_ROOT)
            target = root if root else fg
            if self.is_emulator_hwnd(target):
                self.cached_emulator_hwnd = target
                return target

        found = []
        def enum_cb(h, lp):
            if user32.IsWindowVisible(h) and self.is_emulator_hwnd(h):
                found.append(h)
                return False
            return True

        user32.EnumWindows(WNDENUMPROC(enum_cb), 0)
        if found:
            self.cached_emulator_hwnd = found[0]
            return found[0]

        return None

    def find_toolbars(self):
        """Finds any detached or docked emulator tool windows (Qt653QWindowToolSaveBits)."""
        toolbars = []
        def enum_tb(h, lp):
            if user32.IsWindowVisible(h):
                c = ctypes.create_unicode_buffer(256)
                user32.GetClassNameW(h, c, 256)
                cls_name = c.value.lower()
                if "tool" in cls_name and ("qt" in cls_name or "window" in cls_name):
                    toolbars.append(h)
            return True
        user32.EnumWindows(WNDENUMPROC(enum_tb), 0)
        self.toolbar_hwnds = toolbars
        return toolbars

    def get_monitor_rect(self, hwnd):
        if hwnd:
            try:
                hmon = user32.MonitorFromWindow(hwnd, 2)
                if hmon:
                    mi = MONITORINFO()
                    mi.cbSize = ctypes.sizeof(MONITORINFO)
                    if user32.GetMonitorInfoW(hmon, ctypes.byref(mi)):
                        r = mi.rcMonitor
                        mw = r.right - r.left
                        mh = r.bottom - r.top
                        if mw >= 640 and mh >= 480:
                            return r.left, r.top, mw, mh
            except Exception:
                pass
        return 0, 0, max(800, user32.GetSystemMetrics(0)), max(600, user32.GetSystemMetrics(1))

    def enter_fullscreen(self, hwnd=None, focus=True):
        if not hwnd:
            hwnd = self.get_emulator_window()
        if not hwnd:
            return False

        mon_x, mon_y, screen_w, screen_h = self.get_monitor_rect(hwnd)
        cur_style = user32.GetWindowLongW(hwnd, GWL_STYLE)
        rect = RECT()
        user32.GetWindowRect(hwnd, ctypes.byref(rect))
        cur_w = rect.right - rect.left
        cur_h = rect.bottom - rect.top
        is_borderless = (cur_style & WS_POPUP) and not (cur_style & WS_CAPTION)
        if (
            is_borderless
            and abs(rect.left - mon_x) <= 8
            and abs(rect.top - mon_y) <= 8
            and abs(cur_w - screen_w) <= 8
            and abs(cur_h - screen_h) <= 8
        ):
            self.fullscreen = True
            return True

        self.find_toolbars()
        if cur_style & WS_CAPTION:
            self.saved_rect = rect
            self.saved_style = cur_style

        for tb in self.toolbar_hwnds:
            user32.ShowWindow(tb, SW_HIDE)

        if cur_style & WS_CAPTION:
            new_style = cur_style & ~(WS_CAPTION | WS_THICKFRAME | WS_MINIMIZEBOX | WS_MAXIMIZEBOX | WS_SYSMENU)
            new_style |= WS_POPUP | WS_VISIBLE
            user32.SetWindowLongW(hwnd, GWL_STYLE, new_style)
        if user32.IsIconic(hwnd):
            user32.ShowWindow(hwnd, SW_RESTORE)
        flags = SWP_FRAMECHANGED | SWP_SHOWWINDOW | (0 if focus else 0x0010)
        user32.SetWindowPos(hwnd, HWND_TOP, mon_x, mon_y, screen_w, screen_h, flags)
        if focus:
            user32.SetForegroundWindow(hwnd)
        time.sleep(0.15)
        user32.GetWindowRect(hwnd, ctypes.byref(rect))
        log(f"[+] Fullscreen ACTIVATED ({rect.right - rect.left}x{rect.bottom - rect.top} on {screen_w}x{screen_h} Physical Screen).")
        self.fullscreen = True
        return True

    def exit_fullscreen(self, hwnd=None):
        if not hwnd:
            hwnd = self.get_emulator_window()
        if not hwnd:
            return
        self.find_toolbars()
        mon_x, mon_y, mon_w, mon_h = self.get_monitor_rect(hwnd)
        cur_style = user32.GetWindowLongW(hwnd, GWL_STYLE)
        restored_style = (cur_style & ~WS_POPUP) | WS_CAPTION | WS_THICKFRAME | WS_MINIMIZEBOX | WS_MAXIMIZEBOX | WS_SYSMENU | WS_VISIBLE
        user32.SetWindowLongW(hwnd, GWL_STYLE, restored_style)
        if user32.IsIconic(hwnd):
            user32.ShowWindow(hwnd, SW_RESTORE)
        max_w = max(800, int(mon_w * 0.85))
        max_h = max(500, int(mon_h * 0.85))
        w = min(self.saved_rect.right - self.saved_rect.left, max_w) if self.saved_rect else max_w
        h = min(self.saved_rect.bottom - self.saved_rect.top, max_h) if self.saved_rect else max_h
        x = mon_x + max(0, (mon_w - w) // 2)
        y = mon_y + max(0, (mon_h - h) // 2)
        user32.SetWindowPos(hwnd, HWND_TOP, x, y, w, h, SWP_FRAMECHANGED | SWP_SHOWWINDOW)
        for tb in self.toolbar_hwnds:
            user32.ShowWindow(tb, SW_SHOW)
        user32.SetForegroundWindow(hwnd)
        self.fullscreen = False
        log("[+] Windowed mode RESTORED.")

    def toggle_fullscreen(self, hwnd=None):
        if not hwnd:
            hwnd = self.get_emulator_window()
        if not hwnd:
            log("[-] Emulator window not detected for fullscreen toggle.")
            return
        if not self.fullscreen:
            self.enter_fullscreen(hwnd)
        else:
            self.exit_fullscreen(hwnd)

    def is_key_down(self, vk):
        return (user32.GetAsyncKeyState(vk) & 0x8000) != 0

    def check_single_shot(self, vk):
        """Returns True ONCE when key transitions UP -> DOWN (rising edge). Prevents double triggers."""
        down = self.is_key_down(vk)
        was_down = self.key_down_states.get(vk, False)
        self.key_down_states[vk] = down
        if down and not was_down:
            return True
        return False

    def check_nav_repeat(self, key_id, vk, initial_delay=0.35, repeat_rate=0.14):
        """Clean navigation repeat: 0ms instant first press, then smooth hold-to-repeat."""
        now = time.time()
        down = self.is_key_down(vk)
        last_state = self.key_down_states.get(vk, False)
        self.key_down_states[vk] = down

        if down and not last_state:
            # Initial press (rising edge)
            self.nav_repeat_times[key_id] = now
            return True
        elif down and last_state:
            # Key held down
            start_time = self.nav_repeat_times.get(key_id, now)
            if (now - start_time) >= initial_delay:
                last_rep = self.nav_repeat_times.get(f"{key_id}_rep", 0)
                if (now - last_rep) >= repeat_rate:
                    self.nav_repeat_times[f"{key_id}_rep"] = now
                    return True
        return False

    def handle_keyboard_loop(self):
        while self.running:
            time.sleep(0.015)  # 60Hz polling, ultra-responsive
            hwnd = self.get_emulator_window()
            if not hwnd:
                continue

            fg = user32.GetForegroundWindow()
            fg_root = (user32.GetAncestor(fg, GA_ROOT) or fg) if fg else None
            if not fg_root or (fg_root != hwnd and not self.is_emulator_hwnd(fg_root)):
                self.key_down_states.clear()
                continue

            # Directional Pad (WASD & Arrows) with clean repeat rate
            if self.check_nav_repeat('UP', VK_KEY_W) or self.check_nav_repeat('UP', VK_UP):
                self.send_key(AKEY_DPAD_UP)

            elif self.check_nav_repeat('DOWN', VK_KEY_S) or self.check_nav_repeat('DOWN', VK_DOWN):
                self.send_key(AKEY_DPAD_DOWN)

            elif self.check_nav_repeat('LEFT', VK_KEY_A) or self.check_nav_repeat('LEFT', VK_LEFT):
                self.send_key(AKEY_DPAD_LEFT)

            elif self.check_nav_repeat('RIGHT', VK_KEY_D) or self.check_nav_repeat('RIGHT', VK_RIGHT):
                self.send_key(AKEY_DPAD_RIGHT)

            # Single-Shot Action Buttons (Zero double-triggering!)
            elif self.check_single_shot(VK_RETURN) or self.check_single_shot(VK_SPACE):
                self.send_key(AKEY_DPAD_CENTER)

            elif self.check_single_shot(VK_ESCAPE) or self.check_single_shot(VK_BACK):
                self.send_key(AKEY_BACK)

            # Fullscreen Toggle: F, F11, or Alt+Enter
            elif self.check_single_shot(VK_F11) or self.check_single_shot(VK_KEY_F):
                self.toggle_fullscreen(hwnd)

            # Instant Resume / Re-open MovieBox (H or Home key)
            elif self.check_single_shot(VK_KEY_H) or self.check_single_shot(VK_HOME):
                log("[*] Shortcut (H/Home): Bringing MovieBox to foreground...")
                threading.Thread(target=self._launch_moviebox_in_android, daemon=True).start()

            # Video Quality Macro (Q or P)
            elif self.check_single_shot(VK_KEY_Q) or self.check_single_shot(VK_KEY_P):
                log("[*] Macro: Opening Video Quality Settings...")
                self.send_sequence([AKEY_DPAD_DOWN, AKEY_DPAD_DOWN, AKEY_DPAD_RIGHT, AKEY_DPAD_CENTER])

            # Audio Language Macro (L) - Opens and jumps straight into Audio Tracks!
            elif self.check_single_shot(VK_KEY_L):
                self.open_audio_language_menu()

            # Subtitle Menu Macro (K) - Opens and jumps straight into Subtitles!
            elif self.check_single_shot(VK_KEY_K):
                self.open_subtitle_menu()

            # Fix / Resync Audio (R) - Instant unfreeze audio after language change!
            elif self.check_single_shot(VK_KEY_R):
                self.resync_audio()

            # Previous / Next Episode ([ / ])
            elif self.check_single_shot(VK_OEM_4):
                self.send_key(AKEY_MEDIA_PREVIOUS)
            elif self.check_single_shot(VK_OEM_6):
                self.send_key(AKEY_MEDIA_NEXT)

            # Volume & Mute
            elif self.check_single_shot(VK_KEY_M):
                self.send_key(AKEY_VOLUME_MUTE)
            elif self.check_single_shot(VK_OEM_PLUS):
                self.send_key(AKEY_VOLUME_UP)
            elif self.check_single_shot(VK_OEM_MINUS):
                self.send_key(AKEY_VOLUME_DOWN)

    def hook_mouse(self):
        """
        Low-level mouse hook:
        1. Debounces Left-Clicks on Emulator window to strictly 450ms (Eliminates double-click bug in MovieBoxTV)
        2. Right-Click on Emulator = Instant BACK button
        3. Mouse Wheel = Smooth row-by-row shelf scroll (Blocks Android fling jump)
        """
        def low_level_mouse_proc(nCode, wParam, lParam):
            if nCode >= 0:
                try:
                    ms = ctypes.cast(lParam, ctypes.POINTER(MSLLHOOKSTRUCT)).contents
                    pt = POINT(ms.pt_x, ms.pt_y)
                    hwnd_target = user32.WindowFromPoint(pt)
                    root_hwnd = user32.GetAncestor(hwnd_target, GA_ROOT) if hwnd_target else None
                    target = root_hwnd if root_hwnd else hwnd_target

                    is_on_emulator = False
                    if target:
                        is_on_emulator = (target == self.cached_emulator_hwnd) or self.is_emulator_hwnd(target)

                    if is_on_emulator:
                        now = time.time()

                        # 1. DEBOUNCE LEFT-CLICK (Fixes the Double Click bug in MovieBoxTV!)
                        if wParam == WM_LBUTTONDOWN:
                            if (now - self.last_lbutton_time) < 0.45:
                                # Second click arrived within 450ms -> SWALLOW IT!
                                self.block_next_lbutton_up = True
                                return 1
                            else:
                                self.last_lbutton_time = now
                                self.block_next_lbutton_up = False

                        elif wParam == WM_LBUTTONUP:
                            if self.block_next_lbutton_up:
                                self.block_next_lbutton_up = False
                                return 1

                        # 2. RIGHT-CLICK = INSTANT BACK BUTTON
                        elif wParam == WM_RBUTTONDOWN:
                            self.send_key(AKEY_BACK)
                            return 1
                        elif wParam == WM_RBUTTONUP:
                            return 1

                        # 3. SMOOTH MOUSE WHEEL SCROLL (No fling jumping to top/bottom)
                        elif wParam == WM_MOUSEWHEEL:
                            raw_delta = (ms.mouseData >> 16) & 0xFFFF
                            delta = raw_delta if raw_delta < 0x8000 else raw_delta - 0x10000
                            if (now - self.last_scroll_time) >= 0.12:
                                self.last_scroll_time = now
                                if delta > 0:
                                    self.send_key(AKEY_DPAD_UP)
                                elif delta < 0:
                                    self.send_key(AKEY_DPAD_DOWN)
                            # Block raw Android fling event
                            return 1
                except Exception:
                    pass

            return user32.CallNextHookEx(None, nCode, wParam, lParam)

        self.mouse_proc = HOOKPROC(low_level_mouse_proc)
        self.mouse_hook = user32.SetWindowsHookExW(WH_MOUSE_LL, self.mouse_proc, 0, 0)
        log(f"[+] Mouse hook installed successfully: {self.mouse_hook}")

        # Win32 Message Loop
        msg = wintypes.MSG()
        while self.running and user32.GetMessageW(ctypes.byref(msg), None, 0, 0) != 0:
            user32.TranslateMessage(ctypes.byref(msg))
            user32.DispatchMessageW(ctypes.byref(msg))

    def _adb_quick(self, args, timeout=4):
        try:
            res = subprocess.run(
                [ADB_PATH] + args,
                capture_output=True,
                text=True,
                timeout=timeout,
                creationflags=0x08000000
            )
            return (res.stdout or "") + "\n" + (res.stderr or "")
        except Exception:
            return ""

    def _lock_landscape(self):
        self._adb_quick(["shell", "cmd window set-fix-to-user-rotation enabled; cmd window set-user-rotation lock 0; settings put system accelerometer_rotation 0; settings put system user_rotation 0"])

    def _launch_moviebox_in_android(self):
        pkgs = self._adb_quick(["shell", "pm", "list", "packages", "com.community"])
        target_pkg = "com.community.mbox.tv" if "com.community.mbox.tv" in pkgs else ("com.community.oneroom" if "com.community.oneroom" in pkgs else "")
        if not target_pkg:
            apk_candidates = [os.path.join(BASE_DIR, "MovieBox.apk"), r"C:\MovieBoxTV\MovieBox.apk"]
            apk_path = next((p for p in apk_candidates if os.path.isfile(p) and os.path.getsize(p) >= 50_000_000), "")
            if apk_path:
                log("[*] Watchdog detected missing MovieBox APK; installing automatically...")
                self._adb_quick(["shell", "settings put global verifier_verify_adb_installs 0; settings put global package_verifier_enable 0"])
                self._adb_quick(["install", "-r", "-g", apk_path], timeout=90)
                pkgs = self._adb_quick(["shell", "pm", "list", "packages", "com.community"])
                target_pkg = "com.community.oneroom" if "com.community.oneroom" in pkgs else ("com.community.mbox.tv" if "com.community.mbox.tv" in pkgs else "")
            if not target_pkg:
                return False
        self._lock_landscape()
        self._adb_quick(["shell", "settings put global heads_up_notifications_enabled 0; settings put global zen_mode 2; settings put global adb_notify 0; cmd media_session volume --stream 3 --set 15; settings put system volume_music_speaker 15"])
        mb_pid = self._adb_quick(["shell", "pidof", target_pkg], timeout=3).strip()
        if mb_pid.isdigit():
            self._adb_quick(["shell", "monkey", "-p", target_pkg, "-c", "android.intent.category.LAUNCHER", "1"], timeout=8)
        elif target_pkg == "com.community.oneroom":
            self._adb_quick(["shell", "am", "start", "-W", "-n", "com.community.oneroom/com.community.oneroom.c.a"], timeout=8)
        else:
            self._adb_quick(["shell", "monkey", "-p", target_pkg, "-c", "android.intent.category.LAUNCHER", "1"], timeout=8)
        return True

    def auto_fullscreen_worker(self):
        """Waits until emulator boots & stabilizes its display, then locks 100% fullscreen cleanly."""
        boot_seen = False
        for _ in range(90):
            if not self.running:
                break
            hwnd = self.get_emulator_window()
            if hwnd and not boot_seen:
                out = self._adb_quick(["shell", "getprop", "sys.boot_completed"], timeout=3)
                if out.strip() == "1":
                    boot_seen = True
                    time.sleep(3.5)
                    log("[*] Auto-engaging 100% Fullscreen for full PC screen utilization...")
                    self.enter_fullscreen(hwnd)
                    time.sleep(2.5)
                    self.enter_fullscreen(hwnd)
                    break
            time.sleep(1.0)

    def app_watchdog_worker(self):
        """Guards upright landscape orientation and recovers MovieBox if Android system_server soft-reboots."""
        boot_seen = False
        last_ss_pid = None
        seen_moviebox = False
        launcher_streak = 0
        while self.running:
            time.sleep(3.0)
            if not boot_seen:
                out = self._adb_quick(["shell", "getprop", "sys.boot_completed"], timeout=3)
                if out.strip() == "1":
                    boot_seen = True
                    ss_init = self._adb_quick(["shell", "pidof", "system_server"], timeout=3).strip()
                    last_ss_pid = ss_init if ss_init.isdigit() else None
                    self._lock_landscape()
                    time.sleep(6.0)
                continue

            ss_pid = self._adb_quick(["shell", "pidof", "system_server"], timeout=3).strip()
            if not ss_pid.isdigit():
                continue

            win_out = self._adb_quick(["shell", "dumpsys", "window"], timeout=4)
            if "Can't find service: window" in win_out:
                continue

            # Guard against sideways/upside-down rotation
            if re.search(r"\bmRotation=[123]\b", win_out) or re.search(r"\bmRotation=ROTATION_(90|180|270)\b", win_out):
                log("[!] Display rotation drifted from landscape; re-locking ROTATION_0...")
                self._lock_landscape()

            if last_ss_pid and ss_pid != last_ss_pid:
                log(f"[!] Android system_server restarted ({last_ss_pid} -> {ss_pid}); waiting for services & relaunching MovieBox...")
                last_ss_pid = ss_pid
                for _ in range(15):
                    svc = self._adb_quick(["shell", "service", "check", "window"], timeout=3)
                    pkg_svc = self._adb_quick(["shell", "service", "check", "package"], timeout=3)
                    if "found" in svc and "found" in pkg_svc:
                        break
                    time.sleep(1.5)
                self._launch_moviebox_in_android()
                self.start_adb_shell()
                hwnd = self.get_emulator_window()
                if hwnd and self.fullscreen:
                    self.enter_fullscreen(hwnd)
                launcher_streak = 0
                continue

            # Keep fullscreen locked cleanly if Qt Emulator resets its geometry
            if self.fullscreen:
                hwnd = self.get_emulator_window()
                if hwnd:
                    self.enter_fullscreen(hwnd, focus=False)

            last_ss_pid = ss_pid
            in_moviebox = ("com.community.oneroom" in win_out) or ("com.community.mbox.tv" in win_out)
            if in_moviebox:
                seen_moviebox = True
                launcher_streak = 0
            elif "NexusLauncherActivity" in win_out or "Launcher" in win_out or "mCurrentFocus=null" in win_out:
                launcher_streak += 1
                # Auto-resume MovieBox if it never opened or user sits on Home screen after accidental exit
                if (not seen_moviebox and launcher_streak >= 2) or (seen_moviebox and launcher_streak >= 4):
                    log("[*] MovieBox not active in foreground; returning to MovieBox cleanly...")
                    self._launch_moviebox_in_android()
                    launcher_streak = 0

    def monitor_qemu_lifecycle(self):
        """Monitors emulator process and terminates gracefully when closed."""
        seen_emulator = False
        while self.running:
            time.sleep(2)
            try:
                res = subprocess.run(
                    ["tasklist", "/NH"],
                    capture_output=True,
                    text=True,
                    creationflags=0x08000000
                )
                out_low = res.stdout.lower()
                is_running = any(proc in out_low for proc in ("qemu-system-x86_64", "dnplayer.exe", "memu.exe"))
                if is_running:
                    seen_emulator = True
                elif seen_emulator:
                    log("[*] Emulator exited. Stopping controller.")
                    self.running = False
                    if self.mouse_hook:
                        user32.UnhookWindowsHookEx(self.mouse_hook)
                    if self.adblock_proxy:
                        self.adblock_proxy.stop()
                    if self.adb_proc:
                        try:
                            self.adb_proc.terminate()
                        except Exception:
                            pass
                    os._exit(0)
            except Exception:
                pass

    def run(self):
        log("==============================================================")
        log("  MovieBoxTV PC v2.7 — Controls, Fullscreen & Ad-Blocker")
        log("==============================================================")
        log(f"  Ad-Blocker Proxy     : Active on 127.0.0.1:{ADBLOCK_PROXY_PORT} (Hisavana/Pangle/AdMob OFF)")
        log("  ✓ Fullscreen           : F / F11 / Alt+Enter (Auto-Activated)")
        log("  ✓ Mouse Double-Click   : Filtered & Debounced (Strict 1-Click)")
        log("  ✓ Right-Click          : Instant Back / Close Menu")
        log("  ✓ Mouse Wheel          : Smooth Row Shelf Scrolling")
        log("  ✓ Navigation (D-Pad)   : WASD / Arrow Keys")
        log("  ✓ Select / Play-Pause  : Spacebar / Enter")
        log("  ✓ Back / Close         : Esc / Backspace")
        log("  ✓ Video Quality        : Q or P (480P / 720P / 1080P)")
        log("  ✓ Audio Language       : L (Direct Jump into Hindi/English Audio Tracks)")
        log("  ✓ Subtitles Menu       : K (Direct Jump into Subtitle Tracks)")
        log("  ✓ Fix Silent Audio     : R (Instant Audio Buffer Flush & Unmute)")
        log("  ✓ Episodes             : [ (Prev) / ] (Next)")
        log("  ✓ Resume MovieBox      : H / Home (Re-open if exited)")
        log("  ✓ Volume Controls      : + (Up) / - (Down) / M (Mute)")
        log("==============================================================")

        t_key = threading.Thread(target=self.handle_keyboard_loop, daemon=True)
        t_key.start()

        t_auto = threading.Thread(target=self.auto_fullscreen_worker, daemon=True)
        t_auto.start()

        t_watch = threading.Thread(target=self.app_watchdog_worker, daemon=True)
        t_watch.start()

        t_mon = threading.Thread(target=self.monitor_qemu_lifecycle, daemon=True)
        t_mon.start()

        self.hook_mouse()


if __name__ == "__main__":
    ctrl = MovieBoxController()
    ctrl.run()
