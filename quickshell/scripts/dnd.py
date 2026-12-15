#!/usr/bin/env python3
"""Режим «не беспокоить»: всплывающие уведомления не показываются.

    dnd.py state                 — состояние (JSON)
    dnd.py on | off | toggle     — включить, выключить или переключить
    dnd.py until <минут|1h|30m>  — включить на время (0 = до выключения)

Состояние — ~/.config/quickshell/dnd.json. Уведомления при этом всё равно
попадают в историю сайдбара, просто не всплывают карточками.
"""
import json
import os
import sys
import time

HOME = os.path.expanduser("~")
FILE = f"{HOME}/.config/quickshell/dnd.json"
DEFAULTS = {"on": False, "until": 0}


def save(data):
    os.makedirs(os.path.dirname(FILE), exist_ok=True)
    tmp = f"{FILE}.tmp.{os.getpid()}"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(data, fh, ensure_ascii=False, indent=1)
        fh.write("\n")
    os.replace(tmp, FILE)


def load():
    data = dict(DEFAULTS)
    try:
        with open(FILE, encoding="utf-8") as fh:
            saved = json.load(fh)
        if isinstance(saved, dict):
            data["on"] = bool(saved.get("on"))
            try:
                data["until"] = max(0.0, float(saved.get("until") or 0))
            except (TypeError, ValueError):
                data["until"] = 0.0
    except Exception:
        pass
    if data["on"] and data["until"] > 0 and time.time() >= data["until"]:
        data = dict(DEFAULTS)
        try:
            save(data)
        except Exception:
            pass
    return data


def state():
    data = load()
    remaining = 0
    if data["on"] and data["until"] > 0:
        remaining = max(0, int(data["until"] - time.time()))
    return {
        "ok": True,
        "on": data["on"],
        "until": data["until"],
        "remaining": remaining,
    }


def parse_minutes(value):
    text = (value or "").strip().lower()
    if text.isdigit():
        return int(text)
    if text.endswith("h") and text[:-1].replace(".", "", 1).isdigit():
        return int(float(text[:-1]) * 60)
    if text.endswith("m") and text[:-1].replace(".", "", 1).isdigit():
        return int(float(text[:-1]))
    if text.endswith(("min", "м")):
        num = text.rstrip("minм")
        if num.replace(".", "", 1).isdigit():
            return int(float(num))
    return -1


def main(argv):
    if not argv or argv[0] == "state":
        print(json.dumps(state(), ensure_ascii=False))
        return 0
    cmd = argv[0]
    data = load()
    if cmd == "on":
        data = {"on": True, "until": 0}
    elif cmd == "off":
        data = {"on": False, "until": 0}
    elif cmd == "toggle":
        data = {"on": not data["on"], "until": 0}
    elif cmd == "until" and len(argv) > 1:
        minutes = parse_minutes(argv[1])
        if minutes < 0:
            print(__doc__.strip(), file=sys.stderr)
            return 2
        if minutes == 0:
            data = {"on": False, "until": 0}
        else:
            data = {"on": True, "until": time.time() + minutes * 60}
    else:
        print(__doc__.strip(), file=sys.stderr)
        return 1
    save(data)
    print(json.dumps(state(), ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
