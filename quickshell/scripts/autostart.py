#!/usr/bin/env python3
"""Автозапуск приложений в ~/.config/autostart (*.desktop).

    autostart.py list                 — список приложений и тумблеров (JSON)
    autostart.py add <имя> <команда>  — добавить приложение
    autostart.py set <id> true|false  — включить или выключить
    autostart.py remove <id>          — убрать приложение
    autostart.py run                  — запустить включённые (вызывается sway)

Файлы обычные .desktop: их можно создавать и другими программами. Тумблер
пишет Hidden=true/false и X-GNOME-Autostart-enabled, ничего не удаляя.
"""
import json
import os
import re
import shlex
import shutil
import subprocess
import sys

HOME = os.path.expanduser("~")
DIR = f"{HOME}/.config/autostart"

TRANSLIT = {
    "а": "a", "б": "b", "в": "v", "г": "g", "д": "d", "е": "e", "ё": "e",
    "ж": "zh", "з": "z", "и": "i", "й": "y", "к": "k", "л": "l", "м": "m",
    "н": "n", "о": "o", "п": "p", "р": "r", "с": "s", "т": "t", "у": "u",
    "ф": "f", "х": "h", "ц": "ts", "ч": "ch", "ш": "sh", "щ": "sch",
    "ъ": "", "ы": "y", "ь": "", "э": "e", "ю": "yu", "я": "ya",
    "і": "i", "ї": "yi", "є": "ye", "ґ": "g",
}


def truthy(value):
    return str(value).strip().lower() in ("1", "true", "yes", "on", "да")


def read_desktop(path):
    """Поля секции [Desktop Entry] как словарь (первое значение ключа)."""
    data = {}
    section = ""
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            lines = fh.read().splitlines()
    except OSError:
        return data
    for line in lines:
        s = line.strip()
        if not s or s.startswith("#"):
            continue
        if s.startswith("[") and s.endswith("]"):
            section = s[1:-1].strip()
            continue
        if section != "Desktop Entry" or "=" not in s:
            continue
        key, value = s.split("=", 1)
        key = key.strip()
        if key not in data:
            data[key] = value.strip()
    return data


def is_enabled(entry):
    if str(entry.get("Hidden", "")).lower() == "true":
        return False
    if str(entry.get("X-GNOME-Autostart-enabled", "true")).lower() in ("false", "0", "no"):
        return False
    return True


def item_from_file(filename):
    path = os.path.join(DIR, filename)
    entry = read_desktop(path)
    if not entry:
        return None
    ident = filename[:-len(".desktop")]
    return {
        "id": ident,
        "name": entry.get("Name") or ident,
        "cmd": entry.get("Exec") or "",
        "enabled": is_enabled(entry),
        "file": path,
    }


def list_items():
    if not os.path.isdir(DIR):
        return []
    out = []
    for fn in sorted(os.listdir(DIR)):
        if not fn.endswith(".desktop"):
            continue
        item = item_from_file(fn)
        if item:
            out.append(item)
    out.sort(key=lambda i: (str(i.get("name") or "").lower(), i["id"]))
    return out


def write_file(ident, text):
    os.makedirs(DIR, exist_ok=True)
    path = os.path.join(DIR, ident + ".desktop")
    tmp = f"{path}.tmp.{os.getpid()}"
    with open(tmp, "w", encoding="utf-8") as fh:
        fh.write(text)
    os.replace(tmp, path)
    return path


def update_keys(ident, changes):
    """Поменять ключи в [Desktop Entry], не трогая остальные строки."""
    path = os.path.join(DIR, ident + ".desktop")
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            lines = fh.read().splitlines()
    except OSError:
        return False
    start = -1
    end = len(lines)
    for i, line in enumerate(lines):
        s = line.strip()
        if s == "[Desktop Entry]":
            start = i
            for j in range(i + 1, len(lines)):
                if lines[j].strip().startswith("[") and lines[j].strip().endswith("]"):
                    end = j
                    break
            break
    if start < 0:
        lines.insert(0, "[Desktop Entry]")
        end = len(lines)
    remaining = dict(changes)
    for i in range(start + 1, end):
        line = lines[i]
        if "=" not in line or line.lstrip().startswith("#"):
            continue
        key = line.split("=", 1)[0].strip()
        if key in remaining:
            lines[i] = key + "=" + str(remaining.pop(key))
    if remaining:
        insert = end
        for key, value in remaining.items():
            lines.insert(insert, key + "=" + str(value))
            insert += 1
    write_file(ident, "\n".join(lines) + "\n")
    return True


