{ personal, nixosFeatures }:

personal.linuxWorkstation ./hardware.nix {
  theme.base16Scheme = "nordfox";
  # Headless box: allow password logins for clients without a sysinit key.
  ssh.passwordAuthentication = true;
}
// {
  extraModules = [
    nixosFeatures.remoteBuild
    { home-manager.sharedModules = [ ../../features/rex/home.nix ]; }
  ];
  profile = "dev";
  desktop = false;
}
