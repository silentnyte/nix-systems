{
  description = "NixOS and Home Manager configurations with support for rootless Podman via quadlet-nix";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixos-unstable";

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    impermanence = {
      url = "github:nix-community/impermanence";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
    quadlet-nix = {
      url = "github:SEIAROTg/quadlet-nix";
    };
    nixos-wsl = {
      url = "github:nix-community/NixOS-WSL/main";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    antigravity-nix = {
      url = "github:jacopone/antigravity-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-quadlet-stacks = {
      url = "github:silentnyte/nix-quadlet-stacks";
      # url = "path:/persist/storage/nix-platform/nix-quadlet-stacks";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
      inputs.quadlet-nix.follows = "quadlet-nix";
    };
    hm-modules = {
      url = "github:silentnyte/hm-modules";
      # url = "path:/persist/storage/nix-platform/hm-modules";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.nixpkgs-unstable.follows = "nixpkgs-unstable";
      inputs.home-manager.follows = "home-manager";
      inputs.quadlet-nix.follows = "quadlet-nix";
    };
    nix-modules = {
      url = "github:silentnyte/nix-modules";
      # url = "path:/persist/storage/nix-platform/nix-modules";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.impermanence.follows = "impermanence";
      inputs.quadlet-nix.follows = "quadlet-nix";
    };
    nix-private = {
      url = "git+file:///persist/storage/nix-platform/nix-private";
      flake = false;
    };
  };

  outputs = {
    self,
    nixpkgs,
    home-manager,
    ...
  } @ inputs: let
    outputs = self;
    mkLib = pkgs: pkgs.lib.extend (final: _: (import ./lib final pkgs) // home-manager.lib);
    sysPackages = nixpkgs.legacyPackages;
    # hmPackages = home-manager.inputs.nixpkgs.legacyPackages;

    forAllSystems = nixpkgs.lib.genAttrs [
      "aarch64-linux"
      "i686-linux"
      "x86_64-linux"
      "aarch64-darwin"
    ];

    # Canonical user registry - single source of truth for user identity metadata
    usersInfo = import "${inputs.nix-private}/system-users.nix" {inherit (nixpkgs) lib;};

    # Shared system configuration - define each system once
    systemsConfig = import "${inputs.nix-private}/system-info.nix" {
      inherit (nixpkgs) lib;
      inherit usersInfo;
    };

    # Helper function to create a NixOS system configuration
    # Args:
    #   systemInfo: Attribute set containing system configuration (name, users, etc.)
    #   lib: Nixpkgs lib instance (optional)
    mkSystem = {
      systemInfo, # Complete system info from shared config
      lib ? mkLib sysPackages.${systemInfo.system},
    }: let
      systemConfig = ./systems/${systemInfo.systemName}/configuration.nix;
      # Only directory/LLDAP hosts need all users; other hosts receive only their assigned OS users.
      allUsersHosts = ["m1s"];
      hostUsersInfo =
        if builtins.elem systemInfo.systemName allUsersHosts
        then usersInfo
        else lib.filterAttrs (name: _: builtins.elem name systemInfo.users) usersInfo;
      userConfigs = lib.genAttrs systemInfo.users (
        username: {
          home.username = lib.mkForce username;
          home.homeDirectory = lib.mkForce "${systemInfo.homeRootDir}/${username}";
          imports = [./systems/${systemInfo.systemName}/home-${username}.nix];
          # Pass user metadata directly into the module scope
          _module.args.hmUser = hostUsersInfo.${username};
        }
      );
    in
      nixpkgs.lib.nixosSystem {
        specialArgs = {
          inherit
            inputs
            outputs
            lib
            systemInfo
            systemsConfig
            ;
          usersInfo = hostUsersInfo;
        };
        modules =
          [
            {nixpkgs.hostPlatform = systemInfo.system;}
            ./modules/sops
            ./modules/users
            ./systems/system-common.nix
            inputs.nix-modules.nixosModules.default
            systemConfig
          ]
          ++ lib.lists.optionals (systemInfo.users != []) [
            home-manager.nixosModules.home-manager
            {
              home-manager.sharedModules = [
                ./home/home-common.nix
                inputs.hm-modules.homeManagerModules.default
              ];
              home-manager.backupFileExtension = ".bak";
              home-manager.useGlobalPkgs = true;
              home-manager.useUserPackages = true;
              home-manager.extraSpecialArgs = {
                inherit
                  inputs
                  outputs
                  lib
                  systemInfo
                  systemsConfig
                  ;
                usersInfo = hostUsersInfo;
                unstable = inputs.nixpkgs-unstable.legacyPackages.${systemInfo.system};
              };
              home-manager.users = userConfigs;
            }
          ];
      };
    # Helper function to create a standalone Home Manager configuration
    # Args:
    #   systemInfo: Attribute set containing system configuration
    #   username: Name of the user
    #   hmConfig: Path to the home-manager configuration file
    #   lib: Nixpkgs lib instance (optional)
    #
    # mkHome = {
    #   systemInfo, # Complete system info from shared config
    #   username,
    #   hmConfig, # home-manager home.nix file
    #   lib ? mkLib hmPackages.${systemInfo.system},
    # }:
    #   home-manager.lib.homeManagerConfiguration {
    #     pkgs = hmPackages.${systemInfo.system};
    #     extraSpecialArgs = {
    #       inherit
    #         inputs
    #         outputs
    #         lib
    #         systemInfo
    #         username
    #         ;
    #     };
    #     modules = [
    #       ./home/home-common.nix
    #       inputs.hm-modules.homeManagerModules.default
    #       hmConfig
    #     ];
    #   };
  in {
    # Generate nixosConfigurations and homeConfigurations from shared systemsConfig
    nixosConfigurations =
      nixpkgs.lib.attrsets.mapAttrs (
        _systemName: systemInfo: mkSystem {inherit systemInfo;}
      )
      systemsConfig;

    # Standalone Home Manager (disabled — NixOS-managed HM is used instead)
    # Uncomment homeConfigurations below to enable standalone `home-manager switch`
    # deployments without a full NixOS system (e.g., on non-NixOS hosts).
    # Each key is "<hostname>-<username>" and maps to a mkHome call.
    # homeConfigurations =
    #   let
    #     # Convert systemsConfig to a list of { name = "<host>-<user>"; value = mkHome {...}; }
    #     homeConfigsList = nixpkgs.lib.lists.concatLists (
    #       nixpkgs.lib.attrsets.mapAttrsToList (systemName: systemInfo:
    #         nixpkgs.lib.lists.map (user: {
    #           name = "${systemName}-${user}";
    #           value = mkHome {
    #             inherit systemInfo;
    #             username = user;
    #             hmConfig = ./systems/${systemName}/home-${user}.nix;
    #           };
    #         }) systemInfo.users
    #       ) systemsConfig
    #     );
    #   in
    #     nixpkgs.lib.attrsets.listToAttrs homeConfigsList;

    # Development shell (optional but useful)
    devShells = forAllSystems (
      system: let
        pkgs = nixpkgs.legacyPackages.${system};
      in {
        default = pkgs.mkShell {
          NIX_CONFIG = "extra-experimental-features = nix-command flakes pipe-operators";
          packages = [
            # Core tools
            pkgs.nix
            pkgs.home-manager
            pkgs.git

            # Secrets management
            pkgs.sops
            pkgs.ssh-to-age
            pkgs.age
          ];
        };
      }
    );

    # Scoped core-infrastructure VM integration tests (Linux only; kept outside `checks`/`packages`).
    # Run locally (with uncommitted leaf overrides):
    #   nix build .#integrationTests.x86_64-linux.vps-core --override-input nix-private path:./private --no-link --option sandbox false -L
    integrationTests = let
      vmTests = import ./tests/vm {
        inherit
          inputs
          outputs
          mkLib
          usersInfo
          systemsConfig
          ;
      };
    in
      forAllSystems (
        system:
          nixpkgs.lib.optionalAttrs (builtins.elem system [
            "aarch64-linux"
            "x86_64-linux"
          ]) (vmTests.mkTestSuite system)
      );

    # Formatter for consistent code style (optional but recommended)
    formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.alejandra);
  };
}
