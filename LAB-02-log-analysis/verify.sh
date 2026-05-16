#!/usr/bin/env bash
# verify.sh — runs each query script and compares output against expected values.

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG="$SCRIPT_DIR/airflow-scheduler.log"
QDIR="$SCRIPT_DIR/queries"

PASS=0; FAIL=0

ok()  { printf '  \033[1;32mOK\033[0m   %s\n' "$1"; PASS=$((PASS+1)); }
bad() { printf '  \033[1;31mFAIL\033[0m %s\n' "$1"; FAIL=$((FAIL+1)); }
info(){ printf '\033[1;34m[%s]\033[0m %s\n' "$1" "$2"; }

if [[ ! -f "$LOG" ]]; then
    echo "ERROR: $LOG not found — run setup.sh first." >&2
    exit 1
fi

LINES=$(wc -l < "$LOG" | tr -d ' ')
if [[ "$LINES" != "50000" ]]; then
    echo "ERROR: log has $LINES lines (expected 50000). Re-run setup.sh." >&2
    exit 1
fi

echo "=== LAB-02 verification (log=$LINES lines) ==="
echo

# Helper: normalize whitespace for safe equality check
normalize() { tr -s ' ' | sed 's/^ *//; s/ *$//'; }

# ---- Q1: Top-10 ERROR DAGs ------------------------------
info Q1 "Top-10 DAGs by ERROR"
EXPECTED_Q1=$(cat <<'EOF'
2123 dag_id=orders_etl
1828 dag_id=warehouse_refresh
1794 dag_id=billing_sync
1486 dag_id=ml_features
1314 dag_id=kafka_to_s3
1141 dag_id=fct_payments
1072 dag_id=dim_users_scd2
913 dag_id=session_aggregator
733 dag_id=user_events_etl
604 dag_id=vendor_api_pull
EOF
)
ACTUAL_Q1=$(bash "$QDIR/01-top-errors.sh" 2>&1 | normalize)
EXP_NORM=$(printf '%s\n' "$EXPECTED_Q1" | normalize)
if [[ "$ACTUAL_Q1" == "$EXP_NORM" ]]; then
    ok "Q1 output matches expected"
else
    bad "Q1 output mismatch"
    echo "    --- expected ---"
    printf '%s\n' "$EXPECTED_Q1" | sed 's/^/    /'
    echo "    --- actual ---"
    printf '%s\n' "$ACTUAL_Q1" | sed 's/^/    /'
fi
echo

# ---- Q2: Slow tasks ------------------------------------
info Q2 "Slow tasks count = 2906, top-3 by duration"
Q2_OUT=$(bash "$QDIR/02-slow-tasks.sh" 2>&1)
# count of lines junior produced — we expect they output top-20
LINE_COUNT=$(printf '%s\n' "$Q2_OUT" | grep -c .)
TOP3=$(printf '%s\n' "$Q2_OUT" | head -3 | normalize)
EXPECTED_TOP3=$(cat <<'EOF' | normalize
179.99s fct_payments/transform
179.90s user_events_etl/extract
179.86s user_events_etl/load
EOF
)
if [[ "$TOP3" == "$EXPECTED_TOP3" ]]; then
    ok "Q2 top-3 by duration matches (got $LINE_COUNT lines)"
else
    bad "Q2 top-3 mismatch"
    echo "    --- expected top-3 ---"
    printf '%s\n' "$EXPECTED_TOP3" | sed 's/^/    /'
    echo "    --- actual (full) ---"
    printf '%s\n' "$Q2_OUT" | head -25 | sed 's/^/    /'
fi
echo

