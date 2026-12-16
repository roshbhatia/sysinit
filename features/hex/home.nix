{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.sysinit.hex;
  cli = "/Applications/Hex.app/Contents/MacOS/hex";
  settings = import ./settings.nix {
    inherit lib;
    inherit (cfg) customWords;
  };
  payload = pkgs.sysinit.writeJSON "hex-dictation-settings.json" settings;
in
{
  options.sysinit.hex = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = pkgs.stdenv.hostPlatform.isDarwin;
      description = "Configure Hex dictation shortcuts and vocabulary when the macOS app is installed.";
    };
    customWords = lib.mkOption {
      type = lib.types.listOf (lib.types.addCheck lib.types.nonEmptyStr (word: !lib.hasInfix "," word));
      default = [ ];
      description = "Words and phrases to add to Hex's vocabulary. Each term must be free of commas.";
    };
  };

  config = lib.mkIf (pkgs.stdenv.hostPlatform.isDarwin && cfg.enable) {
    sysinit.hex.customWords = import ./vocabulary.nix;
    home.activation.hexDictation = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      if [ -x ${cli} ]; then
        run ${cli} settings apply ${payload}
      fi
    '';
  };
}
