{- The configuration nutrition-mcp reads, at
   $XDG_CONFIG_HOME/nutrition-mcp/config.dhall:

     let Config = ./Config.dhall

     in  Config::{
         , userAgent = "nutrition-mcp/0.1 (https://example.org/contact)"
         }
-}
let Config =
      { {- The User-Agent Open Food Facts asks clients to send, naming the
           application and a way to reach its operator.
        -}
        userAgent : Text
      }

in  { Type = Config, default = {=} }
