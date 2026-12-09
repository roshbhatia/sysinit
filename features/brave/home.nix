{
  config,
  lib,
  pkgs,
  ...
}:
let
  colors = (import ../theme/colors.nix { inherit lib; }).colorsOf config;
  wallpaper = config.sysinit.brave.newTabWallpaper;
in
{
  options.sysinit.brave = {
    extraExtensionIds = lib.mkOption {
      type = lib.types.listOf (lib.types.strMatching "[a-p]{32}");
      default = [ ];
      description = "Additional Chrome Web Store extension IDs for Brave.";
    };

    newTabWallpaper = lib.mkOption {
      type = lib.types.nullOr (lib.types.strMatching "/.+");
      default = null;
      description = "Absolute path to the local wallpaper for Brave’s managed new tab page.";
    };
  };

  config = {
    programs.brave.enable = true;

    xdg = {
      mimeApps = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
        enable = true;
        defaultApplications = lib.genAttrs [
          "text/html"
          "x-scheme-handler/http"
          "x-scheme-handler/https"
        ] (_: [ "brave-browser.desktop" ]);
      };

      configFile = {
        "brave/new-tab.html" = lib.mkIf (wallpaper != null) {
          text = ''
            <!doctype html>
            <html lang="en">
              <head>
                <meta charset="utf-8">
                <title>New Tab</title>
                <style>
                  html {
                    color-scheme: dark;
                    background: #${colors.base00} center / cover no-repeat fixed;
                    background-image: linear-gradient(#${colors.base00}80, #${colors.base00}80), url("new-tab-wallpaper");
                  }
                </style>
              </head>
              <body></body>
            </html>
          '';
        };
        "brave/new-tab-wallpaper" = lib.mkIf (wallpaper != null) {
          source = config.lib.file.mkOutOfStoreSymlink wallpaper;
        };

        "brave/vimium-settings.json".text = builtins.toJSON {
          settingsVersion = "2.4.1";
          newTabDestination = "browserNewTabPage";
          keyMappings = ''
            unmap <a-p>
            unmap <a-m>
            map d scrollPageDown
            map u scrollPageUp
            map <space><space> Vomnibar.activate
            map <space>w removeTab
            map <space>ff Vomnibar.activate
            map <space>fs Vomnibar.activate
            map <space>tn nextTab
            map <space>tp previousTab
            map <space>tt Vomnibar.activateInNewTab
            map <space>tu restoreTab
            map <space>td duplicateTab
            map <space>ti togglePinTab
            map <space>tm toggleMuteTab
            map <space>v moveTabToNewWindow
            map <space>? showHelp
          '';
          searchEngines = ''
            np: https://search.nixos.org/packages?type=packages&query=%s Nix Packages
            no: https://search.nixos.org/options?channel=unstable&query=%s Nix Options
            gh: https://github.com/search?q=%s GitHub
          '';
          userDefinedLinkHintCss = ''
            div > .vimiumHintMarker {
              background: #${colors.base02};
              border: 1px solid #${colors.base0D};
            }
            div > .vimiumHintMarker span {
              color: #${colors.base05};
              font-family: ${builtins.toJSON config.sysinit.theme.font.monospace}, monospace;
            }
            div > .vimiumHintMarker > .matchingCharacter {
              color: #${colors.base0D};
            }
          '';
        };
      };
    };
  };
}
