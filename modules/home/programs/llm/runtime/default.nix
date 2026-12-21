{
  pkgs,
  lib,
}:
let
  paths = builtins.readFile (pkgs.agent-signals-source + "/runtime/paths.sh");

  joinFragments = lib.concatStringsSep "\n";

  agentRefine = pkgs.sysinit.writeShellApplication {
    name = "agent-refine";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.jq
      pkgs.findutils
      pkgs.gnugrep
    ];
    text = joinFragments [
      paths
      (builtins.readFile ./agent-refine.sh)
    ];
  };
in
{
  inherit agentRefine;
}
