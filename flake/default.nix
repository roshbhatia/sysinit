{
  config,
  getSystem,
  inputs,
  ...
}:
let
  inherit (config) systems;
  inherit (inputs) nixpkgs;
  inherit (nixpkgs) lib;

  mkHostLib =
    overrides:
    let
      hostInputs = inputs // overrides;
    in
    import ../lib {
      inherit (hostInputs) nixpkgs;
      inherit (hostInputs.nixpkgs) lib;
      inputs = hostInputs;
    };

  sysinitLib = mkHostLib { };

  personal = import ../hosts/personal.nix;
  hostConfigs = import ../hosts {
    inherit personal;
    nixosFeatures = config.flake.modules.nixos;
  };
  inherit (sysinitLib) builders;
  inherit (sysinitLib) outputBuilders;

  darwinConfigs = lib.filterAttrs (_: cfg: cfg.platform == "darwin") hostConfigs;
  nixosConfigs = lib.filterAttrs (_: cfg: cfg.platform == "linux") hostConfigs;

  buildConfig = builders.buildConfiguration {
    inherit (inputs)
      darwin
      home-manager
      stylix
      onepassword-shell-plugins
      nix-gaming
      ;
    inherit (builders) mkOverlays;
    inherit mkPkgs;
  };

  darwinConfigurations = outputBuilders.mkConfigurations {
    configs = darwinConfigs;
    inherit buildConfig;
  };

  nixosConfigurations = outputBuilders.mkConfigurations {
    configs = nixosConfigs;
    inherit buildConfig;
  };

  mkPkgs = { system, ... }: (getSystem system).allModuleArgs.pkgs;
  # The Home Manager configuration of a short-lived development host, such
  # as a container or a cloud devbox. `modules` adds to it; see
  # templates/ephemeral.
  mkEphemeralHome =
    {
      system,
      username ? "devbox",
      git ? personal.git,
      theme ? { },
      modules ? [ ],
    }:
    builders.mkHome
      {
        inherit (inputs) home-manager;
        inherit (builders) mkOverlays;
        inherit mkPkgs;
      }
      {
        inherit system username;
        hostname = "ephemeral";
        profile = "minimal";
        theme = true;
        values = {
          inherit git theme;
        };
        extraModules = [ ../modules/home/ephemeral.nix ] ++ modules;
      };

  standaloneStateVersions = {
    dev = "26.05";
    minimal = "26.05";
  };
  standaloneProfiles = builtins.attrNames standaloneStateVersions;
  outputs = {
    inherit darwinConfigurations nixosConfigurations;

    lib = {
      inherit mkHostLib mkEphemeralHome;
      homeConfigurationTargets = lib.genAttrs systems (
        system: map (profile: "${profile}-${system}") standaloneProfiles
      );
      configurationDerivations = lib.genAttrs systems (
        system:
        let
          forSystem = lib.filterAttrs (_: cfg: cfg.pkgs.stdenv.hostPlatform.system == system);
        in
        {
          darwin = lib.mapAttrs (_: cfg: cfg.system.drvPath) (forSystem darwinConfigurations);
          nixos = lib.mapAttrs (_: cfg: cfg.config.system.build.toplevel.drvPath) (
            forSystem nixosConfigurations
          );
          home = lib.genAttrs standaloneProfiles (
            profile: inputs.self.homeConfigurations.${profile + "-" + system}.activationPackage.drvPath
          );
        }
      );
    };

    homeModules = {
      default = ../modules/home;
      options = {
        imports = [
          ../features/theme/options.nix
          ../modules/home/programs/llm/options.nix
          ../features/git/options.nix
          ../features/managed-files/options.nix
        ];
      };
    };

    homeConfigurations =
      let
        buildHome = builders.mkHome {
          inherit (inputs) home-manager;
          inherit (builders) mkOverlays;
          inherit mkPkgs;
        };
      in
      lib.listToAttrs (
        lib.concatMap (
          profile:
          map (system: {
            name = "${profile}-${system}";
            value = buildHome {
              inherit system profile;
              stateVersion = standaloneStateVersions.${profile};
              inherit (personal) username;
              hostname = "standalone";
              values = {
                inherit (personal) git;
              };
            };
          }) systems
        ) standaloneProfiles
      );

    templates = {
      discrete = {
        path = ../templates/discrete;
        description = "Template for discrete host repository consuming sysinit";
      };
      ephemeral = {
        path = ../templates/ephemeral;
        description = "Container image of a short-lived development host";
      };
    };

    overlays = {
      default =
        final: _prev:
        (lib.composeManyExtensions (import ../overlays/default.nix { inherit inputs; })) final _prev;
    };
  };
in
{
  systems = [
    "aarch64-darwin"
    "x86_64-linux"
    "aarch64-linux"
  ];

  perSystem =
    { pkgs, system, ... }:
    {
      _module.args.pkgs = builders.mkPkgs {
        inherit system;
        overlays = builders.mkOverlays;
      };

      packages =
        import ./packages.nix { inherit pkgs; }
        // lib.optionalAttrs (system == "x86_64-linux") {
          vorgossos-installer =
            (import ./installer {
              inherit inputs;
              inherit (personal) authorizedKeys;
              target = nixosConfigurations.vorgossos;
            }).config.system.build.isoImage;
        };
      devShells = import ./dev-shells.nix { inherit pkgs; };
      checks = import ../checks {
        inherit
          inputs
          system
          pkgs
          darwinConfigurations
          nixosConfigurations
          ;
        homeManagerLib = inputs.home-manager.lib;
        inherit (inputs.self) homeConfigurations;
      };
      formatter = import ./formatter.nix { pkgs = nixpkgs.legacyPackages.${system}; };
    };

  flake = outputs;
}
