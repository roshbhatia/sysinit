{
  writeShellApplication,
  lib,
  coreutils,
  nushell,
  seshy-cli,
  wezterm,
  shortcutProviders ? [
    ../review/shortcuts.json
    ../terminal-ui/shortcuts.json
    ../cli/ere-shortcuts.json
    ./shortcuts.json
  ],
}:
let
  shortcuts = builtins.concatMap (path: builtins.fromJSON (builtins.readFile path)) shortcutProviders;
  ids = map (shortcut: "${shortcut.provider}/${shortcut.name}") shortcuts;
  catalog = builtins.toFile "ty-shortcuts.json" (builtins.toJSON shortcuts);
in
assert lib.assertMsg (lib.length ids == lib.length (lib.unique ids)) "Duplicate ty shortcut IDs";
writeShellApplication {
  name = "ty";
  runtimeInputs = [ coreutils ];
  passthru = { inherit shortcuts; };
  text = ''
    export SYSINIT_TY_SY="${seshy-cli}/bin/sy"
    export SYSINIT_TY_WEZTERM="${wezterm}/bin/wezterm"
    export SYSINIT_TY_ENV="${coreutils}/bin/env"
    export SYSINIT_TY_SHORTCUTS="${catalog}"
    exec ${lib.getExe nushell} --no-config-file ${
      import ./ty-source.nix { inherit lib; }
    }/wezterm/ty.nu "$@"
  '';
}
