#!/usr/bin/env bash
set -euo pipefail

HERMES_HOME_DIR="${HERMES_HOME:-$HOME/.hermes}"
NINEROUTER_DATA_DIR="$HOME/.9router"
SYSTEM_SERVICE_FILE="/etc/systemd/system/hermes-gateway.service"
USER_SERVICE_FILE="$HOME/.config/systemd/user/hermes-gateway.service"

confirm() {
  local label="$1"
  local default_answer="${2:-n}"
  local hint="y/N"
  local answer
  if [ "$default_answer" = "y" ]; then
    hint="Y/n"
  fi
  read -rp "$label [$hint]: " answer
  answer="${answer:-$default_answer}"
  [[ "$answer" =~ ^[yY]$ ]]
}

run_root() {
  if [ "${EUID}" -eq 0 ]; then
    "$@"
  else
    sudo "$@"
  fi
}

printf '=== Uninstall Hermes Agent, 9Router, dan Node.js ===\n\n'

if [ -f "$SYSTEM_SERVICE_FILE" ] || [ -f "$USER_SERVICE_FILE" ] || (command -v systemctl >/dev/null 2>&1 && systemctl list-unit-files --type=service 2>/dev/null | grep -q '^hermes-gateway\.service'); then
  if confirm "Hentikan dan hapus service systemd hermes-gateway?" y; then
    if command -v systemctl >/dev/null 2>&1; then
      systemctl disable --now hermes-gateway 2>/dev/null || true
      systemctl reset-failed hermes-gateway 2>/dev/null || true
    fi
    run_root rm -f "$SYSTEM_SERVICE_FILE"
    rm -f "$USER_SERVICE_FILE"
    if command -v systemctl >/dev/null 2>&1; then
      run_root systemctl daemon-reload
      systemctl --user daemon-reload 2>/dev/null || true
    fi
    printf 'Service hermes-gateway dihapus.\n'
  fi
else
  printf 'Service systemd hermes-gateway tidak ditemukan.\n'
fi

if command -v 9router >/dev/null 2>&1 || [ -d "$NINEROUTER_DATA_DIR" ] || (command -v npm >/dev/null 2>&1 && npm list -g --depth=0 2>/dev/null | grep -q '9router'); then
  if confirm "Hentikan proses dan uninstall 9Router?" y; then
    pkill -f '9router' 2>/dev/null || true
    if command -v npm >/dev/null 2>&1; then
      npm uninstall -g 9router >/dev/null 2>&1 || true
    fi
    NINEROUTER_BIN="$(command -v 9router || true)"
    if [ -n "$NINEROUTER_BIN" ]; then
      rm -f "$NINEROUTER_BIN"
    fi
    rm -f /usr/local/bin/9router /usr/bin/9router
    printf '9Router dihapus.\n'
  fi
  if [ -d "$NINEROUTER_DATA_DIR" ]; then
    if confirm "Hapus data dan konfigurasi 9Router di $NINEROUTER_DATA_DIR?" n; then
      rm -rf "$NINEROUTER_DATA_DIR"
      printf 'Data 9Router dihapus.\n'
    fi
  fi
else
  printf '9Router tidak ditemukan.\n'
fi

if dpkg -s nodejs >/dev/null 2>&1 || dpkg -s npm >/dev/null 2>&1; then
  if confirm "Uninstall Node.js dan npm sistem (apt)?" y; then
    NODE_PACKAGES=()
    if dpkg -s nodejs >/dev/null 2>&1; then
      NODE_PACKAGES+=(nodejs)
    fi
    if dpkg -s npm >/dev/null 2>&1; then
      NODE_PACKAGES+=(npm)
    fi
    if [ "${#NODE_PACKAGES[@]}" -gt 0 ]; then
      run_root apt-get purge -y "${NODE_PACKAGES[@]}"
    fi
    run_root apt-get autoremove -y
    run_root apt-get autoclean
    run_root rm -f /etc/apt/sources.list.d/nodesource.list /etc/apt/sources.list.d/nodesource.sources /usr/share/keyrings/nodesource.gpg /etc/apt/keyrings/nodesource.gpg
    run_root rm -rf /usr/local/lib/node_modules/9router /usr/lib/node_modules/9router
    run_root rm -f /usr/local/bin/9router /usr/bin/9router
    rm -rf "$HOME/.npm" "$HOME/.node-gyp"
    run_root apt-get update -y
    printf 'Node.js dan npm dihapus.\n'
  fi
else
  printf 'Node.js/npm sistem (apt) tidak ditemukan.\n'
fi

if [ -d "$HOME/.nvm" ]; then
  if confirm "Folder nvm ditemukan di $HOME/.nvm. Hapus juga?" n; then
    rm -rf "$HOME/.nvm"
    printf 'nvm dihapus.\n'
  fi
fi

if [ -d "$HERMES_HOME_DIR" ] || [ -e "$HOME/.local/bin/hermes" ] || [ -e /usr/local/bin/hermes ]; then
  if confirm "Hapus Hermes Agent, config, sesi, dan API key di $HERMES_HOME_DIR?" y; then
    rm -rf "$HERMES_HOME_DIR"
    rm -f "$HOME/.local/bin/hermes" /usr/local/bin/hermes /usr/bin/hermes
    printf 'Hermes Agent dihapus.\n'
  fi
else
  printf 'Instalasi Hermes Agent tidak ditemukan.\n'
fi

printf '\nSelesai. Sisa yang terdeteksi:\n'
printf 'hermes  : %s\n' "$(command -v hermes || printf 'tidak ada')"
printf 'node    : %s\n' "$(command -v node || printf 'tidak ada')"
printf 'npm     : %s\n' "$(command -v npm || printf 'tidak ada')"
printf '9router : %s\n' "$(command -v 9router || printf 'tidak ada')"
if command -v ss >/dev/null 2>&1 && ss -ltnp 2>/dev/null | grep -q ':20128 '; then
  printf 'Port 20128 masih terbuka.\n'
else
  printf 'Port 20128 bebas.\n'
fi
