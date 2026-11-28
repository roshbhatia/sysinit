#!/usr/bin/env zsh
# shellcheck disable=all

_seshy_debug() {
  [[ -n $SYSINIT_DEBUG ]] && echo "[SESHY] $*" >&2
}

_seshy_err() {
  echo "seshy: $*" >&2
}

_seshy_names() {
  if ! command -v sy > /dev/null 2>&1; then
    _seshy_err "sy not found on PATH"
    return 1
  fi
  sy list --names
}

_seshy_session_name() {
  local dir=$1 root
  root=@seshySessions@
  case "$dir/" in
    "$root"/*)
      dir=${dir#"$root"/}
      echo "${dir%%/*}"
      ;;
    *) echo "" ;;
  esac
}

_seshy_export_workspace() {
  local session root
  session=$(_seshy_session_name "$PWD")
  if [[ -z $session ]]; then
    unset SYSINIT_WORKSPACE
    return 0
  fi
  root=@seshySessions@
  export SYSINIT_WORKSPACE="$root/$session"
  _seshy_debug "workspace $SYSINIT_WORKSPACE"
}

autoload -Uz add-zsh-hook
add-zsh-hook chpwd _seshy_export_workspace
_seshy_export_workspace

if [[ -t 1 && -n $WEZTERM_PANE ]]; then
  ty pane publish 2> /dev/null || true
fi

function s() {
  if (($# == 0)); then
    _seshy_err "usage: s <session>"
    return 1
  fi

  local target
  if ! target=$(sy --greedy "$1" 2> /dev/null) || [[ -z $target ]]; then
    _seshy_err "no session matches \"$1\""
    return 1
  fi

  _seshy_debug "resolved \"$1\" -> $target"
  cd "$target" || return
}

function sl() {
  _seshy_names
}

function si() {
  local session
  session=$(_seshy_names | fzf --height 40% --reverse --prompt "session> ") || return
  if [[ -z $session ]]; then
    _seshy_debug "no session selected"
    return 0
  fi
  s "$session"
}

function wezcopy() {
  local data
  if [[ -t 0 ]]; then
    data="$*"
  else
    data="$(cat)"
  fi
  printf "\033]1337;SetUserVar=%s=%s\007" wez_copy "$(printf '%s' "$data" | base64 | tr -d '\n')"
}

function weznot() {
  [[ -t 2 ]] || return 0
  printf "\033]1337;SetUserVar=%s=%s\007" wez_not "$(printf '%s' "$1" | base64 | tr -d '\n')" >&2
}

function wezmon() {
  local cmd="$*"
  if (($# == 0)); then
    _seshy_err "usage: wezmon <command> [args...]"
    return 2
  fi
  "$@"
  local rc=$?
  if ((rc == 0)); then
    weznot "'$cmd' completed successfully"
  else
    weznot "'$cmd' failed (exit $rc)"
  fi
  return $rc
}
