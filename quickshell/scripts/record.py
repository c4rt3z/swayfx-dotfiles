#!/usr/bin/env python3
"""Запись экрана (wf-recorder) для сайдбара.

    record.py status               — состояние записи и настройки звука (JSON)
    record.py start [full|region]  — начать запись всего экрана или области
    record.py toggle [full|region] — начать, а если уже пишем — остановить
    record.py stop                 — остановить запись и сохранить файл
    record.py set mic true|false   — писать ли микрофон
    record.py set desktop true|false — писать ли звук системы
    record.py open                 — открыть папку с записями

Файлы лежат в ~/Видео/Recordings (папку берём у xdg-user-dir).
Состояние — ~/.cache/quickshell/recording.json: pid wf-recorder, путь к файлу
и время старта; настройки звука — ~/.config/quickshell/recording.json.
Если процесс пропал (упал или убит), status сам подчищает состояние.

Звук как в OBS: микрофон и звук системы — два независимых тумблера. wf-recorder
умеет захватывать только одно устройство, поэтому если включены оба, делаем
временный null-sink и два module-loopback в него (через pactl), а пишем его
monitor. Модули выгружаются в stop/status, если запись завершилась сама.
При старте области сначала спрашиваем геометрию у slurp; отмена выделения —
не ошибка, просто ничего не начинаем.
"""
import json
import os
import shutil
import signal
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from i18n import tr  # noqa: E402

HOME = os.path.expanduser("~")
CACHE = f"{HOME}/.cache/quickshell"
STATE = f"{CACHE}/recording.json"
LOG = f"{CACHE}/record.log"
CFG = f"{HOME}/.config/quickshell/recording.json"
CFG_DEFAULTS = {"mic": False, "desktop": False}


def notify(title, body):
    if shutil.which("notify-send") is None:
        return
    try:
        subprocess.Popen(["notify-send", title, body])
    except Exception:
        pass


def videos_dir():
    base = ""
    if shutil.which("xdg-user-dir"):
        try:
            r = subprocess.run(["xdg-user-dir", "VIDEOS"], capture_output=True, timeout=3)
            base = (r.stdout or b"").decode("utf-8", "replace").strip()
        except Exception:
            base = ""
    if not base or base == HOME:
        base = os.path.expanduser("~/Videos")
    path = os.path.join(base, "Recordings")
    os.makedirs(path, exist_ok=True)
    return path


def have_tool():
    return shutil.which("wf-recorder") is not None


def truthy(value):
    return str(value).strip().lower() in ("1", "true", "yes", "on", "да")


# ── настройки звука ────────────────────────────────────────────────────────


def load_cfg():
    data = dict(CFG_DEFAULTS)
    try:
        with open(CFG, encoding="utf-8") as fh:
            saved = json.load(fh)
        if isinstance(saved, dict):
            for key in data:
                if key in saved:
                    data[key] = bool(saved[key])
    except Exception:
        pass
    return data


def save_cfg(data):
    os.makedirs(os.path.dirname(CFG), exist_ok=True)
    tmp = f"{CFG}.tmp.{os.getpid()}"
    try:
        with open(tmp, "w", encoding="utf-8") as fh:
            json.dump(data, fh, ensure_ascii=False, indent=1)
            fh.write("\n")
        os.replace(tmp, CFG)
    except Exception:
        pass


def pactl(*args, timeout=4):
    exe = shutil.which("pactl")
    if not exe:
        return 127, ""
    try:
        r = subprocess.run([exe] + list(args), capture_output=True, text=True,
                           timeout=timeout)
        return r.returncode, (r.stdout or "").strip()
    except Exception:
        return 1, ""


def pactl_default(get_arg, info_label):
    rc, out = pactl(get_arg)
    if rc == 0 and out:
        return out.splitlines()[0].strip()
    rc, out = pactl("info")
    if rc == 0:
        for line in out.splitlines():
            if line.startswith(info_label):
                return line.split(":", 1)[1].strip()
    return ""


def unload_modules(modules):
    for mid in reversed(list(modules or [])):
        mid = str(mid).strip()
        if mid.isdigit():
            pactl("unload-module", mid)


