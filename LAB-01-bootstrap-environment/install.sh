#!/usr/bin/env bash
# install.sh — bootstrap DE productivity tools (cross-platform, idempotent).
#
# Detects macOS vs Linux (apt-based), installs:
#   ripgrep, fd, fzf, jq, bat, tmux, htop, starship
#
# Safe to re-run.

set -euo pipefail

log()  { printf '\033[1;34m[install]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[warn]\033[0m %s\n' "$*"; }
err()  { printf '\033[1;31m[error]\033[0m %s\n' "$*" >&2; }

detect_os() {
    case "$(uname -s)" in
        Darwin) echo "macos" ;;
        Linux)
            if [[ -f /etc/os-release ]] && grep -qiE 'ubuntu|debian' /etc/os-release; then
                echo "debian"
            else
                echo "linux-other"
            fi
            ;;
        *) echo "unknown" ;;
    esac
}

ensure_brew() {
    if ! command -v brew >/dev/null 2>&1; then
        log "Homebrew not found — installing..."
        /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
        # Add brew to current shell PATH
        if [[ -x /opt/homebrew/bin/brew ]]; then
            eval "$(/opt/homebrew/bin/brew shellenv)"
        elif [[ -x /usr/local/bin/brew ]]; then
            eval "$(/usr/local/bin/brew shellenv)"
        fi
    fi
}

install_macos() {
    ensure_brew
    log "brew update..."
    brew update >/dev/null

    local pkgs=(ripgrep fd fzf jq bat tmux htop starship)
    for p in "${pkgs[@]}"; do
        if brew list --formula 2>/dev/null | grep -qx "$p"; then
            log "$p already installed"
        else
            log "installing $p..."
            brew install "$p"
        fi
    done

    # fzf shell integration
    if [[ -x "$(brew --prefix)/opt/fzf/install" ]]; then
        yes | "$(brew --prefix)/opt/fzf/install" --key-bindings --completion --no-update-rc >/dev/null 2>&1 || true
    fi
}

install_debian() {
    log "apt-get update..."
    sudo apt-get update -y >/dev/null

    # Ubuntu 22.04+/Debian 12+: ripgrep, fd-find, fzf, jq, bat, tmux, htop available in apt.
    # Some distros ship fd-find as 'fdfind' and bat as 'batcat' — мы делаем симлинки.
    local pkgs=(ripgrep fd-find fzf jq bat tmux htop curl)
    for p in "${pkgs[@]}"; do
        if dpkg -l "$p" 2>/dev/null | grep -q "^ii"; then
            log "$p already installed"
        else
            log "installing $p..."
            sudo apt-get install -y "$p"
        fi
    done

    # Symlink fdfind -> fd, batcat -> bat (Debian naming quirk)
    mkdir -p "$HOME/bin"
    if command -v fdfind >/dev/null 2>&1 && ! command -v fd >/dev/null 2>&1; then
        ln -sf "$(command -v fdfind)" "$HOME/bin/fd"
        log "linked fdfind -> ~/bin/fd"
    fi
    if command -v batcat >/dev/null 2>&1 && ! command -v bat >/dev/null 2>&1; then
        ln -sf "$(command -v batcat)" "$HOME/bin/bat"
        log "linked batcat -> ~/bin/bat"
    fi

    # starship — not in apt, install via official script
    if ! command -v starship >/dev/null 2>&1; then
        log "installing starship..."
        curl -sS https://starship.rs/install.sh | sh -s -- -y >/dev/null
    fi
}

setup_ssh_key() {
    mkdir -p "$HOME/.ssh"
    chmod 700 "$HOME/.ssh"
    if [[ ! -f "$HOME/.ssh/id_ed25519" ]]; then
        log "generating ed25519 SSH key..."
        ssh-keygen -t ed25519 -C "$(whoami)@$(hostname)" -f "$HOME/.ssh/id_ed25519" -N "" >/dev/null
        chmod 600 "$HOME/.ssh/id_ed25519"
        chmod 644 "$HOME/.ssh/id_ed25519.pub"
    else
        log "SSH ed25519 key already exists — skipping"
    fi
}

setup_bin_dir() {
    mkdir -p "$HOME/bin"
    local script_dir
    script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    cp "$script_dir/templates/csv-quickcount.sh" "$HOME/bin/csv-quickcount"
    chmod +x "$HOME/bin/csv-quickcount"
    log "installed ~/bin/csv-quickcount"
}

setup_tmux_conf() {
    local script_dir
    script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    if [[ ! -f "$HOME/.tmux.conf" ]]; then
        cp "$script_dir/templates/.tmux.conf" "$HOME/.tmux.conf"
        log "installed ~/.tmux.conf"
    else
        warn "~/.tmux.conf already exists — not overwriting. Diff manually if нужно."
    fi
}

inject_bashrc_snippet() {
    local script_dir snippet rc marker
    script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    snippet="$script_dir/templates/.bashrc.snippet"
    marker="# Added by LAB-01: bootstrap-environment"

    # detect shell rc
    if [[ "$(detect_os)" == "macos" ]]; then
        rc="$HOME/.zshrc"
    else
        rc="$HOME/.bashrc"
    fi
    touch "$rc"

    if grep -qF "$marker" "$rc"; then
        log "shell rc already contains LAB-01 snippet — skipping"
    else
        log "appending LAB-01 snippet to $rc"
        printf '\n' >> "$rc"
        cat "$snippet" >> "$rc"
    fi
}

main() {
    local os
    os="$(detect_os)"
    log "detected OS: $os"

    case "$os" in
        macos)  install_macos  ;;
        debian) install_debian ;;
        *)
            err "Unsupported OS: $os. Manually install ripgrep, fd, fzf, jq, bat, tmux, htop, starship."
            exit 1
            ;;
    esac

    setup_ssh_key
    setup_bin_dir
    setup_tmux_conf
    inject_bashrc_snippet

    log "DONE. Open a new terminal or run: source ~/.bashrc  (or ~/.zshrc)"
    log "Then run: bash verify.sh"
}

main "$@"
