{
  pkgs,
  lib,
  center ? false,
}:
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
pkgs.writeText (if center then "devbox-agent-center.json" else "devbox-picker.json") (
  builtins.toJSON (
    {
      version = "provider/v1";
      name = "devbox";
      description = "Attach to Namespace terminals or resume a saved conversation";
      command = [ (lib.getExe command) ];
      defaults.timeout = "15s";
      actions =
        lib.genAttrs
          (
            [ "provider.validate" ]
            ++ (
              if center then
                [
                  "agent-center.discover"
                  "agent-center.terminal"
                ]
              else
                [
                  "picker.describe"
                  "picker.list"
                  "picker.open"
                ]
            )
          )
          (description: {
            inherit description;
          });
    }
    // lib.optionalAttrs (!center) { kind = "picker"; }
  )
)
