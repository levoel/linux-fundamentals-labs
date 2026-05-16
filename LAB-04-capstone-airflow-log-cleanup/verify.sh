#!/bin/bash
# ============================================================================
# verify.sh — automated check that capstone solution meets criteria
# ============================================================================
# Run from lab dir:
#   bash verify.sh
#
# Or specify path to cleanup.sh:
#   bash verify.sh ./cleanup.sh
# ============================================================================

set -uo pipefail   # NOT set -e — we want to continue on failures and report

SCRIPT="${1:-./cleanup.sh}"
MOCK_DIR="/tmp/mock-airflow-logs"

PASS=0
FAIL=0
WARN=0

# ANSI colors (если terminal)
if [ -t 1 ]; then
    R='\033[0;31m'
    G='\033[0;32m'
    Y='\033[0;33m'
    B='\033[0;34m'
    N='\033[0m'
else
    R='' G='' Y='' B='' N=''
fi

check() {
    local desc="$1"
    local cmd="$2"

    if eval "$cmd" >/dev/null 2>&1; then
        echo -e "${G}[PASS]${N} $desc"
        PASS=$((PASS + 1))
        return 0
    else
        echo -e "${R}[FAIL]${N} $desc"
        FAIL=$((FAIL + 1))
        return 1
    fi
}

warn() {
    local desc="$1"
    local cmd="$2"

    if eval "$cmd" >/dev/null 2>&1; then
        echo -e "${G}[PASS]${N} $desc"
        PASS=$((PASS + 1))
    else
        echo -e "${Y}[WARN]${N} $desc"
        WARN=$((WARN + 1))
    fi
}

echo -e "${B}===========================================${N}"
echo -e "${B}    Capstone Solution Verification${N}"
echo -e "${B}===========================================${N}"
echo ""

# --- Section 1: Script file basics ----------------------------------------
echo -e "${B}[1] Script file basics${N}"

check "Script file exists: $SCRIPT" "[ -f '$SCRIPT' ]"
check "Script is executable" "[ -x '$SCRIPT' ]"
check "Script has shebang" "head -1 '$SCRIPT' | grep -qE '^#!/.+bash'"

echo ""

# --- Section 2: Production preamble ---------------------------------------
echo -e "${B}[2] Production preamble${N}"

check "set -e present" "grep -qE 'set [^-]*-[a-z]*e' '$SCRIPT'"
check "set -u (nounset) present" "grep -qE 'set [^-]*-[a-z]*u' '$SCRIPT'"
check "set -o pipefail present" "grep -qE 'pipefail' '$SCRIPT'"
check "IFS set to safe value" "grep -qE \"IFS=.+(n|t)\" '$SCRIPT'"

echo ""

# --- Section 3: trap / cleanup --------------------------------------------
echo -e "${B}[3] Cleanup и trap${N}"

check "trap for EXIT defined" "grep -qE 'trap.+EXIT' '$SCRIPT'"
warn "trap for INT/TERM defined" "grep -qE 'trap.+(INT|TERM)' '$SCRIPT'"

echo ""

# --- Section 4: CLI options -----------------------------------------------
echo -e "${B}[4] CLI options${N}"

check "--help supported" "'$SCRIPT' --help 2>&1 | grep -qiE 'usage|options'"
check "--dry-run supported" "grep -qE '(--dry-run|-d)' '$SCRIPT'"
check "--log-dir supported" "grep -qE '(--log-dir|-l)' '$SCRIPT'"
check "--retention-days supported" "grep -qE '(--retention-days|-r)' '$SCRIPT'"
warn "--verbose supported" "grep -qE '(--verbose|-v)' '$SCRIPT'"

echo ""

# --- Section 5: shellcheck ------------------------------------------------
echo -e "${B}[5] shellcheck${N}"

if command -v shellcheck >/dev/null 2>&1; then
    if shellcheck "$SCRIPT" >/dev/null 2>&1; then
        echo -e "${G}[PASS]${N} shellcheck clean"
        PASS=$((PASS + 1))
    else
        echo -e "${R}[FAIL]${N} shellcheck warnings/errors:"
        shellcheck "$SCRIPT" 2>&1 | head -20
        FAIL=$((FAIL + 1))
    fi
else
    echo -e "${Y}[SKIP]${N} shellcheck not installed (install: apt install shellcheck)"
fi

echo ""

# --- Section 6: Mock environment + idempotency ---------------------------
echo -e "${B}[6] Mock environment and idempotency${N}"

