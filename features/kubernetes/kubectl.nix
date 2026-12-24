{
  config,
  lib,
  pkgs,
  values ? { },
  ...
}:

let
  yamlFormat = pkgs.formats.yaml { };
  kubeDirectory = "${config.home.homeDirectory}/.kube";
  apiServer = values.homelab.apiServer or null;

  homelab = {
    apiVersion = "v1";
    kind = "Config";
    clusters = [
      {
        name = "homelab";
        cluster.server = apiServer;
      }
    ];
    users = [
      {
        name = "homelab-tailnet";
        # The proxy ignores the token; kubectl prompts for a login without one.
        user.token = "unused";
      }
    ];
    contexts = [
      {
        name = "homelab";
        context = {
          cluster = "homelab";
          user = "homelab-tailnet";
        };
      }
    ];
    current-context = "homelab";
  };

  kuberc = {
    apiVersion = "kubectl.config.k8s.io/v1beta1";
    kind = "Preference";

    defaults = [
      {
        command = "delete";
        options = [
          {
            name = "interactive";
            default = "true";
          }
        ];
      }
    ];

    aliases = [
      {
        name = "getj";
        command = "get";
        options = [
          {
            name = "output";
            default = "json";
          }
        ];
      }
      {
        name = "gety";
        command = "get";
        options = [
          {
            name = "output";
            default = "yaml";
          }
        ];
      }
      {
        name = "getw";
        command = "get";
        options = [
          {
            name = "output";
            default = "wide";
          }
        ];
      }
    ];
  };
in
{
  imports = [ ./kubectl-package.nix ];

  home.file = {
    ".local/bin/k".source = "${pkgs.kubecolor}/bin/kubecolor";

    ".kube/kuberc".source = yamlFormat.generate "kuberc" kuberc;
  };

  # kubectl locks every KUBECONFIG file before it saves a context change, so this one stays writable.
  sysinit.managedFiles = lib.optionalAttrs (apiServer != null) {
    kubeconfig-homelab = {
      path = ".kube/homelab.yaml";
      capture = false;
      format = "yaml";
      content = homelab;
      enforce = [
        "clusters"
        "users"
      ];
    };
  };

  home.sessionVariables = lib.optionalAttrs (apiServer != null) {
    KUBECONFIG = "${kubeDirectory}/config:${kubeDirectory}/homelab.yaml";
  };
}
