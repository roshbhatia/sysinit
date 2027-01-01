{
  inputs,
  ...
}:
[
  inputs.rust-overlay.overlays.default
  (_final: prev: {
    # Use the newer Tailscale package set until the main pin includes its Go TLS fix.
    tailscale =
      if prev.lib.versionOlder prev.tailscale.version "1.104.7" then
        inputs.tailscale-nixpkgs.legacyPackages.${prev.stdenv.hostPlatform.system}.tailscale
      else
        prev.tailscale;
  })
  (_final: prev: {
    sunshine =
      if prev.stdenv.hostPlatform.isLinux then
        (prev.sunshine.override {
          cudaSupport = true;
          cudaPackages = prev.cudaPackages.overrideScope (_: _: { cuda_compat = null; });
        }).overrideAttrs
          (old: {
            appendRunpaths = (old.appendRunpaths or [ ]) ++ [ "/run/opengl-driver/lib" ];
          })
      else
        prev.sunshine;
  })
  (import ./taskwarrior-command.nix)
  (import ./sysinit-writers.nix)
  (import ./nvfetcher-sources.nix)
  (import ./inputs.nix { inherit inputs; })
  (import ./meat.nix { inherit inputs; })
  (import ./sysinit-swayfx.nix { inherit inputs; })
  (import ./rift.nix)
  (import ./sysinit-gotools.nix { inherit inputs; })
  (import ./calldiff.nix)
  (import ./strands.nix)
  (import ./agentgateway.nix)
  (import ./opentelemetry-collector-contrib.nix)
  (import ./python313.nix)
  (import ./kubernetes-zeitgeist.nix)
  (import ./gomvp.nix)
  (import ./gh-dash.nix)
  (import ./nh.nix)
  (import ./mermaid-ascii.nix)
  (import ./pretty-mermaid.nix)
  (final: _prev: {
    terminal-ui = final.callPackage ../features/terminal-ui/package.nix { };
    terminal-ui-present = final.callPackage ../features/terminal-ui/present.nix { };
  })
  (import ./hererocks.nix)
  (import ./pi-coding-agent.nix)
  (import ./amp-cli.nix)
  (import ./amp-acp.nix)
  (import ./devin-cli.nix)
  (import ./grok-build.nix)
  (import ./goose.nix)
  (import ./fzf.nix)
  (import ./nushell.nix)
  (import ./contextive.nix)
  (import ./ioskeleyMono.nix)
  (import ./wumpusMono.nix)
  (import ./bookerly.nix)
  (import ./cm-web-fonts.nix)
  (import ./codex.nix)
  (import ./copilot.nix)
  (import ./opencode.nix)
  (import ./python-tools.nix { inherit inputs; })
  (import ./localias.nix)
  (import ./agent-desktop.nix)
  (import ./namespace-devbox.nix)
  (import ./opencode-browse.nix)
  (import ./screen-relay.nix)
  (import ./git-ai.nix)
  (import ./git-ai-gate.nix)
  (import ./tq-picker)
  (import ./jankyborders)
  (import ./sheets.nix)
  (import ./leaf.nix)
  (import ./mise-nix.nix)
  (import ./nixpkgs-fixes.nix)
  (
    final: prev:
    let
      pristine = import inputs.nixpkgs {
        inherit (final.stdenv.hostPlatform) system;
        inherit (final) config;
      };
    in
    {
      electron_41 = if prev.stdenv.hostPlatform.isDarwin then prev.electron_41 else pristine.electron_41;
      electron = if prev.stdenv.hostPlatform.isDarwin then prev.electron else pristine.electron;
    }
  )
]
