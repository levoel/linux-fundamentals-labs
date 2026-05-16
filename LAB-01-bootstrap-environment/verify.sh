#!/usr/bin/env bash
# verify.sh — checks that LAB-01 setup completed successfully.

set -u

PASS=0
FAIL=0
total=0

ok()   { printf '  \033[1;32mOK\033[0m   %s\n' "$1"; PASS=$((PASS+1)); }
bad()  { printf '  \033[1;31mFAIL\033[0m %s\n' "$1"; FAIL=$((FAIL+1)); }
info() { printf '\033[1;34m[%d/%d]\033[0m %s\n' "$1" "$2" "$3"; }

check() {
    total=$((total+1))
}

# --- helpers to find shell rc ----------------------------------
case "$(uname -s)" in
    Darwin) DEFAULT_RC="$HOME/.zshrc" ;;
    *)      DEFAULT_RC="$HOME/.bashrc" ;;
esac

# Use whichever rc actually contains DE snippet
RC=""
for candidate in "$HOME/.bashrc" "$HOME/.zshrc"; do
    if [[ -f "$candidate" ]] && grep -qF "LAB-01: bootstrap-environment" "$candidate"; then
        RC="$candidate"
        break
    fi
done
[[ -z "$RC" ]] && RC="$DEFAULT_RC"

# Load PATH adjustments from rc into a subshell to verify ~/bin is on PATH
# We don't source rc directly (zsh vs bash differences); we just grep.

echo "=== LAB-01 verification ==="
echo

# 1. CLI tools installed
check
info 1 8 "CLI tools installed in PATH"
MISSING=()
for tool in rg fd fzf jq bat tmux htop starship; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        # Debian fallback names
        if [[ "$tool" == "fd" ]] && command -v fdfind >/dev/null 2>&1; then
            continue
        fi
        if [[ "$tool" == "bat" ]] && command -v batcat >/dev/null 2>&1; then
            continue
        fi
        MISSING+=("$tool")
    fi
done
if [[ ${#MISSING[@]} -eq 0 ]]; then
    ok "all tools present: rg fd fzf jq bat tmux htop starship"
else
    bad "missing tools: ${MISSING[*]}"
fi

# 2. shell rc contains DE aliases
check
info 2 8 "Shell rc has DE aliases (ll, gs, dc)"
if [[ -f "$RC" ]] && grep -qE "alias ll=" "$RC" && grep -qE "alias gs=" "$RC" && grep -qE "alias dc=" "$RC"; then
    ok "aliases ll / gs / dc found in $RC"
else
    bad "DE aliases not found in $RC — did you append templates/.bashrc.snippet?"
fi

# 3. shell rc adds ~/bin to PATH
check
info 3 8 "~/bin added to PATH via shell rc"
if [[ -f "$RC" ]] && grep -qE 'PATH=.*\$HOME/bin|PATH=.*~/bin' "$RC"; then
    ok "PATH export to ~/bin present in $RC"
else
    bad "PATH does not include \$HOME/bin in $RC"
fi

# 4. ~/bin/csv-quickcount exists and executable
check
info 4 8 "~/bin/csv-quickcount installed"
if [[ -x "$HOME/bin/csv-quickcount" ]]; then
    ok "~/bin/csv-quickcount exists and is executable"
else
    bad "~/bin/csv-quickcount missing or not executable"
fi

# 5. csv-quickcount produces correct count
check
info 5 8 "csv-quickcount returns correct row count"
TMPCSV=$(mktemp /tmp/csvqc.XXXXXX.csv)
printf 'id,name\n1,alice\n2,bob\n3,carol\n' > "$TMPCSV"
if [[ -x "$HOME/bin/csv-quickcount" ]]; then
    RESULT=$("$HOME/bin/csv-quickcount" "$TMPCSV" 2>/dev/null || echo "FAIL")
    if [[ "$RESULT" == "3" ]]; then
        ok "csv-quickcount /tmp/test.csv => 3 (correct)"
    else
        bad "csv-quickcount returned '$RESULT' instead of '3'"
    fi
else
    bad "csv-quickcount not executable — cannot test"
fi
rm -f "$TMPCSV"

# 6. SSH ed25519 key exists
check
info 6 8 "SSH ed25519 key generated"
if [[ -f "$HOME/.ssh/id_ed25519" && -f "$HOME/.ssh/id_ed25519.pub" ]]; then
    PERMS=$(stat -f '%Lp' "$HOME/.ssh/id_ed25519" 2>/dev/null || stat -c '%a' "$HOME/.ssh/id_ed25519" 2>/dev/null)
    if [[ "$PERMS" == "600" ]]; then
        ok "~/.ssh/id_ed25519 exists with mode 600"
    else
        bad "~/.ssh/id_ed25519 exists but has mode $PERMS (expected 600 — run: chmod 600 ~/.ssh/id_ed25519)"
    fi
else
    bad "~/.ssh/id_ed25519 not found — generate via ssh-keygen -t ed25519"
fi

# 7. ~/.tmux.conf is valid
check
info 7 8 "~/.tmux.conf exists and is valid"
if [[ ! -f "$HOME/.tmux.conf" ]]; then
    bad "~/.tmux.conf does not exist"
elif ! command -v tmux >/dev/null 2>&1; then
    bad "tmux not installed — cannot validate config"
else
    # tmux source-file inside non-running server is tricky; we use -f to start fresh
    if tmux -f "$HOME/.tmux.conf" -L lab01verify start-server \; kill-server 2>/dev/null; then
        ok "tmux config loads without errors"
    else
        # fallback: try running tmux source inside existing or new server
        if tmux source-file "$HOME/.tmux.conf" 2>/dev/null; then
            ok "tmux source-file ~/.tmux.conf — OK"
        else
            bad "tmux failed to parse ~/.tmux.conf"
        fi
    fi
fi

# 8. starship init present in rc
check
info 8 8 "starship prompt configured in shell rc"
if grep -qE 'starship init' "$RC" 2>/dev/null; then
    ok "starship init found in $RC"
else
    bad "starship init line missing from $RC"
fi

echo
echo "=============================="
echo "  passed: $PASS / $total"
echo "  failed: $FAIL / $total"
echo "=============================="

if [[ $FAIL -eq 0 ]]; then
    echo "All checks passed — LAB-01 is complete."
    exit 0
else
    echo "Some checks failed — fix the items marked FAIL and re-run."
    exit 1
fi
