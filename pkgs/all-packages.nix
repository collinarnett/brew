final: prev:
let
  localHsPkg = hprev: name: hprev.callCabal2nix name ./${name} { };
  localHsPkgNames = [
    "clan-mcp"
    "openfoodfacts"
    "nutrition-mcp"
    "proton-mail-mcp"
    "signal-mcp"
  ];
in
{
  appgate-sdp = prev.callPackage ./appgate-sdp.nix { }; # fixes RPATH/LD_LIBRARY_PATH over upstream
  # 0.13.0 forwards each server's instructions to clients; 0.12.0 drops
  # them. Drop this override once nixpkgs ships 0.13.0 or later.
  mcp-proxy = prev.mcp-proxy.overrideAttrs (old: rec {
    version = "0.13.0";
    src = prev.fetchFromGitHub {
      owner = "sparfenyuk";
      repo = "mcp-proxy";
      tag = "v${version}";
      hash = "sha256-o2qQX1GnU6sxYCxhb0absGrgTq4fYRV4rFZExm/BwvU=";
    };
  });
  monica-mcp = prev.callPackage ./monica-mcp.nix { };
  proton-cal = prev.callPackage ./proton-cal.nix { };
  bypass-paywalls-clean = prev.callPackage ./bypass-paywalls-clean.nix { };
  dod-certs = prev.callPackage ./dod-certs.nix { };
  home-assistant-dracula-theme = prev.callPackage ./home-assistant-dracula-theme.nix { };
  cackey = prev.callPackage ./cackey.nix { };
  clan-commands-json = prev.callPackage ./clan-commands-json.nix { };
  clan-mcp-wrapped =
    let
      exe = prev.haskell.lib.compose.justStaticExecutables final.haskellPackages.clan-mcp;
    in
    exe.overrideAttrs (old: {
      nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ prev.makeWrapper ];
      postFixup = (old.postFixup or "") + ''
        wrapProgram $out/bin/clan-mcp \
          --add-flags "${final.clan-commands-json}/share/clan-mcp/commands.json" \
          --prefix PATH : ${prev.lib.makeBinPath [ final.clan-cli ]}
      '';
    });
  gitlab-mcp = prev.callPackage ./gitlab-mcp.nix { };
  gpt-oss-20b-heretic-ara-v4 = prev.callPackage ./gpt-oss-20b-heretic-ara-v4 { };
  iommu-groups = prev.callPackage ./iommu-groups.nix { };
  mcp-conformance = prev.callPackage ./mcp-conformance { };
  recap-triage = prev.callPackage ./recap-triage { };
  tangaria = prev.callPackage ./tangaria { };
  widevine-firefox = prev.callPackage ./widevine-firefox.nix { };
  # A program's Dhall config file rendered from a Nix value. The schema is
  # the { Type, default } record the program ships; json-to-dhall refuses a
  # value that does not fit its Type, so a config the program would reject
  # fails the build.
  writeDhall =
    name: schema: value:
    prev.runCommand name
      {
        nativeBuildInputs = [ prev.dhall-json ];
        json = builtins.toJSON value;
        passAsFile = [ "json" ];
      }
      ''
        json-to-dhall '(${schema}).Type' --file "$jsonPath" --output "$out"
      '';
  haskellPackages = prev.haskellPackages.override {
    overrides =
      hfinal: hprev:
      prev.lib.genAttrs localHsPkgNames (localHsPkg hprev)
      // {
        proton-mail-mcp = prev.haskell.lib.compose.addTestToolDepends (with prev; [
          dovecot
          openssl
        ]) (localHsPkg hprev "proton-mail-mcp");
        mcp-server = hprev.callCabal2nix "mcp-server" (prev.fetchFromGitHub {
          owner = "collinarnett";
          repo = "haskell-mcp-server";
          rev = "b8f08c9241590db7b46637e4c9b854ec77beee93";
          hash = "sha256-eHqiIzPKkaXW5yQwXr8baGkrEeZ3LfvPWWnM5gmVXbQ=";
        }) { };
      };
  };
  nutrition-mcp = prev.haskell.lib.compose.justStaticExecutables final.haskellPackages.nutrition-mcp;
  proton-mail-mcp = prev.haskell.lib.compose.justStaticExecutables final.haskellPackages.proton-mail-mcp;
  signal-mcp =
    let
      exe = prev.haskell.lib.compose.justStaticExecutables final.haskellPackages.signal-mcp;
    in
    # import-desktop decrypts Signal Desktop's database through sqlcipher.
    exe.overrideAttrs (old: {
      nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ prev.makeWrapper ];
      postFixup = (old.postFixup or "") + ''
        wrapProgram $out/bin/signal-mcp --prefix PATH : ${prev.lib.makeBinPath [ prev.sqlcipher ]}
      '';
    });
}
