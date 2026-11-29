{ pkgs }:
let
  catalog = import ./ere-agent-skills.nix { inherit pkgs; };
  root = pkgs.buildEnv {
    name = "ere-agent-root";
    pathsToLink = [
      "/bin"
      "/etc"
    ];
    paths = with pkgs; [
      bashInteractive
      bubblewrap
      cacert
      codex
      coreutils
      curl
      dockerTools.fakeNss
      findutils
      git
      gnugrep
      jq
      nushell
      opencode
      procps
      ripgrep
      websocat
    ];
  };
  extraCommands = ''
    mkdir -p root/.agents root/.claude tmp var/lib workspace
    chmod 1777 tmp
    cp -a "${catalog}" root/.agents/skills
    ln -s ../.agents/skills root/.claude/skills
    ln -s /workspace/.ere/codex/home root/.codex
  '';
in
pkgs.dockerTools.buildLayeredImage {
  name = "sysinit-ere-agents";
  tag = "${pkgs.codex.version}-${pkgs.opencode.version}-${
    builtins.substring 0 12 (builtins.hashString "sha256" "${root}:${extraCommands}")
  }";
  contents = [ root ];
  inherit extraCommands;
  config = {
    WorkingDir = "/workspace";
    Env = [
      "HOME=/root"
      "PATH=/bin"
      "SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
    ];
  };
}
