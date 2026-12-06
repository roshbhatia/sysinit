{
  lib,
  theme ? true,
  ...
}:
let
  inherit (lib) mkOption types;
in
{
  options.sysinit.theme = {
    enable = mkOption {
      type = types.bool;
      readOnly = true;
      default = theme;
      description = ''
        Whether stylix computes this host's palette.

        This drives `stylix.enable`, so turning it off stops the thing that
        derives colors rather than only hiding the result. Programs whose config
        is themed either way then read the neutral base16 default written down in
        `features/theme/colors.nix`, and the three that can drop their
        themed section entirely do so.

        The point of the flag is that the modules evaluate at all without stylix,
        which is what a standalone home configuration needs. It is not a second
        color scheme.
      '';
    };

    base16Scheme = mkOption {
      type = types.either types.str (types.attrsOf types.str);
      default = "catppuccin-mocha";
      description = ''
        Base16 scheme. Accepts either:
        - a string: name of a scheme in the pinned Tinted Theming source (e.g. "gruvbox-dark-hard")
        - an attrset: handmade scheme with `base00`..`base0F` keys (hex without `#`)
          plus optional `scheme`/`author` metadata, fed straight to stylix's
          `mkSchemeAttrs`.
      '';
    };

    appearance = mkOption {
      type = types.enum [
        "light"
        "dark"
      ];
      default = "dark";
      description = "Appearance mode (light or dark) — sets Stylix polarity";
    };

    font = {
      sansSerif = mkOption {
        type = types.str;
        default = "IBM Plex Sans";
        description = "Proportional sans serif font for document and website text";
      };

      serif = mkOption {
        type = types.str;
        default = "Source Serif 4";
        description = "Proportional serif font for reading";
      };

      monospace = mkOption {
        type = types.str;
        default = "TX-02";
        description = "Monospace font for interfaces, terminals, and code";
      };

      size = mkOption {
        type = types.float;
        default = 11.0;
        description = "Base font size for UI elements (sketchybar etc); tune per-font as metrics vary";
      };

      icons = mkOption {
        type = types.str;
        default = "Symbols Nerd Font Mono";
        description = "Icon font family for sketchybar nerd glyphs; set to monospace to share vertical metrics";
      };

      iconYOffset = mkOption {
        type = types.int;
        default = 0;
        description = "Vertical offset for icon glyphs in sketchybar (positive = up in sketchybar coords)";
      };

      labelYOffset = mkOption {
        type = types.int;
        default = 0;
        description = "Vertical offset for label text in sketchybar (positive = up in sketchybar coords)";
      };

      separatorYOffset = mkOption {
        type = types.int;
        default = 0;
        description = "Vertical offset for separator glyphs in sketchybar; independent of iconYOffset since large separator fonts have different baselines";
      };

      iconSize = mkOption {
        type = types.float;
        default = 0.0;
        description = "Icon glyph font size override (0 = auto-derive from font.size; NerdFont glyphs often sit high in the em-square so reducing this centers them)";
      };

      symbols = mkOption {
        type = types.str;
        default = "Symbols Nerd Font";
        readOnly = true;
        description = "Fallback font for nerd font glyphs (always Symbols Nerd Font)";
      };
    };

    transparency = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = "Whether to enable transparency effects";
      };

      opacity = mkOption {
        type = types.float;
        default = 0.9;
        description = "Opacity level for transparency effects";
      };

      blur = mkOption {
        type = types.int;
        default = 80;
        description = "Background blur amount";
      };
    };
  };

}
