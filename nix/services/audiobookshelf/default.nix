{ config, lib, ... }:

let
  port = 13378;
in {
  virtualisation.oci-containers.containers.audiobookshelf = {
    image = "ghcr.io/advplyr/audiobookshelf:2.39.0@sha256:2a75a62a6f03133ec03a9464f925269fb97c9ccc2d044a469641d79297cf10ed";
    volumes = [
      "/srv/media/audiobooks:/audiobooks"
      "/srv/appdata/audiobookshelf/metadata:/metadata"
      "/srv/appdata/audiobookshelf/config:/config"
    ];

  };

  systemd.services.podman-audiobookshelf = {
    wants = [ "network-online.target" ];
  };

  homelab.containers.audiobookshelf = {
    media = true;
    publish.${toString port} = { sources = [ config.homelab.ips.gw ]; to = 80; };
    appdata = [
      "/srv/appdata/audiobookshelf"
      "/srv/appdata/audiobookshelf/config"
      "/srv/appdata/audiobookshelf/metadata"
    ];
  };

  homelab.backup = {
    paths = [
      "/srv/appdata/audiobookshelf/config"
      "/srv/appdata/audiobookshelf/metadata"
    ];
    exclude = [ "/srv/appdata/audiobookshelf/config/absdatabase.sqlite" ];
    sqlite = [ "/srv/appdata/audiobookshelf/config/absdatabase.sqlite" ];
  };
}
