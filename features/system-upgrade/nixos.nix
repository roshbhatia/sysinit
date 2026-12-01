{
  config,
  inputs,
  pkgs,
  ...
}:

{
  imports = [
    inputs.comin.nixosModules.comin
    ./common.nix
    ./public-remote.nix
  ];

  services.comin.enable = true;

  nix.gc = {
    automatic = true;
    dates = "daily";
  };

  systemd.services.nix-gc = {
    path = [
      pkgs.coreutils
      pkgs.gnused
    ];
    preStart = ''
      ${pkgs.bash}/bin/bash ${./prune-system-generations.sh} \
        /nix/var/nix/profiles/system /run/current-system \
        ${config.nix.package}/bin/nix-env ${pkgs.coreutils}/bin/readlink ${pkgs.coreutils}/bin/sleep 1 0 5 /run/booted-system
    '';
  };
}
