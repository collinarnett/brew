{ nixosConfigurations, rolesAnywhereVarsWriter }:
{ lib, ... }:
let
  inherit (lib)
    attrNames
    concatMap
    filterAttrs
    head
    listToAttrs
    mapAttrsToList
    nameValuePair
    ;
  inherit (lib.tf) ref;

  operator =
    nixosConfigurations.${
      head (attrNames (filterAttrs (_: machine: machine.config.brew.infra.enable) nixosConfigurations))
    }.config;

  caCertificate = operator.clan.core.vars.generators.infra-aws-ca.files."ca.crt".value;

  # The role name doubles as the certificate subject the role trusts.
  identities = concatMap (
    machineName:
    mapAttrsToList (name: identity: {
      roleName = "${machineName}-${name}";
      inherit (identity) policyStatements;
    }) nixosConfigurations.${machineName}.config.brew.infra.awsIdentities
  ) (attrNames nixosConfigurations);

  # Certificate expiry warnings go where ACME sends its own.
  notificationEmail = operator.security.acme.defaults.email;
in
{
  resource.aws_rolesanywhere_trust_anchor.brew = {
    name = "brew";
    enabled = true;
    source = {
      source_type = "CERTIFICATE_BUNDLE";
      source_data.x509_certificate_data = caCertificate;
    };
  };

  resource.aws_iam_role = listToAttrs (
    map (
      identity:
      nameValuePair identity.roleName {
        name = identity.roleName;
        assume_role_policy = builtins.toJSON {
          Version = "2012-10-17";
          Statement = [
            {
              Effect = "Allow";
              Principal.Service = "rolesanywhere.amazonaws.com";
              Action = [
                "sts:AssumeRole"
                "sts:TagSession"
                "sts:SetSourceIdentity"
              ];
              Condition = {
                ArnEquals."aws:SourceArn" = ref "aws_rolesanywhere_trust_anchor.brew.arn";
                StringEquals."aws:PrincipalTag/x509Subject/CN" = identity.roleName;
              };
            }
          ];
        };
      }
    ) identities
  );

  resource.aws_iam_role_policy = listToAttrs (
    map (
      identity:
      nameValuePair identity.roleName {
        name = identity.roleName;
        role = ref "aws_iam_role.${identity.roleName}.id";
        policy = builtins.toJSON {
          Version = "2012-10-17";
          Statement = identity.policyStatements;
        };
      }
    ) identities
  );

  resource.aws_rolesanywhere_profile.brew = {
    name = "brew";
    enabled = true;
    role_arns = map (identity: ref "aws_iam_role.${identity.roleName}.arn") identities;
  };

  data.aws_caller_identity.current = { };

  # Machines build their credential_process command from these. Replacing
  # the resource whenever one changes runs the provisioner again.
  resource.terraform_data.roles_anywhere_vars = {
    triggers_replace = [
      (ref "data.aws_caller_identity.current.account_id")
      (ref "aws_rolesanywhere_trust_anchor.brew.arn")
      (ref "aws_rolesanywhere_profile.brew.arn")
    ];
    provisioner.local-exec = {
      command = lib.getExe rolesAnywhereVarsWriter;
      environment = {
        ACCOUNT_ID = ref "data.aws_caller_identity.current.account_id";
        TRUST_ANCHOR_ARN = ref "aws_rolesanywhere_trust_anchor.brew.arn";
        PROFILE_ARN = ref "aws_rolesanywhere_profile.brew.arn";
      };
    };
  };

  # Roles Anywhere raises an expiry event 45 days before the CA or a
  # certificate in use expires. SNS holds the email subscription pending
  # until its confirmation link is followed.
  resource.aws_sns_topic.roles_anywhere_expiry.name = "brew-roles-anywhere-expiry";

  resource.aws_sns_topic_subscription.roles_anywhere_expiry = {
    topic_arn = ref "aws_sns_topic.roles_anywhere_expiry.arn";
    protocol = "email";
    endpoint = notificationEmail;
  };

  resource.aws_cloudwatch_event_rule.roles_anywhere_expiry = {
    name = "brew-roles-anywhere-expiry";
    event_pattern = builtins.toJSON {
      source = [ "aws.rolesanywhere" ];
      detail-type = [ "Roles Anywhere Certificate Expiration State Change" ];
    };
  };

  resource.aws_cloudwatch_event_target.roles_anywhere_expiry = {
    rule = ref "aws_cloudwatch_event_rule.roles_anywhere_expiry.name";
    arn = ref "aws_sns_topic.roles_anywhere_expiry.arn";
  };

  resource.aws_sns_topic_policy.roles_anywhere_expiry = {
    arn = ref "aws_sns_topic.roles_anywhere_expiry.arn";
    policy = builtins.toJSON {
      Version = "2012-10-17";
      Statement = [
        {
          Effect = "Allow";
          Principal.Service = "events.amazonaws.com";
          Action = "sns:Publish";
          Resource = ref "aws_sns_topic.roles_anywhere_expiry.arn";
          Condition.ArnEquals."aws:SourceArn" = ref "aws_cloudwatch_event_rule.roles_anywhere_expiry.arn";
        }
      ];
    };
  };
}
