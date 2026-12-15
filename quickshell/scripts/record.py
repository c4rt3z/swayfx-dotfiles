#!/usr/bin/env python3
"""Запись экрана (wf-recorder) для сайдбара.

    record.py status           — состояние записи (JSON)
    record.py start [full|region] — начать запись всего экрана или области
    record.py stop             — остановить запись и сохранить файл
    record.py open             — открыть папку с записями

Файлы лежат в ~/Видео/Recordings (папку берём у xdg-user-dir).
Состояние — ~/.cache/quickshell/recording.json: pid wf-recorder, путь к файлу
и время старта. Если процесс пропал (упал или убит), status сам подчищает
состояние. При старте области сначала спрашиваем геометрию у slurp; отмена
выделения — не ошибка, просто ничего не начинаем.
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


def clear_state():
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
        clear_state()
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
    out = {
        "available": available,
        "recording": recording,
        "elapsed": max(0, int(time.time() - started)) if recording and started else 0,
        "path": path,
        "name": os.path.basename(path) if path else "",
        "size": size,
        "dir": videos_dir(),
        "mode": str(state.get("mode") or ""),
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

    folder = videos_dir()
    path = os.path.join(folder, time.strftime("%Y-%m-%d_%H-%M-%S") + ".mp4")
    cmd = ["wf-recorder", "-f", path]
    if geometry:
        cmd += ["-g", geometry]

    os.makedirs(CACHE, exist_ok=True)
    try:
        log = open(LOG, "wb")
    except Exception:
        log = subprocess.DEVNULL
    try:
        proc = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                stderr=log, start_new_session=True, cwd=HOME)
    except Exception as exc:
        return status({"ok": False, "error": str(exc)})
    finally:
        try:
            if log is not subprocess.DEVNULL:
                log.close()
        except Exception:
            pass

    write_state({"pid": proc.pid, "path": path, "started": time.time(), "mode": mode})
    # wf-recorder может сразу упасть (нет протокола, занят экран и т. п.) —
    # даём ему полсекунды и показываем причину из лога
    for _ in range(10):
        if proc.poll() is not None:
            break
        time.sleep(0.05)
    if proc.poll() is not None:
        clear_state()
        msg = log_tail() or tr("wf-recorder завершился с ошибкой")
        return status({"ok": False, "error": msg})

    notify(tr("Запись экрана"), tr("Идёт запись") + ": " + os.path.basename(path))
    return status({"ok": True})


def cmd_stop():
    state = read_state()
    pid = state.get("pid")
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
    clear_state()
    if name:
        notify(tr("Запись экрана"), tr("Запись сохранена") + ": " + name)
    return status({"ok": True, "stopped": True, "name": name, "path": path})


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
    if cmd == "stop":
        print(json.dumps(cmd_stop(), ensure_ascii=False))
        return 0
    if cmd == "open":
        return cmd_open()
    print(__doc__.strip(), file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
