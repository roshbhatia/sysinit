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
  leaf = {
    name = "Leaf";
    detail = "Read and review the pull request";
    command = [
      "${bin}/leaf"
      "pr"
    ];
  };
}
