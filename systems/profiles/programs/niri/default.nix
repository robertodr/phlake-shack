{ pkgs, ... }:

{
  programs.niri = {
    enable = true;
    package = pkgs.niri;
    # Thunar owns file management; the GTK portal handles file selection.
    # Avoid also advertising Nautilus as org.freedesktop.FileManager1.
    useNautilus = false;
  };

  environment = {
    sessionVariables = {
      # needed for electron-based applications to look OK on Wayland
      NIXOS_OZONE_WL = "1";
    };
    systemPackages = [ pkgs.xwayland-satellite ];
  };

  xdg.portal = {
    xdgOpenUsePortal = true;
    # NixOS's Niri module supplies the portal packages and baseline routing.
    config.niri = {
      "org.freedesktop.impl.portal.AppChooser" = "gtk";
      "org.freedesktop.impl.portal.Print" = "gtk";
      "org.freedesktop.impl.portal.RemoteDesktop" = "gnome";
      "org.freedesktop.impl.portal.ScreenCast" = "gnome";
      "org.freedesktop.impl.portal.Screenshot" = "gnome";
    };
  };

  security.pam.services.niri.enableGnomeKeyring = true;
}
