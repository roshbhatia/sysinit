{ inputs }:
final: _prev:
let
  sysinit-gotools = final.buildGoModule {
    pname = "sysinit-gotools";
    version = "0.1.0";

    src = final.lib.fileset.toSource {
      root = ../pkgs;
      fileset = final.lib.fileset.unions [
        ../pkgs/go.mod
        ../pkgs/go.sum
        (final.lib.fileset.fileFilter (file: file.hasExt "go") ../pkgs)
      ];
    };

    vendorHash = "sha256-sq1Ahs22exa9oPfHoVwVpFk0kDlHVC6odGAfCCZdxu4=";

    nativeCheckInputs = [
      final.git
      final.jq
      final.nushell
      final.taskwarrior-cli
      final.pueue
      final.wezterm
      final.seshy
    ];
    postCheck = ''
      go test ./task-board -run '^$' -fuzz '^FuzzSavedSessionNavigation$' -fuzztime=150x -parallel=2
    '';
    TQ_TESTS = "1";
    AGENTGATEWAY_BINARY = "${final.agentgateway}/bin/agentgateway";
    MCP_REMOTE_BINARY = "${final.mcp-remote-go}/bin/mcp-remote";

    meta.platforms = final.lib.platforms.unix;
  };

  select =
    {
      pname,
      package,
      binary,
      names,
      completionNames ? [ ],
      completionPaths ? [ ],
      meta,
    }:
    final.runCommand "${pname}-${final.lib.getVersion package}"
      {
        inherit meta;
        nativeBuildInputs = final.lib.optional (completionNames != [ ]) final.installShellFiles;
        passthru = { inherit package; };
      }
      (
        ''
          mkdir -p "$out/bin"
          ${final.lib.concatMapStringsSep "\n" (name: ''
            ln -s "${package}/bin/${binary}" "$out/bin/${name}"
          '') names}
          if [ -d "${package}/share" ]; then
            mkdir -p "$out/share"
            cp -rs "${package}/share/." "$out/share/"
          fi
          ${final.lib.concatMapStringsSep "\n" (path: ''
            test -s "$out/share/${path}"
          '') completionPaths}
        ''
        +
          final.lib.optionalString
            (completionNames != [ ] && final.stdenv.buildPlatform.canExecute final.stdenv.hostPlatform)
            ''
              for name in ${final.lib.escapeShellArgs completionNames}; do
                bash_completion="$TMPDIR/$name.bash"
                zsh_completion="$TMPDIR/_$name"
                HOME="$TMPDIR" "${package}/bin/${binary}" completion bash > "$bash_completion"
                HOME="$TMPDIR" "${package}/bin/${binary}" completion zsh > "$zsh_completion"
                installShellCompletion --cmd "$name" \
                  --bash "$bash_completion" \
                  --zsh "$zsh_completion"
              done
            ''
      );
