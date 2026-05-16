#!/bin/sh
#
# GitHub raw install:
#   curl -fsSL https://raw.githubusercontent.com/Ba-koD/zj/main/install.sh | sh
#
# Options:
#   ZELLIJ_LAUNCHER_BIN_DIR="$HOME/.local/bin"      Install zellij/fzf here.
#   ZELLIJ_LAUNCHER_INSTALL_DEPS=0                 Skip dependency download.
#   ZELLIJ_LAUNCHER_INSTALL_FZF=0                  Skip fzf download.
#
set -eu

: "${HOME:?HOME is not set}"

LAUNCHER_DIR="$HOME/.config/zellij-launcher"
LAUNCHER_FILE="$LAUNCHER_DIR/launcher.sh"
ZSHRC="$HOME/.zshrc"
BASHRC="$HOME/.bashrc"
START_MARKER="# >>> zellij session launcher >>>"
END_MARKER="# <<< zellij session launcher <<<"
STAMP=$(date '+%Y%m%d_%H%M%S')
BIN_DIR="${ZELLIJ_LAUNCHER_BIN_DIR:-$HOME/.local/bin}"
INSTALL_DEPS="${ZELLIJ_LAUNCHER_INSTALL_DEPS:-1}"
INSTALL_FZF="${ZELLIJ_LAUNCHER_INSTALL_FZF:-1}"

case ":${PATH:-}:" in
  *":$BIN_DIR:"*) ;;
  *) PATH="$BIN_DIR:${PATH:-}"; export PATH ;;
esac

log() {
  printf '%s\n' "$*"
}

mktemp_for() {
  _base=$1
  mktemp "${_base}.XXXXXX" 2>/dev/null || mktemp -t zellij-launcher 2>/dev/null
}

mktemp_dir() {
  mktemp -d "${TMPDIR:-/tmp}/zellij-launcher.XXXXXX" 2>/dev/null || mktemp -d -t zellij-launcher 2>/dev/null
}

have_cmd() {
  command -v "$1" >/dev/null 2>&1
}

have_bin() {
  have_cmd "$1" || [ -x "$BIN_DIR/$1" ]
}

download_file() {
  _url=$1
  _dest=$2
  curl -fL --retry 3 --connect-timeout 20 -o "$_dest" "$_url"
}

latest_github_tag() {
  _repo=$1
  _tag=$(curl -fsSL "https://api.github.com/repos/${_repo}/releases/latest" 2>/dev/null | awk -F'"' '/"tag_name"[[:space:]]*:/ { print $4; exit }')
  if [ -z "$_tag" ]; then
    _latest_url=$(curl -fsSIL -o /dev/null -w '%{url_effective}' "https://github.com/${_repo}/releases/latest" 2>/dev/null) || return 1
    _tag=${_latest_url##*/}
  fi
  [ -n "$_tag" ] || return 1
  printf '%s\n' "$_tag"
}

zellij_target() {
  _os=$(uname -s 2>/dev/null || printf unknown)
  _arch=$(uname -m 2>/dev/null || printf unknown)
  case "$_os:$_arch" in
    Darwin:arm64|Darwin:aarch64) printf '%s\n' "aarch64-apple-darwin" ;;
    Darwin:x86_64|Darwin:amd64) printf '%s\n' "x86_64-apple-darwin" ;;
    Linux:aarch64|Linux:arm64) printf '%s\n' "aarch64-unknown-linux-musl" ;;
    Linux:x86_64|Linux:amd64) printf '%s\n' "x86_64-unknown-linux-musl" ;;
    *) return 1 ;;
  esac
}

fzf_target() {
  _os=$(uname -s 2>/dev/null || printf unknown)
  _arch=$(uname -m 2>/dev/null || printf unknown)
  case "$_os:$_arch" in
    Darwin:arm64|Darwin:aarch64) printf '%s\n' "darwin_arm64" ;;
    Darwin:x86_64|Darwin:amd64) printf '%s\n' "darwin_amd64" ;;
    Linux:aarch64|Linux:arm64) printf '%s\n' "linux_arm64" ;;
    Linux:x86_64|Linux:amd64) printf '%s\n' "linux_amd64" ;;
    Linux:armv5*) printf '%s\n' "linux_armv5" ;;
    Linux:armv6*) printf '%s\n' "linux_armv6" ;;
    Linux:armv7*) printf '%s\n' "linux_armv7" ;;
    Linux:ppc64le) printf '%s\n' "linux_ppc64le" ;;
    Linux:riscv64) printf '%s\n' "linux_riscv64" ;;
    Linux:s390x) printf '%s\n' "linux_s390x" ;;
    *) return 1 ;;
  esac
}

