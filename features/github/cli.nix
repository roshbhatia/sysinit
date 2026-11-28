{
  config,
  lib,
  pkgs,
  ...
}:
{
  home.packages = lib.optional (!config.programs.gh.enable) pkgs.gh;
}
