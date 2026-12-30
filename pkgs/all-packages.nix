final: prev:
let
  localHsPkg = hprev: name: hprev.callCabal2nix name ./${name} { };
  localHsPkgNames = [
    "openfoodfacts"
    "proton-mail-mcp"
    "recap-triage"
    "signal-mcp"
  ];
  # dataframe-sql and the releases it needs that nixpkgs does not carry yet.
  # Drop each once nixpkgs has that version or later.
  hackageReleases = {
    adbc = {
      ver = "0.1.0.0";
      sha256 = "sha256-hPZa9Jje7iHq1EzfKkjpTR9U+EwcLf3Y/FZXoNEHmnQ=";
    };
    adbc-drivers = {
      ver = "0.1.0.0";
      sha256 = "sha256-iN7R3XejLYw6aUurcOBNxHaPgOyiErUQgP59V7otp2s=";
    };
    dataframe-arrow-bridge = {
      ver = "1.3.0.0";
      sha256 = "sha256-Ojm3K5W6sDC+ZYf2GwJArvOSUZLVrv579kKyW4oVZng=";
    };
    dataframe-core = {
      ver = "2.9.0.0";
      sha256 = "sha256-80+JeB3T6LGUgnT8sci0F1caxmtg9dcT0rZ7KGoujuo=";
    };
    dataframe-operations = {
      ver = "2.9.0.0";
      sha256 = "sha256-SNa67Kux7O46shIA5+2FTGo+xgrvTIoz9bWhoDD+Sb0=";
    };
    dataframe-parsing = {
      ver = "2.4.0.0";
      sha256 = "sha256-APRDc1i82uXK5gx2t3dAy/m3mORIw7LZ0dqGTEOHGoU=";
    };
    dataframe-sql = {
      ver = "0.1.0.0";
      sha256 = "sha256-+yNoirMX6qZYwEdEeTj66jK4bjQKYT44XcwIlC2sAnk=";
    };
    duckdb-ffi = {
      ver = "2.0.1.0";
      sha256 = "sha256-eNnY0VMHvxhGGuO1BNlKNCmtKa83MWaSAC/3QL0QXCY=";
    };
    hegg = {
      ver = "0.7.0.0";
      sha256 = "sha256-y8DtEtCROmVEA1Hrcg4eC10jSZMiXRidYnBhFacnInE=";
    };
    hs-bindgen-runtime = {
      ver = "1.0.0.0";
      sha256 = "sha256-BO80rhqLSrgm0zYU6tiJb6E5XjAXuQd2G/k6lTTNJ6o=";
    };
    mcp-protocol = {
      ver = "0.1.0.0";
      sha256 = "sha256-FufHJboab9XQCkYlHTr0E/IoKIqJ73jk0e2QLU5fkpY=";
    };
    mcp-server = {
      ver = "0.4.0.0";
      sha256 = "sha256-/3/gAR4INMAmjsqDNdE1gGN+yFyKICNfRjfrHlo+1xw=";
    };
  };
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
      // prev.lib.mapAttrs (
        pkg: release: hprev.callHackageDirect (release // { inherit pkg; }) { }
      ) hackageReleases
      // prev.lib.genAttrs [ "clan-mcp" "nutrition-mcp" ] (
        name: hprev.callCabal2nix name ./${name} { mcp-server = hfinal.mcp-server_0_4; }
      )
      // {
        # The bindings accept exactly the DuckDB they were generated from.
        duckdb-ffi = hprev.callHackageDirect (hackageReleases.duckdb-ffi // { pkg = "duckdb-ffi"; }) {
          duckdb = final.duckdb_2;
        };
        proton-mail-mcp = prev.haskell.lib.compose.addTestToolDepends (with prev; [
          dovecot
          openssl
        ]) (localHsPkg hprev "proton-mail-mcp");
        # Sends the server's instructions where clients look for them. Drop the
        # patch once https://github.com/drshade/haskell-mcp/pull/54 is released.
        mcp-protocol = prev.haskell.lib.compose.appendPatch (prev.fetchpatch {
          url = "https://github.com/drshade/haskell-mcp/commit/fcecaef1c832ababa5a4fccd2bc3c4c28dff1777.patch";
          relative = "mcp-protocol";
          includes = [ "src/*" ];
          hash = "sha256-pcf9nS9pKtFl9n9PqgZsCRI/y8sMdYcU13uQvlT5Tko=";
        }) (hprev.callHackageDirect (hackageReleases.mcp-protocol // { pkg = "mcp-protocol"; }) { });
        # Reads stdin as UTF-8 whatever the locale. Drop the patch once
        # https://github.com/drshade/haskell-mcp/pull/53 is released.
        mcp-server_0_4 =
          prev.lib.pipe (hprev.callHackageDirect (hackageReleases.mcp-server // { pkg = "mcp-server"; }) { })
            (
              with prev.haskell.lib.compose;
              [
                (appendPatch (
                  prev.fetchpatch {
                    url = "https://github.com/drshade/haskell-mcp/commit/d3b5b7d6f6d54d7c0939d7e3a5a97223f5e282c8.patch";
                    relative = "mcp-server";
                    includes = [ "src/*" ];
                    hash = "sha256-R2MlFBZHP6urt32CsdOIcdp1BxAKKAjxT0aUniUQJEc=";
                  }
                ))
                # Two recorded responses hold the instructions placement that the
                # mcp-protocol patch corrects.
                (overrideCabal { testFlags = [ "--skip=legacy/initialize" ]; })
              ]
            );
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
  recap-triage =
    let
      exe = prev.haskell.lib.compose.justStaticExecutables final.haskellPackages.recap-triage;
    in
    exe.overrideAttrs (old: {
      nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ prev.makeWrapper ];
      postFixup = (old.postFixup or "") + ''
        wrapProgram $out/bin/recap-triage --prefix PATH : ${prev.lib.makeBinPath [ prev.findutils ]}
      '';
    });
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
