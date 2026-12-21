{
  config,
  lib,
  pkgs,
  ...
}:
let
  rex = lib.getExe' config.programs.rex.package "rex";
in
{
  home.packages = [
    (pkgs.writeShellScriptBin "rex-run" ''
      REX_RUN_APP=${config.home.profileDirectory}/bin/rex-app REX_RUN_CLI=${rex} exec ${lib.getExe pkgs.nushell} --no-config-file ${./rex-run.nu} "$@"
    '')
  ];
}
