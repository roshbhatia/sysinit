{ lib, pkgs }:
let
  bridge = pkgs.sysinit.writeShellScript "sysinit-mcp-gateway" ''
    set -euo pipefail
    exec ${pkgs.sysinit-gotools}/bin/mcp-gateway \
      --gateway ${lib.getExe pkgs.agentgateway} \
      --proxy ${lib.getExe pkgs.mcp-remote-go} "$@"
  '';
in
name: server:
let
  transport = server.type or "local";
  managed = server.gateway or false;
  definition = pkgs.sysinit.writeJSON "mcp-${name}.json" (server // { inherit name; });
  common = {
    enabled = server.enabled or true;
    description = server.description or "";
  };
  env = server.env or { };
in
assert lib.assertMsg (
  !managed
  || (
    transport == "http"
    && (server.url or null) != null
    && builtins.match "http://(127[.]0[.]0[.]1|localhost|[[]::1[]])(:[0-9]+)?(/.*)?" server.url != null
  )
) "Managed MCP server ${name} must use a loopback HTTP URL.";
common
// (
  if transport == "local" then
    {
      inherit (server) command;
      args = server.args or [ ];
      inherit env;
    }
  else if transport == "http" && env == { } then
    {
      type = "http";
      inherit (server) url;
      headers = server.headers or { };
    }
    // lib.optionalAttrs ((server.timeout or null) != null) { inherit (server) timeout; }
  else
    {
      command = toString bridge;
      args = [ (toString definition) ];
      inherit env;
    }
)
