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
  # What a short-lived development host needs beyond the minimal profile: the
  # shell, the Rex configuration (so the shortcuts act in its sessions as they
  # do anywhere else), Seshy, and mise for the tools a task brings with it.
  imports = [
    features.mise
    features.nushell
    features.rex
    features.seshy
  ];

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
