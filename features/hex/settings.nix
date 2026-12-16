{ lib, customWords }:
lib.mapAttrs (_: lib.replaceStrings [ "cmd" "alt" "enter" ] [ "command" "option" "return" ]) (
  import ./shortcuts.nix
)
// lib.optionalAttrs (customWords != [ ]) {
  # Hex 3.8.1 merges these terms with the user's vocabulary and its “sounds like” spellings.
  "transcription.recognition_hints" = lib.concatStringsSep ", " (lib.unique customWords);
}
