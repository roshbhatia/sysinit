{
  config,
  hostName,
  lib,
  pkgs,
  ...
}:
let
  personal = import ../personal.nix;

  sshDirectory = "${config.user.home}/.ssh";
  hostKey = "${sshDirectory}/ssh_host_ed25519_key";
  authorizedKeys = pkgs.writeText "arda-authorized-keys" (lib.concatLines personal.authorizedKeys);
  # Android forbids unprivileged binds below port 1024.
  # The authorized keys file is a read-only store path whose parent directories Nix owns.
  sshdConfig = pkgs.writeText "arda-sshd-config" ''
    Port 8022
    HostKey ${hostKey}
    PidFile ${sshDirectory}/sshd.pid
    AuthorizedKeysFile ${authorizedKeys}
    StrictModes no
    PasswordAuthentication no
    KbdInteractiveAuthentication no
    AllowUsers ${config.user.userName}
  '';
  sshdStart = pkgs.writeShellScriptBin "sshd-start" ''
    exec ${lib.getExe pkgs.nushell} --no-config-file ${./sshd-start.nu} \
      --ssh-keygen ${lib.getExe' pkgs.openssh "ssh-keygen"} \
      --sshd ${lib.getExe' pkgs.openssh "sshd"} \
      --config ${sshdConfig} \
      --host-key ${hostKey}
  '';
in
{
  imports = [ ../../features/theme/nix-on-droid.nix ];

  environment.etc."hostname".text = "${hostName}\n";

  environment.packages = with pkgs; [
    curl
    git
    jq
    openssh
    sshdStart
  ];

  nix.extraOptions = "experimental-features = nix-command flakes";
  system.stateVersion = "24.05";
  user.shell = lib.getExe pkgs.nushell;

  home-manager.config = {
    imports = [
      ../../features/git/identity.nix
      ../../features/nushell/interactive.nix
      ../../features/ssh/client.nix
    ];

    home.stateVersion = "24.05";
    sysinit.git = { inherit (personal.git) name email; };
    programs.ssh.settings.vorgossos = {
      HostName = "vorgossos.stork-eel.ts.net";
      User = "rshnbhatia";
    };
  };
}
