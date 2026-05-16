#!/bin/bash
# ============================================================================
# setup.sh — create mock Airflow logs directory for capstone lab
# ============================================================================
# Creates /tmp/mock-airflow-logs/ with:
#   - 50 files dag_*.log older than 7 days (eligible for cleanup)
#   - 30 files dag_*.log newer than 7 days (keep)
#   - 5 files *.log.gz (already compressed, must not be touched)
#   - 1 file with spaces in name (NULL-safety test)
# ============================================================================

set -euo pipefail

MOCK_DIR="${1:-/tmp/mock-airflow-logs}"

echo "Setting up mock environment at: $MOCK_DIR"

# Clean any previous state
rm -rf "$MOCK_DIR"
mkdir -p "$MOCK_DIR"

# DAG names for realism
DAGS=(
    "user_events_etl"
    "orders_aggregation"
    "marketing_attribution"
    "snowflake_loader"
    "data_quality_checks"
    "warehouse_sync"
    "kafka_consumer"
    "report_generator"
    "click_stream_etl"
    "billing_reconciliation"
)

# Generate ~50 OLD log files (older than 7 days)
echo "Creating old log files (>7 days)..."
for i in $(seq 1 50); do
    dag="${DAGS[$((i % ${#DAGS[@]}))]}"
    date_offset=$((8 + i % 30))   # 8 to 37 days old

    file="$MOCK_DIR/${dag}_run_$(printf '%04d' $i).log"

    # Generate some realistic content
    {
        echo "[2026-04-$(printf '%02d' $((i % 28 + 1))) 03:00:00] INFO - Starting DAG run: $dag"
        echo "[2026-04-$(printf '%02d' $((i % 28 + 1))) 03:00:01] INFO - Task: extract started"
        for j in $(seq 1 200); do
            echo "[2026-04-$(printf '%02d' $((i % 28 + 1))) 03:00:$(printf '%02d' $((j % 60)))] DEBUG - Processing record $j"
        done
        echo "[2026-04-$(printf '%02d' $((i % 28 + 1))) 03:05:00] INFO - DAG completed"
    } > "$file"

    # Backdate
    touch -d "$date_offset days ago" "$file"
done

# Generate ~30 NEW log files (newer than 7 days)
echo "Creating new log files (<7 days)..."
for i in $(seq 1 30); do
    dag="${DAGS[$((i % ${#DAGS[@]}))]}"
    date_offset=$((i % 6))   # 0 to 5 days old

    file="$MOCK_DIR/${dag}_run_recent_$(printf '%04d' $i).log"

    {
        echo "[2026-05-$(printf '%02d' $((10 - date_offset))) 03:00:00] INFO - Starting DAG run: $dag"
        echo "[2026-05-$(printf '%02d' $((10 - date_offset))) 03:00:01] INFO - Task: extract started"
        for j in $(seq 1 50); do
            echo "[2026-05-$(printf '%02d' $((10 - date_offset))) 03:00:$(printf '%02d' $((j % 60)))] DEBUG - Processing record $j"
        done
    } > "$file"

    if [ $date_offset -gt 0 ]; then
        touch -d "$date_offset days ago" "$file"
    fi
done

# Generate 5 already-compressed files (.log.gz)
echo "Creating already-compressed .log.gz files..."
for i in $(seq 1 5); do
    dag="${DAGS[$((i % ${#DAGS[@]}))]}"

    file="$MOCK_DIR/${dag}_archived_$(printf '%04d' $i).log"
    echo "[archived content]" > "$file"
    gzip "$file"   # становится $file.gz, original удаляется

    # Backdate
    touch -d "20 days ago" "${file}.gz"
done

# One file with spaces in name (NULL-safety test)
echo "Creating file with spaces in name..."
file_with_spaces="$MOCK_DIR/task with spaces and special chars (v2).log"
echo "[old content with spaces in filename]" > "$file_with_spaces"
touch -d "15 days ago" "$file_with_spaces"

# Summary
echo ""
echo "Setup complete!"
echo "===================================="
echo "Total files: $(ls "$MOCK_DIR" | wc -l)"
echo "Old .log (>7d, candidates): $(find "$MOCK_DIR" -name '*.log' -mtime +7 -not -name '*.gz' 2>/dev/null | wc -l)"
echo "New .log (<7d, keep): $(find "$MOCK_DIR" -name '*.log' -mtime -7 2>/dev/null | wc -l)"
echo "Compressed .log.gz: $(find "$MOCK_DIR" -name '*.log.gz' 2>/dev/null | wc -l)"
echo "Total size: $(du -sh "$MOCK_DIR" | cut -f1)"
echo "===================================="
echo ""
echo "Now run your cleanup.sh:"
echo "  ./cleanup.sh --dry-run --log-dir $MOCK_DIR --verbose"
echo "  ./cleanup.sh --log-dir $MOCK_DIR --verbose"
