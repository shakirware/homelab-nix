{ config, lib, ... }:

let
  puid = "1000";
  pgid = "1001";
in {
  virtualisation.oci-containers.containers.qbittorrent = {
    image = "lscr.io/linuxserver/qbittorrent:version-5.3.1_v2.1.3@sha256:d8a89f6696f87d5c8490cdea6c18ce997841dd86444920c17989eb4faddd345a";
    environment = {
      PUID = puid;
      PGID = pgid;
      TZ = config.time.timeZone;

      WEBUI_PORT = "8080";
    };

    volumes = [ "/srv/appdata/qbittorrent:/config" "/srv/downloads:/data" ];
  };

  homelab.containers.qbittorrent.vpn = true;

  homelab.backup.paths = [ "/srv/appdata/qbittorrent" ];
}
