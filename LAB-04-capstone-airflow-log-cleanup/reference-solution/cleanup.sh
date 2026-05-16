#!/bin/bash
# ============================================================================
# cleanup.sh — Airflow log cleanup and archival (reference solution)
# ============================================================================
# Daily maintenance: find old logs (>N days), gzip compress, optionally
# upload to S3 archive, delete originals, report stats to Slack.
#
# Usage:
#   cleanup.sh [--log-dir DIR] [--retention-days N] [--s3-bucket BUCKET]
#              [--slack-webhook URL] [--dry-run] [--verbose] [--help]
#
# Exit codes:
#   0   Success
#   1   Generic error
#   2   Lock held by another instance
# ============================================================================

# --- 1. Strict mode ---------------------------------------------------------
set -euo pipefail
IFS=$'\n\t'

# --- 2. Constants -----------------------------------------------------------
SCRIPT_NAME="$(basename "$0")"
readonly SCRIPT_NAME
readonly VERSION="1.0.0"

# --- 3. Defaults (overridable via CLI / env) -------------------------------
LOG_DIR="/var/log/airflow"
RETENTION_DAYS=7
S3_BUCKET=""
SLACK_WEBHOOK="${SLACK_WEBHOOK:-}"
DRY_RUN=false
VERBOSE=false
LOCKFILE="/var/run/${SCRIPT_NAME%.sh}.lock"
# Fallback lockfile if /var/run not writable (e.g. running as non-root in lab):
[ ! -w "/var/run" ] 2>/dev/null && LOCKFILE="/tmp/${SCRIPT_NAME%.sh}.lock"
TMPDIR=""

# --- 4. State (mutable globals) --------------------------------------------
declare -ga OLD_LOGS=()
declare -gi COMPRESSED_COUNT=0
declare -gi BYTES_FREED=0

# --- 5. Helpers -------------------------------------------------------------

usage() {
    cat <<EOF
$SCRIPT_NAME v$VERSION — Airflow log cleanup and archival

Usage:
  $SCRIPT_NAME [OPTIONS]

Options:
  -l, --log-dir DIR          Logs directory (default: $LOG_DIR)
  -r, --retention-days N     Keep logs newer than N days (default: $RETENTION_DAYS)
  -s, --s3-bucket BUCKET     Optional S3 bucket for archive
  -w, --slack-webhook URL    Slack webhook URL (or env SLACK_WEBHOOK)
  -d, --dry-run              Preview only, no changes
  -v, --verbose              Enable debug logging
  -h, --help                 Show this help
  -V, --version              Show version

Examples:
  $SCRIPT_NAME --dry-run
  $SCRIPT_NAME -r 14 -s acme-airflow-archive
  $SCRIPT_NAME -v --log-dir /opt/airflow/logs

Exit codes:
  0   Success
  1   Generic error
  2   Lock held by another instance
EOF
}

log() {
    local level="$1"
    shift
    local timestamp
    timestamp=$(date -Iseconds 2>/dev/null || date -u +%Y-%m-%dT%H:%M:%SZ)

    if $VERBOSE || [ "$level" != "DEBUG" ]; then
        echo "$timestamp [$level] $SCRIPT_NAME: $*" >&2
    fi
}

slack_notify() {
    local msg="$1"

    if [ -z "$SLACK_WEBHOOK" ]; then
        log DEBUG "SLACK_WEBHOOK not set, skipping notification"
        return 0
    fi

    if ! command -v jq >/dev/null 2>&1; then
        log WARN "jq not installed, skipping Slack notification"
        return 0
    fi

    local payload
    if ! payload=$(jq -c -n --arg t "$msg" '{text: $t}' 2>/dev/null); then
        log WARN "Failed to encode JSON for Slack"
        return 0
    fi

    if ! curl --max-time 5 --silent --fail \
              -X POST \
              -H 'Content-Type: application/json' \
              --data "$payload" \
              "$SLACK_WEBHOOK" >/dev/null 2>&1; then
        log WARN "Slack notification failed (non-fatal)"
    fi
}

cleanup() {
    local exit_code=$?

    if [ -n "$TMPDIR" ] && [ -d "$TMPDIR" ]; then
        rm -rf "$TMPDIR"
    fi

    rm -f "$LOCKFILE" 2>/dev/null || true

    if [ $exit_code -ne 0 ] && [ $exit_code -ne 2 ]; then
        slack_notify ":x: \`$SCRIPT_NAME\` FAILED on \`$(hostname)\` (exit $exit_code)"
        log ERROR "Exiting with code $exit_code"
    fi

    exit $exit_code
}

# --- 6. Core functions ------------------------------------------------------

parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            -l|--log-dir)         LOG_DIR="$2"; shift 2 ;;
            -r|--retention-days)  RETENTION_DAYS="$2"; shift 2 ;;
            -s|--s3-bucket)       S3_BUCKET="$2"; shift 2 ;;
            -w|--slack-webhook)   SLACK_WEBHOOK="$2"; shift 2 ;;
            -d|--dry-run)         DRY_RUN=true; shift ;;
            -v|--verbose)         VERBOSE=true; shift ;;
            -h|--help)            usage; exit 0 ;;
            -V|--version)         echo "$SCRIPT_NAME v$VERSION"; exit 0 ;;
            *)
                echo "Unknown option: $1" >&2
                usage >&2
                exit 1
                ;;
        esac
    done

    if [ ! -d "$LOG_DIR" ]; then
        echo "Error: log dir does not exist: $LOG_DIR" >&2
        exit 1
    fi

    if ! [[ "$RETENTION_DAYS" =~ ^[0-9]+$ ]]; then
        echo "Error: retention-days must be non-negative integer: $RETENTION_DAYS" >&2
        exit 1
    fi

    if [ "$RETENTION_DAYS" -gt 365 ]; then
        echo "Error: retention-days too high (max 365): $RETENTION_DAYS" >&2
        exit 1
    fi
}

