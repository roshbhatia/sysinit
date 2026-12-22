{
  inputs,
  target,
  authorizedKeys,
}:

inputs.nixpkgs.lib.nixosSystem {
  system = "x86_64-linux";
  modules = [
    "${inputs.nixpkgs}/nixos/modules/installer/cd-dvd/installation-cd-minimal.nix"
    (
      { lib, pkgs, ... }:
      let
        inherit (target.config.networking) hostName;
        install = pkgs.writeShellScriptBin "sysinit-install" ''
          exec ${pkgs.nushell}/bin/nu --no-config-file ${./install.nu} \
            --host ${hostName} \
            --disk ${target.config.disko.devices.disk.main.device} \
            --disko ${target.config.system.build.destroyFormatMount}/bin/disko-destroy-format-mount \
            --system ${target.config.system.build.toplevel} \
            --user ${target.config.sysinit.user.username}
        '';
      in
      {
        # The target closure ships in the image so installing needs no network or binary cache.
        isoImage = {
          storeContents = [ target.config.system.build.toplevel ];
          squashfsCompression = "zstd -Xcompression-level 6";
        };

        # Match the target kernel so its Wi-Fi and GPU work in the installer; ZFS lags new kernels.
        boot = {
          inherit (target.config.boot) kernelPackages;
          supportedFilesystems.zfs = lib.mkForce false;
        };

        networking = {
          hostName = "${hostName}-installer";
          networkmanager.enable = true;
          wireless.enable = lib.mkForce false;
        };

        # Publishes ${hostName}-installer.local, so SSH needs neither Tailscale nor a known address.
        services.avahi = {
          enable = true;
          settings.publish = {
            disable-publishing = false;
            publish-addresses = true;
          };
        };

        users.users.root.openssh.authorizedKeys.keys = authorizedKeys;
        users.users.nixos.openssh.authorizedKeys.keys = authorizedKeys;

        nix.settings.experimental-features = [
          "nix-command"
          "flakes"
        ];

        environment.systemPackages = [ install ];
      }
    )
  ];
}
