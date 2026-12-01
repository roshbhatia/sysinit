{ lib }:
let

  hostOf = url: builtins.head (lib.splitString "/" (lib.removePrefix "https://" url));

  cachix = {
    url = "https://roshbhatia.cachix.org";
    publicKey = "roshbhatia.cachix.org-1:K7Kq2esJYhrV/aCH8Xl7h54y8NULg/k+7WkObNT9VDk=";
  };
  nixosCache.url = "https://cache.nixos.org";

  installer = {
    url = "https://install.determinate.systems/nix/tag/v3.24.3/nix-installer-x86_64-linux";
    sha256 = "795f001c671068eabb3e4d321419fbd4f290531f01b3220ca7661061cfcd39ec";

    flags = [
      "--init"
      "none"
      "--no-confirm"
      "--extra-conf"
      "sandbox = false"
    ];
  };

  repository = "https://github.com/roshbhatia/sysinit.git";

  egressImplicit = [
    "api.github.com"
    "codeload.github.com"
    "channels.nixos.org"
    "releases.nixos.org"
  ];

  scriptUrls = [
    installer.url
    repository
    cachix.url
    nixosCache.url
  ];
in
{
  inherit
    cachix
    nixosCache
    installer
    hostOf
    scriptUrls
    repository
    ;

  substituters = [
    cachix.url
    nixosCache.url
  ];

  binDir = "/usr/local/bin";
  setupScript = "hack/cloud-setup.sh";

  egressAllowlist = map hostOf scriptUrls ++ egressImplicit;

  cursor = {
    name = "sysinit-cloud-tools";
    egressMode = "default_with_network_settings";
  };
}
