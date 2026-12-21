{
  lib,
  colors,
  appearance,
}:
let
  channels =
    value:
    map (offset: lib.fromHexString (lib.substring offset 2 value)) [
      0
      2
      4
    ];

  # Moves `percent` of the way from one base16 color to another.
  mix =
    from: to: percent:
    "#"
    + lib.concatStrings (
      lib.zipListsWith (
        a: b:
        lib.toLower (
          lib.fixedWidthString 2 "0" (lib.toHexString ((a * (100 - percent) + b * percent + 50) / 100))
        )
      ) (channels colors.${from}) (channels colors.${to})
    );

  # OpenCode blends some surfaces with the background and ignores its alpha, so the
  # clear color keeps the channels of base00: `transparent` blends as black.
  clear = "#${colors.base00}00";

  steps = [
    "100"
    "200"
    "300"
    "400"
    "500"
    "600"
    "700"
    "800"
    "900"
  ];

  # A scale runs from the text end at 100 to the background end at 900.
  scale = mixes: lib.listToAttrs (lib.zipListsWith lib.nameValuePair steps mixes);

  gray = scale (
    map (mix "base05" "base00") [
      0
      30
      50
      72
      80
      87
      92
      95
      100
    ]
  );

  # 400 is the base16 color itself.
  hue =
    name:
    scale (
      map (mix name "base05") [
        80
        50
        25
        0
      ]
      ++ map (mix name "base00") [
        40
        70
        82
        90
        95
      ]
    );
in
{
  "$schema" = "https://opencode.ai/theme.json";

  base = {
    categorical = [
      "blue"
      "purple"
      "green"
      "orange"
      "red"
    ];

    text = {
      base = "$hue.neutral.100";
      muted = "$hue.neutral.300";
      action = {
        primary = {
          base = "$text.base";
          "$disabled" = "$text.muted";
          "$focused" = "$text.base";
          "$selected" = "$hue.interactive.400";
        };
        secondary = {
          base = "$text.muted";
          "$hovered" = "$text.base";
          "$focused" = "$hue.interactive.200";
        };
        destructive = {
          base = "$hue.neutral.900";
          "$disabled" = "$text.muted";
        };
      };
      formfield = {
        base = "$text.base";
        "$hovered" = "$hue.interactive.400";
        "$focused" = "$hue.interactive.400";
        "$pressed" = "$hue.interactive.400";
        "$disabled" = "$text.muted";
        "$selected" = "$hue.interactive.400";
      };
      feedback = {
        error.base = "$hue.red.400";
        warning.base = "$hue.yellow.400";
        success.base = "$hue.green.400";
        info.base = "$hue.blue.400";
      };
    };

    # The terminal's own background shows through whatever does not float.
    background = {
      base = clear;
      raised = {
        base = clear;
        # Completion menus open over the transcript.
        high = "$hue.neutral.800";
        max = "$hue.neutral.700";
      };
      action = {
        primary = {
          base = clear;
          "$hovered" = "$hue.neutral.700";
          "$focused" = "$hue.interactive.600";
          "$selected" = clear;
        };
        secondary.base = clear;
        destructive.base = "$hue.red.400";
      };
      formfield.base = "$background.base";
      feedback = {
        error.base = "$background.base";
        warning.base = "$background.base";
        success.base = "$background.base";
        info.base = "$background.base";
      };
    };

    border.base = "$hue.neutral.400";
    scrollbar.base = "$hue.neutral.300";

    diff = {
      text = {
        added = "$hue.green.400";
        removed = "$hue.red.400";
        context = "$hue.neutral.300";
        hunkHeader = "$hue.neutral.300";
      };
      background = {
        added = "$hue.green.800";
        removed = "$hue.red.800";
        context = clear;
      };
      highlight = {
        added = "$hue.green.300";
        removed = "$hue.red.300";
      };
      lineNumber = {
        text = "$hue.neutral.300";
        background = {
          added = "$hue.green.700";
          removed = "$hue.red.700";
        };
      };
    };

    syntax = {
      comment = "$hue.neutral.300";
      keyword = "$hue.purple.400";
      function = "$hue.blue.400";
      variable = "$hue.red.400";
      string = "$hue.green.400";
      number = "$hue.orange.400";
      type = "$hue.yellow.400";
      operator = "$hue.cyan.400";
      punctuation = "$hue.neutral.100";
    };

    markdown = {
      text = "$hue.neutral.100";
      heading = "$hue.purple.400";
      link = "$hue.blue.400";
      linkText = "$hue.cyan.400";
      code = "$hue.green.400";
      blockQuote = "$hue.yellow.400";
      emphasis = "$hue.yellow.400";
      strong = "$hue.orange.400";
      horizontalRule = "$hue.neutral.400";
      listItem = "$hue.blue.400";
      listEnumeration = "$hue.cyan.400";
      image = "$hue.blue.400";
      imageText = "$hue.cyan.400";
      codeBlock = "$hue.neutral.100";
    };

    # A dialog covers the whole transcript, so every surface in it is filled.
    "@dialog".background = {
      base = "$hue.neutral.800";
      raised = {
        base = "$hue.neutral.700";
        high = "$hue.neutral.600";
        max = "$hue.neutral.500";
      };
      action = {
        primary."$hovered" = "$background.raised.max";
        secondary."$hovered" = "$background.raised.max";
      };
    };
  };

  ${appearance}.hue = {
    inherit gray;
    red = hue "base08";
    orange = hue "base09";
    yellow = hue "base0A";
    green = hue "base0B";
    cyan = hue "base0C";
    blue = hue "base0D";
    purple = hue "base0E";
    accent = "$hue.blue";
    interactive = "$hue.blue";
    neutral = "$hue.gray";
  };
}
