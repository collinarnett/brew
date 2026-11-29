{- The configuration proton-mail-mcp reads, at
   $XDG_CONFIG_HOME/proton-mail-mcp/config.dhall:

     let Config = ./Config.dhall

     in  Config::{
         , username = "me@example.org"
         , passwordFile = "/path/to/bridge-password"
         , certificateFile = "/path/to/cert.pem"
         , draftFrom = "Me <me@example.org>"
         }
-}
let Config =
      { {- Bridge's IMAP host. Defaults to 127.0.0.1. -}
        host : Optional Text
      , {- Bridge's IMAP port. Defaults to 1143. -}
        imapPort : Optional Natural
      , {- The Bridge username `info` prints in `protonmail-bridge --cli`. -}
        username : Text
      , {- A path to a file holding the Bridge password, never the Proton
           account password.
        -}
        passwordFile : Text
      , {- A path to the cert.pem from Bridge's `cert export`. The server
           accepts exactly that certificate.
        -}
        certificateFile : Text
      , {- The From address saved drafts carry. -}
        draftFrom : Text
      }

in  { Type = Config, default = { host = None Text, imapPort = None Natural } }
