# https://discourse.nixos.org/t/automatically-unlocking-the-gnome-keyring-using-luks-key-with-greetd-and-hyprland/54260/11
{
  config,
  lib,
  pkgs,
  noctaliaGreeterPackage,
  ...
}:
let
  username = "roberto";
  session = "niri-session";
  greeter = config.services.displayManager.noctalia-greeter;

  # Package for pam_fde_boot_pw - retrieves LUKS password from systemd
  # https://git.sr.ht/~kennylevinsen/pam_fde_boot_pw
  pam_fde_boot_pw = pkgs.stdenv.mkDerivation {
    pname = "pam_fde_boot_pw";
    version = "0.1.0";

    src = pkgs.fetchzip {
      url = "https://git.sr.ht/~kennylevinsen/pam_fde_boot_pw/archive/49bf498fd8d13f73e4a24221818a8a5d2af20088.tar.gz";
      sha256 = "sha256-dS9ufryg3xfxgUzJKDgrvMZP2qaYH+WJQFw1ogl1isc=";
    };

    nativeBuildInputs = [
      pkgs.pkg-config
      pkgs.meson
      pkgs.ninja
    ];
    buildInputs = [
      pkgs.pam
      pkgs.systemd
      pkgs.keyutils
    ];
  };
in
{
  environment.systemPackages = with pkgs; [
    libsecret
    gnome-keyring
    libgnome-keyring
  ];

  # Enable the graphical frontend for managing keyring
  programs.seahorse.enable = true;

  # PAM Configuration
  security.pam.services = {
    # The key insight: greetd's initial_session (autologin) doesn't call PAM auth,
    # so we inject the LUKS password during the session phase instead using pam_fde_boot_pw.
    # See: https://lists.sr.ht/~kennylevinsen/greetd-devel/%3CCAOVAYzup8rEVtq1q4Bw5jZS=tf1WyeWwhHB0jgHvoZyhUuGZeg@mail.gmail.com%3E
    greetd = {
      # Inject the boot passphrase before greetd includes login's session rules,
      # which start GNOME Keyring.
      rules.session.fde_boot_pw = {
        order = config.security.pam.services.greetd.rules.session.login.order - 100;
        enable = true;
        control = "optional";
        modulePath = "${pam_fde_boot_pw}/lib/security/pam_fde_boot_pw.so";
        args = [ "inject_for=gkr" ];
      };
    };
    # Enable gnome-keyring for other PAM services
    greetd-password.enableGnomeKeyring = true;
    login.enableGnomeKeyring = true;
    gdm-password.enableGnomeKeyring = true;
  };

  services = {
    # Enable gnome-keyring service
    gnome.gnome-keyring.enable = true;

    displayManager.noctalia-greeter = {
      enable = true;
      package = noctaliaGreeterPackage;
      passwordlessSyncUsers = [ username ];

      settings = {
        session.default = "Niri";
        user.default = username;

        appearance = {
          scheme = "Synced";
          password_style = "default";
        };

        idle.timeout = 300;

        keyboard = {
          layout = "it,no,se,us";
          variant = "us,,,colemak";
          options = "grp:alt_shift_toggle";
          numlock = true;
        };

        auth = {
          allow_empty_password = false;
          request_timeout = 60;
        };
      };
    };

    # Keep automatic login as greetd's initial session and the greeter for relogin.
    greetd = {
      enable = true;
      settings = {
        initial_session = {
          command = session;
          user = username;
        };
        default_session = {
          user = "greeter";
          # The native module leaves out the display manager's session search path.
          command = lib.escapeShellArgs [
            (lib.getExe' pkgs.coreutils "env")
            "XDG_DATA_DIRS=${config.services.displayManager.sessionData.desktops}/share"
            (lib.getExe' greeter.package "noctalia-greeter-session")
            "--"
          ];
        };
      };
    };

  };

  # greetd systemd service configuration
  # CRITICAL for autologin to work properly
  systemd.services = {
    greetd.serviceConfig = {
      Type = "idle"; # DO NOT CHANGE - "simple" breaks autologin!
      StandardInput = "tty";
      StandardOutput = "tty";
      StandardError = "journal"; # without this errors will spam on screen
      # without the following bootlogs will spam on screen
      TTYReset = true;
      TTYVHangup = true;
      TTYVTDisallocate = true;
      KeyringMode = lib.mkForce "inherit";
    };

    # Disable getty@tty1 to prevent TTY interference
    # https://github.com/NixOS/nixpkgs/issues/103746
    "getty@tty1".enable = false;
    "autovt@tty1".enable = false;
  };
}
