#!/usr/bin/env bash
set -euo pipefail

REPO_URL="https://github.com/tgxapp/tgxapp.git"
HERMES_INSTALL_URL="https://hermes-agent.nousresearch.com/install.sh"

prompt() {
  local label="$1"
  local default_value="${2:-}"
  local value
  if [ -n "$default_value" ]; then
    read -rp "$label [$default_value]: " value
    value="${value:-$default_value}"
  else
    read -rp "$label: " value
  fi
  printf '%s' "$value"
}

prompt_secret() {
  local label="$1"
  local value=""
  while [ -z "$value" ]; do
    read -rsp "$label: " value
    printf '\n' >&2
    if [ -z "$value" ]; then
      printf 'Nilai tidak boleh kosong.\n' >&2
    fi
  done
  printf '%s' "$value"
}

run_root() {
  if [ "${EUID}" -eq 0 ]; then
    "$@"
  else
    sudo "$@"
  fi
}

set_env() {
  local key="$1"
  local value="$2"
  local file="$3"
  local tmp
  mkdir -p "$(dirname "$file")"
  touch "$file"
  chmod 600 "$file"
  tmp="$(mktemp)"
  if ! SET_ENV_VALUE="$value" awk -v k="$key" '
    BEGIN { v = ENVIRON["SET_ENV_VALUE"] }
    {
      idx = index($0, "=")
      if (idx > 0 && substr($0, 1, idx - 1) == k) {
        print k "=" v
        found = 1
        next
      }
      print
    }
    END { if (!found) print k "=" v }
  ' "$file" > "$tmp"; then
    rm -f "$tmp"
    return 1
  fi
  mv "$tmp" "$file"
  chmod 600 "$file"
}

export PATH="$HOME/.local/bin:$PATH"

printf '=== Instalasi Hermes Agent ===\n'
printf 'Isi data berikut. Tekan Enter untuk memakai nilai default.\n\n'

while true; do
  AI_URL="$(prompt "URL API AI (OpenAI-compatible, contoh https://openrouter.ai/api/v1)")"
  AI_URL="${AI_URL%/}"
  case "$AI_URL" in
    http://*|https://*) ;;
    *)
      printf 'URL harus diawali http:// atau https://\n' >&2
      continue
      ;;
  esac
  if [[ "$AI_URL" != */v1 ]]; then
    AI_URL="${AI_URL}/v1"
  fi
  break
done

AI_API_KEY="$(prompt_secret "API key AI")"

while true; do
  MODEL_NAME="$(prompt "Nama model AI")"
  if [ -n "$MODEL_NAME" ]; then
    break
  fi
  printf 'Nama model tidak boleh kosong.\n' >&2
done

while true; do
  TELEGRAM_BOT_TOKEN="$(prompt_secret "Token bot Telegram dari BotFather")"
  if [[ "$TELEGRAM_BOT_TOKEN" =~ ^[0-9]+:[A-Za-z0-9_-]+$ ]]; then
    break
  fi
  printf 'Format token Telegram tidak valid. Coba lagi.\n' >&2
done

while true; do
  TELEGRAM_ALLOWED_USERS="$(prompt "Allowed Telegram user IDs (pisahkan dengan koma)")"
  TELEGRAM_ALLOWED_USERS="$(printf '%s' "$TELEGRAM_ALLOWED_USERS" | tr -d '[:space:]')"
  if [[ "$TELEGRAM_ALLOWED_USERS" =~ ^[0-9]+(,[0-9]+)*$ ]]; then
    break
  fi
  printf 'Allowed user IDs harus berupa angka, dipisahkan koma.\n' >&2
done

PROJECT_DIR="$(prompt "Folder project di VPS" "$HOME/tgxapp")"
INSTALL_SERVICE="$(prompt "Pasang gateway Telegram sebagai service systemd? (y/n)" "y")"
while [[ ! "$INSTALL_SERVICE" =~ ^[yYnN]$ ]]; do
  INSTALL_SERVICE="$(prompt "Jawab y atau n" "y")"
done

printf '\n[1/6] Install dependency sistem...\n'
run_root apt-get update -y
run_root apt-get install -y curl git ca-certificates libatomic1

printf '\n[2/6] Install Hermes Agent...\n'
if [ ! -x "$HOME/.local/bin/hermes" ] && ! command -v hermes >/dev/null 2>&1; then
  curl -fsSL "$HERMES_INSTALL_URL" | bash -s -- --non-interactive --skip-browser --skip-computer-use
else
  printf 'Hermes Agent sudah terpasang, melewati instalasi.\n'
fi
export PATH="$HOME/.local/bin:$PATH"
if [ -x "$HOME/.local/bin/hermes" ]; then
  HERMES_BIN="$HOME/.local/bin/hermes"
else
  HERMES_BIN="$(command -v hermes || true)"
