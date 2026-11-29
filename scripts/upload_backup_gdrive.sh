#!/usr/bin/env bash
# Upload the latest compressed SQLite backup to Google Drive via gws CLI
# and prune older remote snapshots beyond BAYESRATINGS_GDRIVE_KEEP (default 7).
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
if [ -f "$REPO/.env" ]; then
  set -a
  # shellcheck disable=SC1091
  . "$REPO/.env"
  set +a
fi

FOLDER_ID="${BAYESRATINGS_GDRIVE_FOLDER_ID:-}"
KEEP="${BAYESRATINGS_GDRIVE_KEEP:-7}"
BACKUP_DIR="${1:-$REPO/backups}"

if [ -z "$FOLDER_ID" ]; then
  echo "BAYESRATINGS_GDRIVE_FOLDER_ID not set; skipping Google Drive upload"
  exit 0
fi

GWS="$(command -v gws || echo /opt/homebrew/bin/gws)"
if [ ! -x "$GWS" ]; then
  echo "gws CLI not found; skipping Google Drive upload"
  exit 1
fi

LATEST="$(ls -1t "$BACKUP_DIR"/bayesratings-*.db.gz 2>/dev/null | head -n 1 || true)"
if [ -z "$LATEST" ]; then
  echo "no backup archive found in $BACKUP_DIR"
  exit 1
fi

BASENAME="$(basename "$LATEST")"
echo "$(TZ=America/Chicago date '+%F %T CT') gdrive: uploading $BASENAME to folder $FOLDER_ID"
"$GWS" drive +upload "$LATEST" --parent "$FOLDER_ID" --name "$BASENAME"

# Prune older backups in the Drive folder, keeping the newest $KEEP
PY="$REPO/.venv/bin/python"
[ -x "$PY" ] || PY="$(command -v python3)"
OLD_IDS="$("$GWS" drive files list --params "{\"q\": \"'$FOLDER_ID' in parents and trashed = false\", \"orderBy\": \"createdTime desc\", \"pageSize\": 100, \"fields\": \"files(id,name,createdTime)\"}" | "$PY" -c "
import json, re, sys
raw = sys.stdin.read()
start = raw.find('{')
if start < 0:
    sys.exit(0)
data = json.loads(raw[start:])
files = [f for f in data.get('files', []) if re.match(r'^bayesratings-\d{4}-\d{2}-\d{2}\.db\.gz$', f.get('name', ''))]
keep = int(sys.argv[1])
for f in files[keep:]:
    print(f['id'], f['name'])
" "$KEEP")"

if [ -n "$OLD_IDS" ]; then
  while read -r fid fname; do
    [ -z "$fid" ] && continue
    echo "$(TZ=America/Chicago date '+%F %T CT') gdrive: deleting old remote backup $fname ($fid)"
    "$GWS" drive files delete --params "{\"fileId\": \"$fid\"}" >/dev/null || true
  done <<< "$OLD_IDS"
fi

echo "$(TZ=America/Chicago date '+%F %T CT') gdrive: done"
