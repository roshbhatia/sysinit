{ lib, hostname, ... }:

let
  pool = import ../build-pool.nix;
  arrakisBuilder = "ssh-ng://nix-builder@arrakis.stork-eel.ts.net";
  builderIdentity = "/var/root/.ssh/sysinit-builder";
in
{
  programs.ssh.knownHosts = lib.mapAttrs' (
    name: peer: lib.nameValuePair "${name}.stork-eel.ts.net" { publicKey = peer.hostKey; }
  ) pool;

  determinateNix.customSettings = {
    builders = lib.concatStringsSep "; " (
      lib.mapAttrsToList (
        name: peer:
        "ssh-ng://nix-builder@${name}.stork-eel.ts.net x86_64-linux ${builderIdentity} ${toString peer.maxJobs} 2 nixos-test,benchmark,big-parallel,kvm - -"
      ) pool
      ++ [ "${arrakisBuilder} aarch64-linux ${builderIdentity} 4 2 big-parallel - -" ]
    );
    builders-use-substitutes = true;
  };

  system.activationScripts.postActivation.text = lib.mkBefore ''
    /usr/bin/install -d -m 700 /var/root/.ssh
    if [ ! -f /var/root/.ssh/sysinit-builder ]; then
      /usr/bin/ssh-keygen -q -t ed25519 -N "" -C "sysinit-builder-${hostname}" \
        -f /var/root/.ssh/sysinit-builder
    fi
  '';
}
