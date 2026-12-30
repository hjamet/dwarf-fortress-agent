"""DPI-aware screenshot and Steam menu click helpers (strictly for UI/embark & visual checks)."""

from __future__ import annotations

import ctypes
import ctypes.wintypes as wt
import time
from pathlib import Path
from typing import Any


class _BITMAPINFOHEADER(ctypes.Structure):
    _fields_ = [
        ("biSize", wt.DWORD),
        ("biWidth", wt.LONG),
        ("biHeight", wt.LONG),
        ("biPlanes", wt.WORD),
        ("biBitCount", wt.WORD),
        ("biCompression", wt.DWORD),
        ("biSizeImage", wt.DWORD),
        ("biXPelsPerMeter", wt.LONG),
        ("biYPelsPerMeter", wt.LONG),
        ("biClrUsed", wt.DWORD),
        ("biClrImportant", wt.DWORD),
    ]


def _get_df_hwnd() -> tuple[int, int, int, int, int]:
    user32 = ctypes.windll.user32
    user32.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))
    hwnd = user32.FindWindowW("SDL_app", "Dwarf Fortress")
    if not hwnd:
        raise RuntimeError("Dwarf Fortress SDL window not found")
    pt = wt.POINT(0, 0)
    user32.ClientToScreen(hwnd, ctypes.byref(pt))
    rect = wt.RECT()
    user32.GetClientRect(hwnd, ctypes.byref(rect))
    return hwnd, pt.x, pt.y, rect.right, rect.bottom


def capture_window(output_path: str | Path, max_width: int = 1920) -> dict[str, Any]:
    """Capture the live Dwarf Fortress Steam window to a PNG file."""
    from PIL import Image

    hwnd, _, _, w, h = _get_df_hwnd()
    user32 = ctypes.windll.user32
    gdi32 = ctypes.windll.gdi32
    hwnd_dc = user32.GetWindowDC(hwnd)
    mfc_dc = gdi32.CreateCompatibleDC(hwnd_dc)
    bmp = gdi32.CreateCompatibleBitmap(hwnd_dc, w, h)
    gdi32.SelectObject(mfc_dc, bmp)
    try:
        ok = user32.PrintWindow(hwnd, mfc_dc, 2)
        if not ok:
            raise RuntimeError("PrintWindow failed on Dwarf Fortress window")
        bmi = _BITMAPINFOHEADER()
        bmi.biSize = ctypes.sizeof(_BITMAPINFOHEADER)
        bmi.biWidth, bmi.biHeight, bmi.biPlanes, bmi.biBitCount = w, -h, 1, 32
        buf = ctypes.create_string_buffer(w * h * 4)
        gdi32.GetDIBits(mfc_dc, bmp, 0, h, buf, ctypes.byref(bmi), 0)
        img = Image.frombuffer("RGBA", (w, h), buf, "raw", "BGRA", 0, 1)
        if w > max_width:
            scale = max_width / w
            img = img.resize((max_width, int(h * scale)))
        out = Path(output_path)
        out.parent.mkdir(parents=True, exist_ok=True)
        img.save(out)
        return {"path": str(out), "native_size": [w, h], "saved_size": list(img.size)}
    finally:
        gdi32.DeleteObject(bmp)
        gdi32.DeleteDC(mfc_dc)
        user32.ReleaseDC(hwnd, hwnd_dc)


def ensure_window_visible(*, bring_to_front: bool = False) -> dict[str, Any]:
    """Ensure the visible Dwarf Fortress Steam window exists and is not minimized.

    Restores the window immediately if minimized (`IsIconic`) so the player can always
    watch the fortress live. Only raises it to the foreground when `bring_to_front=True`
    (e.g. startup/resume) to avoid stealing focus mid-session.
    """
    hwnd, ox, oy, w, h = _get_df_hwnd()
    user32 = ctypes.windll.user32
    was_minimized = bool(user32.IsIconic(hwnd))
    was_visible = bool(user32.IsWindowVisible(hwnd))
    if was_minimized or not was_visible:
        user32.ShowWindow(hwnd, 9)  # SW_RESTORE
    if bring_to_front:
        user32.ShowWindow(hwnd, 9)
        user32.SetForegroundWindow(hwnd)
    return {
        "hwnd": int(hwnd),
        "was_minimized": was_minimized,
        "was_visible": was_visible,
        "visible_now": bool(user32.IsWindowVisible(hwnd)),
        "minimized_now": bool(user32.IsIconic(hwnd)),
        "brought_to_front": bool(bring_to_front),
        "origin": [ox, oy],
        "size": [w, h],
    }


def click_norm(fx: float, fy: float, *, pause_after: float = 0.5) -> dict[str, Any]:
    """Click normalized (0..1, 0..1) coordinates inside the Dwarf Fortress window."""
    hwnd, ox, oy, w, h = _get_df_hwnd()
    user32 = ctypes.windll.user32
    cx = ox + int(w * fx)
    cy = oy + int(h * fy)
    user32.ShowWindow(hwnd, 9)
    user32.SetForegroundWindow(hwnd)
    time.sleep(0.15)
    user32.SetCursorPos(cx, cy)
    time.sleep(0.1)
    user32.mouse_event(0x0002, 0, 0, 0, 0)
    time.sleep(0.08)
    user32.mouse_event(0x0004, 0, 0, 0, 0)
    if pause_after > 0:
        time.sleep(pause_after)
    return {"clicked_px": [cx, cy], "norm": [fx, fy], "window": [w, h]}
