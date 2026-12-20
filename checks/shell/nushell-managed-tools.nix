{ lib, pkgs }:
let
  nushellLib = import ../../features/nushell/lib.nix { inherit lib; };
  managedProfile = pkgs.buildEnv {
    name = "nushell-managed-tools-profile";
    paths = [ pkgs.jq ];
    pathsToLink = [ "/bin" ];
  };

  userShims = pkgs.runCommand "nushell-unmanaged-tool-shims" { } ''
    mkdir -p "$out/bin"
    printf '#!${pkgs.runtimeShell}\nprintf "unmanaged %%s\\n" "$0"\n' > "$out/bin/jq"
    chmod +x "$out/bin/jq"
  '';
in
(import ../lib/native.nix { inherit pkgs; }) {
  name = "nushell-managed-tools";
  commands = [
    [
      "nu"
      "--no-config-file"
      "-c"
      ''

        use std/util "path add"
        $env.PATH = ["${userShims}/bin"]
        ${nushellLib.pathAdd [
          "${managedProfile}/bin"
          "${pkgs.coreutils}/bin"
        ]}

        let expected = ["${managedProfile}/bin" "${pkgs.coreutils}/bin" "${userShims}/bin"]
        if ($env.PATH | take 3) != $expected {
          error make {msg: "managed path order mismatch"}
        }

        let jq = (which jq | first | get path | into string)
        if $jq != "${managedProfile}/bin/jq" {
          error make {msg: $"jq resolved to ($jq)"}
        }

      ''
    ]
  ];
}
