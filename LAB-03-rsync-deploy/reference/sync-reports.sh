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

set -euo pipefail
IFS=$'\n\t'

# --- Defaults ----------------------------------------------------
SOURCE_DIR="/tmp/daily-reports-source"
BACKUP_DIR="/tmp/daily-reports-backup"
RETENTION_DAYS=7
DRY_RUN=0
LOCKFILE="/tmp/sync-reports.lock"

STAT_FILES_TRANSFERRED=0
STAT_BYTES_TRANSFERRED="0"
STAT_DAYS_DELETED=0

# --- Logging helper ----------------------------------------------
log() {
    local level="$1"; shift
    local ts
    ts="$(date '+%Y-%m-%d %H:%M:%S')"
    if [[ "$level" == "ERROR" ]]; then
        printf '[%s] %s: %s\n' "$ts" "$level" "$*" >&2
    else
        printf '[%s] %s: %s\n' "$ts" "$level" "$*"
    fi
}

usage() {
    sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
    exit 0
}

# --- CLI parsing -------------------------------------------------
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
sha256_of() {
    local f="$1"
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$f" | awk '{print $1}'
    else
        # macOS
        shasum -a 256 "$f" | awk '{print $1}'
    fi
}

# --- Lockfile (single-instance) ----------------------------------
acquire_lock() {
    if ! mkdir "$LOCKFILE" 2>/dev/null; then
        log ERROR "another sync is running (lock: $LOCKFILE) — abort"
        exit 75
    fi
    # shellcheck disable=SC2064
    trap "rmdir '$LOCKFILE' 2>/dev/null || true" EXIT INT TERM
}

# --- rsync the source -> backup ----------------------------------
# We sync only the day-dirs that fall within the retention window — copying
# directories that would immediately be deleted by retention is wasteful and
# breaks idempotency on the next run.
do_rsync() {
    log INFO "syncing $SOURCE_DIR/ -> $BACKUP_DIR/"
    local extra=()
    if [[ $DRY_RUN -eq 1 ]]; then
        extra+=("-n")
        log INFO "(dry-run) no real changes will be made"
    fi

    local cutoff
    local n=$((RETENTION_DAYS - 1))
    if date -v-1d +%Y-%m-%d >/dev/null 2>&1; then
        cutoff=$(date -v-"${n}"d +%Y-%m-%d)
    else
        cutoff=$(date -d "today -${n} days" +%Y-%m-%d)
    fi

    # Build list of source day-dirs to include (>= cutoff). rsync --files-from
    # would work too; here we just pass each dir to rsync explicitly.
    local include_dirs=()
    while IFS= read -r d; do
        local name; name="$(basename "$d")"
        [[ "$name" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || continue
        if [[ ! "$name" < "$cutoff" ]]; then
            include_dirs+=("$d")
        fi
    done < <(find "$SOURCE_DIR" -mindepth 1 -maxdepth 1 -type d | sort)

    if [[ ${#include_dirs[@]} -eq 0 ]]; then
        log WARN "no source day-dirs are within retention window — nothing to sync"
        STAT_FILES_TRANSFERRED=0
        STAT_BYTES_TRANSFERRED="0"
        return 0
    fi

    log INFO "syncing ${#include_dirs[@]} day-dirs (>= $cutoff)"

    local out
    # --stats: portable across GNU rsync and BSD openrsync (macOS default).
    out=$(rsync -a -z --partial --stats \
        ${extra[@]+"${extra[@]}"} \
        "${include_dirs[@]}" "$BACKUP_DIR/")

    # Parse rsync stats output. Tolerate both GNU and BSD wording.
    STAT_FILES_TRANSFERRED=$(printf '%s\n' "$out" \
        | awk -F': ' '/[Nn]umber of (regular )?files transferred/ {gsub(",", "", $2); print $2+0; exit}')
    STAT_BYTES_TRANSFERRED=$(printf '%s\n' "$out" \
        | awk -F': ' '/[Tt]otal transferred file size|[Tt]otal bytes sent/ {gsub(",", "", $2); print $2; exit}' \
        | sed 's/[ ]*bytes.*//')

    [[ -z "$STAT_FILES_TRANSFERRED" ]] && STAT_FILES_TRANSFERRED=0
    [[ -z "$STAT_BYTES_TRANSFERRED" ]] && STAT_BYTES_TRANSFERRED="0"

    printf '%s\n' "$out" | sed 's/^/    /'
}

# --- Verify checksums -------------------------------------------
verify_checksums() {
    if [[ $DRY_RUN -eq 1 ]]; then
        log INFO "(dry-run) skipping checksum verification"
        return 0
    fi
    log INFO "verifying checksums of synced files..."

    # Compute cutoff (same as do_rsync) so we only verify files we actually synced.
    local cutoff
    local n=$((RETENTION_DAYS - 1))
    if date -v-1d +%Y-%m-%d >/dev/null 2>&1; then
        cutoff=$(date -v-"${n}"d +%Y-%m-%d)
    else
        cutoff=$(date -d "today -${n} days" +%Y-%m-%d)
    fi

    local mismatches=0
    local checked=0
    while IFS= read -r -d '' src_file; do
        local rel dst_file src_hash dst_hash day
        rel="${src_file#"$SOURCE_DIR"/}"
        # rel looks like "YYYY-MM-DD/filename" — skip files outside retention window
        day="${rel%%/*}"
        [[ "$day" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || continue
        [[ "$day" < "$cutoff" ]] && continue

        dst_file="$BACKUP_DIR/$rel"
        if [[ ! -f "$dst_file" ]]; then
            log ERROR "missing on backup: $rel"
            mismatches=$((mismatches + 1))
            continue
        fi
        src_hash=$(sha256_of "$src_file")
        dst_hash=$(sha256_of "$dst_file")
        if [[ "$src_hash" != "$dst_hash" ]]; then
            log ERROR "checksum mismatch: $rel"
            mismatches=$((mismatches + 1))
        fi
        checked=$((checked + 1))
    done < <(find "$SOURCE_DIR" -type f -print0)

    log INFO "checksum verify: checked=$checked mismatches=$mismatches"
    if [[ $mismatches -gt 0 ]]; then
        log ERROR "$mismatches file(s) failed checksum verification — abort"
        exit 1
    fi
}

# --- Retention: prune backup directories older than $RETENTION_DAYS ---
prune_old_backups() {
    log INFO "pruning backup dirs older than ${RETENTION_DAYS} days..."

    local cutoff
    # Keep the last RETENTION_DAYS calendar days (inclusive of today).
    # So anything older than (today - RETENTION_DAYS + 1) gets deleted.
    local n=$((RETENTION_DAYS - 1))
    if date -v-1d +%Y-%m-%d >/dev/null 2>&1; then
        cutoff=$(date -v-"${n}"d +%Y-%m-%d)
    else
        cutoff=$(date -d "today -${n} days" +%Y-%m-%d)
    fi
    log INFO "cutoff date: $cutoff (will delete dirs with name < $cutoff)"

    local deleted=0
    while IFS= read -r dir; do
        local name
        name="$(basename "$dir")"
        # only consider YYYY-MM-DD named dirs
        if [[ ! "$name" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
            continue
        fi
        if [[ "$name" < "$cutoff" ]]; then
            if [[ $DRY_RUN -eq 1 ]]; then
                log INFO "(dry-run) would delete: $dir"
            else
                log INFO "deleting old backup: $dir"
                rm -rf "$dir"
            fi
            deleted=$((deleted + 1))
        fi
    done < <(find "$BACKUP_DIR" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort)

    STAT_DAYS_DELETED=$deleted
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
