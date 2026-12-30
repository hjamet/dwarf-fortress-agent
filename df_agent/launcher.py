"""Safe save backup and DRM-free launcher for Dwarf Fortress Steam Edition + DFHack."""

from __future__ import annotations

import ctypes
import os
import shutil
import subprocess
import time
from datetime import datetime
from pathlib import Path
from typing import Any

from .installer import REPO_ROOT, detect_df_dir, install_script_path
from .rpc import DFConnectionError, DFHackRPC

DF_APPDATA_SAVE_DIR = Path(os.environ.get("APPDATA", "")) / "Bay 12 Games" / "Dwarf Fortress" / "save"
BACKUPS_ROOT = REPO_ROOT / "backups"

# Win32 constants for dismissing outdated localization hook dialog (dfint hook error)
_BM_CLICK = 0x00F5


def _dismiss_dfint_modal() -> bool:
    """Click OK on the harmless 'dfint hook error' Win32 #32770 modal if present."""
    if os.name != "nt":
        return False
    user32 = ctypes.windll.user32
    hwnd = user32.FindWindowW("#32770", "dfint hook error")
    if not hwnd:
        return False
    btn = user32.FindWindowExW(hwnd, 0, "Button", "OK")
    if btn:
        user32.SendMessageW(btn, _BM_CLICK, 0, 0)
        return True
    return False


def backup_saves(label: str | None = None) -> dict[str, Any]:
    """Copy %APPDATA%\\Bay 12 Games\\Dwarf Fortress\\save\\ to backups/ without modifying originals."""
    if not DF_APPDATA_SAVE_DIR.is_dir():
        raise FileNotFoundError(f"DF save directory not found: {DF_APPDATA_SAVE_DIR}")
    tag = label or datetime.now().strftime("saves_%Y-%m-%d_%H%M%S")
    dest = BACKUPS_ROOT / tag
    if dest.exists():
        raise FileExistsError(f"Backup destination already exists: {dest}")
    BACKUPS_ROOT.mkdir(parents=True, exist_ok=True)
    shutil.copytree(DF_APPDATA_SAVE_DIR, dest)
    folders = sorted(p.name for p in dest.iterdir() if p.is_dir())
    total_files = sum(1 for _ in dest.rglob("*") if _.is_file())
    return {
        "source": str(DF_APPDATA_SAVE_DIR),
        "backup_dir": str(dest),
        "folders": folders,
        "total_files": total_files,
    }


def launch_df(
    *,
    df_dir: str | Path | None = None,
    wait_seconds: float = 30.0,
    ensure_installed: bool = True,
    stay_alive: bool = False,
) -> dict[str, Any]:
    """Launch Dwarf Fortress directly (SteamAppId=975370) and wait until DFHack RPC responds."""
    # Check if already running and reachable
    try:
        with DFHackRPC(timeout=3.0) as rpc:
            st = rpc.call_bridge("status")["data"]
            return {"already_running": True, "dismissed_dfint": False, "status": st}
    except DFConnectionError:
        pass

    df_root = detect_df_dir(df_dir)
    if ensure_installed:
        install_script_path(df_dir=df_root, reload_live=False)

    exe = df_root / "Dwarf Fortress.exe"
    if not exe.is_file():
        raise FileNotFoundError(f"Dwarf Fortress.exe not found at: {exe}")

    env = os.environ.copy()
    env["SteamAppId"] = "975370"

    creation_flags = 0
    if os.name == "nt" and not stay_alive:
        creation_flags = subprocess.DETACHED_PROCESS | subprocess.CREATE_NEW_PROCESS_GROUP

    proc = subprocess.Popen(
        [str(exe)],
        cwd=str(df_root),
        env=env,
        creationflags=creation_flags,
        close_fds=True,
    )

    deadline = time.monotonic() + wait_seconds
    dismissed_dfint = False
    last_err = ""

    while time.monotonic() < deadline:
        if _dismiss_dfint_modal():
            dismissed_dfint = True
            time.sleep(0.5)
        try:
            with DFHackRPC(timeout=3.0) as rpc:
                st = rpc.call_bridge("status")["data"]
                result = {
                    "already_running": False,
                    "pid": proc.pid,
                    "dismissed_dfint": dismissed_dfint,
                    "status": st,
                }
                if stay_alive:
                    import json
                    print(json.dumps(result, indent=2, ensure_ascii=False), flush=True)
                    proc.wait()
                return result
        except DFConnectionError as exc:
            last_err = str(exc)
            time.sleep(0.5)

    raise TimeoutError(
        f"Dwarf Fortress (PID {proc.pid}) launched but DFHack RPC did not respond within {wait_seconds}s: {last_err}"
    )
