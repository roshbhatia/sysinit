{ lib, ... }:

{
  security.sudo.extraConfig = lib.mkForce "";
  system.defaults.LaunchServices.LSQuarantine = lib.mkForce null;
}
