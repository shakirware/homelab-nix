{ config, lib, pkgs, ... }:

let
  puid = toString config.homelab.ids.uid;
  pgid = toString config.homelab.ids.mediaGid;

  port = 6060;

  net = "books-net";
  podman = "${pkgs.podman}/bin/podman";
  bash = "${pkgs.bash}/bin/bash";
  secretName = "grimmory.env";
  secretFile = config.sops.templates.${secretName}.path;
in {
  sops.secrets."grimmory/db_password" = { };
  sops.secrets."grimmory/root_password" = { };

  # Database credential changes require coordinated MariaDB account migration.
  sops.templates.${secretName} = {
    content = ''
      DATABASE_PASSWORD=${config.sops.placeholder."grimmory/db_password"}
      MYSQL_PASSWORD=${config.sops.placeholder."grimmory/db_password"}
      MYSQL_ROOT_PASSWORD=${config.sops.placeholder."grimmory/root_password"}
    '';
    owner = "root";
    group = "root";
    mode = "0400";
    restartUnits = [ ];
  };

  systemd.services."podman-network-${net}" = {
    description = "Ensure Podman network ${net} exists";
    wantedBy = [ "multi-user.target" ];
    after = [ "podman.service" ];
    requires = [ "podman.service" ];

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = ''
        ${bash} -lc "${podman} network inspect ${net} >/dev/null 2>&1 || ${podman} network create ${net}"
      '';
    };
  };

  virtualisation.oci-containers.containers.grimmory-db = {
    image = "lscr.io/linuxserver/mariadb:11.8.10@sha256:47ccee764b4749c5071013575333f5a24c50b0aba678179b3fd30637cbcce7ee";
    environment = {
      PUID = puid;
      PGID = pgid;
      TZ = config.time.timeZone;
      MYSQL_DATABASE = "grimmory";
      MYSQL_USER = "grimmory";
    };

    environmentFiles = [ secretFile ];
    volumes = [ "/srv/appdata/grimmory/mariadb/config:/config" ];
    extraOptions = [
      "--network=${net}"
      "--network-alias=grimmory-db"
    ];
  };

  systemd.services.podman-grimmory-db = {
    wants = [ "network-online.target" ];
    after = [ "podman-network-${net}.service" ];
    requires = [ "podman-network-${net}.service" ];
  };

  systemd.services.grimmory-db-ready = {
    description = "Wait for Grimmory MariaDB to accept connections";
    after = [ "podman-grimmory-db.service" ];
    requires = [ "podman-grimmory-db.service" ];
    before = [ "podman-grimmory.service" ];

    path = [ pkgs.coreutils pkgs.podman ];

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };

    script = ''
      set -euo pipefail

      for _ in $(seq 1 60); do
        if ${podman} exec grimmory-db mariadb-admin ping -h 127.0.0.1 --silent >/dev/null 2>&1; then
          exit 0
        fi
        sleep 2
      done

      echo "Grimmory MariaDB did not become ready" >&2
      exit 1
    '';
  };

  virtualisation.oci-containers.containers.grimmory = {
    image = "ghcr.io/grimmory-tools/grimmory:v3.5.1@sha256:678d8e8af92f3587d4cfae28ffbe44854105ea56fed6b9590fc56b454f512585";
    environment = {
      USER_ID = puid;
      GROUP_ID = pgid;
      TZ = config.time.timeZone;
      DATABASE_URL = "jdbc:mariadb://grimmory-db:3306/grimmory";
      DATABASE_USERNAME = "grimmory";
      SWAGGER_ENABLED = "false";
      DISK_TYPE = "LOCAL";
      JAVA_TOOL_OPTIONS = "-Xms256m -Xmx1536m";
      SPRING_THREADS_VIRTUAL_ENABLED = "false";
    };

    environmentFiles = [ secretFile ];

    volumes = [
      "/srv/appdata/grimmory/data:/app/data"
      "/srv/media/books/library:/books"
      "/srv/media/books/bookdrop:/bookdrop"
    ];

    extraOptions = [
      "--network=${net}"
      "--health-cmd=wget -q -O /dev/null -T 10 http://localhost:${toString port}/api/v1/healthcheck"
      "--health-interval=60s"
      "--health-timeout=15s"
      "--health-start-period=120s"
      "--health-retries=3"
      "--health-on-failure=restart"
    ];
  };

  systemd.services.podman-grimmory = {
    wants = [ "network-online.target" ];
    after = [
      "podman-network-${net}.service"
      "grimmory-db-ready.service"
      "network-online.target"
      "srv-media.mount"
    ];
    requires = [
      "podman-network-${net}.service"
      "grimmory-db-ready.service"
    ];
    unitConfig.RequiresMountsFor = [ "/srv/media" ];
  };

  homelab.containers.grimmory = {
    publish.${toString port} = [ config.homelab.ips.gw ];
    appdata = [
      "/srv/appdata/grimmory"
      "/srv/appdata/grimmory/data"
      "/srv/appdata/grimmory/mariadb"
      "/srv/appdata/grimmory/mariadb/config"
    ];
  };

  networking.firewall.interfaces."podman4" = {
    allowedUDPPorts = [ 53 ];
    allowedTCPPorts = [ 53 ];
  };

  homelab.backup = {
    # Books are backed up on vm-storage; root squash blocks reading them here.
    paths = [ "/srv/appdata/grimmory/data" ];
    mysql = [{ container = "grimmory-db"; }];
  };
}
