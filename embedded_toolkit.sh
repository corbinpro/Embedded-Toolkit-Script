#!/usr/bin/env bash

set -u -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ "$(id -u)" -eq 0 ]; then
  if [ -n "${SUDO_USER:-}" ]; then
    TARGET_USER="$SUDO_USER"
    USER_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
  else
    echo "Run this as a normal user with sudo (recommended), or set SUDO_USER."
    exit 1
  fi
else
  TARGET_USER="$(whoami)"
  USER_HOME="$HOME"
fi

WORK_DIR="$USER_HOME/embedded-toolkit"
LOG_FILE="$WORK_DIR/install-failures.log"
NVIM_LOG="$WORK_DIR/nvim-setup.log"
NVIM_RELEASE_BASE="https://github.com/neovim/neovim/releases/latest/download"
LAZYNVIM_COMMIT="85c7ff3711b730b4030d03144f6db6375044ae82"
LAZYVIM_COMMIT="28db03f958d58dfff3c647ce28fdc1cb88ac158d"
FAIL_COUNT=0
SUCCESS_COUNT=0

mkdir -p "$WORK_DIR"
: > "$LOG_FILE"
echo "Install started: $(date)" >> "$LOG_FILE"
echo "==========================================" >> "$LOG_FILE"
echo "Neovim/LazyVim setup log: $(date)" > "$NVIM_LOG"

log_fail() {
  local section="$1"
  local name="$2"
  local reason="$3"
  echo "FAILED | $section | $name | $reason" >> "$LOG_FILE"
  echo "  [FAIL] $name -- $reason"
  ((FAIL_COUNT++))
}

log_ok() {
  ((SUCCESS_COUNT++))
}

run_as_target_user() {
  if [ "$(id -u)" -eq 0 ]; then
    sudo -u "$TARGET_USER" -H "$@"
  else
    "$@"
  fi
}

report_file_write() {
  local label="$1"
  local path="$2"
  if [ -s "$path" ]; then
    echo "  [OK] $label -> $path"
  else
    log_fail "config" "$label" "file missing or empty: $path"
  fi
}

print_lazyvim_recovery() {
  echo "  LazyVim recovery commands:"
  echo "    nvim --headless \"+qa\""
  echo "    nvim --headless \"+Lazy! clear\" \"+Lazy! sync\" +qa"
  echo "    nvim --headless \"+checkhealth lazy\" +qa"
  echo "  Full details in: $NVIM_LOG"
}

secure_download() {
  local url="$1"
  local out="$2"
  curl --proto '=https' --tlsv1.2 --fail --location --show-error --retry 3 --retry-delay 2 -o "$out" "$url"
}

if [ "$(id -u)" -ne 0 ]; then
  if ! sudo -v; then
    echo "Failed to obtain sudo privileges."
    exit 1
  fi
  (while true; do sudo -n true; sleep 55; kill -0 "$$" 2>/dev/null || exit; done) &
  KEEPALIVE_PID=$!
  trap 'kill "$KEEPALIVE_PID" 2>/dev/null' EXIT
fi

echo "Select package manager:"
echo "  1) apt (Debian/Ubuntu/Mint)"
echo "  2) pacman (Arch/Manjaro)"
read -rp "Choice [1/2]: " PM_CHOICE
case "$PM_CHOICE" in
  1) PKG_MANAGER="apt" ;;
  2) PKG_MANAGER="pacman" ;;
  *) echo "Invalid choice."; exit 1 ;;
esac

echo "Apply XFCE config files (keyboard shortcuts + terminal theme)?"
read -rp "[Y/n]: " XFCE_APPLY_INPUT
case "${XFCE_APPLY_INPUT,,}" in
  n | no) APPLY_XFCE=0 ;;
  *) APPLY_XFCE=1 ;;
esac

pkg_install() {
  local pkg="$1"
  echo "  -> Installing $pkg"
  if [ "$PKG_MANAGER" = "apt" ]; then
    if sudo apt-get install -y "$pkg"; then
      log_ok
    else
      log_fail "pkg-manager" "$pkg" "apt install failed"
    fi
  else
    if sudo pacman -S --noconfirm --needed "$pkg"; then
      log_ok
    else
      log_fail "pkg-manager" "$pkg" "pacman install failed"
    fi
  fi
}

