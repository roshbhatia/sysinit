{
  perSystem = { pkgs, ... }: {
    packages = { inherit (pkgs) terminal-ui terminal-ui-present; };
  };
}
