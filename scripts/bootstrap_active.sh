#!/usr/bin/env bash
# Fast track for active in-season leagues: NFL, NBA, NHL (MLB decoupled).
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO"
if [ -f "$REPO/.env" ]; then
  set -a
  # shellcheck disable=SC1091
  . "$REPO/.env"
  set +a
fi

PY="$REPO/.venv/bin/python"
BR="$REPO/.venv/bin/bayesratings"
DB="${BAYESRATINGS_DB:-$REPO/data/bayesratings.db}"
LOGDIR="$REPO/data/status"
mkdir -p "$LOGDIR"

echo "=== [1/5] Resuming parallel 5-season backfill for NFL, NBA, NHL ==="
pids=()
for lg in nfl nba nhl; do
  "$BR" backfill --db "$DB" --leagues "$lg" --seasons 5 --rate 0.5 \
    >> "$LOGDIR/backfill-$lg.log" 2>&1 &
  pids+=($!)
done
for pid in "${pids[@]}"; do
  wait "$pid" || true
done

echo "=== [2/5] Extracting player lines and team counts (NFL, NBA, NHL) ==="
"$BR" extract --db "$DB" --leagues nfl,nba,nhl

echo "=== [3/5] Loading NFL nflverse play-by-play and walk-forward team history ==="
"$PY" -m bayesratings.sources.nfl_pbp --db "$DB" --from-season 2006
"$PY" -m bayesratings.nfl_team_hist --db "$DB"

echo "=== [4/5] Running initial update pass (NFL, NBA, NHL) ==="
"$BR" update --db "$DB" --leagues nfl,nba,nhl || true

echo "=== [5/5] Running initial daily fit + backup + Google Drive upload ==="
FORCE=1 "$REPO/scripts/run_daily.sh"

echo "=== Active leagues (NFL, NBA, NHL) bootstrap complete! ==="
