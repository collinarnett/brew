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
      backupUnits = map (name: "restic-backups-${name}") (lib.attrNames config.services.restic.backups);

      startTime = job: lib.last (lib.splitString " " job.timerConfig.OnCalendar);
      jobsByStartTime = lib.groupBy (name: startTime config.services.restic.backups.${name}) (
        lib.attrNames config.services.restic.backups
      );
    in
    {
      options.brew.restic.enable = lib.mkEnableOption "restic";
      config = lib.mkIf cfg.enable {
        assertions = lib.mapAttrsToList (time: jobs: {
          assertion = lib.length jobs == 1;
          message = "restic jobs ${lib.concatStringsSep ", " jobs} all start at ${time}. They share one repository, so each needs its own start time.";
        }) jobsByStartTime;

        clan.core.vars.generators.restic_s3_password = {
          files.restic_s3_password = { };
          prompts.restic_s3_password = {
            description = "Restic S3 repository password";
            type = "hidden";
            persist = true;
          };
        };

        # restic lists, reads, writes and deletes objects under its prefix.
        brew.infra.awsIdentities.restic.services = backupUnits;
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

            # `forget` applies its policy to every snapshot group it
            # considers, and every job's groups live in the one repository.
            # Filtering to the job's own host and paths keeps one job's
            # policy from pruning another job's snapshots.
            backup =
              job:
              job
              // {
                inherit initialize repository passwordFile;
                pruneOpts =
                  job.pruneOpts
                  ++ [ "--host ${config.networking.hostName}" ]
                  ++ map (path: "--path ${lib.escapeShellArg path}") job.paths;
              };
          in
          {
            backups.media = backup {
              timerConfig = schedule "*-*-* 00:00:00";
              pruneOpts = [
                "--keep-last 1"
              ];
              paths = [
                "/persist/save/media"
              ];
            };

            backups.org = backup {
              timerConfig = schedule "*-*-* 00:15:00";
              pruneOpts = [
                "--keep-last 10"
              ];
              paths = [
                "/persist/save/home/collin/org"
              ];
            };

            # Backup for 'projects' and 'work_projects' directories - Daily
            backups.projects = backup {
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
              # This directory nests copies of itself until the path is too
              # long to open, and restic exits with an error, skipping
              # `forget`, when it cannot read a path.
              exclude = [
                "/persist/save/home/collin/work_projects/clan/clan-llm-stash/experiments/clan-agents/outputs/20260227_160246/checkpoints/phase_1/workspace/checkpoints"
              ];
            };

            # Backup for 'Pictures' directory - Weekly
            backups.pictures = backup {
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
            backups.documents = backup {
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
            backups.monica = lib.mkIf config.services.monica.enable (backup {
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
            });

            # SparkyFitness's nightly database dump (01:20) and its uploads.
            backups.sparkyfitness = lib.mkIf config.services.sparkyfitness.enable (backup {
              timerConfig = schedule "*-*-* 02:00:00";
              pruneOpts = [
                "--keep-daily 7"
                "--keep-weekly 4"
                "--keep-monthly 12"
              ];
              paths = [
                "/persist/save${config.services.postgresqlBackup.location}"
                "/persist/save${config.services.sparkyfitness.stateDir}"
              ];
            });

            # Home Assistant's registries, automations and dashboards, and
            # Zigbee2MQTT's table of paired devices.
            backups.home-automation =
              lib.mkIf (config.services.home-assistant.enable || config.services.zigbee2mqtt.enable)
                (backup {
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
                });

            # Backup for 'Videos' directory - Monthly
            backups.videos = backup {
              timerConfig = schedule "*-*-01 01:15:00";
              pruneOpts = [
                "--keep-last 2" # Retain last two snapshots
              ];
              paths = [
                "/persist/save/home/collin/Videos"
              ];
            };
          };

        systemd.services = lib.genAttrs backupUnits (_: {
          environment = {
            AWS_PROFILE = "default";
            AWS_REGION = "us-east-1";
            AWS_SHARED_CREDENTIALS_FILE = config.brew.infra.awsIdentities.restic.credentialsFile;
          };
        });

      };
    };
}
