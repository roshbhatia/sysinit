{ config, lib, ... }:
{
  programs = {
    zoxide = {
      enable = true;
      enableNushellIntegration = true;
      enableZshIntegration = true;
    };
    nushell.extraConfig = lib.mkAfter ''
      def --env --wrapped z [...words: directory] {
          if ($words | is-empty) { __zoxide_z; return }
          let last = $words | last | str replace --regex '([^/])/+$' '$1'
          __zoxide_z ...($words | drop 1) $last
      }
    '';
    zsh.initContent = lib.mkAfter ''
      function z() {
        setopt localoptions extendedglob
        if (( $# )) && [[ ''${argv[-1]} == *[^/]*/ ]]; then
          argv[-1]=''${argv[-1]%%/##}
        fi
        __zoxide_z "$@"
      }
    '';
  };
  home.sessionVariables._ZO_FZF_OPTS = lib.concatStringsSep " " (
    config.programs.fzf.defaultOptions
    ++ lib.mapAttrsToList (name: value: "--color=${name}:${value}") config.programs.fzf.colors
    ++ [
      "--no-multi"
      "--scheme=history"
      "--bind=ctrl-f:jump,jump:accept"
    ]
  );
}
