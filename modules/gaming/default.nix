{ pkgs, lib, ... }:

{
  # Spotify
  environment.systemPackages = with pkgs; [
    discord
    mangohud
    protonup-qt
  ];
  
  allowedUnfreePackages = [
    "steam"
    "steam-unwrapped"
    "discord"
    "discord-unwrapped"
  ];

  hardware.steam-hardware.enable = true;

  environment.sessionVariables = {
    __GL_SHADER_DISK_CACHE_SIZE = "10737418240"; # 10 GB in bytes
    __GL_SHADER_DISK_CACHE_SKIP_CLEANUP = "1";
  };

  programs.steam = {
    enable = true;
    remotePlay.openFirewall = true; # Port for Steam Remote Play
    dedicatedServer.openFirewall = true; # Port for dedicated server
  };
}