fetch_checksum() {
  _checksum_url=$1
  _checksum_asset=$2
  _checksum_tmp=$(mktemp_for "${TMPDIR:-/tmp}/zellij-launcher-sha") || return 1
  if ! download_file "$_checksum_url" "$_checksum_tmp" >/dev/null 2>&1; then
    rm -f "$_checksum_tmp"
    return 1
  fi

  if [ -n "$_checksum_asset" ]; then
    _checksum_value=$(awk -v asset="$_checksum_asset" '$2 == asset { print $1; exit }' "$_checksum_tmp")
  else
    _checksum_value=$(awk 'NF { print $1; exit }' "$_checksum_tmp")
  fi
  rm -f "$_checksum_tmp"
  [ -n "$_checksum_value" ] || return 1
  printf '%s\n' "$_checksum_value"
}

verify_sha256() {
  _expected=$1
  _file=$2
  [ -n "$_expected" ] || return 0

  if have_cmd sha256sum; then
    printf '%s  %s\n' "$_expected" "$_file" | sha256sum -c - >/dev/null 2>&1
    return $?
  fi

  if have_cmd shasum; then
    printf '%s  %s\n' "$_expected" "$_file" | shasum -a 256 -c - >/dev/null 2>&1
    return $?
  fi

  log "Checksum verification skipped; sha256sum/shasum not found."
  return 0
}

install_tar_binary() {
  _bin_name=$1
  _asset_url=$2
  _checksum_url=$3
  _checksum_asset=$4
  _work_dir=$(mktemp_dir) || return 1
  _archive="$_work_dir/archive.tar.gz"
  _extract_dir="$_work_dir/extract"
  mkdir -p "$_extract_dir"

  if ! download_file "$_asset_url" "$_archive" >/dev/null 2>&1; then
    rm -rf "$_work_dir"
    return 1
  fi

  _expected_sha=""
  if [ -n "$_checksum_url" ]; then
    _expected_sha=$(fetch_checksum "$_checksum_url" "$_checksum_asset" 2>/dev/null || printf '')
  fi

  if [ -n "$_expected_sha" ] && [ -n "$_checksum_asset" ] && ! verify_sha256 "$_expected_sha" "$_archive"; then
    rm -rf "$_work_dir"
    return 1
  fi

  if ! tar -xzf "$_archive" -C "$_extract_dir" >/dev/null 2>&1; then
    rm -rf "$_work_dir"
    return 1
  fi

  _candidate=$(find "$_extract_dir" -type f -name "$_bin_name" | awk 'NR == 1 { print; exit }')
  if [ -z "$_candidate" ]; then
    rm -rf "$_work_dir"
    return 1
  fi

  if [ -n "$_expected_sha" ] && [ -z "$_checksum_asset" ] && ! verify_sha256 "$_expected_sha" "$_candidate"; then
    rm -rf "$_work_dir"
    return 1
  fi

  mkdir -p "$BIN_DIR"
  if ! cp "$_candidate" "$BIN_DIR/$_bin_name"; then
    rm -rf "$_work_dir"
    return 1
  fi
  chmod 0755 "$BIN_DIR/$_bin_name"
  rm -rf "$_work_dir"
  return 0
}

install_zellij_dependency() {
  if have_bin zellij; then
    log "Dependency present: zellij"
    return 0
  fi

  _target=$(zellij_target) || {
    log "Dependency skipped: zellij binary is not available for this OS/architecture."
    return 1
  }
  _asset="zellij-${_target}.tar.gz"
  _asset_url="https://github.com/zellij-org/zellij/releases/latest/download/${_asset}"
  _checksum_url="https://github.com/zellij-org/zellij/releases/latest/download/zellij-${_target}.sha256sum"

  log "Installing zellij to $BIN_DIR"
  install_tar_binary zellij "$_asset_url" "$_checksum_url" ""
}

