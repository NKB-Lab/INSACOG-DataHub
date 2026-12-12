"""Lightweight stdlib file watcher that restarts a child process on .py edits."""

import os
import signal
import subprocess
import sys
import time

WATCH_EXTS = (".py",)
IGNORE_DIRS = {"__pycache__", ".git", ".venv", "venv", "media", "static", "static_built"}
POLL_INTERVAL = 1.0


def snapshot_mtimes(root):
    mtimes = {}
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in IGNORE_DIRS]
        for name in filenames:
            if name.endswith(WATCH_EXTS):
                path = os.path.join(dirpath, name)
                try:
                    mtimes[path] = os.stat(path).st_mtime
                except OSError:
                    pass
    return mtimes


def stop_child(proc):
    if proc is None or proc.poll() is not None:
        return
    proc.terminate()
    try:
        proc.wait(timeout=5)
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.wait()


def main():
    cmd = sys.argv[1:]
    if not cmd:
        sys.exit(2)

    root = "/app"
    last = snapshot_mtimes(root)
    proc = subprocess.Popen(cmd)

    def handle_signal(signum, _frame):
        stop_child(proc)
        sys.exit(0)

    signal.signal(signal.SIGTERM, handle_signal)
    signal.signal(signal.SIGINT, handle_signal)

    while True:
        time.sleep(POLL_INTERVAL)
        current = snapshot_mtimes(root)
        if current != last:
            print("[dev-reload] Python change detected, restarting:", " ".join(cmd), flush=True)
            stop_child(proc)
            proc = subprocess.Popen(cmd)
            last = current
        elif proc.poll() is not None:
            print(f"[dev-reload] Process exited ({proc.returncode}), restarting on next change...", flush=True)
            while current == last:
                time.sleep(POLL_INTERVAL)
                current = snapshot_mtimes(root)
            proc = subprocess.Popen(cmd)
            last = current


if __name__ == "__main__":
    main()
