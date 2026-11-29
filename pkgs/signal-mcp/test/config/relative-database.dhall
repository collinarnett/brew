let Config = ../../Config.dhall

in  Config::{ database = "messages.db", socket = "/tmp/socket" }
