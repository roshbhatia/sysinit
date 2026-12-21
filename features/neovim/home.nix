{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    inputs.sysinit-nvim.homeManagerModules.default
    ./options.nix
  ];
  programs.sysinit-neovim = {
    enable = true;
    configPath = config.sysinit.neovim.configPath;
  };
  programs.neovim.extraPackages = lib.optional pkgs.stdenv.hostPlatform.isLinux pkgs.stdenv.cc;
}