def create_mix(source, monitor):
    """Смешать два источника в отдельный null-sink; вернуть (device, modules, err)."""
    if not shutil.which("pactl"):
        return "", [], tr("нет pactl — не удалось смешать микрофон и звук системы")
    name = "qs_rec_mix_" + str(os.getpid()) + "_" + str(int(time.time() * 1000) % 100000)
    rc, out = pactl("load-module", "module-null-sink", "sink_name=" + name)
    module = out.splitlines()[0].strip() if out else ""
    if rc != 0 or not module.isdigit():
        return "", [], tr("не удалось создать микшер звука")
    modules = [module]
    for src in (source, monitor):
        rc, out = pactl("load-module", "module-loopback", "source=" + src,
                        "sink=" + name, "latency_msec=20")
        mid = out.splitlines()[0].strip() if out else ""
        if rc != 0 or not mid.isdigit():
            unload_modules(modules)
            return "", [], tr("не удалось создать микшер звука")
        modules.append(mid)
    return name + ".monitor", modules, ""


def audio_args(cfg):
    """Аргументы wf-recorder для звука и временные модули PulseAudio."""
    mic = bool(cfg.get("mic"))
    desktop = bool(cfg.get("desktop"))
    if not mic and not desktop:
        return [], [], "", ""
    source = pactl_default("get-default-source", "Default Source") or "@DEFAULT_SOURCE@"
    sink = pactl_default("get-default-sink", "Default Sink")
    monitor = (sink + ".monitor") if sink else "@DEFAULT_MONITOR@"
    if mic and desktop:
        device, modules, err = create_mix(source, monitor)
        if err:
            return [], modules, "", err
        return ["--audio=" + device], modules, "both", ""
    if mic:
        return ["--audio=" + source], [], "mic", ""
    return ["--audio=" + monitor], [], "desktop", ""


# ── состояние процесса ─────────────────────────────────────────────────────


def proc_alive(pid):
    """Жив ли ещё именно wf-recorder с этим pid (зомби считаем мёртвым)."""
    try:
        pid = int(pid)
        with open(f"/proc/{pid}/stat", encoding="utf-8") as fh:
            stat = fh.read()
        if stat.rsplit(")", 1)[1].split()[0] == "Z":
            return False
        with open(f"/proc/{pid}/cmdline", "rb") as fh:
            cmd = fh.read().decode("utf-8", "replace")
        if "wf-recorder" not in cmd and "wl-screenrec" not in cmd:
            return False
        os.kill(pid, 0)
        return True
    except Exception:
        return False


def read_state():
    try:
        with open(STATE, encoding="utf-8") as fh:
            data = json.load(fh)
        return data if isinstance(data, dict) else {}
    except Exception:
        return {}


def write_state(data):
    os.makedirs(CACHE, exist_ok=True)
    tmp = f"{STATE}.tmp.{os.getpid()}"
    try:
        with open(tmp, "w", encoding="utf-8") as fh:
            json.dump(data, fh, ensure_ascii=False)
        os.replace(tmp, STATE)
    except Exception:
        pass


def clear_state(modules=None):
    unload_modules(modules)
    try:
        os.remove(STATE)
    except Exception:
        pass


def log_tail():
    try:
        with open(LOG, encoding="utf-8", errors="replace") as fh:
            lines = [l.strip() for l in fh.read().splitlines() if l.strip()]
        return (lines[-1] if lines else "")[:240]
    except Exception:
        return ""


def status(extra=None):
    state = read_state()
    pid = state.get("pid")
    recording = bool(pid) and proc_alive(pid)
    if state and not recording:
        clear_state(state.get("modules") or [])
        state = {}
    path = str(state.get("path") or "")
    size = 0
    if path:
        try:
            size = os.path.getsize(path)
        except Exception:
            size = 0
    started = float(state.get("started") or 0)
    available = have_tool()
    cfg = load_cfg()
    out = {
        "available": available,
        "recording": recording,
        "elapsed": max(0, int(time.time() - started)) if recording and started else 0,
        "path": path,
        "name": os.path.basename(path) if path else "",
        "size": size,
        "dir": videos_dir(),
        "mode": str(state.get("mode") or ""),
        "audio": str(state.get("audio") or "") if recording else "",
        "mic": cfg["mic"],
        "desktop": cfg["desktop"],
        "error": "" if available else tr("нет wf-recorder — установите wf-recorder"),
    }
    if extra:
        out.update(extra)
    return out


