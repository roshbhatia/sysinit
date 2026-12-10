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

  profilesIni = "${config.programs.firefox.configPath}/profiles.ini";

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

  # Firefox's content sandbox can read a profile copy of userContent.css, and Firefox
  # rewrites profiles.ini at startup, reporting "Changes not saved" when it is read-only.
  home = {
    file =
      lib.listToAttrs (map (style: lib.nameValuePair style.target { enable = false; }) contentStyles)
      // {
        ${profilesIni}.enable = false;
      };

    activation = {
      installFirefoxProfilesIni = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        run /bin/rm -f ${lib.escapeShellArg "${config.home.homeDirectory}/${profilesIni}"}
        run /usr/bin/install -m 644 ${
          config.home.file.${profilesIni}.source
        } ${lib.escapeShellArg "${config.home.homeDirectory}/${profilesIni}"}
      '';

      installFirefoxContentStyles = lib.hm.dag.entryAfter [ "linkGeneration" ] (
        lib.concatMapStringsSep "\n" (style: ''
          run /bin/mkdir -p ${lib.escapeShellArg "${config.home.homeDirectory}/${style.directory}"}
          run /usr/bin/install -m 644 ${style.source} ${lib.escapeShellArg "${config.home.homeDirectory}/${style.target}"}
        '') contentStyles
      );
    };
  };
}
