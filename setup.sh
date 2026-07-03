#!/usr/bin/env bash
set -Eeuo pipefail

# ============================================================
# Claude Code setup for Ubuntu on WSL
#
# 実行対象:
#   WSL上のUbuntu
#
# 実行内容:
#   - WSL / Ubuntu / sudo / 空き容量の簡易確認
#   - apt update / upgrade
#   - curl, git, build-essential などの導入
#   - nvm の導入
#   - Node.js LTS の導入
#   - Claude Code の導入
#   - code コマンドが使える場合、VSCode WSL拡張の導入を試行
#
# 実行方法:
#   chmod +x setup-claude-wsl-ubuntu.sh
#   ./setup-claude-wsl-ubuntu.sh
#
# 任意設定:
#   RUN_APT_UPGRADE=0 ./setup-claude-wsl-ubuntu.sh
#   INSTALL_VSCODE_JA=1 ./setup-claude-wsl-ubuntu.sh
#   WORKDIR="$HOME/my-claude-work" ./setup-claude-wsl-ubuntu.sh
# ============================================================

RUN_APT_UPGRADE="${RUN_APT_UPGRADE:-1}"
INSTALL_VSCODE_JA="${INSTALL_VSCODE_JA:-0}"
WORKDIR="${WORKDIR:-$HOME/claude-work}"
REQUIRED_NODE_MAJOR="${REQUIRED_NODE_MAJOR:-22}"
NVM_FALLBACK_VERSION="${NVM_FALLBACK_VERSION:-v0.40.5}"

log() {
  printf '\n[INFO] %s\n' "$*"
}

warn() {
  printf '\n[WARN] %s\n' "$*" >&2
}

die() {
  printf '\n[ERROR] %s\n' "$*" >&2
  exit 1
}

have() {
  command -v "$1" >/dev/null 2>&1
}

run_sudo() {
  if [[ "${EUID}" -eq 0 ]]; then
    "$@"
  else
    sudo "$@"
  fi
}

version_major() {
  # node -v の "v22.11.0" などから 22 を取り出す
  printf '%s' "$1" | sed -E 's/^v?([0-9]+).*/\1/'
}

check_wsl_ubuntu() {
  log "WSL / Ubuntu 環境を確認しています。"

  if grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null; then
    log "WSL環境を検出しました。"
  else
    warn "WSL環境ではない可能性があります。このスクリプトはWSL上のUbuntuを想定しています。"
  fi

  if [[ -n "${WSL_DISTRO_NAME:-}" ]]; then
    log "WSLディストリビューション: ${WSL_DISTRO_NAME}"
    if [[ "${WSL_DISTRO_NAME}" != *Ubuntu* && "${WSL_DISTRO_NAME}" != *ubuntu* ]]; then
      warn "ディストリビューション名にUbuntuが含まれていません。Ubuntu以外では一部の処理が失敗する可能性があります。"
    fi
  fi

  if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    log "Linux distribution: ${PRETTY_NAME:-unknown}"

    if [[ "${ID:-}" != "ubuntu" ]]; then
      warn "このスクリプトはUbuntu向けです。現在のID: ${ID:-unknown}"
    fi
  else
    warn "/etc/os-release を読めませんでした。"
  fi

  local kernel
  kernel="$(uname -r || true)"
  if printf '%s' "$kernel" | grep -qi 'WSL2'; then
    log "WSL2カーネルらしき環境を検出しました: $kernel"
  else
    warn "WSL2かどうかをUbuntu側から明確に確認できませんでした。Windows側で次を確認してください: wsl -l -v"
  fi
}

check_windows_build_if_possible() {
  if have powershell.exe; then
    local build
    build="$(powershell.exe -NoProfile -Command '[Environment]::OSVersion.Version.Build' 2>/dev/null | tr -d '\r' | tail -n 1 || true)"

    if [[ "$build" =~ ^[0-9]+$ ]]; then
      log "Windows build: $build"
      if (( build < 19041 )); then
        warn "Windowsビルドが19041未満です。WSL2利用条件を満たさない可能性があります。"
      fi
    else
      warn "Windowsビルド番号を取得できませんでした。"
    fi
  else
    warn "powershell.exe が見つからないため、Windowsビルド番号の確認をスキップします。"
  fi
}

check_sudo() {
  log "sudo権限を確認しています。"

  if [[ "${EUID}" -eq 0 ]]; then
    log "rootユーザーで実行されています。"
    return
  fi

  if ! have sudo; then
    die "sudo が見つかりません。sudo権限のあるUbuntuユーザーで実行してください。"
  fi

  sudo -v || die "sudo認証に失敗しました。"
  log "sudo権限を確認しました。"
}

