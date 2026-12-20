{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.sysinit.mail;
  themeLib = import ../theme/colors.nix { inherit lib; };
  colors = themeLib.colorsOf config;
  palette = lib.genAttrs (map (n: "base0${n}") [
    "0"
    "1"
    "2"
    "3"
    "4"
    "5"
    "6"
    "7"
    "8"
    "9"
    "A"
    "B"
    "C"
    "D"
    "E"
    "F"
  ]) (name: "#${colors.${name}}");
  accountFile = "${config.xdg.configHome}/email/accounts.json";
  imagePreview = pkgs.writeShellApplication {
    name = "email-image-preview";
    runtimeInputs = [
      pkgs.chafa
      pkgs.coreutils
    ];
    text = ''
      image="$1"
      trap 'rm -f -- "$image"' EXIT
      render() {
        chafa --format=iterm --animate=off --scale=max --clear -- "$image"
        printf '\nPress Enter to close.\n'
      }
      trap render WINCH
      render
      while true; do
        if read -r -t 0.25 _; then break; else
          preview_status=$?
          if [[ "$preview_status" -le 128 ]]; then break; fi
        fi
      done
    '';
  };
  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;
  stateDir = "${config.xdg.stateHome}/email";
  # message.el passes -oi before its extra arguments, so Emacs cannot call `email send` directly.
  sendmail = pkgs.writeTextFile {
    name = "email-sendmail";
    executable = true;
    text = ''
      #!${pkgs.nushell}/bin/nu --no-config-file
      def --wrapped main [...args: string] {
          exec $env.EMAIL_BIN send ...$args
      }
    '';
  };
  init = pkgs.writeText "email-init.el" ''
    ;;; email-init.el --- Mail launcher -*- lexical-binding: t; -*-
    (add-to-list 'load-path "${pkgs.notmuch.emacs}/share/emacs/site-lisp")
    (require 'json)
    (let ((json-array-type 'list))
      (setq sysinit-mail-accounts
        (mapcar (lambda (account) (list (alist-get 'address account) (alist-get 'path account) (alist-get 'name account)))
          (json-read-file ${builtins.toJSON accountFile}))))
    (setq sysinit-mail-palette (json-parse-string ${builtins.toJSON (builtins.toJSON palette)} :object-type 'alist))
    (setq user-mail-address (caar sysinit-mail-accounts)
      user-full-name "Roshan Bhatia"
      sysinit-mail-state-file ${builtins.toJSON substitutions.state}
      sysinit-mail-firefox-command '(
        ${
          lib.concatMapStringsSep " " builtins.toJSON (
            if isDarwin then
              [
                "/usr/bin/open"
                "-a"
                "Firefox"
              ]
            else
              [ (lib.getExe pkgs.firefox) ]
          )
        })
      sysinit-mail-sync-command (list (getenv "EMAIL_BIN") "sync")
      sysinit-mail-chafa-command ${builtins.toJSON "${pkgs.chafa}/bin/chafa"}
      sysinit-mail-image-command ${builtins.toJSON (lib.getExe imagePreview)}
      sendmail-program ${builtins.toJSON "${sendmail}"})
    (load "${./emacs}/sysinit-mail.el")
  '';
  substitutions = {
    accounts = accountFile;
    config = "${config.xdg.configHome}/notmuch/default/config";
    state = "${stateDir}/account";
    state_dir = stateDir;
    notmuch = "${pkgs.notmuch}/bin/notmuch";
    emacs = "${config.programs.emacs.finalPackage}/bin/emacs";
    init = toString init;
    mbsync = "${pkgs.isync}/bin/mbsync";
    msmtp = "${pkgs.msmtp}/bin/msmtp";
    mkdir = "${pkgs.coreutils}/bin/mkdir";
    chmod = "${pkgs.coreutils}/bin/chmod";
    platform = if isDarwin then "darwin" else "linux";
    secret_tool = if isDarwin then "/usr/bin/security" else "${pkgs.libsecret}/bin/secret-tool";
  };
  client = pkgs.writeTextFile {
    name = "email";
    destination = "/bin/email";
    executable = true;
    text =
      "#!${pkgs.nushell}/bin/nu --no-config-file\n"
      + builtins.replaceStrings (map (name: builtins.toJSON "@${name}@") (
        builtins.attrNames substitutions
      )) (map builtins.toJSON (builtins.attrValues substitutions)) (builtins.readFile ./email.nu);
  };

in
{
  options.sysinit.mail.enable =
    lib.mkEnableOption "Gmail in Emacs with notmuch, mbsync, and msmtp"
    // {
      default = true;
    };
  config = lib.mkIf cfg.enable {
    home.packages = [
      client
      pkgs.notmuch
      pkgs.isync
      pkgs.msmtp
      pkgs.libsixel
      pkgs.gmailctl
    ]
    ++ lib.optional (!isDarwin) pkgs.libsecret;
    programs.emacs = {
      enable = true;
      package = pkgs.emacs-nox;
      extraPackages = import ./packages.nix { inherit pkgs; };
    };
  };
}
