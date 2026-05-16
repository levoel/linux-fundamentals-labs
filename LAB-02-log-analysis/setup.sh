#!/usr/bin/env bash
# setup.sh — generate a deterministic synthetic Airflow scheduler log
# (~50,000 lines, realistic patterns). Cross-platform (macOS / Linux).
#
# We use python3 (ships with macOS + every modern Linux) because BSD awk
# and gawk differ in rand() implementations — python's random with a fixed
# seed gives identical output everywhere.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="$SCRIPT_DIR/airflow-scheduler.log"

if ! command -v python3 >/dev/null 2>&1; then
    echo "ERROR: python3 not found in PATH" >&2
    echo "  macOS: should be available by default; try: xcode-select --install" >&2
    echo "  Linux: sudo apt-get install -y python3" >&2
    exit 1
fi

echo "[setup] generating synthetic Airflow scheduler log -> $OUT"

python3 - <<'PYEOF' > "$OUT"
import random

random.seed(42)

dags_owners = [
    ("user_events_etl",    "alice"),
    ("orders_etl",         "bob"),
    ("billing_sync",       "carol"),
    ("ml_features",        "dave"),
    ("warehouse_refresh",  "alice"),
    ("kafka_to_s3",        "erin"),
    ("dim_users_scd2",     "bob"),
    ("fct_payments",       "carol"),
    ("gdpr_cleanup",       "frank"),
    ("session_aggregator", "erin"),
    ("vendor_api_pull",    "dave"),
    ("metrics_export",     "frank"),
]

tasks = ["extract", "transform", "load", "validate", "upload"]

# Per-DAG error multiplier — controls how often this DAG produces ERROR lines
error_mult = {
    "orders_etl":         5.0,
    "billing_sync":       4.0,
    "warehouse_refresh":  3.5,
    "ml_features":        3.0,
    "kafka_to_s3":        2.5,
    "fct_payments":       2.0,
    "dim_users_scd2":     1.8,
    "session_aggregator": 1.5,
    "user_events_etl":    1.2,
    "vendor_api_pull":    1.0,
    "metrics_export":     0.8,
    "gdpr_cleanup":       0.5,
}

# Hourly weights (errors peak at 03:00 and 14:00)
hour_weight = [1.0] * 24
hour_weight[2]  = 3.0
hour_weight[3]  = 8.0
hour_weight[4]  = 5.0
hour_weight[5]  = 2.0
hour_weight[14] = 6.0
hour_weight[15] = 4.0

base_date = "2026-05-13"
total = 50000

for line in range(total):
    hh = random.randrange(24)
    mm = random.randrange(60)
    ss = random.randrange(60)
    ms = random.randrange(1000)
    ts = f"{base_date} {hh:02d}:{mm:02d}:{ss:02d},{ms:03d}"

    dag, owner = random.choice(dags_owners)

    err_threshold = 0.15 * error_mult[dag] * (hour_weight[hh] / 2.0)
    if err_threshold > 0.9:
        err_threshold = 0.9

    roll = random.random()

    if roll < err_threshold:
        kind = random.randrange(3)
        if kind == 0:
            pid = random.randrange(10000, 100000)
            print(f"[{ts}] {{scheduler.py:455}} ERROR - DagFileProcessor (PID {pid}) for /opt/airflow/dags/{dag}.py exited with code 1 dag_id={dag} owner={owner}")
        elif kind == 1:
            task = random.choice(tasks)
            print(f"[{ts}] {{taskinstance.py:1402}} ERROR - Task failed: dag_id={dag} task_id={task} state=failed reason=upstream_failed owner={owner}")
        else:
            print(f"[{ts}] {{dagrun.py:332}} ERROR - DagRun finished: dag_id={dag} state=failed owner={owner}")
    elif roll < err_threshold + 0.15:
        task = random.choice(tasks)
        if random.random() < 0.4:
            dur = 30 + random.random() * 150
        else:
            dur = 5 + random.random() * 25
        if dur > 60:
            state = "failed"
        elif dur > 30:
            state = "failed" if random.random() < 0.5 else "success"
        else:
            state = "success"
        print(f"[{ts}] {{taskinstance.py:1402}} WARN  - Task finished: dag_id={dag} task_id={task} duration={dur:.2f}s state={state} owner={owner}")
    elif roll < err_threshold + 0.20:
        run_id = f"manual__{base_date}T{hh:02d}:{mm:02d}:{ss:02d}"
        print(f"[{ts}] {{scheduler.py:455}} INFO  - DagRun started: dag_id={dag} run_id={run_id} owner={owner}")
    else:
        task = random.choice(tasks)
        dur = 0.5 + random.random() * 25
        print(f"[{ts}] {{taskinstance.py:1402}} INFO  - Task finished: dag_id={dag} task_id={task} duration={dur:.2f}s state=success owner={owner}")
PYEOF

LINES_ACTUAL=$(wc -l < "$OUT" | tr -d ' ')
echo "[setup] generated $LINES_ACTUAL lines"
echo "[setup] file: $OUT"
echo "[setup] sample (first 3 lines):"
head -n 3 "$OUT"
