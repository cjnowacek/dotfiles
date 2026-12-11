#!/usr/bin/env bash
# Show what the ~/Dropbox mount still has to upload, and upload it now.
#
#   dropbox-flush        list the queue, then push every waiting file at once
#   dropbox-flush -n     list only
#
# The mount holds a written file for 10 minutes before uploading it
# (--vfs-write-back 10m in rclone-dropbox.service, there for Blender). Until
# it is uploaded, the file exists only on this machine: dropbox.com does not
# show it, and moving or renaming its folder there leaves the file behind.
# Run this after dropping files in, and before touching them on dropbox.com.
set -euo pipefail
sock=${XDG_RUNTIME_DIR:-/run/user/$UID}/rclone-dropbox.sock
[[ -S "$sock" ]] || { echo "ERROR: mount not running (no $sock); systemctl --user status rclone-dropbox" >&2; exit 1; }
rc() { rclone rc --unix-socket "$sock" "$@"; }

queue=$(rc vfs/queue)
# One line per queued file: "<id>\t<uploading 0|1>\t<MB>\t<name>" (python: jq is not installed here).
mapfile -t rows < <(python3 -c '
import json, sys
for q in json.load(sys.stdin).get("queue") or []:
    print(q["id"], int(q["uploading"]), round(q["size"] / 1048576, 1), q["name"], sep="\t")' <<<"$queue")
n=${#rows[@]}
if ((n == 0)); then echo "Dropbox mount: nothing waiting to upload"; exit 0; fi
for row in "${rows[@]}"; do
  IFS=$'\t' read -r id up mb name <<<"$row"
  printf '%s  %8s MB  %s\n' "$([[ $up == 1 ]] && echo uploading || echo "waiting  ")" "$mb" "$name"
done
[[ "${1:-}" == "-n" ]] && { echo "$n file(s) queued"; exit 0; }

for row in "${rows[@]}"; do
  IFS=$'\t' read -r id up mb name <<<"$row"
  [[ $up == 1 ]] || rc vfs/queue-set-expiry id="$id" expiry=-1 >/dev/null
done
echo "$n file(s) pushed to upload now; run \`dropbox-flush -n\` to watch the queue empty"