echo ""
echo "[1/6] Installing core packages"
if [ "$PKG_MANAGER" = "apt" ]; then
  sudo apt-get update
  CORE_PACKAGES=(
    arduino btop build-essential cmake curl fd-find flatpak gdb git gnuplot
    gnuradio hackrf hunspell-en-us ibus ibus-libpinyin img2pdf lm-sensors
    mpv nano ncdu neovim npm openarena openssh-client picocom pipewire-audio
    pipewire-pulse pipx podman python3-full python3-pip python3-venv qt6-base-dev
    qt6-serialport-dev qt6-svg-dev ranger rtl-sdr rustup screen snapd tmux
    traceroute vim vlc wavemon wget wireplumber xfce4 xfce4-goodies xfce4-terminal
    xorg yt-dlp zstd
  )
else
  CORE_PACKAGES=(
    arduino base-devel btop cmake curl fd flatpak gdb git gnuplot gnuradio
    hackrf hunspell-en_us ibus ibus-libpinyin img2pdf lm_sensors mpv nano
    ncdu neovim npm openarena openssh picocom pipewire-audio pipewire-pulse pipx
    podman python python-pip python-virtualenv qt6-base qt6-serialport qt6-svg
    ranger rtl-sdr rustup screen tmux traceroute vim vlc wavemon wget wireplumber
    xfce4 xfce4-goodies xfce4-terminal xorg-server yt-dlp zstd
  )
fi
for pkg in "${CORE_PACKAGES[@]}"; do
  pkg_install "$pkg"
done

echo ""
echo "[2/6] Installing Neovim (official binary) + LazyVim"
NVIM_PRECHECK_FAILS=0
for dep in curl tar git sha256sum; do
  if command -v "$dep" >/dev/null 2>&1; then
    echo "  [OK] $dep found"
  else
    log_fail "nvim-precheck" "$dep" "required command not found"
    ((NVIM_PRECHECK_FAILS++))
  fi
done
if ! sudo mkdir -p /opt /usr/local/bin >> "$NVIM_LOG" 2>&1; then
  log_fail "nvim-precheck" "install-paths" "cannot prepare /opt or /usr/local/bin"
  ((NVIM_PRECHECK_FAILS++))
fi

if [ "$NVIM_PRECHECK_FAILS" -eq 0 ]; then
  if secure_download "$NVIM_RELEASE_BASE/nvim-linux-x86_64.tar.gz" /tmp/nvim-linux-x86_64.tar.gz >> "$NVIM_LOG" 2>&1 \
    && secure_download "$NVIM_RELEASE_BASE/nvim-linux-x86_64.tar.gz.sha256sum" /tmp/nvim-linux-x86_64.tar.gz.sha256sum >> "$NVIM_LOG" 2>&1; then
    if (cd /tmp && sha256sum -c nvim-linux-x86_64.tar.gz.sha256sum) >> "$NVIM_LOG" 2>&1; then
      echo "  [OK] Neovim tarball checksum verified"
      if sudo rm -rf /opt/nvim-linux-x86_64 >> "$NVIM_LOG" 2>&1 \
        && sudo tar -C /opt -xzf /tmp/nvim-linux-x86_64.tar.gz >> "$NVIM_LOG" 2>&1 \
        && sudo ln -sf /opt/nvim-linux-x86_64/bin/nvim /usr/local/bin/nvim >> "$NVIM_LOG" 2>&1; then
        log_ok
      else
        log_fail "nvim" "install" "failed to install Neovim binary"
      fi
    else
      log_fail "nvim" "checksum" "sha256 verification failed for Neovim tarball"
    fi
  else
    log_fail "nvim" "download" "failed to download Neovim tarball/checksum"
  fi
  rm -f /tmp/nvim-linux-x86_64.tar.gz /tmp/nvim-linux-x86_64.tar.gz.sha256sum
else
  print_lazyvim_recovery
fi

echo ""
echo "[3/6] Writing safe shell aliases and terminal reference"
if ! grep -q "# Embedded Toolkit aliases" "$USER_HOME/.bashrc" 2>/dev/null; then
  cat >> "$USER_HOME/.bashrc" <<'BASHRCEOF'