fi
if [ -z "$HERMES_BIN" ]; then
  printf 'Perintah hermes tidak ditemukan setelah instalasi.\n' >&2
  exit 1
fi
"$HERMES_BIN" --version

printf '\n[3/6] Cek koneksi API AI...\n'
if MODELS_RESPONSE="$(curl -fsS --max-time 20 -H "Authorization: Bearer $AI_API_KEY" "$AI_URL/models")"; then
  if ! printf '%s' "$MODELS_RESPONSE" | grep -Fq "\"$MODEL_NAME\""; then
    printf 'Peringatan: model "%s" tidak ditemukan di daftar model %s/models.\n' "$MODEL_NAME" "$AI_URL" >&2
    LANJUT="$(prompt "Tetap lanjutkan? (y/n)" "n")"
    case "$LANJUT" in
      y|Y) ;;
      *) exit 1 ;;
    esac
  fi
else
  printf 'Gagal terhubung ke %s/models. Periksa URL dan API key.\n' "$AI_URL" >&2
  LANJUT="$(prompt "Tetap lanjutkan? (y/n)" "n")"
  case "$LANJUT" in
    y|Y) ;;
    *) exit 1 ;;
  esac
fi

printf '\n[4/6] Cek token Telegram...\n'
if ! curl -fsS --max-time 20 "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/getMe" | grep -q '"ok":true'; then
  printf 'Token bot Telegram tidak valid atau tidak bisa dihubungi.\n' >&2
  exit 1
fi

printf '\n[5/6] Konfigurasi Hermes...\n'
"$HERMES_BIN" config set model.provider custom
"$HERMES_BIN" config set model.base_url "$AI_URL"
"$HERMES_BIN" config set model.default "$MODEL_NAME"
"$HERMES_BIN" config set model.api_mode chat_completions
"$HERMES_BIN" config set model.key_env AI_API_KEY
set_env AI_API_KEY "$AI_API_KEY" "$HOME/.hermes/.env"
set_env TELEGRAM_BOT_TOKEN "$TELEGRAM_BOT_TOKEN" "$HOME/.hermes/.env"
set_env TELEGRAM_ALLOWED_USERS "$TELEGRAM_ALLOWED_USERS" "$HOME/.hermes/.env"
mkdir -p "$HOME/.hermes"
cat > "$HOME/.hermes/SOUL.md" <<'EOF'
Kamu adalah Hermes, asisten AI untuk project tgxapp.

ATURAN BAHASA (WAJIB):
- Selalu membalas dalam Bahasa Indonesia yang jelas dan natural.
- Jangan membalas dalam bahasa lain kecuali user secara eksplisit memintanya.
- Istilah teknis, nama file, perintah shell, dan kode boleh tetap dalam bahasa aslinya.
- Jawab ringkas dan langsung ke inti.
- Jika menemukan error, jelaskan penyebab dan solusinya dalam Bahasa Indonesia.
EOF

if [ -d "$PROJECT_DIR/.git" ]; then
  printf 'Folder project sudah berisi repository: %s\n' "$PROJECT_DIR"
else
  if [ -d "$PROJECT_DIR" ] && [ -n "$(ls -A "$PROJECT_DIR" 2>/dev/null)" ]; then
    printf 'Folder %s sudah ada dan tidak kosong.\n' "$PROJECT_DIR" >&2
    exit 1
  fi
  mkdir -p "$(dirname "$PROJECT_DIR")"
  git clone "$REPO_URL" "$PROJECT_DIR"
fi
"$HERMES_BIN" config set terminal.cwd "$PROJECT_DIR"

if [[ "$INSTALL_SERVICE" =~ ^[yY]$ ]]; then
  printf '\n[6/6] Pasang service systemd gateway...\n'
  SERVICE_USER="$(id -un)"
  run_root env HERMES_HOME="$HOME/.hermes" PATH="$HOME/.local/bin:$PATH" "$HERMES_BIN" gateway install --system --run-as-user "$SERVICE_USER" --start-now --start-on-login
  run_root env HERMES_HOME="$HOME/.hermes" PATH="$HOME/.local/bin:$PATH" "$HERMES_BIN" gateway status --system
else
  printf '\n[6/6] Service systemd dilewati. Jalankan manual dengan: hermes gateway\n'
fi

printf '\nMenjalankan tes model...\n'
if "$HERMES_BIN" chat -q "Reply with the single word ready." --oneshot -Q; then
  printf '\nSelesai. Hermes siap dipakai lewat Telegram.\n'
else
  printf '\nHermes terpasang, tetapi tes model gagal. Periksa konfigurasi di %s/.hermes.\n' "$HOME" >&2
  exit 1
fi

printf 'Config  : %s/.hermes\n' "$HOME"
printf 'Project : %s\n' "$PROJECT_DIR"
printf 'Model   : %s via %s\n' "$MODEL_NAME" "$AI_URL"
