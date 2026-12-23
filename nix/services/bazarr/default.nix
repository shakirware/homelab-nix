{ config, lib, ... }:

let
  puid = toString config.homelab.ids.uid;
  pgid = toString config.homelab.ids.mediaGid;

  appdataDir = "/srv/appdata/bazarr";
in {
  virtualisation.oci-containers.containers.bazarr = {
    image = "lscr.io/linuxserver/bazarr:version-v1.6.3@sha256:80949d78aac6b9b1fb7a242b480e74b0370a80be966fc14bdd2133ecd93098fa";
    environment = {
      PUID = puid;
      PGID = pgid;
      TZ = config.time.timeZone;
    };

    # Same /media mount as Sonarr and Radarr, so their paths need no mapping.
    volumes = [
      "${appdataDir}:/config"
      "/srv/media:/media"
    ];
  };

  homelab.containers.bazarr = {
    publish."6767" = [ config.homelab.ips.gw ];
    media = true;
    appdata = appdataDir;
  };

  systemd.services.podman-bazarr.after =
    [ "podman-sonarr.service" "podman-radarr.service" ];

  homelab.backup = {
    paths = [ "${appdataDir}/config" ];
    sqlite = [ "${appdataDir}/db/bazarr.db" ];
  };
}
