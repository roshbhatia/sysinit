{
  lib,
  pkgs,
  values,
  ...
}:

# Split one model across hosts with llama.cpp's RPC backend: `rpcServer` hosts
# donate their CUDA GPU, and the `server` host runs llama-server and loads
# layers onto itself and every peer in `rpcPeers`.
let
  cfg = values.llama;
  rpcPort = 50052;
  nvidia = cfg.rpcServer or false;

  package =
    (pkgs.llama-cpp.override {
      rpcSupport = true;
      cudaSupport = nvidia;
      vulkanSupport = !nvidia;
    }).overrideAttrs
      (old: {
        # Build for the RTX 2070 SUPER (Turing) only; the default arch list multiplies CUDA compile time.
        cmakeFlags = old.cmakeFlags ++ lib.optional nvidia "-DCMAKE_CUDA_ARCHITECTURES=75";
      });
in
{
  config = lib.mkMerge [
    # rpc-server has no authentication. It listens on every interface but the
    # NixOS firewall only admits it on the trusted tailscale0 interface.
    (lib.mkIf (cfg.rpcServer or false) {
      systemd.services.llama-rpc = {
        description = "llama.cpp RPC backend";
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];
        environment.LLAMA_CACHE = "/var/cache/llama-rpc";
        serviceConfig = {
          # Offer only the GPU; by default the server also offers its CPU as a remote device.
          ExecStart = "${lib.getExe' package "ggml-rpc-server"} --host 0.0.0.0 --port ${toString rpcPort} --device CUDA0 --cache";
          DynamicUser = true;
          CacheDirectory = "llama-rpc";
          SupplementaryGroups = [
            "video"
            "render"
          ];
          Restart = "on-failure";
        };
      };
    })

    (lib.mkIf (cfg.server or false) {
      services.llama-cpp = {
        enable = true;
        inherit package;
        settings = {
          host = "0.0.0.0";
          port = 8080;
          hf-repo = "Qwen/Qwen3-32B-GGUF:Q4_K_M";
          rpc = lib.concatMapStringsSep "," (peer: "${peer}:${toString rpcPort}") cfg.rpcPeers;
          n-gpu-layers = 99;
          ctx-size = 16384;
          flash-attn = "on";
          jinja = true;
          # Qwen3's recommended sampling for thinking mode.
          temp = 0.6;
          top-p = 0.95;
          top-k = 20;
        };
      };

      systemd.services.llama-cpp = {
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];
        serviceConfig.SupplementaryGroups = [
          "video"
          "render"
        ];
      };
    })
  ];
}
