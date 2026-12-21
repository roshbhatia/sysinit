{
  pkgs,
  lib,
}:
let
  paths = builtins.readFile (pkgs.agent-signals-source + "/runtime/paths.sh");

  joinFragments = lib.concatStringsSep "\n";

  reviewScript = pkgs.sysinit.writeShellApplication {
    name = "agent-review";
    runtimeInputs = [
      pkgs.git
      pkgs.jq
      pkgs.coreutils
      pkgs.gnugrep
    ];
    text = builtins.readFile ./agent-review.sh;
  };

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
  inherit
    reviewScript
    agentRefine
    ;
}
