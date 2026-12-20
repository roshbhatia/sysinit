if [ -n "${REX_BLOCK:-}" ]; then
  export AGENT_NOTIFY_PROFILE=prompt
fi
exec "$NOTIFY_EXE" "$@"
