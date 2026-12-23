#!/usr/bin/env bash
set -euo pipefail

INTERVAL="${INTERVAL:-60}"

pids=()

cleanup() {
  if ((${#pids[@]})); then
    kill "${pids[@]}" 2> /dev/null || true
    wait "${pids[@]}" 2> /dev/null || true
  fi
  pids=()
}
trap 'cleanup; exit 0' TERM INT
trap cleanup EXIT

names() {
  kubectl get httproutes.gateway.networking.k8s.io -A \
    -o jsonpath='{range .items[*].spec.hostnames[*]}{@}{"\n"}{end}' \
    2> /dev/null |
    sed -n -e '/^\*\./d' -e "s/\.${DOMAIN_PATTERN}$/.local/" -e '/\.local$/p' |
    sort -u
}

current="__init__"
while true; do
  if next="$(names)" && [ "$next" != "$current" ]; then
    cleanup
    count=0
    while read -r n; do
      [ -n "$n" ] || continue
      avahi-publish -a -R "$n" "$GATEWAY" &
      pids+=("$!")
      count=$((count + 1))
    done <<< "$next"
    current="$next"
    logger -t mdns-aliases "publishing $count alias(es) -> $GATEWAY"
  fi
  sleep "$INTERVAL"
done
