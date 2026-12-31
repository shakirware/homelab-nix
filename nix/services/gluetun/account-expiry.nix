{ config, lib, pkgs, ... }:

let
  textfileDir = "/var/lib/prometheus-node-exporter-textfile";
  accountFile = config.sops.secrets."gluetun/account_number".path;
  apiUrl = "https://api.mullvad.net";

  check = pkgs.writeShellApplication {
    name = "mullvad-account-expiry";
    runtimeInputs = with pkgs; [ coreutils curl jq ];
    text = ''
      out="${textfileDir}/homelab_vpn_account.prom"
      curl_opts=(-fsS --max-time 15 --retry 3 --retry-connrefused)

      token="$(
        tr -cd '0-9' <"${accountFile}" |
          jq -Rc '{account_number: .}' |
          curl "''${curl_opts[@]}" -H 'Content-Type: application/json' \
            --data-binary @- "${apiUrl}/auth/v1/token" |
          jq -er '.access_token'
      )"

      expiry="$(
        curl "''${curl_opts[@]}" \
          -H @<(printf 'Authorization: Bearer %s\n' "$token") \
          "${apiUrl}/accounts/v1/accounts/me" |
          jq -er '.expiry'
      )"
      expiry_ts="$(date -d "$expiry" +%s)"

      tmp="$(mktemp "${textfileDir}/.homelab_vpn_account.XXXXXX")"
      trap 'rm -f "$tmp"' EXIT

      cat >"$tmp" <<METRICS
      # HELP homelab_vpn_account_expiry_timestamp_seconds Time the VPN account runs out.
      # TYPE homelab_vpn_account_expiry_timestamp_seconds gauge
      homelab_vpn_account_expiry_timestamp_seconds{provider="mullvad"} $expiry_ts
      # HELP homelab_vpn_account_last_success_timestamp_seconds Time of the last successful expiry lookup.
      # TYPE homelab_vpn_account_last_success_timestamp_seconds gauge
      homelab_vpn_account_last_success_timestamp_seconds{provider="mullvad"} $(date +%s)
      METRICS

      chmod 0644 "$tmp"
      mv -f "$tmp" "$out"
      echo "mullvad: account expires $expiry"
    '';
  };
in {
  sops.secrets."gluetun/account_number" = { };

  systemd.services.mullvad-account-expiry = {
    description = "Export Mullvad account expiry to Prometheus";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];

    serviceConfig = {
      Type = "oneshot";
      ExecStart = lib.getExe check;
      TimeoutStartSec = "3m";
    };
  };

  systemd.timers.mullvad-account-expiry = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "5m";
      OnUnitActiveSec = "12h";
    };
  };
}
