{
  config,
  lib,
  pkgs,
  ...
}:

let
  contentStyles =
    lib.mapAttrsToList
      (
        name: profile:
        let
          directory = "Library/Application Support/Firefox/Profiles/${profile.path}/chrome";
        in
        {
          inherit directory;
          target = "${directory}/userContent.css";
          source = pkgs.writeText "firefox-${name}-userContent.css" profile.userContent;
        }
      )
      (
        lib.filterAttrs (
          _: profile: profile.userContent != null && profile.userContent != ""
        ) config.programs.firefox.profiles
      );

  firefoxWrapper =
    pkgs.runCommand "firefox-homebrew-wrapper"
      {
        pname = "firefox";
        version = "homebrew";
      }
      ''
        mkdir -p $out/bin
        cat > $out/bin/firefox <<EOF
        #!/bin/sh
        exec /Applications/Firefox.app/Contents/MacOS/firefox "\$@"
        EOF
        chmod +x $out/bin/firefox
      '';
in
{
  imports = [
    ../../../features/firefox/home.nix
  ];

  programs.firefox.package = firefoxWrapper // {
    override = _args: firefoxWrapper;
  };

  # Firefox's content sandbox can read the profile copy of the stylesheet.
  home.file = lib.listToAttrs (
    map (style: lib.nameValuePair style.target { enable = false; }) contentStyles
  );

  home.activation.installFirefoxContentStyles = lib.hm.dag.entryAfter [ "linkGeneration" ] (
    lib.concatMapStringsSep "\n" (style: ''
      run /bin/mkdir -p ${lib.escapeShellArg "${config.home.homeDirectory}/${style.directory}"}
      run /usr/bin/install -m 644 ${style.source} ${lib.escapeShellArg "${config.home.homeDirectory}/${style.target}"}
    '') contentStyles
  );
}
