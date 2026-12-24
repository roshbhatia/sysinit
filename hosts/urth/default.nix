{ personal, nixosFeatures }:

personal.linuxWorkstation ./hardware.nix {
  theme.base16Scheme = "gruvbox-dark-soft";
  # Headless box: allow password logins for clients without a sysinit key.
  ssh.passwordAuthentication = true;
}
// {
  extraModules = [
    ../homelab-worker.nix
    { home-manager.sharedModules = [ ../../features/rex/home.nix ]; }
    nixosFeatures.remoteBuild
  ];
  profile = "dev";
  desktop = false;
}
