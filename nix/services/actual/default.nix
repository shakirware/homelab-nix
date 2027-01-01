{ config, lib, ... }:

let

  port = 5006;

  appdataDir = "/srv/appdata/actual";

  gwIp = config.homelab.ips.gw;

  uid = toString config.homelab.ids.uid;
  gid = toString config.homelab.ids.mediaGid;
in {
  systemd.tmpfiles.rules =
    lib.mkAfter [ "d ${appdataDir} 2775 ${config.homelab.ids.user} media - -" ];

  virtualisation.oci-containers.containers.actual = {
    image = "ghcr.io/actualbudget/actual:27.1.0@sha256:aba87f6e8ab3461654e1b634806fc46ff45358d39b27e00af8ba9a06c086ae89";
    environment = { TZ = config.time.timeZone; };

    extraOptions = [ "--user=${uid}:${gid}" ];

    volumes = [ "${appdataDir}:/data" ];
  };

  homelab.containers.actual.publish.${toString port} = { sources = [ gwIp ]; to = 5006; };

  homelab.backup = {
    paths = [ appdataDir ];
    exclude = [ "${appdataDir}/**/*.sqlite" ];
    sqlite = [
      "${appdataDir}/server-files/*.sqlite"
      "${appdataDir}/user-files/*.sqlite"
    ];
  };
}
