{- The configuration every signal-mcp mode reads, at
   $XDG_CONFIG_HOME/signal-mcp/config.dhall:

     let Config = ./Config.dhall

     in  Config::{
         , database = "/home/me/.local/share/signal-mcp/messages.db"
         , socket = "/home/me/.local/state/signal-cli/socket"
         }
-}
let Config =
      { {- The message history, an absolute path. -}
        database : Text
      , {- signal-cli's JSON-RPC socket, an absolute path. -}
        socket : Text
      , {- The account to send and receive as. Required only when
           signal-cli holds several.
        -}
        account : Optional Text
      }

in  { Type = Config, default.account = None Text }
