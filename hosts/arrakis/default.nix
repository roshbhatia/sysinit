{ personal, nixosFeatures }:

(personal.linuxWorkstation ./hardware.nix {
  k3s.enable = true;
  theme = {
    base16Scheme = "everforest-dark-soft";
    font.monospace = "WumpusMono Nerd Font Mono";
  };
})
// {
  extraModules = [
    nixosFeatures.remoteBuild
    nixosFeatures.screenSharing
    ({ config, ... }: {
      home-manager.users.${config.sysinit.user.username}.sysinit.queue.enable = true;
    })
  ];
}