install_fzf_dependency() {
  if have_bin fzf; then
    log "Dependency present: fzf"
    return 0
  fi

  _target=$(fzf_target) || {
    log "Dependency skipped: fzf binary is not available for this OS/architecture."
    return 1
  }
  _tag=$(latest_github_tag junegunn/fzf) || {
    log "Dependency skipped: could not resolve latest fzf release."
    return 1
  }
  _version=${_tag#v}
  _asset="fzf-${_version}-${_target}.tar.gz"
  _asset_url="https://github.com/junegunn/fzf/releases/download/${_tag}/${_asset}"
  _checksum_url="https://github.com/junegunn/fzf/releases/download/${_tag}/fzf_${_version}_checksums.txt"

  log "Installing fzf to $BIN_DIR"
  install_tar_binary fzf "$_asset_url" "$_checksum_url" "$_asset"
}

install_dependencies() {
  case "$INSTALL_DEPS" in
    0|false|FALSE|no|NO)
      log "Dependency install skipped by ZELLIJ_LAUNCHER_INSTALL_DEPS=$INSTALL_DEPS"
      return 0
      ;;
  esac

  if ! have_cmd curl; then
    log "Dependency install skipped: curl is required."
    return 0
  fi
  if ! have_cmd tar; then
    log "Dependency install skipped: tar is required."
    return 0
  fi

  mkdir -p "$BIN_DIR"

  if ! install_zellij_dependency; then
    log "Warning: zellij was not installed automatically; launcher will stay quiet until zellij is available."
  fi

  case "$INSTALL_FZF" in
    0|false|FALSE|no|NO)
      log "Dependency install skipped: fzf disabled by ZELLIJ_LAUNCHER_INSTALL_FZF=$INSTALL_FZF"
      ;;
    *)
      if ! install_fzf_dependency; then
        log "Warning: fzf was not installed automatically; numbered menu fallback will be used."
      fi
      ;;
  esac
}

backup_if_exists() {
  _path=$1
  if [ -e "$_path" ]; then
    _backup="${_path}.backup.${STAMP}"
    cp -p "$_path" "$_backup"
    printf '%s\n' "$_backup"
  else
    printf '%s\n' ""
  fi
}

write_launcher() {
  mkdir -p "$LAUNCHER_DIR"
  LAUNCHER_BACKUP=$(backup_if_exists "$LAUNCHER_FILE")
  _tmp=$(mktemp_for "$LAUNCHER_FILE")

  cat > "$_tmp" <<'LAUNCHER_EOF'
# shellcheck shell=sh

_zellij_launcher_bin_dir="${ZELLIJ_LAUNCHER_BIN_DIR:-$HOME/.local/bin}"
if [ -d "$_zellij_launcher_bin_dir" ]; then
  case ":${PATH:-}:" in
    *":$_zellij_launcher_bin_dir:"*) ;;
    *) PATH="$_zellij_launcher_bin_dir:${PATH:-}"; export PATH ;;
  esac
fi

_zellij_launcher_strip_ansi() {
  awk '
    BEGIN { esc = sprintf("%c", 27) }
    {
      gsub(esc "\\[[0-9;?]*[ -/]*[@-~]", "")
      print
    }
  '
}

_zellij_launcher_mktemp() {
  mktemp "${TMPDIR:-/tmp}/zellij-launcher.XXXXXX" 2>/dev/null || mktemp -t zellij-launcher 2>/dev/null
}

_zellij_launcher_in_zellij() {
  [ -n "${ZELLIJ:-}" ] || [ -n "${ZELLIJ_SESSION_NAME:-}" ]
}

_zellij_launcher_interactive_tty() {
  case $- in
    *i*) ;;
    *) return 1 ;;
  esac
  [ -t 0 ] && [ -t 1 ] && [ -z "${CI:-}" ] && [ -z "${SSH_ORIGINAL_COMMAND:-}" ]
}

