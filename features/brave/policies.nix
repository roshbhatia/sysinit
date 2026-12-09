{ config, lib }:
let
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
  BraveLocalAIEnabled = false;
  BraveNewsDisabled = true;
  BraveP3AEnabled = false;
  BravePlaylistEnabled = false;
  BraveRewardsDisabled = true;
  BraveSpeedreaderEnabled = false;
  BraveStatsPingEnabled = false;
  BraveTalkDisabled = true;
  BraveVPNDisabled = true;
  BraveWalletDisabled = true;
  BraveWaybackMachineEnabled = false;
  BraveWebDiscoveryEnabled = false;
  DefaultSearchProviderEnabled = true;
  DefaultSearchProviderName = "Google";
  DefaultSearchProviderSearchURL = "https://www.google.com/search?q={searchTerms}";
  NewTabPageLocation = "file://${config.xdg.configHome}/brave/new-tab.html";
  RestoreOnStartup = 1;
  SearchSuggestEnabled = false;
  ShowHomeButton = false;
  SiteSearchSettings = import ./search-engines.nix;
  TorDisabled = true;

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
