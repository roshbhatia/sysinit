{ config, lib }:
let
  colors = (import ../theme/colors.nix { inherit lib; }).colorsOf config;
  updateUrl = "https://clients2.google.com/service/update2/crx";
  extensions = [
    "aeblfdkhhhdcdjpifhhbdiojplfjncoa" # 1Password
    "cnjifjpddelmedmihgijeibhnjfabmlf" # Obsidian Web Clipper
    "dbepggeogbaibhgnhhndojpepiihcmeb" # Vimium
    "dneaehbmnbhcippjikoajpoabadpodje" # Old Reddit Redirect
    "hlepfoohegkhhmjieoechaddaejaokhf" # Refined GitHub
    "kbmfpngjjgdllneeigpgjifpgocmfgmb" # Reddit Enhancement Suite
    "ldpochfccmkkmhdbclfhpagapcfdljkj" # Decentraleyes
    "mnjggcdmjocbbbhaepdhchncahnbgone" # SponsorBlock
  ]
  ++ config.sysinit.brave.extraExtensionIds;
in
{
  BookmarkBarEnabled = false;
  BraveAIChatEnabled = false;
  BraveNewsDisabled = true;
  BraveRewardsDisabled = true;
  BraveTalkDisabled = true;
  BraveVPNDisabled = true;
  BraveWalletDisabled = true;
  BrowserThemeColor = "#${colors.base00}";
  DefaultSearchProviderEnabled = true;
  DefaultSearchProviderName = "Google";
  DefaultSearchProviderSearchURL = "https://www.google.com/search?q={searchTerms}";
  RestoreOnStartup = 1;
  SearchSuggestEnabled = false;
  ShowHomeButton = false;

  ExtensionSettings = lib.genAttrs extensions (
    id:
    {
      installation_mode = "force_installed";
      update_url = updateUrl;
    }
    // lib.optionalAttrs (id == "aeblfdkhhhdcdjpifhhbdiojplfjncoa") {
      toolbar_pin = "force_pinned";
    }
  );
}
// lib.optionalAttrs (config.sysinit.brave.newTabWallpaper != null) {
  NewTabPageLocation = "file://${config.xdg.configHome}/brave/new-tab.html";
}
