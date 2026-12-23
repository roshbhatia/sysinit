{ pkgs, ... }:
let
  filename = "Qwen3.8-27B-UD-Q4_K_XL.gguf";
  revision = "4af51b3542f775b0a8e4b310bfb3f17e01c306c9";
  model = pkgs.fetchurl {
    url = "https://huggingface.co/unsloth/Qwen3.8-27B-GGUF/resolve/${revision}/${filename}";
    sha256 = "2a5f3565f39cf885103da591182c1266da64745737b42b452fd3e675369f1211";
  };
in
{
  services.llama-cpp = {
    enable = true;
    package = pkgs.llama-cpp.override { vulkanSupport = true; };
    settings = {
      inherit model;
      alias = "qwen3.8-27b";
      host = "0.0.0.0";
      port = 8080;
      device = "Vulkan0";
      n-gpu-layers = "all";
      ctx-size = 8192;
      parallel = 1;
      jinja = true;
      sleep-idle-seconds = 300;
    };
  };
  # LiteLLM reaches this port through the Tailscale egress Service.
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 8080 ];
  systemd.services.llama-cpp = {
    environment.XDG_CACHE_HOME = "/var/cache/llama-cpp";
    serviceConfig.SupplementaryGroups = [
      "render"
      "video"
    ];
  };
}