check_disk_space() {
  log "ディスク空き容量を確認しています。"

  local available_kb min_kb
  available_kb="$(df -Pk "$HOME" | awk 'NR==2 {print $4}')"
  min_kb=$((10 * 1024 * 1024))

  if [[ -z "$available_kb" || ! "$available_kb" =~ ^[0-9]+$ ]]; then
    warn "空き容量を確認できませんでした。"
    return
  fi

  local available_gb
  available_gb=$((available_kb / 1024 / 1024))
  log "HOME配下の空き容量: 約 ${available_gb} GB"

  if (( available_kb < min_kb )); then
    die "空き容量が10GB未満です。不要なファイルを削除してから再実行してください。"
  fi
}

apt_setup() {
  log "apt パッケージ一覧を更新しています。"
  run_sudo apt-get update

  if [[ "$RUN_APT_UPGRADE" == "1" ]]; then
    log "インストール済みパッケージをアップグレードしています。"
    run_sudo DEBIAN_FRONTEND=noninteractive apt-get upgrade -y
  else
    log "RUN_APT_UPGRADE=0 のため apt upgrade はスキップします。"
  fi

  log "必要なパッケージをインストールしています。"
  run_sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \
    ca-certificates \
    curl \
    git \
    wget \
    build-essential \
    gnupg
}

check_internet() {
  log "インターネット接続を確認しています。"

  if curl -fsI --connect-timeout 15 https://github.com >/dev/null 2>&1; then
    log "インターネット接続を確認しました。"
  else
    warn "github.com への接続確認に失敗しました。ネットワーク、プロキシ、SSL証明書設定を確認してください。"
  fi
}

source_nvm() {
  export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"

  if [[ -s "$NVM_DIR/nvm.sh" ]]; then
    # shellcheck disable=SC1090
    . "$NVM_DIR/nvm.sh"
  fi

  if [[ -s "$NVM_DIR/bash_completion" ]]; then
    # shellcheck disable=SC1090
    . "$NVM_DIR/bash_completion"
  fi
}

