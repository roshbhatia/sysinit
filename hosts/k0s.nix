{ pkgs }:
pkgs.fetchurl {
  url = "https://github.com/k0sproject/k0s/releases/download/v1.36.6+k0s.0/k0s-v1.36.6+k0s.0-amd64";
  hash = "sha256-JuraJyzzWkZxYTM90yu/KxY79iDEOfk7V1G81glwDKA=";
  executable = true;
}