def slugify(name):
    text = str(name or "").strip().lower()
    text = "".join(TRANSLIT.get(ch, ch) for ch in text)
    text = re.sub(r"[^a-z0-9]+", "-", text).strip("-")
    return (text[:40] or "app")


def cmd_add(name, cmd):
    name = " ".join(str(name or "").split())
    cmd = str(cmd or "").strip()
    if not cmd:
        return {"ok": False, "error": "нужна команда"}
    if not name:
        try:
            name = shlex.split(cmd)[0]
        except Exception:
            name = "Приложение"
    base = slugify(name)
    ident = base
    n = 2
    while os.path.exists(os.path.join(DIR, ident + ".desktop")):
        ident = f"{base}-{n}"
        n += 1
    text = "\n".join([
        "[Desktop Entry]",
        "Type=Application",
        "Name=" + name,
        "Exec=" + cmd,
        "X-GNOME-Autostart-enabled=true",
        "",
    ])
    write_file(ident, text)
    return {"ok": True, "id": ident, "items": list_items()}


def cmd_set(ident, enabled):
    if not re.fullmatch(r"[A-Za-z0-9._-]+", ident or ""):
        return {"ok": False, "error": "неверный id"}
    path = os.path.join(DIR, ident + ".desktop")
    if not os.path.isfile(path):
        return {"ok": False, "error": "не найдено"}
    on = truthy(enabled)
    update_keys(ident, {
        "Hidden": "false" if on else "true",
        "X-GNOME-Autostart-enabled": "true" if on else "false",
    })
    return {"ok": True, "items": list_items()}


def cmd_remove(ident):
    if not re.fullmatch(r"[A-Za-z0-9._-]+", ident or ""):
        return {"ok": False, "error": "неверный id"}
    path = os.path.join(DIR, ident + ".desktop")
    try:
        os.remove(path)
    except OSError:
        return {"ok": False, "error": "не найдено"}
    return {"ok": True, "items": list_items()}


def session_allowed(entry):
    only = [x.strip().lower() for x in str(entry.get("OnlyShowIn") or "").split(";") if x.strip()]
    if only and not any(x in ("sway", "swayfx") for x in only):
        return False
    not_in = [x.strip().lower() for x in str(entry.get("NotShowIn") or "").split(";") if x.strip()]
    if any(x in ("sway", "swayfx") for x in not_in):
        return False
    return True


def clean_exec(raw):
    text = re.sub(r"%[fFuUdDnNickvm]", "", raw or "")
    return text.replace("%%", "%").strip()


def cmd_run():
    if not os.path.isdir(DIR):
        return 0
    for fn in sorted(os.listdir(DIR)):
        if not fn.endswith(".desktop"):
            continue
        path = os.path.join(DIR, fn)
        entry = read_desktop(path)
        if not entry or not is_enabled(entry) or not session_allowed(entry):
            continue
        try_exec = entry.get("TryExec") or ""
        if try_exec and not shutil.which(try_exec):
            continue
        raw = clean_exec(entry.get("Exec") or "")
        if not raw:
            continue
        try:
            argv = shlex.split(raw, posix=True)
        except Exception:
            continue
        if not argv:
            continue
        try:
            subprocess.Popen(argv, cwd=HOME, stdin=subprocess.DEVNULL,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             start_new_session=True)
        except Exception:
            pass
    return 0


def main(argv):
    if not argv or argv[0] == "list":
        print(json.dumps({"ok": True, "items": list_items()}, ensure_ascii=False))
        return 0
    cmd = argv[0]
    if cmd == "add" and len(argv) > 2:
        result = cmd_add(argv[1], " ".join(argv[2:]))
        print(json.dumps(result, ensure_ascii=False))
        return 0 if result.get("ok") else 2
    if cmd == "set" and len(argv) > 2:
        result = cmd_set(argv[1], argv[2])
        print(json.dumps(result, ensure_ascii=False))
        return 0 if result.get("ok") else 2
    if cmd == "remove" and len(argv) > 1:
        result = cmd_remove(argv[1])
        print(json.dumps(result, ensure_ascii=False))
        return 0 if result.get("ok") else 2
    if cmd == "run":
        return cmd_run()
    print(__doc__.strip(), file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
