{ personal, nixosFeatures }:

(personal.linuxWorkstation ./hardware.nix {
  theme = {
    base16Scheme = "everforest-dark-soft";
    font.monospace = "WumpusMono Nerd Font Mono";
  };
})
// {
  extraModules = [
    ../homelab-worker.nix
    ../homelab/backup-server.nix
    nixosFeatures.remoteBuild
    nixosFeatures.screenSharing
    ({ config, ... }: {
      home-manager.users.${config.sysinit.user.username}.sysinit.queue.enable = true;
    })
  ];
}
