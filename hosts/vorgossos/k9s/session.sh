#!/usr/bin/env bash
set -euo pipefail

export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/config}"
cd "$HOME" || exit 1

want_shell=0
trap 'want_shell=1' INT

while true; do
  k9s || true

  want_shell=0
  printf '\n[k9s-session] exited. restarting in 3s; Ctrl-C for a shell.\n'
  sleep 3 || true
  if [ "$want_shell" = 1 ]; then
    trap - INT
    printf '[k9s-session] run k9s-session to come back.\n'
    exec "${SHELL:-/bin/bash}" -l
  fi
done
