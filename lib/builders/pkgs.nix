{
  lib,
  nixpkgs,
  inputs,
}:

{
  mkPkgs =
    {
      system,
      overlays ? [ ],
    }:
    import nixpkgs {
      inherit system overlays;
      config = {
        allowUnsupportedSystem = true;
        allowUnfreePredicate =
          pkg:
          builtins.elem (lib.getName pkg) [
            "1password"
            "1password-cli"
            "_1password-gui"
            "amp-cli"
            "antigravity-cli"
            "apple_cursor"
            "cccl"
            "copilot-language-server"
            "cuda_crt"
            "cuda_cudart"
            "cuda_nvcc"
            "cuda_nvml_dev"
            "cuda_nvrtc"
            "devin-cli"
            "github-copilot-cli"
            "grok-build"
            "libcublas"
            "libnvvm"
            "meat"
            "nvidia-kernel-modules"
            "nvidia-settings"
            "nvidia-x11"
            "obsidian"
            "steam"
            "steam-unwrapped"
            "upbound"
          ];
      };
    };

  mkOverlays = import ../../overlays/default.nix { inherit inputs; };
}
