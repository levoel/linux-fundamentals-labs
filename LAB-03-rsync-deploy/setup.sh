#!/usr/bin/env bash
# setup.sh — prepare mock daily-reports source and empty backup target.
# Idempotent: re-running clears source and recreates, preserves backup.

set -euo pipefail

SOURCE="/tmp/daily-reports-source"
BACKUP="/tmp/daily-reports-backup"

# Use a fixed "today" matching the course date so verify.sh expectations are stable.
TODAY="2026-05-13"

log() { printf '[setup] %s\n' "$*"; }

log "preparing source dir: $SOURCE"
rm -rf "$SOURCE"
mkdir -p "$SOURCE"

# Generate 9 days (today + 8 prior). Retention=7 keeps today..today-6 (7 days);
# day-7 (== cutoff, lexicographic boundary) and day-8 must be pruned.
for offset in 0 1 2 3 4 5 6 7 8; do
    # cross-platform date arithmetic
    if date -v-1d +%Y-%m-%d >/dev/null 2>&1; then
        # BSD date (macOS)
        d=$(date -j -f "%Y-%m-%d" -v-"${offset}"d "$TODAY" +%Y-%m-%d)
    else
        # GNU date (Linux)
        d=$(date -d "$TODAY -$offset days" +%Y-%m-%d)
    fi

    day_dir="$SOURCE/$d"
    mkdir -p "$day_dir"

    # ~50 files of mixed types per day
    for i in $(seq -w 1 20); do
        cat > "$day_dir/orders_chunk_${i}.csv" <<EOF
order_id,user_id,amount,created_at
${i}001,u1001,${i}.99,${d}T08:00:00Z
${i}002,u1002,${i}9.50,${d}T08:00:01Z
${i}003,u1003,${i}99.00,${d}T08:00:02Z
EOF
    done

    for i in $(seq -w 1 15); do
        # 10# prefix forces base-10 (avoid octal interpretation for 08, 09)
        printf '{"date":"%s","metric":"users_active","value":%d}\n' "$d" "$((1000 + 10#$i + offset * 50))" \
            > "$day_dir/metric_users_${i}.json"
    done

    for i in $(seq -w 1 15); do
        # log files — slightly bigger
        {
            echo "# Airflow task log for $d (chunk $i)"
            for ln in $(seq 1 50); do
                printf '[%s 08:%02d:%02d] INFO line %d for chunk %s\n' "$d" "$((ln % 60))" "$((ln * 2 % 60))" "$ln" "$i"
            done
        } > "$day_dir/task_log_${i}.log"
    done

    # Set mtime on the directory to its date (so retention by mtime works too if junior chooses that)
    if [[ "$(uname -s)" == "Darwin" ]]; then
        touch -t "${d//-/}0800.00" "$day_dir"
    else
        touch -d "${d} 08:00:00" "$day_dir"
    fi
done

# Create backup target if not exists (do NOT wipe — for idempotency test)
if [[ ! -d "$BACKUP" ]]; then
    log "creating empty backup dir: $BACKUP"
    mkdir -p "$BACKUP"
else
    log "backup dir already exists (preserved): $BACKUP"
fi

# Stats
SRC_DAYS=$(find "$SOURCE" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')
SRC_FILES=$(find "$SOURCE" -type f | wc -l | tr -d ' ')
BACKUP_DAYS=$(find "$BACKUP" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | wc -l | tr -d ' ')

log "source: $SRC_DAYS day-dirs, $SRC_FILES files total"
log "backup: $BACKUP_DAYS day-dirs (before sync)"
log "today (simulated): $TODAY"
log "retention default: 7 days  -> oldest day to be pruned on first sync run"
log "DONE. Now edit skeleton/sync-reports.sh and run it."
