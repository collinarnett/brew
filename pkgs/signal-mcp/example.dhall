let Config = ./Config.dhall

in  Config::{
    , database = "/home/me/.local/share/signal-mcp/messages.db"
    , socket = "/home/me/.local/state/signal-cli/socket"
    }
