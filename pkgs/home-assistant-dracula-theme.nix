{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "home-assistant-dracula-theme";
  version = "1.3.0";

  src = fetchFromGitHub {
    owner = "dracula";
    repo = "home-assistant";
    tag = "v${finalAttrs.version}";
    hash = "sha256-ABe7WCzPhmacWrEDcglOkK7bX2IlcRc/M3CPXWru7+s=";
  };

  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    install -Dt $out/themes themes/dracula.yaml
    runHook postInstall
  '';

  # services.home-assistant.themes only accepts packages carrying this.
  passthru.isHomeAssistantTheme = true;

  meta = {
    description = "Dracula theme for Home Assistant";
    homepage = "https://github.com/dracula/home-assistant";
    license = lib.licenses.mit;
  };
})
