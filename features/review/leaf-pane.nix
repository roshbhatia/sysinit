{
  lib,
  writeShellApplication,
  coreutils,
  nushell,
  sysinit-ty,
  leaf-reader,
}:
let
  source = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./leaf-pane.nu
      ./placement.nu
    ];
  };
in
writeShellApplication {
  name = "leaf-pane";
  runtimeInputs = [
    coreutils
    sysinit-ty
    leaf-reader
  ];
  text = ''
    exec ${lib.getExe nushell} --no-config-file ${source}/leaf-pane.nu "$@"
  '';
}
