{ config, lib, pkgs, ... }:

let
  apiPort = 3000;
  filesPort = 3125;
  webPort = 3002;

  baseDomain = config.homelab.baseDomain;

  apiHost = "notes-api.${baseDomain}";
  apiUrl = "https://${apiHost}";

  filesHost = "notes-files.${baseDomain}";

  baseDir = "/srv/appdata/standardnotes";
  logsDir = "${baseDir}/logs";
  uploadsDir = "${baseDir}/uploads";

  envName = "standardnotes.env";
  mysqlEnvName = "standardnotes-mysql.env";
  envFile = config.sops.templates.${envName}.path;
  mysqlEnvFile = config.sops.templates.${mysqlEnvName}.path;
  localstackBootstrap = "${baseDir}/localstack_bootstrap.sh";

  podman = "${pkgs.podman}/bin/podman";
  snNet = "podman";

  podmanIfaces = ''{ "podman0", "cni-podman0" }'';

  serverImage =
    "docker.io/standardnotes/server:latest@sha256:6c1532b31dabf5b3e644fb2a458d3795f28138ac1ac5c4505a9fa1cea10524bb";
  webImage = "docker.io/standardnotes/web:latest@sha256:dae356fc6989228112012a48acc8cac3c89d97b2c4fa3d4574e8a2eb4dddae5b";

  localstackImage = "docker.io/localstack/localstack:3.8@sha256:b279c01f4cfb8f985a482e4014cabc1e2697b9d7a6c8c8db2e40f4d9f93687c7";
  mysqlImage = "docker.io/library/mysql:8@sha256:32e5836cf9530d670b55a27114f647c7d6bca27efacb87b47f83b41e7362c378";
  redisImage = "docker.io/library/redis:6.2-alpine@sha256:3f9c6e23ed6bea3b41d0ef709fc164c1a0b7c00d5a21a60e0e9c33ada5496881";

  mysqlVol = "standardnotes-mysql";
  redisVol = "standardnotes-redis";

  waitScript = pkgs.writeShellScript "standardnotes-wait-deps" ''
    set -euo pipefail

    if [ ! -f "${mysqlEnvFile}" ]; then
      echo "standardnotes: missing ${mysqlEnvFile}" >&2
      exit 1
    fi

    DB_PASS="$(grep '^MYSQL_ROOT_PASSWORD=' "${mysqlEnvFile}" | cut -d= -f2- || true)"
    if [ -z "$DB_PASS" ]; then
      echo "standardnotes: MYSQL_ROOT_PASSWORD not found in ${mysqlEnvFile}" >&2
      exit 1
    fi

    echo "standardnotes: waiting for mysql..."
    for i in $(seq 1 150); do
      if ${podman} exec db_self_hosted mysqladmin ping -uroot -p"$DB_PASS" --silent >/dev/null 2>&1; then
        break
      fi
      sleep 2
    done
    ${podman} exec db_self_hosted mysqladmin ping -uroot -p"$DB_PASS" --silent >/dev/null

    echo "standardnotes: waiting for redis..."
    for i in $(seq 1 150); do
      if ${podman} exec cache_self_hosted redis-cli ping 2>/dev/null | grep -q PONG; then
        break
      fi
      sleep 2
    done
    ${podman} exec cache_self_hosted redis-cli ping | grep -q PONG

    echo "standardnotes: db + cache ready"
  '';
