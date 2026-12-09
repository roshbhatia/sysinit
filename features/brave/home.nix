{
  config,
  lib,
  pkgs,
  ...
}:
let
  colors = (import ../theme/colors.nix { inherit lib; }).colorsOf config;
  searchEngines = import ./search-engines.nix;
  theme = import ./theme.nix;
in
{
  options.sysinit.brave.extraExtensionIds = lib.mkOption {
    type = lib.types.listOf (lib.types.strMatching "[a-p]{32}");
    default = [ ];
    description = "Additional Chrome Web Store extension IDs for Brave.";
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
        "brave/new-tab.html".text = ''
          <!doctype html>
          <html lang="en">
            <head>
              <meta charset="utf-8">
              <title>New Tab</title>
              <style>
                html {
                  color-scheme: dark;
                  background-color: ${theme.newTabBackground};
                }
              </style>
            </head>
            <body></body>
          </html>
        '';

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
          searchEngines = lib.concatMapStringsSep "\n" (
            engine:
            "${engine.shortcut}: ${lib.replaceStrings [ "{searchTerms}" ] [ "%s" ] engine.url} ${engine.name}"
          ) searchEngines;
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
