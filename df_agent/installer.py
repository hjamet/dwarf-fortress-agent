"""Idempotent registration of our Lua bridge in DFHack's script-paths.txt."""

from __future__ import annotations

import os
from pathlib import Path
from typing import Any

from .rpc import DFConnectionError, DFHackRPC

REPO_ROOT = Path(__file__).resolve().parent.parent
LUA_DIR = REPO_ROOT / "lua"

COMMON_DF_DIRS = [
    Path(r"Z:\SteamLibrary\steamapps\common\Dwarf Fortress"),
    Path(r"C:\Program Files (x86)\Steam\steamapps\common\Dwarf Fortress"),
    Path(r"D:\SteamLibrary\steamapps\common\Dwarf Fortress"),
    Path(r"E:\SteamLibrary\steamapps\common\Dwarf Fortress"),
]


def detect_df_dir(explicit: str | Path | None = None) -> Path:
    if explicit:
        p = Path(explicit)
        if not (p / "dfhack-config").is_dir():
            raise FileNotFoundError(f"DFHack config directory not found under: {p}")
        return p
    env_dir = os.environ.get("DF_DIR")
    if env_dir:
        p = Path(env_dir)
        if (p / "dfhack-config").is_dir():
            return p
    for candidate in COMMON_DF_DIRS:
        if (candidate / "dfhack-config").is_dir():
            return candidate
    raise FileNotFoundError(
        "Could not locate Dwarf Fortress directory with dfhack-config/. Pass --df-dir or set DF_DIR."
    )


def install_script_path(df_dir: Path | None = None, reload_live: bool = True) -> dict[str, Any]:
    df_root = detect_df_dir(df_dir)
    script_paths_file = df_root / "dfhack-config" / "script-paths.txt"
    if not LUA_DIR.is_dir():
        raise FileNotFoundError(f"Bridge lua directory missing: {LUA_DIR}")

    lua_entry = "+" + LUA_DIR.as_posix()
    existing_lines: list[str] = []
    if script_paths_file.exists():
        existing_lines = script_paths_file.read_text(encoding="utf-8").splitlines()

    normalized_target = LUA_DIR.resolve()
    already_present = False
    for line in existing_lines:
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        raw_path = stripped[1:] if stripped.startswith("+") else stripped
        try:
            if Path(raw_path).resolve() == normalized_target:
                already_present = True
                break
        except OSError:
            continue

    if not already_present:
        new_lines = list(existing_lines)
        if new_lines and new_lines[-1].strip() != "":
            new_lines.append("")
        new_lines.append(lua_entry)
        script_paths_file.write_text("\n".join(new_lines) + "\n", encoding="utf-8")

    live_reloaded = False
    live_status: dict[str, Any] | None = None
    live_error: str | None = None

    if reload_live:
        try:
            with DFHackRPC() as rpc:
                rpc.run_command("lua", ["require('script-manager').reload()"])
                live_reloaded = True
                live_status = rpc.call_bridge("status")["data"]
        except DFConnectionError as exc:
            live_error = str(exc)

    return {
        "df_dir": str(df_root),
        "script_paths_file": str(script_paths_file),
        "lua_entry": lua_entry,
        "added": not already_present,
        "already_present": already_present,
        "live_reloaded": live_reloaded,
        "live_status": live_status,
        "live_error": live_error,
    }
