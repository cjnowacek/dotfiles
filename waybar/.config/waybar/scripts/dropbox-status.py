#!/usr/bin/env python3
"""Waybar custom module + live view for the rclone Dropbox mount.

  dropbox-status.py            one JSON line for waybar: {text, tooltip, class}
  dropbox-status.py --watch    live upload view in a terminal (left-click opens it)

Reads the mount's upload queue over its control socket
($XDG_RUNTIME_DIR/rclone-dropbox.sock, opened by --rc in
rclone-dropbox.service). A file written into ~/Dropbox waits 10 minutes before
it uploads; until then it exists only on this machine. The bar says so:

  mounted     nothing pending
  waiting     files queued, none uploading yet (text: "N waiting")
  uploading   text: "up X/N  P%"
  unmounted   service down

Uploads made THROUGH the mount show with progress. A separate `rclone copy`
or `sync` to dropbox: (a script, an agent) talks to Dropbox directly and
reports no progress here; it is only detected, and shown as "direct upload".
"""
import json, os, subprocess, sys, time

SOCK = os.path.join(os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}"), "rclone-dropbox.sock")
MNT = os.path.expanduser("~/Dropbox")
ICON = chr(0xF01E5)  # Nerd Font md-dropbox; built here because editors strip a raw glyph


def rc(cmd):
    out = subprocess.run(["rclone", "rc", "--unix-socket", SOCK, cmd],
                         capture_output=True, text=True, timeout=8)
    return json.loads(out.stdout) if out.returncode == 0 else {}


def mounted():
    return (os.path.ismount(MNT) and subprocess.run(
        ["systemctl", "--user", "is-active", "--quiet", "rclone-dropbox.service"]).returncode == 0)


def direct_uploads():
    """Other rclone processes writing to dropbox: right now (not the mount)."""
    out = subprocess.run(["pgrep", "-af", r"rclone (copy|copyto|sync|move|moveto) "],
                         capture_output=True, text=True).stdout.splitlines()
    cmds = [l.split(" ", 1)[1] for l in out if " " in l]
    return [c for c in cmds if c.split()[0].endswith("rclone") and "dropbox:" in c and "--dry-run" not in c]


def mb(n):
    return f"{n / 1048576:.0f} MB" if n >= 1048576 else f"{n / 1024:.0f} KB"


def snapshot():
    """-> list of dicts: name, size, done (bytes), state, speed, eta, wait (s until upload)"""
    queue = rc("vfs/queue").get("queue") or []
    moving = {t.get("name"): t for t in rc("core/stats").get("transferring") or []}
    rows = []
    for q in queue:
        t = moving.get(q["name"], {})
        rows.append({
            "name": q["name"], "size": q.get("size", 0), "done": t.get("bytes", 0),
            "state": "uploading" if q.get("uploading") else "waiting",
            "speed": t.get("speed", 0) or 0, "eta": t.get("eta"),
            "wait": max(0, q.get("expiry", 0)), "tries": q.get("tries", 0),
        })
    rows.sort(key=lambda r: (r["state"] != "uploading", r["wait"], r["name"]))
    return rows


def line(r, width=24):
    if r["state"] == "uploading":
        pct = r["done"] / r["size"] if r["size"] else 0
        fill = int(pct * width)
        bar = "#" * fill + "-" * (width - fill)
        extra = f"{mb(r['speed'])}/s" + (f", {int(r['eta'])}s left" if r["eta"] else "")
        return f"[{bar}] {pct:4.0%}  {mb(r['size']):>8}  {r['name']}  ({extra})"
    m, s = divmod(int(r["wait"]), 60)
    retry = f", try {r['tries'] + 1}" if r["tries"] else ""
    return f"[{'.' * width}] wait  {mb(r['size']):>8}  {r['name']}  (uploads in {m}m{s:02d}s{retry})"


def bar():
    if not mounted():
        state = subprocess.run(["systemctl", "--user", "is-active", "rclone-dropbox.service"],
                               capture_output=True, text=True).stdout.strip() or "unknown"
        return {"text": f"{ICON}  Dropbox down", "class": "unmounted",
                "tooltip": f"Dropbox NOT mounted (service: {state})\nRight-click: restart"}
    rows = snapshot()
    hint = "Left-click: live progress  •  Middle-click: upload now  •  Right-click: restart"
    direct = direct_uploads()
    if not rows and direct:
        return {"text": f"{ICON}  direct upload", "class": "uploading",
                "tooltip": "A separate rclone job is uploading to Dropbox (no progress available here):\n"
                           + "\n".join(d[:110] for d in direct) + f"\n{hint}"}
    if not rows:
        return {"text": f"{ICON}  Dropbox", "class": "mounted",
                "tooltip": f"Dropbox mounted: nothing waiting in the mount's queue\n{hint}"}
    up = [r for r in rows if r["state"] == "uploading"]
    total = sum(r["size"] for r in rows)
    listing = "\n".join(f"{r['state']:9} {mb(r['size']):>8}  {r['name']}" for r in rows[:15])
    if len(rows) > 15:
        listing += f"\n… and {len(rows) - 15} more"
    if up:
        pct = sum(r["done"] for r in rows) / total if total else 0
        text, cls = f"{ICON}  up {len(up)}/{len(rows)}  {pct:.0%}", "uploading"
    else:
        m = int(min(r["wait"] for r in rows) // 60) + 1
        text, cls = f"{ICON}  {len(rows)} waiting", "waiting"
        listing = f"Not on Dropbox yet: first upload in about {m} min\n" + listing
    return {"text": text, "class": cls, "tooltip": f"{listing}\n{mb(total)} pending\n{hint}"}


def watch():
    try:
        while True:
            out = ["\033[H\033[2J" + "Dropbox mount: upload queue   (f = upload now, q = quit)\n"]
            if not mounted():
                out.append("mount is DOWN: systemctl --user status rclone-dropbox")
            else:
                rows = snapshot()
                out += [line(r) for r in rows] or ["nothing waiting in the mount's queue"]
                for d in direct_uploads():
                    out.append(f"\ndirect upload running (no progress available): {d[:100]}")
                if rows:
                    out.append(f"\n{len(rows)} file(s), {mb(sum(r['size'] for r in rows))} pending")
            print("\n".join(out), flush=True)
            key = read_key(1.0)
            if key == "q":
                return
            if key == "f":
                subprocess.run([os.path.expanduser("~/.local/bin/dropbox-flush")], capture_output=True)
    except KeyboardInterrupt:
        pass


def read_key(timeout):
    import select, termios, tty
    if not sys.stdin.isatty():
        time.sleep(timeout); return ""
    fd = sys.stdin.fileno(); old = termios.tcgetattr(fd)
    try:
        tty.setcbreak(fd)
        return sys.stdin.read(1) if select.select([sys.stdin], [], [], timeout)[0] else ""
    finally:
        termios.tcsetattr(fd, termios.TCSADRAIN, old)


if __name__ == "__main__":
    if "--watch" in sys.argv:
        watch()
    else:
        try:
            print(json.dumps(bar()))
        except Exception as e:  # never leave the bar slot blank
            print(json.dumps({"text": f"{ICON}  Dropbox ?", "class": "unmounted", "tooltip": f"status script failed: {e}"}))
