{
  config,
  lib,
  pkgs,
  ...
}:

let
  features = lib.mergeAttrsList (
    map (file: (import file).flake.modules.homeManager or { }) (
      import ../../features/module-exports.nix
    )
  );
in
{
  # A short-lived development host has the dev profile, so the editor, the
  # shell, and the tools are the ones of any other machine. It also takes the
  # Rex configuration, which is otherwise a workstation's, so the shortcuts
  # act in its sessions as they do anywhere else.
  imports = [ features.rex ];

  # The theme reaches desktop programs through dconf, which needs a session
  # bus. A host like this has no desktop and often no bus.
  dconf.enable = false;

  # A pane inherits the Rex server's environment. A host that is not NixOS
  # knows nothing of the Nix profile, and Nushell reads no profile script that
  # would add it, so whatever starts the server on the host starts this.
  home.packages = [
    (pkgs.writeShellScriptBin "rex-server" ''
      export PATH="${config.home.profileDirectory}/bin:/nix/var/nix/profiles/default/bin:${config.home.homeDirectory}/.local/bin:$PATH"
      exec rex server run "$@"
    '')
  ];
}