def cmd_start(mode="full"):
    if mode not in ("full", "region"):
        mode = "full"
    if not have_tool():
        return status({"ok": False, "error": tr("нет wf-recorder — установите wf-recorder")})
    cur = status()
    if cur["recording"]:
        return status({"ok": True, "already": True})

    geometry = ""
    if mode == "region":
        if shutil.which("slurp") is None:
            return status({"ok": False, "error": tr("нет slurp — установите slurp")})
        try:
            r = subprocess.run(["slurp"], capture_output=True, timeout=300)
        except Exception:
            return status({"ok": False, "error": tr("не удалось выбрать область")})
        geometry = (r.stdout or b"").decode("utf-8", "replace").strip()
        if r.returncode != 0 or not geometry:
            return status({"ok": False, "cancelled": True})

    extra, modules, audio_label, audio_err = audio_args(load_cfg())
    if audio_err:
        return status({"ok": False, "error": audio_err})

    folder = videos_dir()
    path = os.path.join(folder, time.strftime("%Y-%m-%d_%H-%M-%S") + ".mp4")
    cmd = ["wf-recorder", "-f", path]
    if geometry:
        cmd += ["-g", geometry]
    cmd += extra

    os.makedirs(CACHE, exist_ok=True)
    try:
        log = open(LOG, "wb")
    except Exception:
        log = subprocess.DEVNULL
    try:
        proc = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                stderr=log, start_new_session=True, cwd=HOME)
    except Exception as exc:
        unload_modules(modules)
        return status({"ok": False, "error": str(exc)})
    finally:
        try:
            if log is not subprocess.DEVNULL:
                log.close()
        except Exception:
            pass

    write_state({"pid": proc.pid, "path": path, "started": time.time(),
                 "mode": mode, "audio": audio_label, "modules": modules})
    # wf-recorder может сразу упасть (нет протокола, занят экран и т. п.) —
    # даём ему полсекунды и показываем причину из лога
    for _ in range(10):
        if proc.poll() is not None:
            break
        time.sleep(0.05)
    if proc.poll() is not None:
        clear_state(modules)
        msg = log_tail() or tr("wf-recorder завершился с ошибкой")
        return status({"ok": False, "error": msg})

    notify(tr("Запись экрана"), tr("Идёт запись") + ": " + os.path.basename(path))
    return status({"ok": True})


def cmd_stop():
    state = read_state()
    pid = state.get("pid")
    modules = state.get("modules") or []
    if not pid:
        return status({"ok": True, "stopped": False})
    alive = proc_alive(pid)
    if alive:
        try:
            os.kill(int(pid), signal.SIGINT)
        except Exception:
            pass
        for _ in range(80):
            if not proc_alive(pid):
                break
            time.sleep(0.05)
        if proc_alive(pid):
            try:
                os.kill(int(pid), signal.SIGTERM)
            except Exception:
                pass
            time.sleep(0.5)
        if proc_alive(pid):
            try:
                os.kill(int(pid), signal.SIGKILL)
            except Exception:
                pass
    path = str(state.get("path") or "")
    name = os.path.basename(path) if path else ""
    clear_state(modules)
    if name:
        notify(tr("Запись экрана"), tr("Запись сохранена") + ": " + name)
    return status({"ok": True, "stopped": True, "name": name, "path": path})


def cmd_toggle(mode="full"):
    if status()["recording"]:
        return cmd_stop()
    return cmd_start(mode)


def cmd_set(key, value):
    if key not in CFG_DEFAULTS:
        return status({"ok": False, "error": tr("неизвестная настройка звука")})
    cfg = load_cfg()
    cfg[key] = truthy(value)
    save_cfg(cfg)
    return status({"ok": True})


def cmd_open():
    folder = videos_dir()
    exe = shutil.which("xdg-open")
    if exe:
        try:
            subprocess.Popen([exe, folder], stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL)
        except Exception:
            pass
    return 0


def main(argv):
    cmd = argv[0] if argv else "status"
    if cmd == "status":
        print(json.dumps(status(), ensure_ascii=False))
        return 0
    if cmd == "start":
        mode = argv[1] if len(argv) > 1 else "full"
        result = cmd_start(mode)
        print(json.dumps(result, ensure_ascii=False))
        return 0 if result.get("ok") else 1
    if cmd == "toggle":
        mode = argv[1] if len(argv) > 1 else "full"
        result = cmd_toggle(mode)
        print(json.dumps(result, ensure_ascii=False))
        return 0 if result.get("ok") else 1
    if cmd == "stop":
        print(json.dumps(cmd_stop(), ensure_ascii=False))
        return 0
    if cmd == "set" and len(argv) >= 3:
        result = cmd_set(argv[1], argv[2])
        print(json.dumps(result, ensure_ascii=False))
        return 0 if result.get("ok") else 2
    if cmd == "open":
        return cmd_open()
    print(__doc__.strip(), file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
