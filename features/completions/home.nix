{ pkgs, ... }:
{
  home.packages = [
    (pkgs.runCommand "sysinit-shell-completions" { nativeBuildInputs = [ pkgs.installShellFiles ]; } ''
      ${pkgs.ere}/bin/ere completion bash > ere.bash
      ${pkgs.ere}/bin/ere completion zsh > _ere
      ${pkgs.ere}/bin/ere completion fish > ere.fish
      cp ${./sgg.fish} sgg.fish
      cp ${./sgg.zsh} _sgg
      installShellCompletion --bash ere.bash
      installShellCompletion --zsh _ere _sgg
      installShellCompletion --fish ere.fish sgg.fish
    '')
  ];
}
