{
  config,
  lib,
  pkgs,
  ...
}:
let
  colors = (import ../theme/colors.nix { inherit lib; }).colorsOf config;
  searchEngines = import ./search-engines.nix;
  wallpaper = config.stylix.image or null;
  preferences =
    map
      (family: {
        path = [
          "webkit"
          "webprefs"
          "fonts"
          family
          "Zyyy"
        ];
        value = config.sysinit.theme.font.monospace;
      })
      [
        "standard"
        "sansserif"
        "fixed"
      ]
    ++ [
      {
        path = [
          "browser"
          "theme"
          "color_scheme2"
        ];
        # Chromium BrowserColorScheme: 1 is light, 2 is dark.
        value = if config.sysinit.theme.appearance == "dark" then 2 else 1;
      }
      {
        path = [
          "brave"
          "tabs"
          "vertical_tabs_enabled"
        ];
        value = true;
      }
      {
        path = [
          "brave"
          "location_bar_is_wide"
        ];
        value = true;
      }
    ]
    ++
      map
        (button: {
          path = [
            "brave"
            "show_${button}_button"
          ];
          value = false;
        })
        [
          "bookmarks"
          "side_panel"
          "screenshot"
        ];
  rgb =
    name:
    map (offset: lib.fromHexString (lib.substring offset 2 colors.${name})) [
      0
      2
      4
    ];
in
{
  options.sysinit.brave.extraExtensionIds = lib.mkOption {
    type = lib.types.listOf (lib.types.strMatching "[a-p]{32}");
    default = [ ];
    description = "Additional Chrome Web Store extension IDs for Brave.";
  };

  config = {
    programs.brave = {
      enable = true;
      # Linux launches go through this wrapper; macOS Dock launches pass no flags, so both extensions are loaded by hand there.
      commandLineArgs = lib.mkIf pkgs.stdenv.hostPlatform.isLinux [
        "--load-extension=${config.xdg.configHome}/brave/theme,${config.xdg.configHome}/brave/new-tab"
      ];
    };

    # Brave rewrites Preferences from memory on exit, so a switch made while it runs applies at the next one.
    sysinit.managedFiles.brave-preferences = {
      path =
        if pkgs.stdenv.hostPlatform.isDarwin then
          "Library/Application Support/BraveSoftware/Brave-Browser/Default/Preferences"
        else
          ".config/BraveSoftware/Brave-Browser/Default/Preferences";
      capture = false;
      createIfMissing = false;
      content = lib.foldl' lib.recursiveUpdate { } (
        map (preference: lib.setAttrByPath preference.path preference.value) preferences
      );
      enforce = map (preference: preference.path) preferences;
    };

    xdg = {
      mimeApps = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
        enable = true;
        defaultApplications = lib.genAttrs [
          "text/html"
          "x-scheme-handler/http"
          "x-scheme-handler/https"
        ] (_: [ "brave-browser.desktop" ]);
      };

      configFile =
        lib.mapAttrs' (name: text: lib.nameValuePair "brave/new-tab/${name}" { inherit text; }) (
          import ./new-tab.nix {
            inherit colors searchEngines wallpaper;
            inherit (config.sysinit.theme) appearance;
            font = config.sysinit.theme.font.monospace;
            defaultSearchUrl = (import ./policies.nix { inherit config lib; }).DefaultSearchProviderSearchURL;
          }
        )
        // {
          "brave/new-tab/new-tab-wallpaper" = lib.mkIf (wallpaper != null) { source = wallpaper; };

          # The BrowserThemeColor policy would block this theme.
          "brave/theme/manifest.json".text = builtins.toJSON {
            manifest_version = 3;
            name = "sysinit";
            version = "1.0";
            theme.colors = {
              frame = rgb "base00";
              frame_inactive = rgb "base00";
              background_tab = rgb "base00";
              background_tab_inactive = rgb "base00";
              toolbar = rgb "base01";
              toolbar_text = rgb "base05";
              toolbar_button_icon = rgb "base05";
              tab_text = rgb "base05";
              tab_background_text = rgb "base04";
              tab_background_text_inactive = rgb "base03";
              bookmark_text = rgb "base05";
              omnibox_background = rgb "base02";
              omnibox_text = rgb "base05";
              ntp_background = rgb "base00";
              ntp_text = rgb "base05";
              ntp_link = rgb "base0D";
            };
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
