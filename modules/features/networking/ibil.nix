# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2022-2025 Brian McGillion
# Ibil route planner and satellite maps, behind a password
#
# Usage:
#   features.networking.ibil = {
#     enable = true;
#     domain = "planner.example.com";
#     passwordFile = config.sops.secrets.ibil-htpasswd.path;
#   };
#
#   /srv/ibil/planner  the planner, a folder of static files
#   /srv/ibil/maps     the map pictures, as satellite/{z}/{x}/{y}.png
{
  config,
  lib,
  ...
}:
let
  cfg = config.features.networking.ibil;
in
{
  options.features.networking.ibil = {
    enable = lib.mkEnableOption "the Ibil route planner and satellite maps";

    domain = lib.mkOption {
      type = lib.types.str;
      example = "planner.example.com";
      description = "Host name of the planner. Browsers keep the drives for this name.";
    };

    passwordFile = lib.mkOption {
      type = lib.types.path;
      example = "/run/secrets/ibil-htpasswd";
      description = "htpasswd file, readable by nginx, of who may use the planner and the maps.";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.tmpfiles.rules = [
      "d /srv/ibil/planner 0755 brian users -"
      "d /srv/ibil/maps 0755 brian users -"
    ];

    security.acme.acceptTerms = true;

    networking.firewall.allowedTCPPorts = [
      80
      443
    ];

    services.nginx = {
      enable = true;
      recommendedGzipSettings = true;
      recommendedOptimisation = true;
      recommendedTlsSettings = true;

      virtualHosts.${cfg.domain} = {
        enableACME = true;
        forceSSL = true;
        basicAuthFile = cfg.passwordFile;
        root = "/srv/ibil/planner";
        locations = {
          "/".extraConfig = ''
            add_header Cache-Control "no-cache";
          '';
          # The folder has the version in its name.
          "/maplibre/".extraConfig = ''
            add_header Cache-Control "private, max-age=31536000";
          '';
          # The pictures are JPEG, whatever their name says.
          "~ \"^/tiles/([0-9]+)/([0-9]+)/([0-9]+)\\.jpg$\"" = {
            alias = "/srv/ibil/maps/satellite/$1/$2/$3.png";
            extraConfig = ''
              types { }
              default_type image/jpeg;
              add_header Cache-Control "private, max-age=2592000";
              access_log off;
              log_not_found off;
            '';
          };
        };
      };
    };
  };
}
