{
  config,
  lib,
  pkgs,
  ...
}:
let
  rendered = pkgs.writeText "ssh_config" config.home.file.".ssh/config".text;
in
{
  programs.ssh = {
    enable = true;
    includes = [ "~/.namespace/ssh/*.ssh" ];
    enableDefaultConfig = false;
  };

  # The Namespace devbox CLI opens ~/.ssh/config for writing before every ssh
  # setup and fails on a store link, so the file is installed as a copy.
  home.file.".ssh/config".enable = false;
  home.activation.sshConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    run install -D -m 0600 ${rendered} "$HOME/.ssh/config"
  '';
}
