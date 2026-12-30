{
  description = "My NixOS systems and Home Manager configurations";

  inputs = {
    deploy-rs = {
      # Match the cached deploy/activate binary in the existing nixpkgs pin.
      url = "github:serokell/deploy-rs?rev=e760371d631165e7d8de5b0dcf148e21ec4c16f0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    disko = {
      url = "github:nix-community/disko";
    };

    git-hooks = {
      url = "github:cachix/git-hooks.nix";
    };

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
    };

    impermanence = {
      url = "github:nix-community/impermanence?rev=fa627f4c8b8e92f58f58a73d99ee4e1304e64eb2";
    };

    llm-agents = {
      url = "github:numtide/llm-agents.nix";
    };

    nix4vscode = {
      url = "github:nix-community/nix4vscode";
      inputs.nixpkgs.follows = "unstable";
    };

    nixos-hardware = {
      url = "github:nixos/nixos-hardware";
    };

    noctalia = {
      # Track the latest revision already built by Noctalia's binary cache.
      url = "github:noctalia-dev/noctalia/cachix";
    };

    noctalia-greeter = {
      url = "github:noctalia-dev/noctalia-greeter";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixpkgs = {
      url = "github:nixos/nixpkgs/nixos-26.11";
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
    };

    stylix = {
      url = "github:nix-community/stylix/release-26.11";
    };

    unstable = {
      url = "github:nixos/nixpkgs/nixos-unstable";
    };
  };

  outputs =
    {
      deploy-rs,
      disko,
      home-manager,
      impermanence,
      llm-agents,
      nix4vscode,
      nixos-hardware,
      noctalia,
      noctalia-greeter,
      nixpkgs,
      sops-nix,
      stylix,
      unstable,
      ...
    }@inputs:
    let
      system = "x86_64-linux";
      user = "roberto";

      # Expose llm-agents' own flake packages as pkgs.llm-agents. They are built
      # against llm-agents' pinned nixpkgs, so the store paths match its CI and
      # are substituted from cache.numtide.com instead of compiled locally
      # (unlike overlays.shared-nixpkgs, which rebuilds them against ours).
      llmAgentsOverlay = final: _prev: {
        llm-agents = llm-agents.packages.${final.stdenv.hostPlatform.system};
      };
      pkgsUnstable = import unstable {
        inherit system;
        config.allowUnfree = true;
      };

      darwinSystem = "aarch64-darwin";
      darwinPkgsUnstable = import unstable {
        system = darwinSystem;
        config.allowUnfree = true;
      };
      darwinPkgs = import nixpkgs {
        system = darwinSystem;
        config.allowUnfree = true;
        overlays = [ llmAgentsOverlay ];
      };

      # Deployment tooling only: do not add this overlay to either host.
      deployPkgs = import nixpkgs {
        inherit system;
        overlays = [
          deploy-rs.overlays.default
          (_final: prev: {
            deploy-rs = {
              deploy-rs = nixpkgs.legacyPackages.${system}.deploy-rs;
              inherit (prev.deploy-rs) lib;
            };
          })
        ];
      };

      preCommitCheck = inputs.git-hooks.lib.${system}.run {
        src = ./.;
        package = nixpkgs.legacyPackages.${system}.prek;
        hooks = {
          deadnix.enable = true;
          nixfmt.enable = true;
          statix.enable = true;
        };
      };

      mkHost =
        {
          name,
          hardwareModule,
          homeModule,
          extraModules ? [ ],
        }:
        nixpkgs.lib.nixosSystem {
          modules = [
            (_: {
              # This enables unfree for the 'pkgs' (stable) set
              nixpkgs.config.allowUnfree = true;
              nixpkgs.overlays = [
                llmAgentsOverlay
                nix4vscode.overlays.default
                (final: _prev: {
                  kenn-forge = final.callPackage ./pkgs/kenn-forge { };
                  oleafly = final.callPackage ./pkgs/oleafly { };
                  vibefeld = final.callPackage ./pkgs/vibefeld { };
                })
              ];
            })
            (./. + "/systems/${system}/${name}")
            disko.nixosModules.disko
            home-manager.nixosModules.home-manager
            {
              home-manager = {
                backupFileExtension = "bak";
                extraSpecialArgs = {
                  inherit pkgsUnstable;
                  # Keep the upstream cached Shell build with the native HM module.
                  noctaliaPackage = noctalia.packages.${system}.default;
                };
                sharedModules = [ ./homes/modules ];
                useGlobalPkgs = true;
                useUserPackages = true;
                users.${user} = import homeModule;
              };
            }
            impermanence.nixosModules.impermanence
            hardwareModule
            sops-nix.nixosModules.sops
            stylix.nixosModules.stylix
          ]
          ++ extraModules;
          specialArgs = {
            inherit pkgsUnstable;
            noctaliaGreeterPackage = noctalia-greeter.packages.${system}.default;
          };
        };

      # Internal base for storage comparisons; the public hostname-selected
      # target always adds the manual-LUKS policy.
      dancerBase = mkHost {
        name = "dancer";
        hardwareModule = nixos-hardware.nixosModules.lenovo-thinkpad-x1;
        homeModule = ./homes/roberto-at-dancer;
      };
    in
    {
      homeConfigurations."robertoeikas@crokus" = home-manager.lib.homeManagerConfiguration {
        pkgs = darwinPkgs;
        extraSpecialArgs = {
          pkgsUnstable = darwinPkgsUnstable;
        };
        modules = [
          ./homes/modules
          ./homes/robertoeikas-at-crokus
        ];
      };

      packages.${darwinSystem}.b9s = darwinPkgs.callPackage ./pkgs/b9s { };

      packages.${system} = {
        b9s = nixpkgs.legacyPackages.${system}.callPackage ./pkgs/b9s { };
        oleafly = nixpkgs.legacyPackages.${system}.callPackage ./pkgs/oleafly { };
        vibefeld = nixpkgs.legacyPackages.${system}.callPackage ./pkgs/vibefeld { };
      };

      devShells.${system}.default = nixpkgs.legacyPackages.${system}.mkShell {
        packages = [ preCommitCheck.config.package ] ++ preCommitCheck.enabledPackages;
      };

      apps.${system}.deploy = {
        type = "app";
        program = "${deployPkgs.deploy-rs.deploy-rs}/bin/deploy";
      };

      deploy.nodes.dancer = {
        hostname = "192.168.68.104";
        sshUser = user;
        user = "root";
        # Custom sudo must consume the password deploy-rs sends over stdin.
        sudo = "/run/wrappers/bin/sudo -S -p '' -u";
        interactiveSudo = true;
        sshOpts = [
          "-o"
          "ForwardAgent=no"
        ];
        remoteBuild = true;
        autoRollback = true;
        magicRollback = true;
        profiles.system = {
          profilePath = "/nix/var/nix/profiles/system";
          path = deployPkgs.deploy-rs.lib.activate.nixos inputs.self.nixosConfigurations.dancer;
        };
      };

      checks.${system} = {
        # Schema validation needs path strings, not a local build of Dancer.
        inherit
          (deployPkgs.deploy-rs.lib.deployChecks (
            builtins.fromJSON (builtins.unsafeDiscardStringContext (builtins.toJSON inputs.self.deploy))
          ))
          deploy-schema
          ;
        # Full-profile realization: deliberately not part of local prechecks.
        inherit (deployPkgs.deploy-rs.lib.deployChecks inputs.self.deploy) deploy-activate;
        pre-commit = preCommitCheck;
        deploy-rs-eval = import ./tests/deploy-rs-eval.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (inputs) self;
        };
        herdr-settings-activation = import ./tests/herdr-settings-activation.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (inputs) self;
        };
        pi-bounded-compaction = import ./tests/pi-bounded-compaction.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (inputs) self;
        };
        pi-settings-activation = import ./tests/pi-settings-activation.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (inputs) self;
        };
        pi-starship-activation = import ./tests/pi-starship-activation.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (inputs) self;
        };
        oleafly = inputs.self.packages.${system}.oleafly.tests.install;
        kenn-forge = import ./tests/kenn-forge.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (inputs.self.nixosConfigurations) kellanved;
        };
        obsidian = import ./tests/obsidian.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (inputs.self.nixosConfigurations) kellanved;
        };
        # Building this Home Manager artifact runs the native KDL validation.
        niri-config =
          inputs.self.nixosConfigurations.kellanved.config.home-manager.users.${user}.xdg.configFile."niri/config.kdl".source;
        vscode-settings-activation = import ./tests/vscode-settings-activation.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (inputs) self;
        };
        starship-battery-eval = import ./tests/starship-battery-eval.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (inputs.self.nixosConfigurations) dancer kellanved;
        };
        agent-rtk-hooks = import ./tests/agent-rtk-hooks.nix {
          inherit (inputs.self.nixosConfigurations) kellanved dancer;
          crokus = inputs.self.homeConfigurations."robertoeikas@crokus";
        };
        agent-clis = import ./tests/agent-clis.nix {
          inherit (inputs) self;
          pkgs = nixpkgs.legacyPackages.${system};
        };
        agent-skills-eval = import ./tests/agent-skills-eval.nix {
          inherit (inputs) self;
          pkgs = nixpkgs.legacyPackages.${system};
        };
        crokus-eval = import ./tests/crokus-eval.nix {
          inherit (inputs) self;
          pkgs = nixpkgs.legacyPackages.${system};
        };
        host-invariants = import ./tests/host-invariants.nix {
          self = inputs.self or (throw "self input unavailable");
          pkgs = nixpkgs.legacyPackages.${system};
        };
        dancer-manual-boot-eval = import ./tests/dancer-manual-boot-eval.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (inputs.self.nixosConfigurations) dancer kellanved;
          manualDancer = inputs.self.nixosConfigurations.dancer-manual-boot;
          baseDancer = dancerBase;
          hasManualTarget = true;
        };
        t3code-dancer = import ./tests/t3code-dancer.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (inputs.self.nixosConfigurations) dancer kellanved;
        };
        dancer-unlock-keyring = import ./tests/dancer-unlock-keyring.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (inputs.self.nixosConfigurations) dancer;
        };
        fwupd-efi = import ./tests/fwupd-efi.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          fwupdPackage = inputs.self.nixosConfigurations.dancer.config.services.fwupd.package;
        };
        tailscale-ssh-eval = import ./tests/tailscale-ssh-eval.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (inputs) self;
        };
        ssh-lan-tailscale = import ./tests/ssh-lan-tailscale.nix {
          pkgs = nixpkgs.legacyPackages.${system};
        };
        ssh-lan = import ./tests/ssh-lan.nix {
          inherit pkgsUnstable;
          pkgs = nixpkgs.legacyPackages.${system};
        };
        impermanence = import ./tests/impermanence.nix {
          inherit disko impermanence;
          pkgs = nixpkgs.legacyPackages.${system};
        };
      };

      nixosConfigurations = {
        kellanved = mkHost {
          name = "kellanved";
          hardwareModule = nixos-hardware.nixosModules.framework-13-7040-amd;
          homeModule = ./homes/roberto-at-kellanved;
        };
        dancer = dancerBase.extendModules {
          modules = [ ./systems/profiles/boot/manual-luks ];
        };
        # Compatibility name for the original rollback target; no separate policy.
        dancer-manual-boot = inputs.self.nixosConfigurations.dancer;
      };

    };
}
