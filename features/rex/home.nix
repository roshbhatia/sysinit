{
  config,
  inputs,
  lib,
  osConfig ? null,
  pkgs,
  values ? { },
  ...
}:

let
  themeLib = import ../theme/colors.nix { inherit lib; };
  palette = import ../theme/terminal-palette.nix (themeLib.colorsOf config);
  themeConfig = config.sysinit.theme;
  harnesses = import ../../modules/home/programs/llm/harnesses/registry.nix;
  rexValues = values.rex or { };
  hostName = rexValues.name or (if osConfig == null then "" else osConfig.networking.hostName or "");

  # Rex imports Ghostty theme files; the palette stays owned by the theme module.
  ghosttyTheme = pkgs.writeText "sysinit-rex-theme" (
    lib.concatLines (
      lib.imap0 (index: color: "palette = ${toString index}=${color}") (palette.ansi ++ palette.brights)
      ++ [
        "background = ${palette.background}"
        "foreground = ${palette.foreground}"
        "cursor-color = ${palette.cursor_bg}"
        "cursor-text = ${palette.cursor_fg}"
        "selection-background = ${palette.selection_bg}"
        "selection-foreground = ${palette.selection_fg}"
      ]
    )
  );

  # A terminal program sets its own pane's colours with OSC 4, 10, 11 and 12, and
  # Rex shows them in that pane alone. A server cannot know which client is
  # looking, so every host colours its own panes: a pane on another host wears
  # that host's palette inside the local app's theme.
  paneColours = lib.concatStrings (
    lib.imap0 (index: color: "\\e]4;${toString index};${color}\\a") (palette.ansi ++ palette.brights)
    ++ [
      "\\e]10;${palette.foreground}\\a"
      "\\e]11;${palette.background}\\a"
      "\\e]12;${palette.cursor_bg}\\a"
    ]
  );

  settings = {
    inherit rex;
    reviewLink = lib.getExe pkgs.agent-review-link;
    thumbs = "${inputs.rex-thumbs}";
    leaf = {
      plugin = "${pkgs.leaf-reader.rexPlugin}/init.lua";
      bin = lib.getExe pkgs.leaf-reader;
    };
    theme = "${config.xdg.configHome}/rex/themes/sysinit";
    font = themeConfig.font.monospace;
    # Rex matches family names exactly; the plain family falls through to an
    # unrelated Nerd Font with older glyph assignments.
    fallbackFonts = "${themeConfig.font.symbols} Mono";
    fontSize = 11;
    shell = import ../../modules/shared/terminal-shell.nix config;
    sy = lib.getExe pkgs.seshy;
    # copy.lua writes a chosen link to the clipboard with it.
    copy =
      if pkgs.stdenv.hostPlatform.isDarwin then
        [ "/usr/bin/pbcopy" ]
      else
        [ (lib.getExe' pkgs.wl-clipboard "wl-copy") ];
    # Agent harnesses by the name they start as; bindings.lua passes them the
    # ctrl chords their prompts use.
    harnesses = map (harness: harness.command) (builtins.attrValues harnesses);
    # A host is reached at its Rex tailnet device first, which also serves a
    # client without ssh keys, and over ssh second. `ssh = true` marks a host
    # whose server is not on the tailnet. A machine never lists itself.
    hosts = map (
      host:
      let
        name = host.name or host;
      in
      {
        label = name;
        endpoints =
          lib.optional (!(host.ssh or false)) (
            # The short name resolves only where MagicDNS search domains apply.
            if rexValues ? tailnet then "https://${name}-rex.${rexValues.tailnet}" else "${name}-rex"
          )
          ++ [ "ssh://${name}" ];
      }
    ) (builtins.filter (host: (host.name or host) != hostName) (rexValues.hosts or [ ]));
  }
  # paste.lua saves a clipboard image with it; only macOS has one.
  // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
    pngpaste = lib.getExe' pkgs.pngpaste "pngpaste";
  };

  rex = lib.getExe' config.programs.rex.package "rex";
  discover = pkgs.sysinit.writeShellApplication {
    name = "rex-discover";
    runtimeInputs = [
      config.programs.rex.package
      pkgs.tailscale
    ];
    text = ''
      exec ${lib.getExe pkgs.nushell} --no-config-file ${./discover.nu} ${
        lib.escapeShellArgs [
          (rexValues.tailnet or "")
          hostName
        ]
      }
    '';
  };
  rexApp = pkgs.writeShellScriptBin "rex-app" ''
    REX_APP_CLI=${rex} exec ${lib.getExe pkgs.nushell} --no-config-file ${./app.nu} "$@"
  '';
in
{
  imports = [
    inputs.rex.homeManagerModules.default
    ../fastfetch/home.nix
  ];

  programs.rex = {
    enable = true;
    config = ''
      sysinit = rex.json.decode([==[${builtins.toJSON settings}]==])
      -- Hint-based copy, as tmux-thumbs; bindings.lua owns its key.
      local patterns = {
        { pat = "ENG%-%d+", word = true },
        { pat = "OWL%-%d+", word = true },
        { pat = "[%w][%w%-]*/[%w_.%-]+#%d+", word = true }, -- owner/repo#123
        { pat = "%.#[%w_][%w_.%-]*", trim = true }, -- local flake targets
      }
      -- A bare UUID is already hinted. Include the prefix Rex commands accept.
      local uuid = {}
      for _, width in ipairs({ 8, 4, 4, 4, 12 }) do
        uuid[#uuid + 1] = ("%x"):rep(width)
      end
      for _, kind in ipairs({ "block", "window", "session" }) do
        patterns[#patterns + 1] = { pat = kind .. ":" .. table.concat(uuid, "%-"), word = true }
      end
      dofile(sysinit.thumbs .. "/init.lua").setup({ key = false, patterns = patterns })
      -- Leaf's palette actions; cmd+shift+a asks about the selection.
      dofile(sysinit.leaf.plugin).setup({ bin = { sysinit.leaf.bin } })
      require("sysinit")
      -- Neovim restores its own session by directory; Rex only has to start it again.
      rex.set("resume.trust.nvim", { command = { "nvim" } })
      -- Codex does not report a resume command. Rex detects it in a pane's
      -- foreground and, after a restart, continues the latest conversation of
      -- the pane's directory. Rex warns at every load when a rule with a fixed
      -- `run` matches variable words, so each rule names only literal words,
      -- and `--cd` takes the conversation and the prompt after its directory.
      for name, command in pairs({
        ["codex-new"] = { "codex" },
        ["codex-resume"] = { "codex", "resume" },
        ["codex-fork"] = { "codex", "fork" },
      }) do
        rex.set("resume.trust." .. name, {
          command = command,
          flags = { ["--last"] = "drop", ["--cd"] = { "drop", values = "many" } },
          detect = true,
          run = { "codex", "resume", "--last" },
        })
      end
    ''
    # The Mac app lists only the hosts saved in the app, and a declared host
    # with the same label would shadow that entry for the CLI, so hosts are
    # declared in the file only where no app runs.
    + lib.optionalString pkgs.stdenv.hostPlatform.isLinux ''
      for _, host in ipairs(sysinit.hosts) do
        -- The timer owns tailnet devices. Explicit SSH-only entries stay declared.
        if ${if rexValues ? tailnet then "#host.endpoints == 1" else "true"} then
          rex.host(host)
        end
      end
    '';
  };

  # Rex draws the selected pane's own border in splits. Follow its layout
  # only while shortcuts are locked to cover the single visible pane case.
  launchd.agents.rex-lock-border =
    lib.mkIf (pkgs.stdenv.hostPlatform.isDarwin && (osConfig.services.jankyborders.enable or false))
      {
        enable = true;
        config =
          let
            lock = "${config.home.homeDirectory}/.local/state/sysinit/rex-locked";
          in
          {
            ProgramArguments = [
              rex
              "--autostart=false"
              "do"
              "--all"
              "${./lock-border.lua}"
              "--args"
              (builtins.toJSON {
                inherit lock;
                rift = lib.getExe' pkgs.rift "rift-cli";
                borders = lib.getExe' osConfig.services.jankyborders.package "borders";
                normal = osConfig.services.jankyborders.active_color;
                red = "0xff${lib.removePrefix "#" (builtins.elemAt palette.ansi 1)}";
              })
            ];
            KeepAlive.PathState."${lock}" = true;
            ThrottleInterval = 1;
          };
      };

  launchd.agents.rex-discover = lib.mkIf (pkgs.stdenv.hostPlatform.isDarwin && rexValues ? tailnet) {
    enable = true;
    config = {
      ProgramArguments = [ (lib.getExe discover) ];
      RunAtLoad = true;
      StartInterval = 60;
    };
  };
  systemd.user.services.rex-discover =
    lib.mkIf (pkgs.stdenv.hostPlatform.isLinux && rexValues ? tailnet)
      {
        Unit.Description = "Discover Rex servers on the tailnet";
        Service = {
          Type = "oneshot";
          ExecStart = lib.getExe discover;
        };
      };
  systemd.user.timers.rex-discover =
    lib.mkIf (pkgs.stdenv.hostPlatform.isLinux && rexValues ? tailnet)
      {
        Unit.Description = "Refresh the Rex host directory";
        Timer = {
          OnStartupSec = "10s";
          OnUnitInactiveSec = "1min";
        };
        Install.WantedBy = [ "timers.target" ];
      };

  # On macOS the Rex app runs the server.
  services.rex = lib.mkIf (pkgs.stdenv.hostPlatform.isLinux && (rexValues.server or false)) {
    enable = true;
    # The server joins the tailnet as its own device, so the phone and any
    # client without ssh keys can reach it. The device is named <host>-rex, as
    # the Rex app names its own, because tailscaled already holds the machine's
    # name. The first start waits for a browser sign-in; no auth key is stored.
    tailscale = {
      enable = true;
      hostname = "${osConfig.networking.hostName}-rex";
    };
  };

  # These settings have no client action yet; Rex reads them at launch.
  # The app keeps its settings in its preferences and reads them at launch,
  # so they are written there. A change made in Settings lasts until the next
  # activation; record it here to keep it.
  targets.darwin.defaults."com.superlogical.rex" = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin (
    {
      # Window and sidebar
      "Workspace.tabStyle" = "vertical";
      # Where cmd+b puts the horizontal tabs. No client action offers this edge.
      "Workspace.tabBarEdge" = "bottom";
      "Workspace.sidebarPosition" = "left";
      "Workspace.sidebarShowsNavigation" = false;
      "Workspace.interfaceStyle" = "useTheme";
      "Workspace.usesPaneGlass" = true;
      "Workspace.prefersSampledPaneRim" = true;
      "Workspace.paneDensity" = "comfortable";
      "Workspace.tabIconTintMode" = "off";
      "Workspace.appIcon" = "shell";
      "Workspace.hiddenChromeButtons" = [
        "activity"
        "commandPalette"
        "newTab"
      ];
      "Workspace.hiddenPaneButtons" = [
        "close"
        "float"
        "minimize"
        "splitDown"
        "splitRight"
        "zoom"
      ];
      "Workspace.showsActivePaneBorder" = true;
      "Workspace.activePaneBorderColor" = "accent";
      "Workspace.showsKeySequenceHints" = true;
      "Workspace.listSearchVimMotions" = true;

      # Terminal
      "Workspace.terminalFontName" = settings.font;
      "Workspace.terminalFontPointSize" = settings.fontSize;
      "Workspace.terminalFallbackFontNames" = [ settings.fallbackFonts ];
      "Workspace.terminalAllowsLigatures" = true;
      "Workspace.terminalStartupCommand" = lib.escapeShellArgs settings.shell;
      "Workspace.terminalCursorStyle" = "bar";
      "Workspace.terminalCursorRounded" = false;
      "Workspace.terminalSmoothCursorMovement" = true;
      "Workspace.terminalSmoothScrolling" = true;
      "Workspace.terminalCopyOnSelect" = true;
      "Workspace.cursorShadersEnabled" = false;
      # The review link printed after each agent turn opens without a prompt.
      "Workspace.terminalCustomSchemeLinks" = "open";

      # Agents report their status to Rex; Rex raises the notifications.
      "Workspace.showsProgramStatusInTabs" = true;
      # Oh My Posh already sets the terminal title to the current folder.
      "Workspace.prefersGeneratedTitles" = false;
      "Workspace.showsProgramActivityNotifications" = true;
      "Workspace.showsProgramActivityDockBadge" = true;
      "Workspace.activityGrouping" = "priority";

      # The quick terminal floats where it was last placed instead of at an edge.
      "Workspace.quickTerminalPin" = "off";
      "Workspace.quickTerminalStyle" = "inherit";
      "Workspace.quickTerminalToolbarBehavior" = "hidden";

      # Go to Anything, the pane picker, needs both.
      "rex.developer-mode-enabled" = true;
      "Workspace.experiments.usesNewQuickSwitcher" = true;
      # `rex do` and rex-app act on the app only with remote control on.
      "rex.client.remoteControl" = true;
      # Agents label a session after their task; llm/lib/rex.nix installs the matching hooks.
      "rex.agents.names-sessions" = true;
    }
    # The bundled server's tailnet device must not take the machine's own name.
    // lib.optionalAttrs (rexValues ? tailnetHostname) {
      "rex.server.tailnet-hostname" = rexValues.tailnetHostname;
    }
    // lib.optionalAttrs themeConfig.transparency.enable {
      "Workspace.experiments.isAdvancedAppearanceEnabled" = true;
      "Workspace.usesAdvancedCustomization" = true;
      # Rex's scale is steeper than the theme's opacity: 0.9 there reads well as 30 here.
      "Workspace.windowTransparencyPercent" = builtins.floor (
        (1 - themeConfig.transparency.opacity) * 300 + 0.5
      );
      "Workspace.windowBlurPercent" = themeConfig.transparency.blur;
    }
  );

  # An app that reaches a Linux server through ssh also arrives on its unix
  # socket, so the wrapper cannot tell it from a local app there. A server
  # has no app of its own, and its theme path does not exist on the client.
  home.packages = lib.optional pkgs.stdenv.hostPlatform.isDarwin rexApp;

  programs = {
    # Sent before every prompt, not once: a program that resets the colours
    # (OSC 104, 110, 111) returns the pane to the client's theme.
    nushell.extraConfig = lib.mkAfter ''
      source ${
        pkgs.replaceVars ./first-pane.nu {
          inherit rex;
          fastfetch = lib.getExe config.programs.fastfetch.package;
        }
      }
      if ($env.REX_BLOCK? | is-not-empty) {
        $env.config.hooks.pre_prompt = (
          $env.config.hooks.pre_prompt? | default [ ] | append {|| print --no-newline "${paneColours}" }
        )
      }
    '';

    # A session opened from another machine starts the login shell, which is
    # zsh on macOS; only a local pane gets the app's startup command.
    zsh.initContent = lib.mkOrder 100 ''
      if [[ -o interactive && -n $REX_BLOCK && $SHLVL -eq 1 ]]; then
        exec ${lib.escapeShellArgs settings.shell}
      fi
    '';
  };

  xdg.configFile = {
    "rex/sysinit".source = ./lua/sysinit;
    "rex/themes/sysinit".source = ghosttyTheme;
    # agents review and agents handoff reach conversations on the same hosts.
    "sysinit/agent-center/hosts.json".text = builtins.toJSON {
      hosts = map (host: host.label) settings.hosts;
    };
  };

  # The server reads init.lua only on reload, and appearance settings live in
  # each client, so both are applied when a server and client are running.
  home.activation.rexReload = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if ${rex} --autostart=false config reload > /dev/null 2>&1; then
      ${lib.optionalString pkgs.stdenv.hostPlatform.isDarwin "${lib.getExe rexApp} sysinit_apply_appearance > /dev/null 2>&1 || true"}
      :
    fi
  '';
}
