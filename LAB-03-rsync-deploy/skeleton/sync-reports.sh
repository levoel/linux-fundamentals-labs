#!/usr/bin/env bash
# sync-reports.sh — daily report sync to backup with retention.
#
# Usage:
#   sync-reports.sh [--dry-run] [--source DIR] [--backup DIR] [--retention DAYS] [--help]
#
# Defaults:
#   --source     /tmp/daily-reports-source
#   --backup     /tmp/daily-reports-backup
#   --retention  7

# TODO 1: enable bash strict mode
#   set -euo pipefail
#   IFS=$'\n\t'

set -e

# --- Defaults ----------------------------------------------------
SOURCE_DIR="/tmp/daily-reports-source"
BACKUP_DIR="/tmp/daily-reports-backup"
RETENTION_DAYS=7
DRY_RUN=0
LOCKFILE="/tmp/sync-reports.lock"

# Stats counters (incremented during run)
STAT_FILES_TRANSFERRED=0
STAT_BYTES_TRANSFERRED=0
STAT_DAYS_DELETED=0

# --- Logging helper ----------------------------------------------
# TODO 2: implement log() that prints "[YYYY-MM-DD HH:MM:SS] LEVEL: message"
#         INFO/WARN go to stdout, ERROR goes to stderr.
log() {
    local level="$1"; shift
    local ts
    ts="$(date '+%Y-%m-%d %H:%M:%S')"
    # TODO: route to stdout or stderr based on level
    echo "[$ts] $level: $*"
}

usage() {
    sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
    exit 0
}

# --- CLI parsing -------------------------------------------------
# TODO 3: parse --dry-run, --source DIR, --backup DIR, --retention DAYS, --help
while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run)    DRY_RUN=1; shift ;;
        --source)     SOURCE_DIR="$2"; shift 2 ;;
        --backup)     BACKUP_DIR="$2"; shift 2 ;;
        --retention)  RETENTION_DAYS="$2"; shift 2 ;;
        --help|-h)    usage ;;
        *)
            log ERROR "unknown argument: $1"
            exit 64
            ;;
    esac
done

# --- Cross-platform sha256 ---------------------------------------
# TODO 4: define sha256_of() that prints sha256 hex of "$1".
#         On Linux: sha256sum FILE | cut -d' ' -f1
#         On macOS: shasum -a 256 FILE | cut -d' ' -f1
sha256_of() {
    # TODO: implement
    echo "TODO"
}

# --- Lockfile (single-instance) ----------------------------------
# TODO 5: acquire $LOCKFILE atomically. Hint: mkdir is atomic on most FS.
#         Trap EXIT to remove the lock.
acquire_lock() {
    if ! mkdir "$LOCKFILE" 2>/dev/null; then
        log ERROR "another sync is running (lock: $LOCKFILE) — abort"
        exit 75
    fi
    trap 'rmdir "$LOCKFILE" 2>/dev/null || true' EXIT INT TERM
}

# --- rsync the source -> backup ----------------------------------
# TODO 6: invoke rsync with:
#   -a (archive) -z (compress) --partial --info=stats2 --human-readable
#   When $DRY_RUN==1 — add -n.
#   Capture output to parse "Number of regular files transferred" and "Total transferred file size".
do_rsync() {
    log INFO "syncing $SOURCE_DIR/ -> $BACKUP_DIR/"
    local extra=()
    if [[ $DRY_RUN -eq 1 ]]; then
        extra+=("-n")
        log INFO "(dry-run) no real changes will be made"
    fi

    # TODO: implement rsync command and parse stats output.
    # Example:
    #   local out
    #   out=$(rsync -a -z --partial --info=stats2 --human-readable "${extra[@]}" "$SOURCE_DIR/" "$BACKUP_DIR/")
    #   STAT_FILES_TRANSFERRED=$(printf '%s\n' "$out" | awk -F': ' '/Number of regular files transferred/ {gsub(",", "", $2); print $2+0}')
    #   STAT_BYTES_TRANSFERRED=$(printf '%s\n' "$out" | awk -F': ' '/Total transferred file size/ {print $2}')
    #   printf '%s\n' "$out" | sed 's/^/    /'

    log WARN "TODO: implement do_rsync"
}

# --- Verify checksums -------------------------------------------
# TODO 7: For each file in $SOURCE_DIR find its counterpart in $BACKUP_DIR,
#         compute sha256 on both, compare. Skip checksums if --dry-run.
#         If any mismatch — log ERROR and exit 1.
verify_checksums() {
    if [[ $DRY_RUN -eq 1 ]]; then
        log INFO "(dry-run) skipping checksum verification"
        return 0
    fi
    log INFO "verifying checksums of synced files..."

    # TODO: implement. Hint:
    #   while IFS= read -r -d '' src_file; do
    #     rel="${src_file#"$SOURCE_DIR"/}"
    #     dst_file="$BACKUP_DIR/$rel"
    #     ...
    #   done < <(find "$SOURCE_DIR" -type f -print0)

    log WARN "TODO: implement verify_checksums"
}

# --- Retention: prune backup directories older than $RETENTION_DAYS ---
# TODO 8: For each top-level dir in $BACKUP_DIR matching YYYY-MM-DD,
#         decide if it's older than RETENTION_DAYS days from "today".
#         Today: 2026-05-13 (or `date +%Y-%m-%d` in real life).
#         Delete (rm -rf) old ones. Skip in --dry-run.
#         Hint: parse dir name and convert to seconds since epoch with `date -d` (GNU) or
#         `date -j -f` (BSD). Or simply compare strings YYYY-MM-DD lexicographically against
#         today minus RETENTION_DAYS days.
prune_old_backups() {
    log INFO "pruning backup dirs older than ${RETENTION_DAYS} days..."

    # cross-platform "today minus N days" -> YYYY-MM-DD
    local cutoff
    if date -v-1d +%Y-%m-%d >/dev/null 2>&1; then
        # BSD/macOS
        cutoff=$(date -v-"${RETENTION_DAYS}"d +%Y-%m-%d)
    else
        cutoff=$(date -d "today -${RETENTION_DAYS} days" +%Y-%m-%d)
    fi
    log INFO "cutoff date: $cutoff (delete dirs with name < $cutoff)"

    # TODO: iterate over backup subdirs, delete those whose name is older than $cutoff.
    # Hint: `[[ "$name" < "$cutoff" ]]` works lexicographically for YYYY-MM-DD format.

    log WARN "TODO: implement prune_old_backups"
}

# --- Main --------------------------------------------------------
main() {
    log INFO "sync-reports start (dry-run=$DRY_RUN)"
    log INFO "source=$SOURCE_DIR  backup=$BACKUP_DIR  retention=${RETENTION_DAYS}d"

    if [[ ! -d "$SOURCE_DIR" ]]; then
        log ERROR "source dir does not exist: $SOURCE_DIR"
        exit 2
    fi
    mkdir -p "$BACKUP_DIR"

    acquire_lock

    do_rsync
    verify_checksums
    prune_old_backups

    log INFO "stats: files=$STAT_FILES_TRANSFERRED bytes=$STAT_BYTES_TRANSFERRED deleted_days=$STAT_DAYS_DELETED"
    log INFO "sync-reports done"
}

main "$@"