_zellij_launcher_sessions() {
  command -v zellij >/dev/null 2>&1 || return 0

  _zlj_tmp=$(_zellij_launcher_mktemp) || return 1
  if zellij list-sessions --short --no-formatting >"$_zlj_tmp" 2>/dev/null; then
    :
  elif zellij list-sessions --no-formatting >"$_zlj_tmp" 2>/dev/null; then
    :
  elif zellij list-sessions >"$_zlj_tmp" 2>/dev/null; then
    :
  else
    rm -f "$_zlj_tmp"
    return 0
  fi

  _zellij_launcher_strip_ansi <"$_zlj_tmp" | awk '
    NF {
      sub(/\r$/, "")
      sub(/[[:space:]]+\(current\)$/, "")
      if ($0 !~ /^[[:space:]]*$/ && $0 !~ /^[Nn]o active sessions/) {
        print
      }
    }
  '
  rm -f "$_zlj_tmp"
}

_zellij_launcher_prompt_name() {
  printf 'New Zellij session name (empty/q to stay in shell): ' >&2
  IFS= read -r _zlj_name || return 1
  _zlj_trimmed=$(printf '%s' "$_zlj_name" | awk '{$1=$1; print}')
  case $_zlj_trimmed in
    ""|q|Q) return 1 ;;
  esac
  printf '%s\n' "$_zlj_name"
}

_zellij_launcher_attach_or_create() {
  _zlj_session=$1
  command -v zellij >/dev/null 2>&1 || return 0

  if zellij attach --create -- "$_zlj_session" 2>/dev/null; then
    return 0
  fi
  if zellij attach -- "$_zlj_session" 2>/dev/null; then
    return 0
  fi
  zellij --session "$_zlj_session"
}

_zellij_launcher_new_session() {
  _zlj_session=$(_zellij_launcher_prompt_name) || return 0
  _zellij_launcher_attach_or_create "$_zlj_session"
}

_zellij_launcher_fzf_menu() {
  _zlj_sessions=$1
  _zlj_choice=$(
    {
      printf '%s\n' "$_zlj_sessions"
      printf '%s\n' '[new session]' '[quit]'
    } | fzf --prompt='Zellij session> ' --height=40% --reverse
  ) || return 0

  case $_zlj_choice in
    ""|"[quit]") return 0 ;;
    "[new session]") _zellij_launcher_new_session ;;
    *) _zellij_launcher_attach_or_create "$_zlj_choice" ;;
  esac
}

_zellij_launcher_number_menu() {
  _zlj_sessions=$1
  _zlj_tmp=$(_zellij_launcher_mktemp) || return 1
  printf '%s\n' "$_zlj_sessions" >"$_zlj_tmp"
  _zlj_count=$(awk 'END { print NR + 0 }' "$_zlj_tmp")

  awk '{ printf "%d. %s\n", NR, $0 }' "$_zlj_tmp"
  printf 'n. 새 세션 생성\n'
  printf 'q. 일반 쉘 유지\n'
  printf 'Select Zellij session: '
  IFS= read -r _zlj_choice || {
    rm -f "$_zlj_tmp"
    return 0
  }

  case $_zlj_choice in
    ""|q|Q)
      rm -f "$_zlj_tmp"
      return 0
      ;;
    n|N)
      rm -f "$_zlj_tmp"
      _zellij_launcher_new_session
      return $?
      ;;
    *[!0-9]*)
      rm -f "$_zlj_tmp"
      return 0
      ;;
  esac

  if [ "$_zlj_choice" -ge 1 ] 2>/dev/null && [ "$_zlj_choice" -le "$_zlj_count" ] 2>/dev/null; then
    _zlj_session=$(awk -v n="$_zlj_choice" 'NR == n { print; exit }' "$_zlj_tmp")
    rm -f "$_zlj_tmp"
    [ -n "$_zlj_session" ] && _zellij_launcher_attach_or_create "$_zlj_session"
    return $?
  fi

  rm -f "$_zlj_tmp"
  return 0
}

zellij_launcher() {
  command -v zellij >/dev/null 2>&1 || return 0
  _zellij_launcher_interactive_tty || return 0
  _zellij_launcher_in_zellij && return 0
  case ${TERM:-} in
    ""|dumb) return 0 ;;
  esac

  _zlj_sessions=$(_zellij_launcher_sessions)
  if [ -z "$_zlj_sessions" ]; then
    _zellij_launcher_new_session
    return $?
  fi

  if command -v fzf >/dev/null 2>&1; then
    _zellij_launcher_fzf_menu "$_zlj_sessions"
  else
    _zellij_launcher_number_menu "$_zlj_sessions"
  fi
}

