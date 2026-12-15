#!/usr/bin/env python3
"""Режим питания (power-profiles-daemon) для сайдбара и панели батареи.

    power-profile.py state        — доступность и активный профиль (JSON)
    power-profile.py set <имя>    — переключить: power-saver|balanced|performance

Скрипт ничего не помнит: правда живёт в power-profiles-daemon, а здесь только
тонкая обёртка над powerprofilesctl — чтобы QML не разбирал его вывод сам.
"""
import json
import os
import shutil
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from i18n import tr  # noqa: E402

PROFILES = ["power-saver", "balanced", "performance"]


def tool():
    return shutil.which("powerprofilesctl")


def state(error=""):
    exe = tool()
    if not exe:
        return {"available": False, "active": "", "profiles": [],
                "error": error or tr("нет powerprofilesctl — установите power-profiles-daemon")}
    try:
        r = subprocess.run([exe, "get"], capture_output=True, text=True, timeout=4)
    except Exception as exc:
        return {"available": False, "active": "", "profiles": [],
                "error": error or str(exc)}
    if r.returncode != 0:
        msg = (r.stderr or r.stdout or "").strip().splitlines()
        return {"available": False, "active": "", "profiles": [],
                "error": error or (msg[0][:160] if msg else tr("power-profiles-daemon не запущен"))}
    active = (r.stdout or "").strip().splitlines()
    active = active[0].strip() if active else ""
    return {"available": True, "active": active, "profiles": PROFILES, "error": error}


def set_profile(profile):
    if profile not in PROFILES:
        return dict(state(tr("неизвестный профиль")), ok=False)
    exe = tool()
    if not exe:
        return dict(state(), ok=False)
    try:
        r = subprocess.run([exe, "set", profile], capture_output=True, text=True, timeout=6)
    except Exception as exc:
        return dict(state(str(exc)), ok=False)
    if r.returncode != 0:
        lines = (r.stderr or r.stdout or "").strip().splitlines()
        msg = lines[0][:160] if lines else tr("не удалось переключить профиль")
        return dict(state(msg), ok=False)
    out = state()
    out["ok"] = out.get("active") == profile
    return out


def main(argv):
    cmd = argv[0] if argv else "state"
    if cmd == "state":
        print(json.dumps(state(), ensure_ascii=False))
        return 0
    if cmd == "set" and len(argv) > 1:
        out = set_profile(argv[1].strip())
        print(json.dumps(out, ensure_ascii=False))
        return 0 if out.get("ok") else 1
    print(__doc__.strip(), file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
