#!/usr/bin/env zsh
# shellcheck disable=all

# An unresponsive Rex server must not block every prompt, so pane capture is bounded.
_ask_capture() {
  local snapshot

  [[ ${ASK_CAPTURE:-1} == 1 ]] || return 0
  [[ -n $REX_BLOCK ]] || return 0
  export ASK_CAPTURE_ID="$REX_BLOCK"
  command -v ask > /dev/null 2>&1 || return 0
  command -v rex > /dev/null 2>&1 || return 0
  snapshot=$(@timeout@ 0.25 rex --autostart=false capture --block "$REX_BLOCK" 2> /dev/null) || return 0
  print -rn -- "$snapshot" | @timeout@ --kill-after=0.1 0.25 ask --capture 2> /dev/null || return 0
}

autoload -Uz add-zsh-hook
add-zsh-hook preexec _ask_capture
