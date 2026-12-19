{ config, lib, ... }:

let
  puid = toString config.homelab.ids.uid;
  pgid = toString config.homelab.ids.mediaGid;
in {
  virtualisation.oci-containers.containers.radarr = {
    image = "lscr.io/linuxserver/radarr:version-7.0.3.10918@sha256:07d984c203ea7f124d7382cf8155b3a84737f2d7877447259c9d20b69702d994";
    environment = {
      PUID = puid;
      PGID = pgid;
      TZ = config.time.timeZone;
      # Host headers Radarr answers to (loopback and its own hostname are
      # always allowed): Caddy, and vm-media's IP, which Prowlarr, Seerr,
      # Cleanuparr, Profilarr and Homepage use.
      RADARR__SERVER__ALLOWEDHOSTS =
        "radarr.${config.homelab.baseDomain},${config.homelab.ips.media}";
    };

    volumes = [
      "/srv/appdata/radarr:/config"
      "/srv/downloads:/downloads"
      "/srv/media:/media"
    ];
  };

  homelab.containers.radarr = {
    publish."7878" = [ config.homelab.ips.gw ];
    media = true;
  };

  homelab.backup = {
    paths = [ "/srv/appdata/radarr/config.xml" ];
    sqlite = [ "/srv/appdata/radarr/radarr.db" ];
  };
}
