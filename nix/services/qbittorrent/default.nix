{ config, lib, ... }:

let
  puid = "1000";
  pgid = "1001";
in {
  virtualisation.oci-containers.containers.qbittorrent = {
    image = "lscr.io/linuxserver/qbittorrent:version-5.3.1_v2.1.3@sha256:bed7ec2b4268d7a904c864440a78c18ecc53e6b7e054413e9d1c99afb8c7f163";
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