# ---- Q3: Errors by hour --------------------------------
info Q3 "Errors per hour"
EXPECTED_Q3=$(cat <<'EOF'
00 338
01 384
02 956
03 1682
04 1354
05 726
06 340
07 364
08 355
09 345
10 352
11 344
12 306
13 378
14 1509
15 1216
16 388
17 365
18 361
19 341
20 333
21 335
22 338
23 347
EOF
)
ACTUAL_Q3=$(bash "$QDIR/03-errors-by-hour.sh" 2>&1 | normalize)
EXP_NORM=$(printf '%s\n' "$EXPECTED_Q3" | normalize)
if [[ "$ACTUAL_Q3" == "$EXP_NORM" ]]; then
    ok "Q3 hourly distribution matches expected"
else
    bad "Q3 mismatch"
    echo "    --- expected ---"
    printf '%s\n' "$EXPECTED_Q3" | sed 's/^/    /'
    echo "    --- actual ---"
    printf '%s\n' "$ACTUAL_Q3" | sed 's/^/    /'
fi
echo

# ---- Q4: Failed owners ---------------------------------
info Q4 "Unique failed owners"
EXPECTED_Q4=$(cat <<'EOF'
owner=alice
owner=bob
owner=carol
owner=dave
owner=erin
owner=frank
EOF
)
ACTUAL_Q4=$(bash "$QDIR/04-failed-owners.sh" 2>&1 | normalize)
EXP_NORM=$(printf '%s\n' "$EXPECTED_Q4" | normalize)
if [[ "$ACTUAL_Q4" == "$EXP_NORM" ]]; then
    ok "Q4 unique failed owners matches"
else
    bad "Q4 mismatch"
    echo "    --- expected ---"
    printf '%s\n' "$EXPECTED_Q4" | sed 's/^/    /'
    echo "    --- actual ---"
    printf '%s\n' "$ACTUAL_Q4" | sed 's/^/    /'
fi
echo

# ---- Q5: JSON report -----------------------------------
info Q5 "JSON report valid and has correct values"
bash "$QDIR/05-json-report.sh" > /dev/null 2>&1 || true
REPORT="$SCRIPT_DIR/report.json"

if [[ ! -f "$REPORT" ]]; then
    bad "Q5: report.json not created"
elif ! jq empty "$REPORT" 2>/dev/null; then
    bad "Q5: report.json is not valid JSON"
else
    Q5_OK=1
    for key in generated_at total_lines total_errors top_dags_by_errors slow_tasks_count unique_failed_owners; do
        if ! jq -e ".$key" "$REPORT" >/dev/null 2>&1; then
            bad "Q5: missing key '.${key}' in report.json"
            Q5_OK=0
        fi
    done
    if [[ $Q5_OK -eq 1 ]]; then
        TL=$(jq -r '.total_lines' "$REPORT")
        TE=$(jq -r '.total_errors' "$REPORT")
        STC=$(jq -r '.slow_tasks_count' "$REPORT")
        TDC=$(jq -r '.top_dags_by_errors | length' "$REPORT")
        UFC=$(jq -r '.unique_failed_owners | length' "$REPORT")
        TOP1=$(jq -r '.top_dags_by_errors[0].dag_id' "$REPORT")
        TOP1C=$(jq -r '.top_dags_by_errors[0].error_count' "$REPORT")

        if [[ "$TL" == "50000" && "$TE" == "13757" && "$STC" == "2906" && \
              "$TDC" == "10" && "$UFC" == "6" && \
              "$TOP1" == "orders_etl" && "$TOP1C" == "2123" ]]; then
            ok "Q5 report.json structure and values match"
        else
            bad "Q5 values mismatch: total_lines=$TL total_errors=$TE slow=$STC top_dags=$TDC owners=$UFC top1=$TOP1/$TOP1C"
            echo "    expected: total_lines=50000 total_errors=13757 slow=2906 top_dags=10 owners=6 top1=orders_etl/2123"
        fi
    fi
fi

echo
echo "=============================="
echo "  passed: $PASS / 5"
echo "  failed: $FAIL / 5"
echo "=============================="

[[ $FAIL -eq 0 ]] || exit 1
echo "All checks passed — LAB-02 is complete."
