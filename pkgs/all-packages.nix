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
  monica-mcp = prev.callPackage ./monica-mcp.nix { };
  proton-cal = prev.callPackage ./proton-cal.nix { };
  bypass-paywalls-clean = prev.callPackage ./bypass-paywalls-clean.nix { };
  dod-certs = prev.callPackage ./dod-certs.nix { };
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
          rev = "af15fc736073ac2ed0d16f382b76db9cdc590e75";
          hash = "sha256-tolMEGXH5ao6Ay9ePpKVuj0j3ALa6fDuLDHhttQDYL4=";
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
