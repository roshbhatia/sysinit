final: _prev:
let
  viewer = final.writeShellApplication {
    name = "pueue-task-view";
    runtimeInputs = [
      final.pueue
      final.less
    ];
    text = ''exec ${final.lib.getExe final.nushell} --no-config-file ${./view.nu} "$@"'';
  };
  queue = final.writeShellApplication {
    name = "task-queue";
    runtimeInputs = [
      final.pueue
      final.taskwarrior-cli
      final.atuin
      viewer
    ];
    text = ''
      export SYSINIT_TERMINAL_PROVIDER="''${SYSINIT_TERMINAL_PROVIDER:-${terminalManifest}}"
      exec ${final.sysinit-gotools}/bin/tq "$@"
    '';
  };
  queuePackage = final.symlinkJoin {
    name = "task-queue";
    paths = [ queue ];
    postBuild = ''ln -s task-queue "$out/bin/tq"'';
    meta = queue.meta // {
      mainProgram = "task-queue";
    };
  };
  # rex comes from the user's profile; the Rex input owns the package.
  rexProvider = final.writeShellApplication {
    name = "tq-rex-provider";
    text = "exec ${final.sysinit-gotools}/bin/tq rex-provider";
  };
  terminalManifest = "${terminalProvider}/share/sysinit/terminal-providers/rex.json";
  terminalProvider = final.writeTextDir "share/sysinit/terminal-providers/rex.json" (
    builtins.toJSON {
      version = "provider/v1";
      name = "rex";
      description = "Run and review tasks in Rex blocks";
      command = [ (final.lib.getExe rexProvider) ];
      actions =
        final.lib.genAttrs
          [ "terminal.spawn" "terminal.status" "terminal.focus" "terminal.close" "terminal.review" ]
          (action: {
            description = action;
          });
    }
  );
in
{
  tq-terminal-rex = terminalProvider;
  task-queue = queuePackage;
  tq = queuePackage;
  pueue-task-view = viewer;
}