zj() {
  zellij_launcher
}

zjl() {
  command -v zellij >/dev/null 2>&1 || return 0
  zellij list-sessions "$@"
}

zjn() {
  command -v zellij >/dev/null 2>&1 || return 0
  if [ "$#" -eq 0 ]; then
    _zlj_session=$(_zellij_launcher_prompt_name) || return 0
  else
    _zlj_session=$*
  fi
  _zellij_launcher_attach_or_create "$_zlj_session"
}

codexz() {
  if _zellij_launcher_in_zellij; then
    command codex "$@"
    return $?
  fi

  if ! command -v zellij >/dev/null 2>&1; then
    command codex "$@"
    return $?
  fi

  printf 'Choose or create a Zellij session, then run codex inside it'
  if [ "$#" -gt 0 ]; then
    printf ' with your desired arguments'
  fi
  printf '.\n'
  zellij_launcher
}
LAUNCHER_EOF

  chmod 0644 "$_tmp"
  mv "$_tmp" "$LAUNCHER_FILE"
}

write_rc_block() {
  cat <<'RC_BLOCK_EOF'
# >>> zellij session launcher >>>
case $- in
  *i*)
    if [ -f "$HOME/.config/zellij-launcher/launcher.sh" ]; then
      . "$HOME/.config/zellij-launcher/launcher.sh"
      if [ -z "${NO_ZELLIJ:-}" ] && [ -z "${ZELLIJ:-}" ] && [ -z "${ZELLIJ_SESSION_NAME:-}" ]; then
        zellij_launcher
      fi
    fi
    ;;
esac
# <<< zellij session launcher <<<
RC_BLOCK_EOF
}

update_rc_file() {
  _rc=$1
  _backup=$(backup_if_exists "$_rc")
  _tmp=$(mktemp_for "$_rc")

  if [ -e "$_rc" ]; then
    cp -p "$_rc" "$_tmp"
    _src=$_rc
  else
    : >"$_tmp"
    _src=/dev/null
  fi

  awk -v start="$START_MARKER" -v end="$END_MARKER" '
    $0 == start { skip = 1; next }
    $0 == end { skip = 0; next }
    skip != 1 { print }
  ' "$_src" >"$_tmp"

  if [ -s "$_tmp" ]; then
    printf '\n' >>"$_tmp"
  fi
  write_rc_block >>"$_tmp"
  mv "$_tmp" "$_rc"
  printf '%s\n' "$_backup"
}

run_checks() {
  sh -n "$LAUNCHER_FILE"

  if command -v bash >/dev/null 2>&1; then
    bash -n "$LAUNCHER_FILE"
    NO_ZELLIJ=1 bash -ic 'true' >/dev/null 2>&1
  fi

  if command -v zsh >/dev/null 2>&1; then
    zsh -n "$LAUNCHER_FILE"
    NO_ZELLIJ=1 zsh -ic 'true' >/dev/null 2>&1
  fi
}

install_dependencies
write_launcher
ZSHRC_BACKUP=$(update_rc_file "$ZSHRC")
BASHRC_BACKUP=$(update_rc_file "$BASHRC")
run_checks

log "Zellij launcher installed."
log "Launcher: $LAUNCHER_FILE"
log "Updated: $ZSHRC"
log "Updated: $BASHRC"
if [ -n "${LAUNCHER_BACKUP:-}" ]; then
  log "Launcher backup: $LAUNCHER_BACKUP"
fi
if [ -n "$ZSHRC_BACKUP" ]; then
  log "zsh backup: $ZSHRC_BACKUP"
else
  log "zsh backup: none; file did not exist before install"
fi
if [ -n "$BASHRC_BACKUP" ]; then
  log "bash backup: $BASHRC_BACKUP"
else
  log "bash backup: none; file did not exist before install"
fi
if command -v zellij >/dev/null 2>&1; then
  log "zellij: $(command -v zellij)"
else
  log "zellij: not found"
fi
if command -v fzf >/dev/null 2>&1; then
  log "fzf: $(command -v fzf)"
else
  log "fzf: not found; numbered menu fallback is active"
fi
log "Syntax checks: sh -n, bash -n, zsh -n, NO_ZELLIJ=1 bash -ic true, NO_ZELLIJ=1 zsh -ic true"
