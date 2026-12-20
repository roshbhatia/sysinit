{
  description = "Personal system configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    tailscale-nixpkgs.url = "github:NixOS/nixpkgs/d8b8a6de1fab544cd5e31a8b01558aff71cba89b";
    flake-parts = {
      url = "github:hercules-ci/flake-parts/63bf28d1422cb81de4e64a29cb4c7b92ca5d97fc";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    comin = {
      url = "github:nlewo/comin/v0.15.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixos-hardware = {
      url = "github:NixOS/nixos-hardware";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    theme-schemes = {
      url = "github:tinted-theming/schemes/6f92e2d42f1ecff784a7a7b2e1dc9da00a97b8b6";
      flake = false;
    };

    systems.url = "github:nix-systems/default";

    darwin = {
      url = "github:nix-darwin/nix-darwin/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    determinate.url = "https://flakehub.com/f/DeterminateSystems/determinate/3";

    home-manager = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    elephant-goldfish-model = {
      url = "github:google/elephant-goldfish-model";
      flake = false;
    };

    firefox-addons = {
      url = "gitlab:rycee/nur-expressions?dir=pkgs/firefox-addons";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    stylix = {
      url = "github:danth/stylix/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    onepassword-shell-plugins = {
      url = "github:1Password/shell-plugins";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nur = {
      url = "github:nix-community/NUR";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-gaming = {
      url = "github:fufexan/nix-gaming";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # SwayFX's pinned libinput matches the scroll methods its IPC supports.
    swayfx = {
      url = "github:WillPower3309/swayfx";
      inputs.scenefx.follows = "scenefx";
    };

    # Top-level so it updates past swayfx's pin; bef6e5e fails to compile its gradient shader on Mesa.
    scenefx = {
      url = "github:wlrfx/scenefx";
      inputs.nixpkgs.follows = "swayfx/nixpkgs";
      inputs.flake-utils.follows = "swayfx/flake-utils";
    };

    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-claude-code = {
      url = "github:ryoppippi/nix-claude-code";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    ask = {
      url = "github:roshbhatia/ask/f21aa596de6a592b66952a36661084bda73fbe9e";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    gate = {
      url = "github:roshbhatia/gate/v0.5.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    changes = {
      url = "github:roshbhatia/changes";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        systems.follows = "systems";
      };
    };

    seshy = {
      url = "github:roshbhatia/seshy/59be631a67b75c2073bacaa5f5344de069ae7dd1";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    scaffold.url = "github:roshbhatia/scaffold/dd926f11c15a6ba2aa0c138d4caff776989db0d9";

    ere = {
      url = "github:roshbhatia/ere/dd96a384b736ac20665aa54f53330e71b764b0c4";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    traces = {
      url = "github:roshbhatia/traces/84de868ec4ad38bf5c2cd812b56244e971ed3afa";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        systems.follows = "systems";
      };
    };

    agent-signals = {
      url = "github:roshbhatia/agent-signals";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    firefox-tabs = {
      url = "github:roshbhatia/firefox-tabs";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    worker = {
      url = "github:roshbhatia/worker";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    command-palette = {
      url = "github:roshbhatia/CommandPalette.spoon";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    agent-notes = {
      url = "github:roshbhatia/agent-notes";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    rex = {
      url = "https://pkgs.superlogical.com/rex/nix/stable.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Keep the fork's dependency lock so consumers match its CI cache paths.
    wezterm-fork.url = "github:roshbhatia/wezterm/54ab53bb42a9a40f7e656d74d8a734df823a6dd4?dir=nix";
    sysinit-wezterm = {
      url = "github:roshbhatia/sysinit.wezterm/c0af67f99668ba5d794470ab68befab31a2d0092";
      inputs.session-tree = {
        url = "github:roshbhatia/session-tree.wezterm/746046ba6cc238d8e4a9965c73849e8807ccae7a";
        inputs.nixpkgs.follows = "nixpkgs";
      };
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sysinit-nvim = {
      url = "github:roshbhatia/sysinit.nvim";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        changes.follows = "changes";
      };
    };
    hunk = {
      url = "github:modem-dev/hunk";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    hunk-commit-log = {
      url = "github:sadick254/hunk-commit-log";
      flake = false;
    };
    hunk-viewed = {
      url = "github:jacegodk/hunk-viewed";
      flake = false;
    };
    prose-style = {
      url = "github:roshbhatia/prose-style/8d131f507a7a43a99f25cc4e16d97b75cf921a8e";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    tether = {
      url = "github:roshbhatia/tether/6943abef2b779473a1ca8e143dd74c7d46b2e4a1";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    citelock = {
      url = "github:roshbhatia/citelock/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nuvim = {
      url = "github:roshbhatia/nu_plugin_nvim/main";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    meat = {
      url = "github:boldsoftware/meat";
      flake = false;
    };

    janestreet-skills = {
      url = "github:janestreet/agent_skills";
      flake = false;
    };

    ast-grep-skills = {
      url = "github:ast-grep/agent-skill";
      flake = false;
    };

    pyproject-nix = {
      url = "github:pyproject-nix/pyproject.nix/d43f0e74444c1f266c640fc49ce6ce6fb69d33c3";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    uv2nix = {
      url = "github:pyproject-nix/uv2nix/c361746c7d630d98b972378290547c8d35542a7a";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        pyproject-nix.follows = "pyproject-nix";
      };
    };

    pyproject-build-systems = {
      url = "github:pyproject-nix/build-system-pkgs/bdbc5f8dd2ad6136bb2ccecb14f6ec343965b194";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        pyproject-nix.follows = "pyproject-nix";
        uv2nix.follows = "uv2nix";
      };
    };

  };

  outputs =
    inputs:
    inputs.flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [
        inputs.flake-parts.flakeModules.modules
        ./flake
        ./features
      ];
    };
}
