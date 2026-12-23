{ lib, pkgs, ... }:
let
  faces = {
    Regular = "2ee3686104026fb212b40597a7e8d7e406b6f007adb8b0c92022d3df82604ce6";
    Bold = "f296ffccfdb658e3f0e2aa33e24dabc1e2460c50a3315a0012e03f9a214da1c7";
    Italic = "1435e5cf3c736c0e7c0ade954a539882cf0872b24cb7941ea2946c69106e4e28";
    BoldItalic = "3e3159b835201aa357ab2d389a268052075411b0792eadcf977320ffa7fc1536";
  };
  fonts = pkgs.writeText "ioskeley-faces.json" (
    builtins.toJSON (
      lib.mapAttrsToList (face: sha256: {
        weight = if lib.hasPrefix "Bold" face then 700 else 400;
        style = if lib.hasSuffix "Italic" face then "italic" else "normal";
        path = pkgs.fetchurl {
          url = "https://raw.githubusercontent.com/ahatem/IoskeleyMono/v2.2.0/site/fonts/IoskeleyMono-${face}.woff2";
          inherit sha256;
        };
      }) faces
    )
  );
  index = pkgs.runCommand "ttyd-index.html" { } ''
    grep -oE '0x[[:xdigit:]]{2}' ${pkgs.ttyd.src}/src/html.h | cut -c3- | ${pkgs.xxd}/bin/xxd -r -p | gzip -dc > index.html
    ${pkgs.nushell}/bin/nu --no-config-file ${./k9s/index.nu} index.html ${fonts} "$out"
  '';
  theme = builtins.toJSON (builtins.fromJSON (builtins.readFile ./k9s/theme.json));
  argocd-core = pkgs.writeShellScriptBin "argocd-core" ''
    export KUBECONFIG="$HOME/.kube/argocd-core.conf:''${KUBECONFIG:-$HOME/.kube/config}"
    exec ${pkgs.argocd}/bin/argocd --core "$@"
  '';
in
{
  home-manager.users.rshnbhatia = {
    xdg.configFile = {
      "k9s/plugins.yaml".source = ./k9s/k9s-plugins.yaml;
      "k9s/skins/reticle.yaml".source = ./k9s/k9s-skin-reticle.yaml;
      "k9s/skins/rose-pine.yaml".source = ./k9s/k9s-skin-rose-pine.yaml;
    };
  };
  environment.systemPackages = [
    argocd-core
    pkgs.cmctl
    pkgs.kubecolor
  ];
  systemd.services.ttyd-k9s = {
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" ];
    path = with pkgs; [
      k9s
      kubectl
      bash
      coreutils
      less
      argocd-core
      cmctl
      jq
    ];
    environment.KUBECONFIG = "/home/rshnbhatia/.kube/config";
    serviceConfig = {
      ExecStart = ''${pkgs.ttyd}/bin/ttyd -i lo -p 7682 -W -O -H tailscale-user-login -I ${index} -t 'theme=${theme}' -t 'fontFamily="Ioskeley Mono", "Berkeley Mono", "SF Mono", Menlo, monospace' -t fontSize=15 -t cursorBlink=true ${pkgs.bash}/bin/bash ${./k9s/session.sh}'';
      User = "rshnbhatia";
      Group = "users";
      WorkingDirectory = "/home/rshnbhatia";
      Restart = "always";
    };
  };
  systemd.services.tailscaled-k9s = {
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [
      "network-online.target"
      "ttyd-k9s.service"
    ];
    serviceConfig = {
      RuntimeDirectory = "tailscaled-k9s";
      RuntimeDirectoryMode = "0700";
      StateDirectory = "tailscaled-k9s";
      StateDirectoryMode = "0700";
      ExecStart = "${pkgs.tailscale}/bin/tailscaled --tun=userspace-networking --port=0 --socket=/run/tailscaled-k9s/tailscaled.sock --statedir=/var/lib/tailscaled-k9s";
      Restart = "on-failure";
    };
  };
}