# Embedded Toolkit aliases
alias ls='ls --color=auto'
alias fan='python3 $HOME/Applications/thinkfan-ui/src/main.py'
alias gpu='sudo intel_gpu_top'
alias perf="$HOME/system/performance_mode.sh"
alias bal="$HOME/system/balanced_mode.sh"
alias eco="$HOME/system/eco_mode.sh"
alias status="$HOME/system/status.sh"
BASHRCEOF
  report_file_write ".bashrc embedded alias block" "$USER_HOME/.bashrc"
fi

cp -f "$SCRIPT_DIR/terminal-template.txt" "$USER_HOME/terminal.txt"
report_file_write "terminal.txt" "$USER_HOME/terminal.txt"

echo ""
echo "[4/6] Writing theme/config files (nvim, tmux, ranger, btop)"
mkdir -p "$USER_HOME/.config/nvim/lua/config" "$USER_HOME/.config/nvim/lua/plugins"
cat > "$USER_HOME/.config/nvim/init.lua" <<'NVIMINITEOF'
require("config.lazy")
NVIMINITEOF
report_file_write "nvim init.lua" "$USER_HOME/.config/nvim/init.lua"

cat > "$USER_HOME/.config/nvim/lua/config/lazy.lua" <<'NVIMLAZYEOF'
local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not (vim.uv or vim.loop).fs_stat(lazypath) then
  local lazyrepo = "https://github.com/folke/lazy.nvim.git"
  local out = vim.fn.system({ "git", "clone", "--filter=blob:none", "--branch=stable", lazyrepo, lazypath })
  if vim.v.shell_error ~= 0 then
    vim.api.nvim_echo({ { out, "ErrorMsg" } }, true, {})
    os.exit(1)
  end
end
vim.opt.rtp:prepend(lazypath)
require("lazy").setup({
  spec = {
    { "LazyVim/LazyVim", import = "lazyvim.plugins", commit = "28db03f958d58dfff3c647ce28fdc1cb88ac158d" },
    { import = "plugins" },
  },
  defaults = { lazy = false, version = false },
})
NVIMLAZYEOF
report_file_write "nvim lazy.lua" "$USER_HOME/.config/nvim/lua/config/lazy.lua"

cat > "$USER_HOME/.config/nvim/lua/plugins/theme.lua" <<'NVIMTHEMEEOF'
return {
  { "sainnhe/gruvbox-material" },
  { "LazyVim/LazyVim", opts = { colorscheme = "gruvbox-material" } },
}
NVIMTHEMEEOF
report_file_write "nvim theme.lua" "$USER_HOME/.config/nvim/lua/plugins/theme.lua"

cat > "$USER_HOME/.tmux.conf" <<'TMUXEOF'
set -g default-terminal "tmux-256color"
set -ga terminal-overrides ",xterm-256color:RGB"
set -g status-style "bg=#282828,fg=#ebdbb2"
set -g window-status-current-style "fg=#282828,bg=#fabd2f,bold"
set -g pane-active-border-style "fg=#b8bb26"
set -g mouse on
setw -g mode-keys vi
TMUXEOF
report_file_write "tmux config" "$USER_HOME/.tmux.conf"

mkdir -p "$USER_HOME/.config/ranger/colorschemes"
cp -f "$SCRIPT_DIR/gruvbox.py" "$USER_HOME/.config/ranger/colorschemes/gruvbox.py"
cat > "$USER_HOME/.config/ranger/rc.conf" <<'RANGERCONFEOF'
set colorscheme gruvbox
set editor nvim
RANGERCONFEOF
report_file_write "ranger gruvbox.py" "$USER_HOME/.config/ranger/colorschemes/gruvbox.py"
report_file_write "ranger rc.conf" "$USER_HOME/.config/ranger/rc.conf"

mkdir -p "$USER_HOME/.config/btop"
cat > "$USER_HOME/.config/btop/btop.conf" <<'BTOPCONFEOF'
color_theme = "/usr/share/btop/themes/gruvbox_material_dark.theme"
theme_background = True
truecolor = True
vim_keys = True
rounded_corners = True
shown_boxes = "cpu mem proc net"
BTOPCONFEOF
report_file_write "btop.conf" "$USER_HOME/.config/btop/btop.conf"

