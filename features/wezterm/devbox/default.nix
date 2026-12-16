{ pkgs, lib }:
let
  command = pkgs.writeShellApplication {
    name = "devbox-picker";
    runtimeInputs = [ pkgs.namespace-devbox ];
    text = ''
      export PATH="$PATH:${lib.makeBinPath [ pkgs.namespace-cli ]}"
      exec ${lib.getExe pkgs.nushell} --no-config-file --stdin ${./provider.nu} ${lib.getExe pkgs.ere}
    '';
  };
in
pkgs.writeText "devbox-picker.json" (
  builtins.toJSON {
    version = "provider/v1";
    kind = "picker";
    name = "devbox";
    description = "Attach to Namespace terminals or resume a saved conversation";
    command = [ (lib.getExe command) ];
    defaults.timeout = "15s";
    actions =
      lib.genAttrs
        [
          "provider.validate"
          "picker.describe"
          "picker.list"
          "picker.open"
          "agent-center.discover"
          "agent-center.terminal"
        ]
        (description: {
          inherit description;
        });
  }
)
