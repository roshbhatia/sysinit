{
  lib,
  writeShellApplication,
  coreutils,
  nushell,
  sysinit-ty,
}:
writeShellApplication {
  name = "wezterm-agent-context";
  runtimeInputs = [
    coreutils
    sysinit-ty
  ];
  text = ''
    exec ${lib.getExe nushell} --no-config-file ${./context-hook.nu}
  '';
}
