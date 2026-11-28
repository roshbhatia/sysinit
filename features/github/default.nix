{
  flake.modules.homeManager = {
    githubCli = ./cli.nix;
    github = ./home.nix;
  };
}
