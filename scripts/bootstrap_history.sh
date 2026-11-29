#!/usr/bin/env bash
# One-time 5-season backfill (4 leagues in parallel) + NFL/MLB history + initial daily fit.
# Safe to stop and rerun (all steps are resumable).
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

echo "=== [1/6] Backfilling 5 completed seasons + current IN PARALLEL (nfl, nba, nhl, mlb) ==="
pids=()
for lg in nfl nba nhl mlb; do
  echo "  starting $lg backfill -> $LOGDIR/backfill-$lg.log"
  "$BR" backfill --db "$DB" --leagues "$lg" --seasons 5 --rate 0.5 \
    > "$LOGDIR/backfill-$lg.log" 2>&1 &
  pids+=($!)
done

fail=0
for pid in "${pids[@]}"; do
  wait "$pid" || fail=1
done
if [ "$fail" -ne 0 ]; then
  echo "WARNING: one or more parallel backfills returned non-zero; check $LOGDIR/backfill-*.log"
fi

echo "=== [2/6] Extracting player lines and team counts ==="
"$BR" extract --db "$DB" --leagues nfl,nba,nhl,mlb

echo "=== [3/6] Loading NFL nflverse play-by-play and walk-forward team history ==="
"$PY" -m bayesratings.sources.nfl_pbp --db "$DB" --from-season 2006
"$PY" -m bayesratings.nfl_team_hist --db "$DB"

echo "=== [4/6] Loading MLB extra boxes, Statcast batted balls, and walk-forward team history ==="
mkdir -p "$REPO/data/mlb_extra"
CUR_YEAR="$(date +%Y)"
for yr in $(seq 2022 "$CUR_YEAR"); do
  OUT="$REPO/data/mlb_extra/mlb_extra_${yr}.db"
  "$PY" "$REPO/scripts/backfill_mlb_extra.py" --out "$OUT" --from-season "$yr" --to-season "$yr"
  "$PY" "$REPO/scripts/load_mlb_extra.py" --db "$DB" --from "$OUT"
  "$PY" -m bayesratings.mlb_team_hist --db "$DB" --season "$yr"
done

echo "=== [5/6] Running initial update pass ==="
"$BR" update --db "$DB" --leagues nfl,nba,nhl,mlb || true

echo "=== [6/6] Running initial daily model fit + backup + Google Drive upload ==="
FORCE=1 "$REPO/scripts/run_daily.sh"

echo "=== Bootstrap complete ==="
