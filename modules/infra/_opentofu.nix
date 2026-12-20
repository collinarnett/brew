{ stateKeyProvider }:
{ lib, ... }:
{
  # The state is committed to the repository, which is public, so OpenTofu
  # refuses to write it or a plan unencrypted. The encryption block takes
  # static references, which JSON spells as bare strings; OpenTofu rejects
  # a "${...}" template in these fields.
  terraform.encryption = {
    key_provider.external.clan.command = [ (lib.getExe stateKeyProvider) ];
    key_provider.pbkdf2.state.chain = "key_provider.external.clan";
    method.aes_gcm.state.keys = "key_provider.pbkdf2.state";
    state = {
      method = "method.aes_gcm.state";
      enforced = true;
    };
    plan = {
      method = "method.aes_gcm.state";
      enforced = true;
    };
  };

  # Credentials come from `aws login --profile brew`, which caches a
  # short-lived session for this profile.
  provider.aws = {
    region = "us-east-1";
    profile = "brew";
  };
}
