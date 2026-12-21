{
  lib,
  config,
  ...
}:
let
  themeLib = import ../theme/colors.nix { inherit lib; };
  themeColors = themeLib.colorsOf config;
  ompColors = {
    primary = "#${themeColors.base0D}";
    muted = "#${themeColors.base03}";
    error = "#${themeColors.base08}";
    accent = "#${themeColors.base0E}";
    info = "#${themeColors.base0D}";
  };
  palette = {
    inherit (ompColors) primary;
    muted = "p:primary";
    inherit (ompColors) error;
    inherit (ompColors) accent;
    inherit (ompColors) info;
  };
in
{
  # Claude Code's status line; harnesses/claude runs `oh-my-posh claude` with it.
  xdg.configFile."oh-my-posh/claude.json".text = builtins.toJSON {
    version = 3;
    inherit palette;
    blocks = [
      {
        alignment = "left";
        type = "prompt";
        segments = [
          {
            foreground = "p:accent";
            style = "plain";
            template = "{{ .Model.DisplayName }}";
            type = "claude";
          }
          {
            foreground = "p:info";
            style = "plain";
            # The percentage is null until the first response; print nothing then.
            template = "{{ if .ContextWindow.UsedPercentage }} {{ .TokenUsagePercent }}% ctx{{ end }}";
            type = "claude";
          }
          {
            foreground = "p:info";
            properties = {
              branch_icon = "";
            };
            style = "plain";
            template = " <p:accent>git</>({{ .HEAD }})";
            type = "git";
          }
        ];
      }
    ];
  };

  programs.oh-my-posh = {
    enable = true;
    enableFishIntegration = true;

    enableNushellIntegration = false;
    enableZshIntegration = true;

    settings = {
      "$schema" = "https://raw.githubusercontent.com/JanDeDobbeleer/oh-my-posh/main/themes/schema.json";
      console_title_template = "{{ .Folder }}";
      inherit palette;
      blocks = [
        {
          alignment = "left";
          segments = [
            {
              foreground = "p:accent";
              style = "plain";
              template = "{{ .UserName }}";
              type = "session";
            }
            {
              foreground = "p:info";
              style = "plain";
              template = "@[";
              type = "session";
            }
            {
              foreground = "p:accent";
              style = "plain";
              template = "{{.HostName}}";
              type = "path";
            }
            {
              foreground = "p:info";
              style = "plain";
              template = "] ➜";
              type = "session";
            }
            {
              foreground = "p:info";
              properties = {
                style = "agnoster_short";
              };
              style = "plain";
              template = " {{ .Path }} ";
              type = "path";
            }
            {
              foreground = "p:info";
              properties = {
                branch_icon = "";
              };
              style = "plain";
              template = "<p:accent>git</>({{ .HEAD }}) ";
              type = "git";
            }
            {
              foreground = "p:accent";
              style = "plain";
              template = "󱄅 ({{ .Type }}) ";
              type = "nix-shell";
            }
          ];
          type = "prompt";
        }
      ];
      final_space = true;
      version = 3;
    };
  };
}