echo ""
echo "[5/6] LazyVim sync + verification"
LAZY_BASE="$USER_HOME/.local/share/nvim/lazy"
run_as_target_user mkdir -p "$LAZY_BASE" >> "$NVIM_LOG" 2>&1 || true
if [ ! -d "$LAZY_BASE/lazy.nvim/.git" ]; then
  if run_as_target_user git clone --filter=blob:none https://github.com/folke/lazy.nvim.git "$LAZY_BASE/lazy.nvim" >> "$NVIM_LOG" 2>&1; then
    echo "  [OK] lazy.nvim repo cloned"
  else
    log_fail "lazyvim" "lazy.nvim-clone" "failed to clone lazy.nvim"
  fi
fi

if [ -d "$LAZY_BASE/lazy.nvim/.git" ]; then
  if run_as_target_user git -C "$LAZY_BASE/lazy.nvim" fetch --depth 1 origin "$LAZYNVIM_COMMIT" >> "$NVIM_LOG" 2>&1 \
    && run_as_target_user git -C "$LAZY_BASE/lazy.nvim" checkout --detach "$LAZYNVIM_COMMIT" >> "$NVIM_LOG" 2>&1; then
    echo "  [OK] lazy.nvim pinned to $LAZYNVIM_COMMIT"
  else
    log_fail "lazyvim" "lazy.nvim-pin" "failed to pin lazy.nvim to commit"
  fi
fi

if run_as_target_user nvim --headless "+Lazy! sync" +qa >> "$NVIM_LOG" 2>&1; then
  log_ok
  echo "  [OK] LazyVim sync complete"
else
  log_fail "lazyvim" "sync" "failed to run :Lazy! sync"
  print_lazyvim_recovery
fi

if [ -d "$LAZY_BASE/lazy.nvim" ]; then
  echo "  [OK] lazy.nvim installed"
else
  log_fail "lazyvim-verify" "lazy.nvim" "missing $LAZY_BASE/lazy.nvim"
fi
if [ -d "$LAZY_BASE/LazyVim" ]; then
  echo "  [OK] LazyVim installed"
  if run_as_target_user git -C "$LAZY_BASE/LazyVim" rev-parse --verify "$LAZYVIM_COMMIT^{commit}" >> "$NVIM_LOG" 2>&1; then
    echo "  [OK] LazyVim commit $LAZYVIM_COMMIT is present"
  else
    log_fail "lazyvim-verify" "LazyVim-commit" "pinned commit not present in local clone"
  fi
else
  log_fail "lazyvim-verify" "LazyVim" "missing $LAZY_BASE/LazyVim"
fi

echo ""
echo "[6/6] Optional XFCE channel files"
if [ "$APPLY_XFCE" -eq 1 ]; then
  XFCE_DIR="$USER_HOME/.config/xfce4/xfconf/xfce-perchannel-xml"
  mkdir -p "$XFCE_DIR"
  cp -f "$SCRIPT_DIR/xfce4-keyboard-shortcuts.xml" "$XFCE_DIR/xfce4-keyboard-shortcuts.xml"
  cp -f "$SCRIPT_DIR/xfce4-terminal.xml" "$XFCE_DIR/xfce4-terminal.xml"
  report_file_write "xfce4-keyboard-shortcuts.xml" "$XFCE_DIR/xfce4-keyboard-shortcuts.xml"
  report_file_write "xfce4-terminal.xml" "$XFCE_DIR/xfce4-terminal.xml"
fi

if [ "$(id -u)" -eq 0 ] && [ "$TARGET_USER" != "root" ]; then
  chown -R "$TARGET_USER:$TARGET_USER" "$WORK_DIR" "$USER_HOME/.config/nvim" "$USER_HOME/.config/ranger" "$USER_HOME/.config/btop" 2>/dev/null || true
  [ -f "$USER_HOME/.tmux.conf" ] && chown "$TARGET_USER:$TARGET_USER" "$USER_HOME/.tmux.conf" 2>/dev/null || true
  [ -f "$USER_HOME/terminal.txt" ] && chown "$TARGET_USER:$TARGET_USER" "$USER_HOME/terminal.txt" 2>/dev/null || true
  [ -d "$USER_HOME/.config/xfce4" ] && chown -R "$TARGET_USER:$TARGET_USER" "$USER_HOME/.config/xfce4" 2>/dev/null || true
fi

echo ""
echo "========================================"
echo "INSTALL COMPLETE"
echo "========================================"
echo "Succeeded: $SUCCESS_COUNT"
echo "Failed:    $FAIL_COUNT"
echo "Failure log: $LOG_FILE"
echo "Neovim/LazyVim log: $NVIM_LOG"
