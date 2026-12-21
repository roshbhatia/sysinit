{ config, browser }:
let
  bin = "${config.home.profileDirectory}/bin";
in
{
  browser = {
    name = "Firefox";
    detail = "Open on github.com";
    bundle = browser;
    kinds = [
      "pull"
      "actions"
    ];
  };
  gh-enhance = {
    name = "gh enhance";
    detail = "Watch the run's jobs and logs";
    command = [
      "${bin}/gh"
      "enhance"
    ];
    kinds = [ "actions" ];
  };
  octo = {
    name = "Neovim (Octo)";
    detail = "Review pull requests and GitHub threads";
    command = [
      "${bin}/gh-pr-diff"
      "--tool"
      "nvim"
    ];
  };
}
