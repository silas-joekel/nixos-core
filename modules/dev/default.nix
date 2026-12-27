{ pkgs, ... }:

let
  nx = pkgs.writeShellApplication {
    name = "nx";
    runtimeInputs = [
      pkgs.nodejs_22
      pkgs.pnpm
    ];
    text = ''
      if [ -x ./node_modules/.bin/nx ]; then
        exec ./node_modules/.bin/nx "$@"
      fi
      exec pnpm dlx nx "$@"
    '';
  };
in
{
  programs.git = {
    enable = true;
    lfs.enable = true;
  };

  virtualisation.docker = {
    enable = true;
    # The Compose plugin is what current Docker installs expose as `docker compose`.
    package = pkgs.docker;
  };

  environment.systemPackages = with pkgs; [
    docker-compose
    nodejs_22
    pnpm
    nx
    jdk21
    maven
    python3
    uv
    mise
    pre-commit
  ];
}
