{
  lib,
  writeShellApplication,
  coreutils,
  nushell,
  sysinit-ty,
  leaf-reader,
  agent-sessions,
  stdenv,
  procps,
}:
let
  source = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./leaf-pane.nu
      ./leaf-origin.nu
      ./leaf-send.nu
      ./placement.nu
    ];
  };
  tools = [
    coreutils
    sysinit-ty
    agent-sessions
  ]
  ++ lib.optionals stdenv.hostPlatform.isLinux [ procps ];
  sender = writeShellApplication {
    name = "leaf-agent-send";
    runtimeInputs = tools;
    text = ''
      exec ${lib.getExe nushell} --no-config-file ${source}/leaf-send.nu "$@"
    '';
  };
in
writeShellApplication {
  name = "leaf-pane";
  runtimeInputs = tools ++ [ leaf-reader ];
  text = ''
    export SYSINIT_LEAF_SENDER=${lib.getExe sender}
    exec ${lib.getExe nushell} --no-config-file ${source}/leaf-pane.nu "$@"
  '';
}
