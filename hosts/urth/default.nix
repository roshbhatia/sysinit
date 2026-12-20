{ personal }:

personal.linuxWorkstation ./hardware.nix {
  theme.base16Scheme = "oxocarbon-dark";
  # Headless box: allow password logins for clients without a sysinit key.
  ssh.passwordAuthentication = true;
  llama = {
    server = true;
    rpcPeers = [ "arrakis.stork-eel.ts.net" ];
  };
}
