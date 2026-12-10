{ lib, pkgs, ... }:
{
  home.packages = [
    pkgs.terminal-ui
    pkgs.terminal-ui-present
  ];
  sysinit.llm.mcp.additionalServers.terminal-ui = {
    command = lib.getExe pkgs.terminal-ui;
    args = [ "mcp" ];
    description = "Inspect or filter the newest generated terminal view running on this host";
  };
  sysinit.llm.instructions.skillRoutes = [
    {
      intent = "Render a skill's results as an interactive terminal view or ask for a selection in WezTerm";
      skills = [ "generative-tui" ];
    }
  ];
}
