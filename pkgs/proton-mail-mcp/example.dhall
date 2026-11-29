let Config = ./Config.dhall

in  Config::{
    , username = "me@example.org"
    , passwordFile = "/run/secrets/bridge"
    , certificateFile = "/var/lib/bridge/cert.pem"
    , draftFrom = "me@example.org"
    , imapPort = Some 1143
    }
