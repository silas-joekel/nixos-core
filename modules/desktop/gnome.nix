{ pkgs, ... }:

{
  services.displayManager.gdm.enable = true;
  services.desktopManager.gnome.enable = true;

  # Keep the desktop usable and leave out the extra GNOME apps.
  environment.gnome.excludePackages = with pkgs; [
    epiphany
    gnome-calendar
    gnome-contacts
    gnome-maps
    gnome-music
    gnome-weather
    gnome-clocks
    gnome-characters
    gnome-connections
    gnome-tour
    decibels
    showtime
    snapshot
    simple-scan
    yelp
    gnome-font-viewer
  ];

  services.desktopManager.gnome.extraGSettingsOverrides = ''
    [org.gnome.shell]
    favorite-apps=['org.gnome.Nautilus.desktop', 'org.gnome.Console.desktop', 'org.gnome.TextEditor.desktop']
  '';


  services.xserver = {
    enable = true;
    xkb.layout = "de";
  };
  
  services.printing.enable = true;
  services.avahi.enable = true;
  services.avahi.nssmdns4 = true;

  # Exklusive GNOME-Pakete
  environment.systemPackages = with pkgs; [
    gnome-tweaks
    gnomeExtensions.appindicator
    gnomeExtensions.dash-to-dock
  ];
  
  # Audio
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };
}