acquire_lock() {
    exec 9>"$LOCKFILE" || {
        echo "Error: cannot open lockfile $LOCKFILE" >&2
        exit 1
    }

    if ! flock -n 9; then
        log INFO "Another instance is running (lock $LOCKFILE held), exiting"
        exit 2
    fi

    log DEBUG "Lock acquired: $LOCKFILE"
}

find_old_logs() {
    log INFO "Searching $LOG_DIR for files older than ${RETENTION_DAYS} days..."

    mapfile -t -d '' OLD_LOGS < <(
        find "$LOG_DIR" \
            -type f \
            -name '*.log' \
            -mtime +"$RETENTION_DAYS" \
            -not -name '*.gz' \
            -print0
    )

    log INFO "Found ${#OLD_LOGS[@]} candidate files"
}

compress_logs() {
    if [ "${#OLD_LOGS[@]}" -eq 0 ]; then
        log INFO "No files to compress"
        return 0
    fi

    log INFO "Compressing ${#OLD_LOGS[@]} files..."

    for f in "${OLD_LOGS[@]}"; do
        local orig_size
        if ! orig_size=$(stat -c %s "$f" 2>/dev/null); then
            # BSD stat (macOS) syntax fallback
            if ! orig_size=$(stat -f %z "$f" 2>/dev/null); then
                log WARN "Cannot stat $f, skipping"
                continue
            fi
        fi

        if $DRY_RUN; then
            log INFO "[DRY-RUN] Would compress: $f (${orig_size} bytes)"
            COMPRESSED_COUNT=$((COMPRESSED_COUNT + 1))
            continue
        fi

        if gzip -9 "$f" 2>/dev/null; then
            local gz_size
            gz_size=$(stat -c %s "${f}.gz" 2>/dev/null || stat -f %z "${f}.gz" 2>/dev/null || echo 0)
            BYTES_FREED=$((BYTES_FREED + orig_size - gz_size))
            COMPRESSED_COUNT=$((COMPRESSED_COUNT + 1))
            log DEBUG "Compressed: $f ($orig_size -> $gz_size bytes)"
        else
            log WARN "Failed to compress $f"
        fi
    done

    log INFO "Compressed $COMPRESSED_COUNT files, freed $BYTES_FREED bytes"
}

upload_to_s3() {
    if [ -z "$S3_BUCKET" ]; then
        log DEBUG "S3_BUCKET not set, skipping upload"
        return 0
    fi

    if ! command -v aws >/dev/null 2>&1; then
        log ERROR "aws CLI not installed, cannot upload to S3"
        return 1
    fi

    local date_prefix
    date_prefix=$(date +%Y/%m/%d)
    local target
    target="s3://${S3_BUCKET}/${date_prefix}/$(hostname)/"

    log INFO "Syncing compressed logs to $target"

    if $DRY_RUN; then
        log INFO "[DRY-RUN] Would run: aws s3 sync $LOG_DIR/ $target --include '*.gz'"
        return 0
    fi

    if aws s3 sync "$LOG_DIR/" "$target" \
        --exclude '*' \
        --include '*.gz' \
        --storage-class STANDARD_IA \
        --only-show-errors; then
        log INFO "S3 sync succeeded"
    else
        log ERROR "S3 sync failed"
        return 1
    fi
}

report_stats() {
    local human_freed
    if command -v numfmt >/dev/null 2>&1; then
        human_freed=$(numfmt --to=iec --suffix=B "$BYTES_FREED" 2>/dev/null || echo "${BYTES_FREED}B")
    else
        human_freed="${BYTES_FREED}B"
    fi

    local duration=$SECONDS
    local mode_label
    mode_label=$($DRY_RUN && echo "DRY-RUN" || echo "real")

    local msg
    msg=":white_check_mark: \`$SCRIPT_NAME\` succeeded on \`$(hostname)\`
- Files: ${COMPRESSED_COUNT}
- Freed: ${human_freed}
- Retention: ${RETENTION_DAYS} days
- Mode: ${mode_label}
- Duration: ${duration}s"

    log INFO "Summary: ${COMPRESSED_COUNT} files, ${human_freed} freed, ${duration}s (${mode_label})"
    slack_notify "$msg"
}

# --- 7. Main orchestrator ---------------------------------------------------

main() {
    parse_args "$@"

    log INFO "Starting $SCRIPT_NAME v$VERSION (retention: ${RETENTION_DAYS}d, dry-run: $DRY_RUN)"

    acquire_lock

    TMPDIR=$(mktemp -d -t "${SCRIPT_NAME%.sh}.XXXXXX")
    trap cleanup EXIT INT TERM

    find_old_logs
    compress_logs
    upload_to_s3
    report_stats

    log INFO "Completed successfully"
}

# --- 8. Entry point (testable: source-able without auto-execution) ---------

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
