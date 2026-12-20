{
  config,
  lib,
  pkgs,
  ...
}:

let
  interfaceFont = config.sysinit.theme.font.sansSerif;

  # manifestId lets Home Manager name the plugin directory without reading the manifest at eval time.
  releasePlugin =
    {
      id,
      repo,
      version,
      hashes,
    }:
    pkgs.linkFarm "obsidian-plugin-${id}-${version}" (
      lib.mapAttrsToList (name: hash: {
        inherit name;
        path = pkgs.fetchurl {
          url = "https://github.com/${repo}/releases/download/${version}/${name}";
          inherit hash;
        };
      }) hashes
    )
    // {
      manifestId = id;
    };

  communityPlugins = map releasePlugin [
    {
      id = "obsidian-git";
      repo = "Vinzent03/obsidian-git";
      version = "2.45.0";
      hashes = {
        "main.js" = "sha256-UlTrAOA0C8UQQOw12QvbtWsKg40y0Qe9JZyp1qic79c=";
        "manifest.json" = "sha256-eyrRjL134Ze5g+ZDodhQUu2DHmciWYBaZdZG81dI4uM=";
        "styles.css" = "sha256-+6XViRWwNPmhZmLHXr6o7h3xuh1EQa8LAimB1ZgnuzY=";
      };
    }
    {
      id = "obsidian-importer";
      repo = "obsidianmd/obsidian-importer";
      version = "3.2.0";
      hashes = {
        "main.js" = "sha256-w6oCfuTOFDGtGm/GmYZeXnb0kxGlvycIjzpaCa6vSlM=";
        "manifest.json" = "sha256-SDytM9pWr8dBoTLpoc4CTnRyQMY9SItoIaKoINSb23Y=";
        "styles.css" = "sha256-13Q5W51OgfKDdEltCjJ6Z6br5HrjBbRarxqxAvRqqd0=";
      };
    }
    {
      id = "table-editor-obsidian";
      repo = "tgrosinger/advanced-tables-obsidian";
      version = "0.23.2";
      hashes = {
        "main.js" = "sha256-z13U3b3evvaMyZzZOog+M4lcfxI9BLxdEQbqbjOLp5E=";
        "manifest.json" = "sha256-aYtPd0ReB9iH8zRQ6vUzoo4Jm3tIP2QvqIM2L/vY/+k=";
        "styles.css" = "sha256-I/ow128Rf9PRYkxMLm3e2r+AmSOZawU0iV+CVOpqOfc=";
      };
    }
    {
      id = "obsidian-vimrc-support";
      repo = "esm7/obsidian-vimrc-support";
      version = "0.10.2";
      hashes = {
        "main.js" = "sha256-aGNzThnu8lBeBUJQyoIbxTL21iceb1AXKx6KBHNObOI=";
        "manifest.json" = "sha256-st5aS+ORuI69konjgVYtFJGlh5ef0Iu9pqf/Ub4n0FY=";
      };
    }
  ];

  nicerCheckboxes =
    builtins.replaceStrings
      [ "@checkboxIcon@" ]
      [
        (lib.escapeURL (builtins.readFile ./snippets/nicer-checkboxes-check.svg))
      ]
      (builtins.readFile ./snippets/nicer-checkboxes.css.tmpl);

  snippets = {
    "bullet-point-relationship-lines".source = ./snippets/bullet-point-relationship-lines.css;
    "smaller-scrollbar".source = ./snippets/smaller-scrollbar.css;
    "enlarge-image-on-hover".source = ./snippets/enlarge-image-on-hover.css;
    "nicer-checkboxes".text = nicerCheckboxes;
    "bigger-link-popup-preview".source = ./snippets/bigger-link-popup-preview.css;
    "image-cards".source = ./snippets/image-cards.css;
    "readable-layout".source = ./snippets/readable-layout.css;
  };
in
{
  # extraFiles targets resolve under <vault>/.obsidian; vimrc-support reads the vault root.
  home.file."orgfiles/.obsidian.vimrc".source = ./obsidian.vimrc;

  # Notes are personal prose, so the vault checks AI tells only, not the technical-manual styles.
  home.file."orgfiles/.vale.ini".text = ''
    StylesPath = ${pkgs.vale-styles}/styles
    MinAlertLevel = suggestion

    [*.md]
    BasedOnStyles = Slop
    Sysinit.EmDash = YES
    Sysinit.Emoji = YES
  '';

  programs.obsidian = {
    enable = true;

    vaults = {
      MainVault = {
        enable = true;
        target = "orgfiles";

        settings = {
          app = {
            "vim-mode" = true;
          };

          appearance = {
            baseFontSize = 16;
            interfaceFontFamily = interfaceFont;
            monospaceFontFamily = config.sysinit.theme.font.monospace;
            textFontFamily = config.sysinit.theme.font.serif;
          };

          cssSnippets =
            config.programs.obsidian.defaultSettings.cssSnippets
            ++ lib.mapAttrsToList (name: value: { inherit name; } // value) snippets;

          inherit communityPlugins;
        };
      };
    };
  };
}
