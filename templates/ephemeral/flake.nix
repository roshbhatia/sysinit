{
  description = "A short-lived development host built from roshbhatia/sysinit";

  inputs.sysinit.url = "github:roshbhatia/sysinit";

  outputs =
    { sysinit, ... }:
    {
      # The Dockerfile builds and activates this for the user `devbox`.
      home = sysinit.lib.mkEphemeralHome {
        system = "x86_64-linux";
        # theme.base16Scheme = "catppuccin-frappe";
        # git = {
        #   name = "Your Name";
        #   email = "you@example.com";
        #   username = "you";
        # };
        # Home Manager modules: more packages, programs, and files.
        modules = [ ];
      };
    };
}
