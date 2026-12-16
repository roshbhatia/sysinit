{
  programs.ssh = {
    enable = true;
    includes = [ "~/.namespace/ssh/*.ssh" ];
    enableDefaultConfig = false;
  };
}