in
{
  inherit sysinit-gotools;

  task-board =
    let
      board = final.writeShellApplication {
        name = "task-board";
        runtimeInputs = [
          final.taskwarrior-cli
          final.gh
          final.agent-workspace
          final.jq
        ];
        text = ''
          export SYSINIT_TERMINAL_PROVIDER="''${SYSINIT_TERMINAL_PROVIDER:-${final.tq-terminal-wezterm}/share/sysinit/terminal-providers/wezterm.json}"
          exec ${sysinit-gotools}/bin/task-board "$@"
        '';
        meta = {
          description = "Taskwarrior Kanban with linked queue attempts and workspaces";
          mainProgram = "task-board";
          platforms = final.lib.platforms.unix;
        };
      };
    in
    final.symlinkJoin {
      name = "task-board";
      paths = [ board ];
      postBuild = ''ln -s task-board "$out/bin/tb"'';
      inherit (board) meta;
    };

  seshy = select {
    pname = "seshy";
    package = final.seshy-cli;
    binary = "sy";
    names = [
      "sy"
      "seshy"
    ];
    completionPaths = [
      "bash-completion/completions/sy.bash"
      "fish/vendor_completions.d/sy.fish"
      "nushell/vendor/autoload/sy.nu"
      "zsh/site-functions/_sy"
    ];
    meta = {
      description = "Minimal session manager for multi-repo, worktree-based work";
      mainProgram = "sy";
      platforms = final.lib.platforms.unix;
    };
  };

  changes = final.symlinkJoin {
    name = "changes-terminal-${final.lib.getVersion final.changes-cli}";
    inherit (final.changes-cli) version;
    paths = [ final.changes-cli ];
    nativeBuildInputs = [ final.makeWrapper ];
    postBuild = ''
      rm "$out/bin/changes"
      makeWrapper ${final.lib.getExe final.nushell} "$out/bin/changes" \
        --add-flags "--no-config-file ${../features/changes/changes-entry.nu} ${final.lib.getExe final.changes-cli}"
    '';
    meta = final.changes-cli.meta // {
      mainProgram = "changes";
      priority = (final.changes-cli.meta.priority or 5) - 1;
    };
  };

  traces = final.traces-cli;

  inherit (final.callPackage (inputs.sysinit-nvim + /workbench) { })
    sysinit-reviewr
    sysinit-editor-workbench
    ;

  ask =
    let

      wrappers = final.lib.filter (name: name != "") (
        final.lib.splitString "\n" (builtins.readFile (inputs.ask + "/wrappers.txt"))
      );
    in
    final.runCommand "ask-${final.ask-cli.version}"
      {
        nativeBuildInputs = [
          final.installShellFiles
          final.makeWrapper
        ];
        meta = {
          description = "Agents in your shell!";
          mainProgram = "ask";
          platforms = final.lib.platforms.unix;
        };
      }
      (
        ''
          mkdir -p "$out/bin"
          cp -rs "${final.ask-cli}/bin/." "$out/bin/"
          wrapProgram "$out/bin/ask" --suffix PATH : "${final.lib.makeBinPath [ final.ask-providers ]}"
          mkdir -p "$out/share"
          cp -r "${final.ask-cli}/share/." "$out/share/"
          chmod -R u+w "$out/share"
          for name in ${final.lib.escapeShellArgs wrappers}; do
            ln -s "$out/bin/ask" "$out/bin/$name"
          done
        ''
        + final.lib.optionalString (final.stdenv.buildPlatform.canExecute final.stdenv.hostPlatform) ''
          for name in ${final.lib.escapeShellArgs wrappers}; do
            bash_completion="$TMPDIR/$name.bash"
            fish_completion="$TMPDIR/$name.fish"
            nu_completion="$TMPDIR/$name.nu"
            zsh_completion="$TMPDIR/_$name"
            "$out/bin/$name" completion bash > "$bash_completion"
            "$out/bin/$name" completion fish > "$fish_completion"
            "$out/bin/$name" completion nu > "$nu_completion"
            "$out/bin/$name" completion zsh > "$zsh_completion"
            installShellCompletion --cmd "$name" \
              --bash "$bash_completion" \
              --fish "$fish_completion" \
              --zsh "$zsh_completion"
            mkdir -p "$out/share/nushell/vendor/autoload"
            cp "$nu_completion" "$out/share/nushell/vendor/autoload/$name.nu"
          done
        ''
      );

  agent-diff = final.callPackage ../features/review/package.nix { };
  leaf-pane = final.callPackage ../features/review/leaf-pane.nix {
    agent-sessions = (final.callPackage ../modules/home/programs/llm/runtime { }).sessionsScript;
  };
  agent-review-link = final.callPackage ../features/review/review-link.nix { };
  github-projections = final.callPackage ../features/review/projections.nix { };
  pr-review-pane = final.callPackage ../features/review/pr-review-pane.nix { };
  pr-review = final.callPackage ../features/review/pr-review.nix { };
  agent-workspace = final.callPackage ../features/workspace/package.nix { };
  sysinit-ty = final.callPackage ../features/wezterm/ty.nix { };

  sysinit-utils =
    let
      external = {
        agent-state = "${final.agent-state}/bin/agent-state";
        agent-watch = "${final.worker}/bin/agent-watch";
        firefox-tabs = "${final.firefox-tabs}/bin/firefox-tabs";
        worker = "${final.worker}/bin/worker";
        ws = "${final.workspace-cli}/bin/ws";
      };

      runtimePath = final.lib.makeBinPath [
        final.git
        final.curl
        final.atuin
      ];
    in
    final.runCommand "utils-${sysinit-gotools.version}"
      {
        nativeBuildInputs = [ final.makeBinaryWrapper ];
        meta = {
          description = "The commands that used to be shell scripts, one binary and one name each";
          mainProgram = "utils";
          platforms = final.lib.platforms.unix;
        };
      }
      ''
        mkdir -p "$out/bin"
        makeWrapper "${sysinit-gotools}/bin/utils" "$out/bin/utils" \
          --prefix PATH : "${runtimePath}"
        ln -s "${final.wezspawn}/bin/wezspawn" "$out/bin/wezspawn"
        makeWrapper "${sysinit-gotools}/bin/utils" "$out/bin/agent-statusline" \
          --argv0 agent-statusline --prefix PATH : "${runtimePath}"
        makeWrapper "${sysinit-gotools}/bin/utils" "$out/bin/threads" \
          --argv0 threads --prefix PATH : "${runtimePath}"
        ${final.lib.concatStringsSep "\n" (
          final.lib.mapAttrsToList (name: binary: ''
            ln -s "${binary}" "$out/bin/${name}"
          '') external
        )}
        ln -s "${final.sysinit-ty}/bin/ty" "$out/bin/ty"
      '';
}
