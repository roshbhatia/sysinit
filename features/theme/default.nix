{
  flake.modules = {
    darwin.theme = ./darwin.nix;
    homeManager.theme = ./home.nix;
    nixos.theme = ./nixos.nix;
  };
}
