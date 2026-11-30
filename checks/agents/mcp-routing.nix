{ pkgs }:
let
  inherit (pkgs) lib;
  routeServer = import ../../modules/home/programs/llm/lib/mcp-routing.nix { inherit lib pkgs; };
  catalog = import ../../modules/home/programs/llm/lib/mcp-catalog.nix {
    inherit lib routeServer;
    additionalServers = {
      disabled = {
        command = "must-not-start";
        enabled = false;
      };
      workspace = {
        command = "fixture";
        args = [ "argument with spaces" ];
        env.SYSINIT_TEST_SESSION = "fixture-session";
      };
      remote = {
        type = "http";
        url = "https://example.com/mcp";
        headers."X-MCP-Fixture" = "fixture";
        timeout = 10;
      };
      gateway = {
        type = "http";
        url = "http://127.0.0.1:18080/mcp";
        gateway = true;
      };
      legacy = {
        type = "sse";
        url = "https://example.com/sse";
      };
      remoteWithEnv = {
        type = "http";
        url = "https://example.com/mcp";
        env.MCP_FIXTURE = "fixture";
      };
    };
  };
  mcp = import ../../modules/home/programs/llm/lib/mcp.nix { inherit lib; };
  renderers = [
    mcp.formatForClaude
    mcp.formatForAmp
    mcp.formatForCursor
    mcp.formatForAntigravity
    mcp.formatForGoose
    mcp.formatForCopilot
    (mcp.formatForOpencode [ ])
  ];
  normalize = servers: servers.servers or servers;
  rendered = map (render: normalize (render catalog.servers)) renderers;
  names = [
    "gateway"
    "legacy"
    "remote"
    "remoteWithEnv"
    "workspace"
  ];
  endpoint = server: server.url or server.serverUrl or server.uri;
  executable = server: server.command or server.cmd;
  invalidGateway = builtins.tryEval (
    routeServer "gateway" {
      type = "http";
      url = "http://localhost.example.com/mcp";
      gateway = true;
    }
  );
in
assert builtins.all (servers: builtins.attrNames servers == names) rendered;
assert builtins.all (servers: endpoint servers.gateway == "http://127.0.0.1:18080/mcp") rendered;
assert builtins.all (servers: endpoint servers.remote == "https://example.com/mcp") rendered;
assert builtins.all (servers: servers.remote.headers."X-MCP-Fixture" == "fixture") rendered;
assert builtins.all (
  servers: builtins.head (lib.toList (executable servers.workspace)) == "fixture"
) rendered;
assert lib.hasSuffix "sysinit-mcp-gateway" catalog.servers.legacy.command;
assert lib.hasSuffix "sysinit-mcp-gateway" catalog.servers.remoteWithEnv.command;
assert catalog.servers.remoteWithEnv.env.MCP_FIXTURE == "fixture";
assert !invalidGateway.success;
assert (mcp.formatForOpencode [ ] catalog.servers).servers.remote.timeout == 10;
assert catalog.servers.workspace.args == [ "argument with spaces" ];
assert catalog.servers.workspace.env.SYSINIT_TEST_SESSION == "fixture-session";
pkgs.runCommand "mcp-client-routing" { } "touch $out"
