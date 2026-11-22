# Jellyfin API key shared by the Jellyfin server, which registers it, and the
# Kodi clients, which sign in with it. Jellyfin tokens are 32 lowercase hex
# characters, so the generated key is indistinguishable from one Jellyfin
# issues itself.
{ pkgs }:
{
  share = true;
  files.api_key = { };
  runtimeInputs = [ pkgs.openssl ];
  script = ''
    openssl rand -hex 16 > "$out"/api_key
  '';
}
