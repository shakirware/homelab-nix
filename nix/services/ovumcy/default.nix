{ config, lib, ... }:

let
  port = 8090;

  appdataDir = "/var/lib/ovumcy";
  dataDir = "${appdataDir}/data";
  fenceDir = "${appdataDir}/fence";

  gwIp = config.homelab.ips.gw;

  uid = "10001";

  envName = "ovumcy.env";
in {
  sops.secrets."ovumcy/secret_key" = { };

  sops.templates.${envName}.content = ''
    SECRET_KEY=${config.sops.placeholder."ovumcy/secret_key"}
  '';

  systemd.tmpfiles.rules = lib.mkAfter [
    "d ${appdataDir} 0750 root root - -"
    "d ${dataDir} 0700 ${uid} ${uid} - -"
    "d ${fenceDir} 0700 ${uid} ${uid} - -"
  ];

  virtualisation.oci-containers.containers.ovumcy = {
    image = "ghcr.io/ovumcy/ovumcy-web:v2.4.1@sha256:85621567a288ee05bcdc803262c1942c28d086117545e45b2fde51bcaa1527b6";

    environment = {
      TZ = config.time.timeZone;
      DEFAULT_LANGUAGE = "en";
      REGISTRATION_MODE = "closed";

      DB_DRIVER = "sqlite";
      DB_PATH = "/app/data/ovumcy.db";
      CALENDAR_FEED_FENCE_PATH = "/app/fence/calendar-feed.fence";

      COOKIE_SECURE = "true";
      TRUST_PROXY_ENABLED = "true";
      PROXY_HEADER = "X-Real-IP";
      TRUSTED_PROXIES = gwIp;

      REMINDER_SCHEDULER_ENABLED = "false";
      OIDC_ENABLED = "false";
      AUDIT_LOG_ENABLED = "false";
    };

    environmentFiles = [ config.sops.templates.${envName}.path ];

    volumes = [
      "${dataDir}:/app/data"
      "${fenceDir}:/app/fence"
    ];

    extraOptions = [
      "--init"
      "--read-only"
      "--tmpfs=/tmp"
      "--cap-drop=ALL"
      "--security-opt=no-new-privileges"
    ];
  };

  homelab.containers.ovumcy.publish.${toString port} = {
    sources = [ gwIp ];
    to = 8080;
  };

  homelab.backup = {
    paths = [ dataDir ];
    exclude = [ "${dataDir}/ovumcy.db" ];
    sqlite = [ "${dataDir}/ovumcy.db" ];
  };
}
