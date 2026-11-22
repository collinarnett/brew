{
  config,
  lib,
  ...
}:
let
  inherit (lib) mkIf;
  cfg = config.brew.homelab;
in
{
  config = mkIf (cfg.enable && cfg.crowdsec.enable) {
    services.crowdsec = {
      enable = true;
      autoUpdateService = true;
      # /var/log/nginx is 0750 nginx:nginx; group membership grants read
      # access to the access logs.
      extraGroups = [ "nginx" ];
      hub.collections = [
        # Syslog/sshd parsers plus ssh-bruteforce and ssh-slow-bruteforce
        # scenarios.
        "crowdsecurity/linux"
        # Nginx access-log parser plus http probing, path traversal, and
        # CVE-scan scenarios.
        "crowdsecurity/nginx"
      ];
      settings = {
        config = {
          # Holds the engine database and hub. The machine and bouncer
          # registrations in that database are what the credential files
          # below authenticate as; pointing this anywhere else starts an
          # empty database and the local API rejects those credentials.
          config_paths.data_dir = "/var/lib/crowdsec/state";
          # Credential files are written by cscli at first start
          # (`machine add --auto` against the local API, `capi register`
          # against the central one), so they must live in the writable,
          # persisted state directory. Registering with the central API is
          # what delivers the community blocklist of known-bad IPs; the
          # reciprocal half of that exchange uploads locally detected
          # attacker IPs.
          api = {
            client.credentials_path = "/var/lib/crowdsec/lapi.yaml";
            server = {
              # Serve the local API so the firewall bouncer can pull ban
              # decisions. 8080 belongs to searx.
              enable = true;
              listen_uri = "127.0.0.1:8081";
              online_client.credentials_path = "/var/lib/crowdsec/capi.yaml";
            };
          };
        };
        acquisitions = [
          {
            source = "journalctl";
            journalctl_filter = [ "_SYSTEMD_UNIT=sshd.service" ];
            labels.type = "syslog";
          }
          {
            source = "file";
            filenames = [ "/var/log/nginx/*.log" ];
            labels.type = "nginx";
          }
        ];
        # The clan yggdrasil service drops every source on the ygg
        # interface that is not a clan machine or one of its
        # extraYggdrasilIPs, so any event from the overlay range comes
        # from a trusted peer. Banning one cuts that machine off from
        # this host entirely.
        parsers.s02Enrich = [
          {
            name = "brew/yggdrasil-whitelist";
            description = "Never ban clan peers reaching this host over Yggdrasil";
            whitelist = {
              reason = "Clan Yggdrasil overlay";
              cidr = [ "200::/7" ];
            };
          }
        ];
      };
    };

    # cscli aborts outright when the configured CAPI credentials file is
    # missing, but `cscli capi register` only writes it as the last step
    # of first-start setup. An empty file passes the load (treated as
    # "not yet registered") and gets filled in by the registration.
    systemd.tmpfiles.rules = [
      "f /var/lib/crowdsec/capi.yaml 0600 crowdsec crowdsec -"
    ];

    # Drops packets from IPs the engine has banned. Registers itself
    # against the local API on first start and stores its key under
    # /var/lib/crowdsec-firewall-bouncer-register.
    services.crowdsec-firewall-bouncer.enable = true;
  };
}
