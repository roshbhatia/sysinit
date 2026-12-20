{
  pkgs,
  lib,
  notificationSettings ? { },
  iconOverrides ? { },
  notificationAppPath ? null,
}:
let
  registry = import ../harnesses/registry.nix;

  svgs =
    (builtins.mapAttrs (name: _h: ./icons/${name}.svg) (lib.filterAttrs (_name: h: h.ownIcon) registry))
    // {
      agent = ./icons/agent.svg;
    }
    // iconOverrides;

  paths = builtins.readFile (pkgs.agent-signals-source + "/runtime/paths.sh");

  joinFragments = lib.concatStringsSep "\n";

  iconCommands = lib.concatStringsSep "\n" (
    lib.mapAttrsToList (
      name: src:
      "rsvg-convert --width 256 --height 256 --keep-aspect-ratio --background-color '#FFFFFF' ${lib.escapeShellArg "${src}"} --output \"$out\"/${lib.escapeShellArg "${name}.png"}"
    ) svgs
  );

  iconSources = pkgs.writeText "agent-notify-icon-sources.json" (builtins.toJSON svgs);
  icons =
    pkgs.runCommand "agent-notify-icons"
      {
        nativeBuildInputs = [
          pkgs.librsvg
          pkgs.nushell
          pkgs.libxml2
        ];
      }
      ''
        nu --no-config-file ${./check-icons.nu} ${iconSources}
        mkdir -p "$out"
        ${iconCommands}
        nu --no-config-file ${./check-icons.nu} ${iconSources} "$out"
      '';

  appPackage =
    if pkgs.stdenv.hostPlatform.isDarwin then
      import ./macos-notifier.nix {
        inherit lib pkgs;
        icon = svgs.agent;
      }
    else
      null;

  notifier =
    if pkgs.stdenv.hostPlatform.isDarwin then
      pkgs.writeShellApplication {
        name = "alerter";
        text = ''
          NOTIFICATION_EXE=${lib.escapeShellArg "${notificationAppPath}/Contents/MacOS/terminal-notifier"}
          ${builtins.readFile ./macos-notifier.sh}
        '';
      }
    else
      null;

  script = pkgs.mkAgentNotifier {
    inherit notifier;
    # agent-signals still names WezTerm as a notifier input; an empty stand-in
    # keeps the nixpkgs build out of the closure.
    pkgs = pkgs // {
      wezterm = pkgs.emptyDirectory;
    };
    settings = lib.recursiveUpdate {
      defaultIcon = "${icons}/agent.png";
      agents = lib.mapAttrs (name: h: {
        inherit (h) label;
        icon = "${icons}/${if builtins.hasAttr name svgs then name else "agent"}.png";
      }) registry;
    } notificationSettings;
  };

  promptScript = pkgs.sysinit.writeShellApplication {
    name = "agent-prompt";
    runtimeInputs = [ script ];
    text = ''
      NOTIFY_EXE=${lib.getExe script}
      ${builtins.readFile ./agent-prompt.sh}
    '';
  };

  reviewScript = pkgs.sysinit.writeShellApplication {
    name = "agent-review";
    runtimeInputs = [
      pkgs.git
      pkgs.jq
      pkgs.coreutils
      pkgs.gnugrep
    ];
    text = joinFragments [
      paths
      (builtins.readFile ./agent-review.sh)
    ];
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

  # A notification click raises Rex and focuses the pane when one was recorded.
  focusScript = pkgs.sysinit.writeShellApplication {
    name = "agent-focus";
    runtimeInputs = [ pkgs.rex ];
    bashOptions = [ ];
    text = ''
      [ -z "''${1:-}" ] || rex --autostart=false block focus "$1" > /dev/null 2>&1 || true
      ${lib.optionalString pkgs.stdenv.hostPlatform.isDarwin "/usr/bin/open -a Rex 2> /dev/null || true"}
    '';
  };
in
{
  inherit
    icons
    script
    promptScript
    focusScript
    reviewScript
    agentRefine
    appPackage
    ;

  inherit (script) configFile schema;
  assetManifest = pkgs.writeText "agent-notify-assets.json" (
    builtins.toJSON {
      version = "agent-notify-assets/v1";
      size = 256;
      background = "#FFFFFF";
      icons = lib.mapAttrs (name: source: {
        inherit source;
        rendered = "${icons}/${name}.png";
      }) svgs;
    }
  );

  iconFiles = lib.listToAttrs (
    map (
      name:
      lib.nameValuePair "agent-notify/icons/${name}.png" {
        source = "${icons}/${name}.png";
      }
    ) (builtins.attrNames svgs)
  );
}
