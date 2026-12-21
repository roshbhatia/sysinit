{ personal }:

# Prepared for the move from Ubuntu: nothing is installed from this entry
# until the installer image runs on the machine.
personal.linuxWorkstation ./hardware.nix {
  theme.base16Scheme = "nordfox";
  # Headless box: allow password logins for clients without a sysinit key.
  ssh.passwordAuthentication = true;
}
// {
  profile = "dev";
  desktop = false;
}
