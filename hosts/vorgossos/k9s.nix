{ pkgs, ... }:
let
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
}
