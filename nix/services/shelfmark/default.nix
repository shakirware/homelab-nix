{ config, lib, ... }:

let
  puid = toString config.homelab.ids.uid;
  pgid = toString config.homelab.ids.mediaGid;

  port = 8084;
in {
  homelab.containers.shelfmark.appdata = "/srv/appdata/shelfmark";

  virtualisation.oci-containers.containers.shelfmark = {
    image = "ghcr.io/calibrain/shelfmark:v1.8.0@sha256:651adb415c529b5e0764522a28fcae0f1a4f41c1ae3ef7df1052a97b9762a733";
    environment = {
      PUID = puid;
      PGID = pgid;
      TZ = config.time.timeZone;
      FLASK_PORT = toString port;
      INGEST_DIR = "/books";
      SEARCH_MODE = "universal";
      SHOW_COMBINED_SELECTOR = "false";
      BOOKS_OUTPUT_MODE = "folder";
      FILE_ORGANIZATION = "none";
      HARDLINK_TORRENTS = "false";
      DESTINATION_AUDIOBOOK = "/audiobooks";
      FILE_ORGANIZATION_AUDIOBOOK = "organize";
      HARDLINK_TORRENTS_AUDIOBOOK = "false";
    };

    volumes = [
      "/srv/appdata/shelfmark:/config"
      "/srv/media/books/bookdrop:/books"
      "/srv/media/audiobooks:/audiobooks"
      "/srv/downloads:/data"
    ];

    extraOptions = [ "--network=container:gluetun" ];
  };

  systemd.services.podman-shelfmark = {
    wants = [ "network-online.target" ];
    after = [
      "network-online.target"
      "srv-media.mount"
      "srv-downloads.mount"
      "podman-gluetun.service"
    ];
    requires = [ "podman-gluetun.service" ];
    unitConfig.RequiresMountsFor = [ "/srv/media" "/srv/downloads" ];
  };

  homelab.firewall.restrict.${toString port} = [ config.homelab.ips.gw ];

  homelab.backup = {
    paths = [ "/srv/appdata/shelfmark" ];
    exclude = [ "/srv/appdata/shelfmark/users.db" ];
    sqlite = [ "/srv/appdata/shelfmark/users.db" ];
  };
}
