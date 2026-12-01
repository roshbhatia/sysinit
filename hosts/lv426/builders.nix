{ lib, hostname, ... }:

let
  arrakisBuilder = "ssh-ng://nix-builder@arrakis.stork-eel.ts.net";
  builderIdentity = "/var/root/.ssh/sysinit-builder";
in
{
  determinateNix.customSettings = {
    builders = lib.concatStringsSep "; " [
      "${arrakisBuilder} x86_64-linux ${builderIdentity} 8 2 nixos-test,benchmark,big-parallel,kvm - -"
      "${arrakisBuilder} aarch64-linux ${builderIdentity} 4 2 big-parallel - -"
    ];
    builders-use-substitutes = true;
  };

  programs.ssh.knownHosts.arrakis-builder = {
    hostNames = [ "arrakis.stork-eel.ts.net" ];
    publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILFMJdjdiDn8ofDD+3z9w5SDoFdfzocrCxDXtvCemZrj";
  };

  system.activationScripts.postActivation.text = lib.mkBefore ''
    /usr/bin/install -d -m 700 /var/root/.ssh
    if [ ! -f /var/root/.ssh/sysinit-builder ]; then
      /usr/bin/ssh-keygen -q -t ed25519 -N "" -C "sysinit-builder-${hostname}" \
        -f /var/root/.ssh/sysinit-builder
    fi
  '';
}