in {
  sops.secrets."standardnotes/db_password" = { };
  sops.secrets."standardnotes/auth_jwt_secret" = { };
  sops.secrets."standardnotes/auth_server_encryption_key" = { };
  sops.secrets."standardnotes/valet_token_secret" = { };

  # Database credential changes require a coordinated MySQL migration.  These
  # templates deliberately do not restart containers automatically.
  #
  # COOKIE_DOMAIN must stay on the API host: the auth server issues session
  # cookies scoped to it, so widening this to the base domain would invalidate
  # every existing session.  Change only as a deliberate, announced migration.
  sops.templates.${envName} = {
    content = ''
      DB_HOST=db
      DB_PORT=3306
      DB_USERNAME=std_notes_user
      DB_PASSWORD=${config.sops.placeholder."standardnotes/db_password"}
      DB_DATABASE=standard_notes_db
      DB_TYPE=mysql
      REDIS_PORT=6379
      REDIS_HOST=cache
      CACHE_TYPE=redis
      AUTH_JWT_SECRET=${config.sops.placeholder."standardnotes/auth_jwt_secret"}
      AUTH_SERVER_ENCRYPTION_SERVER_KEY=${config.sops.placeholder."standardnotes/auth_server_encryption_key"}
      VALET_TOKEN_SECRET=${config.sops.placeholder."standardnotes/valet_token_secret"}
      COOKIE_DOMAIN=${apiHost}
      PUBLIC_FILES_SERVER_URL=https://${filesHost}
    '';
    owner = "root";
    group = "root";
    mode = "0400";
    restartUnits = [ ];
  };

  sops.templates.${mysqlEnvName} = {
    content = ''
      MYSQL_ROOT_PASSWORD=${config.sops.placeholder."standardnotes/db_password"}
      MYSQL_PASSWORD=${config.sops.placeholder."standardnotes/db_password"}
    '';
    owner = "root";
    group = "root";
    mode = "0400";
    restartUnits = [ ];
  };

  systemd.tmpfiles.rules = lib.mkAfter [
    "d ${baseDir} 0700 root root - -"
    "d ${logsDir} 0750 root root - -"
    "d ${uploadsDir} 0750 root root - -"
  ];

  systemd.services.standardnotes-config = {
    description = "Prepare Standard Notes directories and LocalStack bootstrap";
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };

    path = [ pkgs.coreutils pkgs.bash pkgs.curl ];

    script = ''
            set -euo pipefail

            install -d -m 0700 ${baseDir}
            install -d -m 0750 ${logsDir} ${uploadsDir}

            if [ ! -f ${localstackBootstrap} ]; then
              curl -fsSL https://raw.githubusercontent.com/standardnotes/server/main/docker/localstack_bootstrap.sh \
                -o ${localstackBootstrap}
              chmod 0755 ${localstackBootstrap}
            fi

    '';
  };

  virtualisation.oci-containers.containers = {
    server_self_hosted = {
      image = serverImage;
      environment = { TZ = config.time.timeZone; };
      environmentFiles = [ envFile ];

      ports = [
        "0.0.0.0:${toString apiPort}:3000"
        "0.0.0.0:${toString filesPort}:3104"
      ];

      volumes = [
        "${logsDir}:/var/lib/server/logs"
        "${uploadsDir}:/opt/server/packages/files/dist/uploads"
      ];

      extraOptions = [ "--network=${snNet}" ];
    };

    localstack_self_hosted = {
      image = localstackImage;
      environment = {
        SERVICES = "sns,sqs";
        HOSTNAME_EXTERNAL = "localstack";
        LS_LOG = "warn";
      };

      volumes = [
        "${localstackBootstrap}:/etc/localstack/init/ready.d/localstack_bootstrap.sh:ro"
      ];

      extraOptions = [
        "--network=${snNet}"
        "--network-alias=localstack"
        "--health-cmd=i=0; until .venv/bin/localstack status services --format=json >/dev/null 2>&1; do i=$((i+1)); [ $i -ge 12 ] && exit 1; sleep 5; done"
        "--health-interval=10s"
        "--health-timeout=75s"
        "--health-start-period=15s"
        "--health-retries=5"
      ];
    };

    db_self_hosted = {
      image = mysqlImage;
      environment = {
        MYSQL_DATABASE = "standard_notes_db";
        MYSQL_USER = "std_notes_user";
      };

      environmentFiles = [ mysqlEnvFile ];
      volumes = [ "${mysqlVol}:/var/lib/mysql" ];

      extraOptions = [ "--network=${snNet}" "--network-alias=db" ];
    };

    cache_self_hosted = {
      image = redisImage;
      volumes = [ "${redisVol}:/data" ];

      extraOptions = [ "--network=${snNet}" "--network-alias=cache" ];
    };

    standardnotes_web = {
      image = webImage;
      environment = {
        TZ = config.time.timeZone;

        # Key fix: stop the web app defaulting to api.standardnotes.com
        DEFAULT_SYNC_SERVER = apiUrl;
      };

      ports = [ "0.0.0.0:${toString webPort}:80" ];
    };
  };

  systemd.services.podman-server_self_hosted.serviceConfig = {
    Restart = lib.mkForce "on-failure";
    RestartSec = lib.mkForce "5s";
    ExecStartPre = [ waitScript ];
  };
  systemd.services.podman-db_self_hosted.serviceConfig = {
    Restart = lib.mkForce "on-failure";
    RestartSec = lib.mkForce "5s";
  };
  systemd.services.podman-cache_self_hosted.serviceConfig = {
    Restart = lib.mkForce "on-failure";
    RestartSec = lib.mkForce "5s";
  };
  systemd.services.podman-localstack_self_hosted.serviceConfig = {
    Restart = lib.mkForce "on-failure";
    RestartSec = lib.mkForce "5s";
  };
  systemd.services.podman-standardnotes_web.serviceConfig = {
    Restart = lib.mkForce "on-failure";
    RestartSec = lib.mkForce "5s";
  };

  boot.kernel.sysctl."net.ipv4.ip_forward" = 1;

  networking.firewall.filterForward = true;

  homelab.firewall.restrict = lib.genAttrs
    (map toString [ apiPort filesPort webPort ])
    (_: [ config.homelab.ips.gw ]);

  networking.nftables.tables."nixos-fw" = {
    family = "inet";
    content = lib.mkAfter ''
      chain forward-allow {
        # allow established/related (safe)
        ct state established,related accept

        # allow forwarding to/from podman bridges (netavark + legacy cni)
        iifname { "podman0", "cni-podman0" } accept
        oifname { "podman0", "cni-podman0" } accept
      }
    '';
  };

  homelab.backup = {
    paths = [ uploadsDir "${baseDir}/data" ];
    mysql = [{ container = "db_self_hosted"; }];
  };
}
