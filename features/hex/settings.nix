{ lib, customWords }:
lib.mapAttrs (
  _: lib.replaceStrings [ "cmd" "alt" "enter" "grave" ] [ "command" "option" "return" "`" ]
) (import ./shortcuts.nix)
// {
  "labs.second_dictation_shortcut" = true;
  shortcut_mode = "toggle";
}
// lib.optionalAttrs (customWords != [ ]) {
  # Hex 3.8.1 merges these terms with the user's vocabulary and its “sounds like” spellings.
  "transcription.recognition_hints" = lib.concatStringsSep ", " (lib.unique customWords);
}