get_latest_nvm_tag() {
  local tag
  tag="$(
    curl -fsSL --connect-timeout 20 https://api.github.com/repos/nvm-sh/nvm/releases/latest 2>/dev/null \
      | sed -nE 's/.*"tag_name"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' \
      | head -n 1 || true
  )"

  if [[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    printf '%s\n' "$tag"
  else
    printf '%s\n' "$NVM_FALLBACK_VERSION"
  fi
}

install_nvm_if_needed() {
  log "nvm を確認しています。"

  source_nvm

  if type nvm >/dev/null 2>&1; then
    log "nvm はインストール済みです: $(nvm --version)"
    return
  fi

  local nvm_version
  nvm_version="$(get_latest_nvm_tag)"

  log "nvm が見つからないため、インストールします: ${nvm_version}"
  curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/${nvm_version}/install.sh" | bash

  source_nvm

  if ! type nvm >/dev/null 2>&1; then
    die "nvm のインストール後に nvm コマンドを読み込めませんでした。ターミナルを開き直して再実行してください。"
  fi

  log "nvm のインストールが完了しました: $(nvm --version)"
}

install_node_if_needed() {
  log "Node.js を確認しています。"

  source_nvm

  if ! type nvm >/dev/null 2>&1; then
    die "nvm が利用できません。"
  fi

  local current_major=0

  if have node; then
    local current_version
    current_version="$(node -v)"
    current_major="$(version_major "$current_version")"
    log "現在のNode.js: ${current_version}"
  else
    log "Node.js はまだインストールされていません。"
  fi

  if (( current_major >= REQUIRED_NODE_MAJOR )); then
    log "Node.js ${REQUIRED_NODE_MAJOR} 以上を満たしています。"
  else
    log "Node.js LTS をインストールします。"
    nvm install --lts
    nvm use --lts

    current_major="$(version_major "$(node -v)")"

    if (( current_major < REQUIRED_NODE_MAJOR )); then
      warn "LTS版がNode.js ${REQUIRED_NODE_MAJOR} 未満のため、Node.js ${REQUIRED_NODE_MAJOR} を明示的にインストールします。"
      nvm install "$REQUIRED_NODE_MAJOR"
      nvm use "$REQUIRED_NODE_MAJOR"
      nvm alias default "$REQUIRED_NODE_MAJOR"
    else
      nvm alias default 'lts/*'
    fi
  fi

  log "Node.js: $(node -v)"
  log "npm: $(npm -v)"

  local final_major
  final_major="$(version_major "$(node -v)")"

  if (( final_major < REQUIRED_NODE_MAJOR )); then
    die "Node.js ${REQUIRED_NODE_MAJOR} 以上が必要ですが、現在は $(node -v) です。"
  fi
}

install_claude_if_needed() {
  log "Claude Code を確認しています。"

  source_nvm

  if have claude; then
    log "Claude Code はインストール済みです: $(claude --version 2>/dev/null || printf 'version unknown')"
    return
  fi

  if ! have npm; then
    die "npm が見つかりません。Node.js/npm のセットアップを確認してください。"
  fi

  log "Claude Code を npm でインストールします。sudo は使いません。"
  npm install -g @anthropic-ai/claude-code

  # nvm配下のnpm global binを現在シェルのPATHにも反映
  local npm_prefix
  npm_prefix="$(npm config get prefix 2>/dev/null || true)"
  if [[ -n "$npm_prefix" && -d "$npm_prefix/bin" ]]; then
    export PATH="$npm_prefix/bin:$PATH"
  fi

  if have claude; then
    log "Claude Code のインストールが完了しました: $(claude --version 2>/dev/null || printf 'version unknown')"
  else
    warn "Claude Code をインストールしましたが、claude コマンドがPATH上に見つかりません。ターミナルを開き直して確認してください。"
  fi
}

install_vscode_extensions_if_possible() {
  log "VSCode の code コマンドを確認しています。"

  if ! have code; then
    warn "code コマンドが見つかりません。VSCode本体はWindows側にインストールし、PATHへ追加してください。"
    warn "Windows側でVSCodeを入れた後、Ubuntuターミナルを開き直して code . を試してください。"
    return
  fi

  if ! code --version >/dev/null 2>&1; then
    warn "code コマンドはありますが、VSCode CLIとして正常に実行できませんでした。"
    return
  fi

  log "code コマンドを確認しました。VSCode WSL拡張を確認します。"

  local ext_wsl="ms-vscode-remote.remote-wsl"

  if code --list-extensions 2>/dev/null | tr -d '\r' | grep -iFxq "$ext_wsl"; then
    log "VSCode WSL拡張はインストール済みです: $ext_wsl"
  else
    log "VSCode WSL拡張をインストールします: $ext_wsl"
    code --install-extension "$ext_wsl" --force || warn "VSCode WSL拡張のインストールに失敗しました。VSCode画面から手動で入れてください。"
  fi

  if [[ "$INSTALL_VSCODE_JA" == "1" ]]; then
    local ext_ja="MS-CEINTL.vscode-language-pack-ja"

    if code --list-extensions 2>/dev/null | tr -d '\r' | grep -iFxq "$ext_ja"; then
      log "VSCode日本語化拡張はインストール済みです: $ext_ja"
    else
      log "VSCode日本語化拡張をインストールします: $ext_ja"
      code --install-extension "$ext_ja" --force || warn "VSCode日本語化拡張のインストールに失敗しました。"
    fi
  else
    log "日本語化拡張は任意のためスキップします。必要なら INSTALL_VSCODE_JA=1 を付けて再実行してください。"
  fi
}

prepare_workdir() {
  log "作業フォルダを作成しています: $WORKDIR"
  mkdir -p "$WORKDIR"
}

print_summary() {
  printf '\n============================================================\n'
  printf 'セットアップ確認結果\n'
  printf '============================================================\n'

  printf 'Ubuntu/WSL: '
  if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    printf '%s\n' "${PRETTY_NAME:-unknown}"
  else
    printf 'unknown\n'
  fi

  printf 'nvm: '
  source_nvm
  if type nvm >/dev/null 2>&1; then
    nvm --version
  else
    printf 'not found\n'
  fi

  printf 'Node.js: '
  if have node; then
    node -v
  else
    printf 'not found\n'
  fi

  printf 'npm: '
  if have npm; then
    npm -v
  else
    printf 'not found\n'
  fi

  printf 'Claude Code: '
  if have claude; then
    claude --version 2>/dev/null || printf 'installed, version unknown\n'
  else
    printf 'not found\n'
  fi

  printf 'VSCode code command: '
  if have code; then
    printf 'found\n'
  else
    printf 'not found\n'
  fi

  printf '\n次に実行するコマンド:\n'
  printf '  cd "%s"\n' "$WORKDIR"
  printf '  claude\n'

  printf '\nVSCodeで開く場合:\n'
  printf '  cd "%s"\n' "$WORKDIR"
  printf '  code .\n'

  printf '\n注意:\n'
  printf '  - Claude Codeの初回認証は対話式です。このスクリプトでは自動ログインしません。\n'
  printf '  - Linuxではコマンド名は大文字小文字を区別します。Claude ではなく claude を使ってください。\n'
  printf '  - --dangerously-skip-permissions は権限確認を省略する危険なオプションなので、自動実行していません。\n'
  printf '============================================================\n'
}

main() {
  check_wsl_ubuntu
  check_windows_build_if_possible
  check_sudo
  check_disk_space
  apt_setup
  check_internet
  install_nvm_if_needed
  install_node_if_needed
  install_claude_if_needed
  install_vscode_extensions_if_possible
  prepare_workdir
  print_summary
}

main "$@"
