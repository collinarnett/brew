{ ... }:
{
  flake.modules.nixos.restic =
    {
      config,
      lib,
      ...
    }:
    let
      cfg = config.brew.restic;
      bucket = "collin-backups";
      prefix = "restic";
    in
    {
      options.brew.restic.enable = lib.mkEnableOption "restic";
      config = lib.mkIf cfg.enable {
        clan.core.vars.generators.restic_s3_password = {
          files.restic_s3_password = { };
          prompts.restic_s3_password = {
            description = "Restic S3 repository password";
            type = "hidden";
            persist = true;
          };
        };

        # Credentials for the backup bucket alone. The IAM user behind
        # them can only read and write objects under the restic prefix of
        # collin-backups, so a leak from a backup job reaches no other
        # bucket and nothing else in the account.
        clan.core.vars.generators.restic-aws-credentials = {
          files.restic-aws-credentials = { };
          prompts.restic-aws-credentials = {
            description = "AWS credentials file contents for the restic S3 repository";
            type = "multiline";
            persist = true;
          };
        };

        # restic lists, reads, writes and deletes objects under its prefix.
        brew.infra.awsIdentities.restic.policyStatements = [
          {
            Effect = "Allow";
            Action = "s3:GetBucketLocation";
            Resource = "arn:aws:s3:::${bucket}";
          }
          {
            Effect = "Allow";
            Action = "s3:ListBucket";
            Resource = "arn:aws:s3:::${bucket}";
            Condition.StringLike."s3:prefix" = [
              prefix
              "${prefix}/*"
            ];
          }
          {
            Effect = "Allow";
            Action = [
              "s3:GetObject"
              "s3:PutObject"
              "s3:DeleteObject"
            ];
            Resource = "arn:aws:s3:::${bucket}/${prefix}/*";
          }
        ];

        services.restic =
          let
            initialize = true;
            repository = "s3:s3.us-east-1.amazonaws.com/${bucket}/${prefix}";
            passwordFile = config.clan.core.vars.generators.restic_s3_password.files.restic_s3_password.path;

            # Every job writes to the one repository above. A backup takes a
            # shared lock, but the `forget --prune` that follows it needs an
            # exclusive lock, which no other job's shared lock can coexist
            # with. Each job therefore gets its own slot, spaced far wider
            # than the longest run so a prune never meets a sibling's backup.
            schedule = onCalendar: {
              OnCalendar = onCalendar;
              Persistent = true;
            };
          in
          {
            backups.media = {
              inherit initialize repository passwordFile;
              timerConfig = schedule "*-*-* 00:00:00";
              pruneOpts = [
                "--keep-last 1"
              ];
              paths = [
                "/persist/save/media"
              ];
            };

            backups.org = {
              inherit initialize repository passwordFile;
              timerConfig = schedule "*-*-* 00:15:00";
              pruneOpts = [
                "--keep-last 10"
              ];
              paths = [
                "/persist/save/home/collin/org"
              ];
            };

            # Backup for 'projects' and 'work_projects' directories - Daily
            backups.projects = {
              inherit initialize repository passwordFile;
              timerConfig = schedule "*-*-* 00:30:00";
              pruneOpts = [
                "--keep-daily 7" # Retain daily snapshots for 1 week
                "--keep-weekly 4" # Retain weekly snapshots for 1 month
                "--keep-monthly 6" # Retain monthly snapshots for 6 months
              ];
              paths = [
                "/persist/save/home/collin/projects"
                "/persist/save/home/collin/work_projects"
              ];
            };

            # Backup for 'Pictures' directory - Weekly
            backups.pictures = {
              inherit initialize repository passwordFile;
              timerConfig = schedule "Mon *-*-* 01:00:00";
              pruneOpts = [
                "--keep-weekly 4" # Retain weekly snapshots for 1 month
                "--keep-monthly 6" # Retain monthly snapshots for 6 months
              ];
              paths = [
                "/persist/save/home/collin/Pictures"
              ];
            };

            # Backup for 'Documents' directory - Daily
            backups.documents = {
              inherit initialize repository passwordFile;
              timerConfig = schedule "*-*-* 00:45:00";
              pruneOpts = [
                "--keep-daily 7" # Retain daily snapshots for 1 week
                "--keep-weekly 4" # Retain weekly snapshots for 1 month
                "--keep-monthly 12" # Retain monthly snapshots for 1 year
              ];
              paths = [
                "/persist/save/home/collin/Documents"
              ];
            };

            # Monica's nightly database dump (01:20) and its uploaded files.
            backups.monica = lib.mkIf config.services.monica.enable {
              inherit initialize repository passwordFile;
              timerConfig = schedule "*-*-* 01:30:00";
              pruneOpts = [
                "--keep-daily 7"
                "--keep-weekly 4"
                "--keep-monthly 12"
              ];
              paths = [
                "/persist/save${config.services.mysqlBackup.location}"
                "/persist/save${config.services.monica.dataDir}"
              ];
            };

            # SparkyFitness's nightly database dump (01:20) and its uploads.
            backups.sparkyfitness = lib.mkIf config.services.sparkyfitness.enable {
              inherit initialize repository passwordFile;
              timerConfig = schedule "*-*-* 01:30:00";
              pruneOpts = [
                "--keep-daily 7"
                "--keep-weekly 4"
                "--keep-monthly 12"
              ];
              paths = [
                "/persist/save${config.services.postgresqlBackup.location}"
                "/persist/save${config.services.sparkyfitness.stateDir}"
              ];
            };

            # Home Assistant's registries, automations and dashboards, and
            # Zigbee2MQTT's table of paired devices.
            backups.home-automation =
              lib.mkIf (config.services.home-assistant.enable || config.services.zigbee2mqtt.enable)
                {
                  inherit initialize repository passwordFile;
                  timerConfig = schedule "*-*-* 01:45:00";
                  pruneOpts = [
                    "--keep-daily 7"
                    "--keep-weekly 4"
                    "--keep-monthly 12"
                  ];
                  paths =
                    lib.optional config.services.home-assistant.enable "/persist/save${config.services.home-assistant.configDir}"
                    ++ lib.optional config.services.zigbee2mqtt.enable "/persist/save${config.services.zigbee2mqtt.dataDir}";
                  # The recorder database is sensor history, and a copy
                  # taken while SQLite is writing it may not open.
                  exclude = [ "home-assistant_v2.db*" ];
                };

            # Backup for 'Videos' directory - Monthly
            backups.videos = {
              inherit initialize repository passwordFile;
              timerConfig = schedule "*-*-01 01:15:00";
              pruneOpts = [
                "--keep-last 2" # Retain last two snapshots
              ];
              paths = [
                "/persist/save/home/collin/Videos"
              ];
            };
          };

        systemd.services =
          lib.genAttrs
            (
              [
                "restic-backups-projects"
                "restic-backups-org"
                "restic-backups-pictures"
                "restic-backups-documents"
                "restic-backups-media"
                "restic-backups-videos"
              ]
              ++ lib.optional config.services.monica.enable "restic-backups-monica"
              ++ lib.optional (
                config.services.home-assistant.enable || config.services.zigbee2mqtt.enable
              ) "restic-backups-home-automation"
            )
            (_: {
              environment = {
                AWS_PROFILE = "default";
                AWS_REGION = "us-east-1";
                AWS_SHARED_CREDENTIALS_FILE =
                  config.clan.core.vars.generators.restic-aws-credentials.files.restic-aws-credentials.path;
              };
            });

      };
    };
}
