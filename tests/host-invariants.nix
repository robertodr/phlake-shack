{ self, pkgs }:
let
  inherit (pkgs) lib;
  kellanved = import ./host-snapshot.nix {
    flake = self;
    host = "kellanved";
  };
  c = self.nixosConfigurations.dancer.config;
  h = c.home-manager.users.roberto;
  disk = c.disko.devices.disk.nvme0n1;
  luks = disk.content.partitions.luks.content;
  subvolumes = luks.content.subvolumes;
  dancerHomePackageNames = map lib.getName h.home.packages;
  frameworkConfig = self.nixosConfigurations.kellanved.config;
  frameworkHome = frameworkConfig.home-manager.users.roberto;
  selectedPackage = home: name: lib.findFirst (p: lib.getName p == name) null home.home.packages;
  upstreamLock = builtins.fromJSON (builtins.readFile "${self.inputs.llm-agents}/flake.lock");
  upstreamNixpkgs = upstreamLock.nodes.${upstreamLock.nodes.root.inputs.nixpkgs};
  upstreamNixpkgsRevision = upstreamNixpkgs.locked.rev;
  rootLock = builtins.fromJSON (builtins.readFile "${self}/flake.lock");
  llmNode = rootLock.nodes.${rootLock.nodes.root.inputs.llm-agents};
  ciNode = llmNode.inputs.nixpkgs;
  dancerSshAuthSock = h.home.sessionVariables.SSH_AUTH_SOCK or "";
  dancerSshInitializationRaw = h.sshAuthSock.initialization or null;
  dancerSshInitialization =
    if dancerSshInitializationRaw == null then
      {
        bash = "";
        fish = "";
      }
    else
      dancerSshInitializationRaw;
  contains = needle: haystack: lib.hasInfix needle haystack;
  fwupdRules = builtins.filter (contains " /run/fwupd-efi ") c.systemd.tmpfiles.rules;
  assertions = [
    {
      assertion = !(h.home.activation ? updatePiExtensions);
      message = "Dancer boot activation must not run mutable Pi/npm package updates";
    }
    {
      assertion =
        !(frameworkHome.home.activation ? updatePiExtensions)
        && lib.elem "timers.target" frameworkHome.systemd.user.timers.pi-update-extensions.Install.WantedBy
        && lib.any (lib.hasInfix "update --extensions") (
          lib.toList frameworkHome.systemd.user.services.pi-update-extensions.Service.ExecStart
        );
      message = "Framework must update Pi extensions automatically without blocking boot activation";
    }
    {
      assertion = h.systemd.user.timers.pi-update-extensions.Install.WantedBy == [ ];
      message = "Dancer must retain explicit Pi extension updates";
    }
    {
      assertion =
        fwupdRules == [
          "C+ /run/fwupd-efi - - - - ${c.services.fwupd.package.fwupd-efi}/libexec/fwupd/efi"
        ];
      message = "Dancer must populate the matching fwupd EFI helper with a single rule";
    }
    {
      assertion = lib.versionAtLeast c.services.fwupd.package.version "2.1.6";
      message = "Dancer fwupd must include the fix for Lenovo's KEK JCat catalog size";
    }
    {
      assertion = lib.any (p: p.outPath == c.services.fwupd.package.outPath) c.environment.systemPackages;
      message = "Dancer must install the matching fwupd client alongside the daemon";
    }
    {
      assertion =
        builtins.isString ciNode && rootLock.nodes.${ciNode}.original == upstreamNixpkgs.original;
      message = "llm-agents nixpkgs must inherit upstream's input declaration rather than duplicate a hardcoded revision";
    }
    {
      assertion = !frameworkConfig.stylix.targets.gtksourceview.enable;
      message = "Framework must not apply Stylix's global GtkSourceView package overlay";
    }
    {
      assertion = frameworkHome.stylix.targets.gtksourceview.enable;
      message = "Framework must retain syntax styling through the Home Manager GtkSourceView target";
    }
    {
      assertion =
        let
          portal = frameworkConfig.xdg.portal;
          backends = map lib.getName portal.extraPortals;
          policy = {
            default = "gnome;gtk";
            "org.freedesktop.impl.portal.Access" = "gtk";
            "org.freedesktop.impl.portal.AppChooser" = "gtk";
            "org.freedesktop.impl.portal.FileChooser" = "gtk";
            "org.freedesktop.impl.portal.Notification" = "gtk";
            "org.freedesktop.impl.portal.Print" = "gtk";
            "org.freedesktop.impl.portal.RemoteDesktop" = "gnome";
            "org.freedesktop.impl.portal.ScreenCast" = "gnome";
            "org.freedesktop.impl.portal.Screenshot" = "gnome";
            "org.freedesktop.impl.portal.Secret" = "gnome-keyring";
          };
        in
        portal.enable
        && portal.xdgOpenUsePortal
        && builtins.intersectAttrs policy (portal.config.niri or { }) == policy
        && lib.all (name: lib.elem name backends) [
          "xdg-desktop-portal-gnome"
          "xdg-desktop-portal-gtk"
          "gnome-keyring"
        ];
      message = "Framework must keep the Niri portal defaults, explicit routing, and backend packages";
    }
    {
      assertion =
        let
          cfg = frameworkHome.programs.noctalia;
          service = frameworkHome.systemd.user.services.noctalia;
        in
        cfg.enable
        && cfg.systemd.enable
        && cfg.checkConfig
        && cfg.package.outPath == self.inputs.noctalia.packages.x86_64-linux.default.outPath
        && service.Unit.PartOf == [ "graphical-session.target" ]
        && service.Unit.After == [ "niri.service" ]
        && service.Install.WantedBy == [ "niri.service" ]
        && service.Service.Type == "notify";
      message = "Framework Noctalia Shell must use the cached package and start after Niri readiness";
    }
    {
      assertion =
        let
          greeter = frameworkConfig.services.displayManager.noctalia-greeter;
          greetd = frameworkConfig.services.greetd;
          unit = frameworkConfig.systemd.services.greetd.serviceConfig;
          username = frameworkHome.home.username;
          sessions = builtins.unsafeDiscardStringContext "${frameworkConfig.services.displayManager.sessionData.desktops}/share";
        in
        greeter.enable
        && greeter.package.outPath == self.inputs.noctalia-greeter.packages.x86_64-linux.default.outPath
        && greeter.passwordlessSyncUsers == [ username ]
        && !greeter.settings.auth.allow_empty_password
        &&
          greetd.settings.initial_session == {
            command = "niri-session";
            user = username;
          }
        && greetd.settings.default_session.user == "greeter"
        && contains "XDG_DATA_DIRS=${sessions}" greetd.settings.default_session.command
        && contains "/bin/noctalia-greeter-session" greetd.settings.default_session.command
        && greetd.settings.terminal.vt == 1
        && unit.Type == "idle"
        && unit.KeyringMode == "inherit"
        && !frameworkConfig.systemd.services."autovt@tty1".enable
        && !frameworkConfig.systemd.services."getty@tty1".enable;
      message = "Framework Noctalia Greeter must preserve Niri login, session discovery, scoped sync, and VT1 ownership";
    }
    {
      assertion =
        let
          rules = frameworkConfig.security.pam.services.greetd.rules.session;
          inherit (self.nixosConfigurations.kellanved.pkgs) pam_fde_boot_pw;
          inject = rules.fde_boot_pw;
        in
        inject.enable
        && inject.order < rules.login.order
        && inject.control == "optional"
        && inject.modulePath == "${pam_fde_boot_pw}/lib/security/pam_fde_boot_pw.so"
        && inject.args == [ "inject_for=gkr" ]
        && frameworkConfig.security.pam.services.login.enableGnomeKeyring;
      message = "Framework must pass the boot key to GNOME Keyring before the greetd login session";
    }
    {
      assertion = self.nixosConfigurations.kellanved.pkgs.inkscape.outPath == pkgs.inkscape.outPath;
      message = "ordinary Framework pkgs.inkscape must be cache-compatible without a separate package argument";
    }
    {
      assertion = self.inputs.llm-agents.inputs.nixpkgs.rev == upstreamNixpkgsRevision;
      message = "llm-agents must retain its upstream CI nixpkgs pin for cached GitButler packages";
    }
    {
      assertion =
        (selectedPackage frameworkHome "gitbutler").outPath
        == self.inputs.llm-agents.packages.x86_64-linux.gitbutler.outPath;
      message = "Framework GitButler must use the upstream CI package, not the shared overlay build";
    }
    {
      assertion =
        (selectedPackage h "but").outPath == self.inputs.llm-agents.packages.x86_64-linux.but.outPath;
      message = "Dancer GitButler CLI must use the upstream CI package";
    }
    {
      assertion = (selectedPackage frameworkHome "inkscape").outPath == pkgs.inkscape.outPath;
      message = "Framework Inkscape must use the stock nixpkgs build, not a globally themed dependency";
    }
    {
      assertion =
        lib.elem "https://cache.numtide.com" c.nix.settings.substituters
        && lib.elem "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g=" c.nix.settings.trusted-public-keys;
      message = "Numtide cache must be configured with its published signature verification key";
    }
    {
      assertion =
        let
          hasSshfs = lib.any (p: lib.getName p == lib.getName pkgs.sshfs);
        in
        hasSshfs frameworkConfig.environment.systemPackages
        && !(hasSshfs (c.environment.systemPackages ++ h.home.packages));
      message = "SSHFS must be installed on Framework, not Dancer";
    }
    {
      assertion = !c.virtualisation.docker.enable && !(c.systemd.services ? docker);
      message = "dancer must not enable the Docker daemon";
    }
    {
      assertion = !(lib.elem "docker" c.users.users.roberto.extraGroups);
      message = "dancer must not grant Docker group access";
    }
    {
      assertion =
        !(lib.elem "/var/lib/docker" (
          map (entry: entry.directory) c.environment.persistence."/persist".directories
        ));
      message = "dancer must not bind Docker state into the rolled-back root";
    }
    {
      assertion =
        !h.programs.emacs.enable
        && !(builtins.any (name: lib.hasPrefix "emacs" name) (
          map lib.getName (c.environment.systemPackages ++ h.home.packages)
        ));
      message = "dancer must not enable or install Emacs";
    }
    {
      assertion = !(contains "美男象" h.programs.starship.settings.format);
      message = "dancer prompt must not include the Framework Chinese nickname";
    }
    {
      assertion =
        h.programs.starship.settings.hostname.ssh_only == false
        && contains "cyan" h.programs.starship.settings.hostname.format;
      message = "dancer prompt must always identify its host using cyan";
    }
    {
      assertion = h.programs.starship.settings.directory.style == "bold #5fafff";
      message = "dancer prompt directory must use its distinct blue palette";
    }
    {
      assertion = self.nixosConfigurations ? dancer;
      message = "flake must define nixosConfigurations.dancer";
    }
    {
      assertion = c.networking.hostName == "dancer";
      message = "dancer hostname must be dancer";
    }
    {
      assertion = c.nixpkgs.hostPlatform.system == "x86_64-linux";
      message = "dancer platform must be x86_64-linux";
    }
    {
      assertion = c.system.stateVersion == "26.05";
      message = "dancer system stateVersion must be 26.05";
    }
    {
      assertion = h.home.stateVersion == "26.05";
      message = "dancer home stateVersion must be 26.05";
    }
    {
      assertion = h.home.username == "roberto";
      message = "dancer home username must be roberto";
    }
    {
      assertion = h.home.homeDirectory == "/home/roberto";
      message = "dancer home directory must be /home/roberto";
    }
    {
      assertion = h.programs.git.settings.user.name == "Roberto Di Remigio Eikås";
      message = "dancer Git author name must match the shared identity";
    }
    {
      assertion = h.programs.git.settings.user.email == "roberto@totaltrash.xyz";
      message = "dancer Git author email must match the shared identity";
    }
    {
      assertion = h.programs.git.settings.gpg.format == "ssh";
      message = "dancer Git signing must use SSH format";
    }
    {
      assertion = h.programs.git.settings.commit.gpgSign == true;
      message = "dancer Git commits must be signed";
    }
    {
      assertion = h.programs.git.settings.tag.gpgSign == true;
      message = "dancer Git tags must be signed";
    }
    {
      assertion =
        (h.programs.git.settings.user.signingkey or null) == "/home/roberto/.ssh/git_signing_ed25519";
      message = "dancer Git signing key must be the local headless signing key path";
    }
    {
      assertion = h.services.ssh-agent.enable == true;
      message = "dancer must enable the Home Manager ssh-agent";
    }
    {
      assertion = !(contains ".1password" dancerSshAuthSock);
      message = "dancer SSH_AUTH_SOCK must not point at the 1Password socket";
    }
    {
      assertion = !(contains ".1password" dancerSshInitialization.bash);
      message = "dancer Bash SSH agent initialization must not use the 1Password socket";
    }
    {
      assertion = !(contains ".1password" dancerSshInitialization.fish);
      message = "dancer Fish SSH agent initialization must not use the 1Password socket";
    }
    {
      assertion = !(h.programs.git.settings ? merge);
      message = "dancer Git config must not require a GUI merge tool";
    }
    {
      assertion = h.programs.vscode.enable == false;
      message = "dancer must not activate VS Code";
    }
    {
      assertion = h.services.kenn-forge.enable == false;
      message = "dancer must not activate kenn-forge";
    }
    {
      assertion = builtins.all (name: lib.elem name dancerHomePackageNames) [
        "git"
        "gh"
        "tmux"
        "fish"
        "helix-wrapped"
        "ripgrep"
        "nixd"
        "but"
      ];
      message = "dancer home must include required shared development CLI packages and tmux";
    }
    {
      assertion = !c.programs.niri.enable;
      message = "dancer must not enable niri";
    }
    {
      assertion = !c.services.greetd.enable;
      message = "dancer must not enable greetd";
    }
    {
      assertion = disk.device == "/dev/nvme0n1";
      message = "dancer disk device must be /dev/nvme0n1";
    }
    {
      assertion = disk.content.partitions.ESP.size == "2G";
      message = "dancer ESP size must be 2G";
    }
    {
      assertion = luks.name == "encrypted";
      message = "dancer LUKS name must be encrypted";
    }
    {
      assertion = lib.elem "luks2" luks.extraFormatArgs;
      message = "dancer LUKS format must request luks2";
    }
    {
      assertion = builtins.all (name: builtins.hasAttr name subvolumes) [
        "/root"
        "/home"
        "/nix"
        "/persist"
        "/swap"
      ];
      message = "dancer must define required btrfs subvolumes";
    }
    {
      assertion = subvolumes."/swap".swap.swapfile.size == "8G";
      message = "dancer swapfile must be 8G";
    }
    {
      assertion = c.boot.resumeDevice == "";
      message = "dancer must not configure a resume device";
    }
    {
      assertion = !(builtins.any (param: lib.hasPrefix "amdgpu." param) c.boot.kernelParams);
      message = "dancer must not inherit AMD kernel parameters";
    }
    {
      assertion = c.services.openssh.enable;
      message = "dancer must enable the LAN-plus-Tailscale OpenSSH policy";
    }
    {
      assertion =
        let
          persisted = map (entry: entry.file) c.environment.persistence."/persist".files;
        in
        lib.all (
          key: lib.elem key.path persisted && lib.elem "${key.path}.pub" persisted
        ) c.services.openssh.hostKeys;
      message = "Dancer must persist every configured OpenSSH host key pair";
    }
    {
      assertion = c.services.openssh.openFirewall == false;
      message = "dancer SSH must not use OpenSSH's unrestricted firewall opening";
    }
    {
      assertion = c.services.openssh.settings.PermitRootLogin == "no";
      message = "dancer SSH must deny root login";
    }
    {
      assertion = c.services.openssh.settings.PasswordAuthentication == false;
      message = "dancer SSH must disable password authentication";
    }
    {
      assertion = c.services.openssh.settings.KbdInteractiveAuthentication == false;
      message = "dancer SSH must disable keyboard-interactive authentication";
    }
    {
      assertion =
        c.users.users.roberto.openssh.authorizedKeys.keys == [
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICJ9IOPT5M3d01EAiSbDV7fCpqO2mEqH2ibbZoTSfZ+H kellanved"
        ];
      message = "dancer SSH must authorize only the approved initial login key";
    }
    {
      assertion = !(lib.elem 22 c.networking.firewall.allowedTCPPorts);
      message = "dancer firewall must not globally open TCP/22";
    }
    {
      assertion = builtins.all (iface: iface == "lo") c.networking.firewall.trustedInterfaces;
      message = "dancer firewall must not trust physical interfaces";
    }
    {
      assertion = c.networking.nftables.enable == false;
      message = "dancer SSH firewall policy must pin the iptables backend";
    }
    {
      assertion = c.services.logind.settings.Login.HandleLidSwitch == "ignore";
      message = "dancer lid switch policy must ignore";
    }
    {
      assertion = c.systemd.sleep.settings.Sleep.AllowSuspend == false;
      message = "dancer suspend must be disabled";
    }
    {
      assertion = c.systemd.sleep.settings.Sleep.AllowHibernation == false;
      message = "dancer hibernation must be disabled";
    }
    {
      assertion = c.systemd.targets.sleep.enable == false;
      message = "dancer sleep target must be masked";
    }
    {
      assertion = c.systemd.targets.suspend.enable == false;
      message = "dancer suspend target must be masked";
    }
    {
      assertion = c.systemd.targets.hibernate.enable == false;
      message = "dancer hibernate target must be masked";
    }
    {
      assertion = builtins.attrNames c.sops.secrets == [ ];
      message = "dancer must not configure existing SOPS secrets";
    }
  ]
  ++ [
    {
      assertion = kellanved.git.user.name == "Roberto Di Remigio Eikås";
      message = "kellanved Git author name changed";
    }
    {
      assertion = kellanved.git.user.email == "roberto@totaltrash.xyz";
      message = "kellanved Git author email changed";
    }
    {
      assertion =
        lib.hasPrefix "ssh-ed25519 " kellanved.git.user.signingkey && kellanved.git.commit.gpgSign;
      message = "Framework commits must use SSH signing";
    }
    {
      assertion =
        kellanved.hostname == "kellanved"
        && kellanved.stateVersion == "24.11"
        && kellanved.homeStateVersion == "24.11"
        && kellanved.niri
        && kellanved.greetd
        && kellanved.resumeDevice != ""
        && lib.any (lib.hasPrefix "resume_offset=") kellanved.kernelParams
        && kellanved.fileSystems."/persist".neededForBoot;
      message = "Framework must retain its local desktop, persistent state and hibernation configuration";
    }
    {
      assertion =
        !frameworkConfig.services.openssh.enable
        && !lib.elem 22 frameworkConfig.networking.firewall.allowedTCPPorts;
      message = "Framework is an SSH client only";
    }
    {
      assertion =
        lib.all
          (
            host:
            host.users.users.roberto.hashedPassword == null
            && host.users.users.roberto.hashedPasswordFile == "/persist/secrets/roberto-password-hash"
            && lib.all (user: user == "root") host.nix.settings.trusted-users
          )
          [
            c
            frameworkConfig
          ];
      message = "Linux hosts must provision the password hash at runtime and restrict daemon trust to root";
    }
  ];
  failures = builtins.filter (check: !check.assertion) assertions;
in
assert
  failures == [ ] || throw (builtins.concatStringsSep "\n" (map (check: check.message) failures));
pkgs.runCommand "host-invariants" { } ''
  touch "$out"
''