if [ ! -d "$MOCK_DIR" ]; then
    echo -e "${Y}[INFO]${N} Mock env not found, creating..."
    bash "$(dirname "$0")/mock-environment/setup.sh" "$MOCK_DIR" >/dev/null 2>&1
fi

# Count before
COUNT_OLD_LOG_BEFORE=$(find "$MOCK_DIR" -name '*.log' -mtime +7 -not -name '*.gz' 2>/dev/null | wc -l)
COUNT_NEW_LOG_BEFORE=$(find "$MOCK_DIR" -name '*.log' -mtime -7 2>/dev/null | wc -l)
COUNT_GZ_BEFORE=$(find "$MOCK_DIR" -name '*.log.gz' 2>/dev/null | wc -l)

echo -e "${B}[INFO]${N} Before: old=$COUNT_OLD_LOG_BEFORE, new=$COUNT_NEW_LOG_BEFORE, gz=$COUNT_GZ_BEFORE"

# Dry-run должен не менять state
"$SCRIPT" --dry-run --log-dir "$MOCK_DIR" >/dev/null 2>&1
COUNT_AFTER_DRY=$(find "$MOCK_DIR" -name '*.log' -mtime +7 -not -name '*.gz' 2>/dev/null | wc -l)
check "Dry-run не меняет state" "[ '$COUNT_AFTER_DRY' -eq '$COUNT_OLD_LOG_BEFORE' ]"

# Real run
"$SCRIPT" --log-dir "$MOCK_DIR" >/dev/null 2>&1
COUNT_OLD_LOG_AFTER=$(find "$MOCK_DIR" -name '*.log' -mtime +7 -not -name '*.gz' 2>/dev/null | wc -l)
COUNT_NEW_LOG_AFTER=$(find "$MOCK_DIR" -name '*.log' -mtime -7 2>/dev/null | wc -l)
COUNT_GZ_AFTER=$(find "$MOCK_DIR" -name '*.log.gz' 2>/dev/null | wc -l)

echo -e "${B}[INFO]${N} After real run: old=$COUNT_OLD_LOG_AFTER, new=$COUNT_NEW_LOG_AFTER, gz=$COUNT_GZ_AFTER"

check "Old logs compressed (count went down)" "[ '$COUNT_OLD_LOG_AFTER' -lt '$COUNT_OLD_LOG_BEFORE' ]"
check "New logs untouched" "[ '$COUNT_NEW_LOG_AFTER' -eq '$COUNT_NEW_LOG_BEFORE' ]"
check "Compressed files created" "[ '$COUNT_GZ_AFTER' -gt '$COUNT_GZ_BEFORE' ]"

# Idempotency
"$SCRIPT" --log-dir "$MOCK_DIR" >/dev/null 2>&1
COUNT_OLD_LOG_AFTER2=$(find "$MOCK_DIR" -name '*.log' -mtime +7 -not -name '*.gz' 2>/dev/null | wc -l)
COUNT_GZ_AFTER2=$(find "$MOCK_DIR" -name '*.log.gz' 2>/dev/null | wc -l)
check "Idempotent (second run no-op)" "[ '$COUNT_OLD_LOG_AFTER2' -eq '$COUNT_OLD_LOG_AFTER' ] && [ '$COUNT_GZ_AFTER2' -eq '$COUNT_GZ_AFTER' ]"

echo ""

# --- Section 7: systemd unit files ---------------------------------------
echo -e "${B}[7] systemd unit files (optional)${N}"

if [ -f "$(dirname "$0")/airflow-log-cleanup.service" ] || [ -f "./airflow-log-cleanup.service" ]; then
    if command -v systemd-analyze >/dev/null 2>&1; then
        # Try to find service unit
        for path in "./airflow-log-cleanup.service" "$(dirname "$0")/airflow-log-cleanup.service"; do
            if [ -f "$path" ]; then
                warn "service unit validates" "systemd-analyze verify '$path'"
                break
            fi
        done
    fi
else
    echo -e "${Y}[SKIP]${N} No systemd unit file found"
fi

echo ""

# --- Summary ---------------------------------------------------------------
echo -e "${B}===========================================${N}"
echo -e "Results: ${G}$PASS passed${N}, ${R}$FAIL failed${N}, ${Y}$WARN warnings${N}"
echo -e "${B}===========================================${N}"

if [ $FAIL -gt 0 ]; then
    echo -e "${R}Capstone has failures. Review and fix.${N}"
    exit 1
elif [ $WARN -gt 0 ]; then
    echo -e "${Y}Capstone is functional but could be improved.${N}"
    exit 0
else
    echo -e "${G}Capstone solution looks good!${N}"
    exit 0
fi
