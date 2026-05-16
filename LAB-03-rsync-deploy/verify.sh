#!/usr/bin/env bash
# verify.sh — checks LAB-03 implementation.
#
# Looks for the user's sync-reports.sh in one of:
#   1. ./sync-reports.sh  (preferred — junior copies skeleton here and edits)
#   2. ./skeleton/sync-reports.sh

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ -f "$SCRIPT_DIR/sync-reports.sh" ]]; then
    SYNC="$SCRIPT_DIR/sync-reports.sh"
elif [[ -f "$SCRIPT_DIR/skeleton/sync-reports.sh" ]]; then
    SYNC="$SCRIPT_DIR/skeleton/sync-reports.sh"
else
    echo "ERROR: sync-reports.sh not found. Copy skeleton/sync-reports.sh -> ./sync-reports.sh" >&2
    exit 1
fi

BACKUP="/tmp/daily-reports-backup"

PASS=0; FAIL=0
ok()  { printf '  \033[1;32mOK\033[0m   %s\n' "$1"; PASS=$((PASS+1)); }
bad() { printf '  \033[1;31mFAIL\033[0m %s\n' "$1"; FAIL=$((FAIL+1)); }
info(){ printf '\033[1;34m[%s/8]\033[0m %s\n' "$1" "$2"; }

echo "=== LAB-03 verification (using $SYNC) ==="
echo

# Reset state: regenerate fresh source, wipe backup so we have known starting point
bash "$SCRIPT_DIR/setup.sh" >/dev/null
rm -rf "$BACKUP"
mkdir -p "$BACKUP"

# --- 1. --help works ----------------------------------------------
info 1 "--help prints usage and exits 0"
if HELP_OUT=$(bash "$SYNC" --help 2>&1) && [[ "$HELP_OUT" == *"Usage"* || "$HELP_OUT" == *"usage"* ]]; then
    ok "--help works and contains 'Usage'"
else
    bad "--help does not work or missing 'Usage' text"
fi
echo

# --- 2. --dry-run does not change anything -----------------------
info 2 "--dry-run leaves disk untouched"
BACKUP_BEFORE=$(find "$BACKUP" -mindepth 1 | wc -l | tr -d ' ')
bash "$SYNC" --dry-run >/dev/null 2>&1 || true
BACKUP_AFTER=$(find "$BACKUP" -mindepth 1 | wc -l | tr -d ' ')
if [[ "$BACKUP_BEFORE" == "$BACKUP_AFTER" ]]; then
    ok "--dry-run did not modify backup (files before=$BACKUP_BEFORE after=$BACKUP_AFTER)"
else
    bad "--dry-run modified backup: before=$BACKUP_BEFORE after=$BACKUP_AFTER"
fi
echo

# --- 3. Real run: rsync brings data over -------------------------
info 3 "real run copies files to backup"
RUN_OUT=$(bash "$SYNC" 2>&1) || { bad "script exited non-zero. output:"; printf '%s\n' "$RUN_OUT" | sed 's/^/    /'; }
FILES_IN_BACKUP=$(find "$BACKUP" -type f | wc -l | tr -d ' ')
if [[ "$FILES_IN_BACKUP" -gt 0 ]]; then
    ok "backup now contains $FILES_IN_BACKUP files"
else
    bad "backup empty after sync — rsync didn't run?"
    printf '%s\n' "$RUN_OUT" | sed 's/^/    /'
fi
echo

# --- 4. Retention: 7 days kept, older deleted --------------------
info 4 "retention pruned old days (kept exactly 7)"
DAYS_IN_BACKUP=$(find "$BACKUP" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')
OLDEST="2026-05-06"  # source has 8 days (today + 7 prior); oldest should be pruned
HAS_OLDEST=0
[[ -d "$BACKUP/$OLDEST" ]] && HAS_OLDEST=1

if [[ "$DAYS_IN_BACKUP" == "7" && "$HAS_OLDEST" == "0" ]]; then
    ok "backup has 7 day-dirs and $OLDEST is deleted"
elif [[ "$DAYS_IN_BACKUP" == "8" && "$HAS_OLDEST" == "1" ]]; then
    bad "retention not applied: still have 8 day-dirs including $OLDEST"
else
    bad "unexpected backup state: days=$DAYS_IN_BACKUP has_oldest=$HAS_OLDEST"
    find "$BACKUP" -mindepth 1 -maxdepth 1 -type d | sed 's/^/    /'
fi
echo

# --- 5. Checksum verification mentioned in output -----------------
info 5 "checksum verification step executed"
if echo "$RUN_OUT" | grep -qiE 'checksum|sha256|verify'; then
    ok "script logs checksum verification step"
else
    bad "no mention of checksum verification in output"
fi
echo

# --- 6. Idempotency: second run is a no-op -----------------------
info 6 "second run is idempotent (no files transferred, no dirs deleted)"
RUN2=$(bash "$SYNC" 2>&1) || true
# expect: STAT_FILES_TRANSFERRED=0 OR rsync says "Number of regular files transferred: 0"
if echo "$RUN2" | grep -qE 'files=0|files transferred: 0|Number of regular files transferred: 0'; then
    DAYS_AFTER2=$(find "$BACKUP" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')
    if [[ "$DAYS_AFTER2" == "7" ]]; then
        ok "second run transferred 0 files and kept 7 day-dirs"
    else
        bad "second run changed day-dir count to $DAYS_AFTER2"
    fi
else
    bad "second run still reports file transfers — not idempotent"
    printf '%s\n' "$RUN2" | sed 's/^/    /' | head -20
fi
echo

# --- 7. rsync flags: -a -z --partial used ------------------------
info 7 "script uses rsync with -a, -z, --partial"
SCRIPT_BODY=$(cat "$SYNC")
MISSING=()
echo "$SCRIPT_BODY" | grep -qE 'rsync[^|]*\-a' || MISSING+=("-a")
echo "$SCRIPT_BODY" | grep -qE 'rsync[^|]*\-z' || MISSING+=("-z")
echo "$SCRIPT_BODY" | grep -qE '\-\-partial' || MISSING+=("--partial")
if [[ ${#MISSING[@]} -eq 0 ]]; then
    ok "rsync invocation includes -a, -z, --partial"
else
    bad "missing rsync flags: ${MISSING[*]}"
fi
echo

# --- 8. shellcheck clean -----------------------------------------
info 8 "shellcheck passes (or shellcheck not installed)"
if command -v shellcheck >/dev/null 2>&1; then
    if SC_OUT=$(shellcheck "$SYNC" 2>&1); then
        ok "shellcheck — clean"
    else
        bad "shellcheck found issues:"
        printf '%s\n' "$SC_OUT" | sed 's/^/    /' | head -30
    fi
else
    ok "shellcheck not installed — skipping (install: brew install shellcheck / apt-get install shellcheck)"
fi
echo

echo "=============================="
echo "  passed: $PASS / 8"
echo "  failed: $FAIL / 8"
echo "=============================="

[[ $FAIL -eq 0 ]] || exit 1
echo "All checks passed — LAB-03 is complete."
