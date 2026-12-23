{
  flake.modules.nixos.remoteBuild =
    {
      config,
      hostname,
      lib,
      ...
    }:
    let
      pool = import ../hosts/build-pool.nix;
      peers = removeAttrs pool [ hostname ];
      authorize = key: ''restrict,command="${config.nix.package}/bin/nix-daemon --stdio" ${key}'';
    in
    {
      boot.binfmt = lib.mkIf (hostname == "arrakis") {
        emulatedSystems = [ "aarch64-linux" ];
        preferStaticEmulators = true;
      };

      users.groups.nix-builder = { };
      users.users.nix-builder = {
        isSystemUser = true;
        group = "nix-builder";
        shell = config.users.users.root.shell;
        openssh.authorizedKeys.keys = map authorize (
          [
            "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBgLQuRNF3ji49cm1muC4fY2leyMgAg9q9GJsxVJirB5 sysinit-builder-CLK69JXNPK"
          ]
          ++ lib.mapAttrsToList (_: peer: peer.builderKey) peers
        );
      };
      programs.ssh.knownHosts = lib.mapAttrs' (
        name: peer: lib.nameValuePair "${name}.stork-eel.ts.net" { publicKey = peer.hostKey; }
      ) peers;
      nix = {
        distributedBuilds = true;
        buildMachines = lib.mapAttrsToList (name: peer: {
          hostName = "${name}.stork-eel.ts.net";
          system = "x86_64-linux";
          protocol = "ssh-ng";
          sshUser = "nix-builder";
          sshKey = "/root/.ssh/sysinit-builder";
          inherit (peer) maxJobs;
          supportedFeatures = [
            "benchmark"
            "big-parallel"
            "kvm"
            "nixos-test"
          ];
        }) peers;
        settings = {
          builders-use-substitutes = true;
          trusted-users = [
            "root"
            "nix-builder"
          ];
        };
      };
    };
}
