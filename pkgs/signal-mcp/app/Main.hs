module Main (main) where

import MCP.Server (runMcpServerStdio)
import MCP.Server.Types
import System.Environment (getArgs)
import System.Exit (die)

import SignalMcp.Config
import SignalMcp.Desktop (importDesktop)
import SignalMcp.Ingest (ingest)
import SignalMcp.Read qualified as Read
import SignalMcp.Send qualified as Send
import SignalMcp.Store (openWritable)

data Mode
  = Ingest
  | Serve
  | ImportDesktop FilePath

main :: IO ()
main = do
  (mode, configPath) <-
    getArgs >>= \case
      ["import-desktop", desktopDir] -> (ImportDesktop desktopDir,) <$> defaultConfigPath
      ["import-desktop", desktopDir, path] -> pure (ImportDesktop desktopDir, path)
      [mode] -> (,) <$> parseMode mode <*> defaultConfigPath
      [mode, path] -> (,path) <$> parseMode mode
      _ -> usage
  config <- loadConfig configPath >>= either (die . renderConfigError) pure
  case mode of
    Serve -> do
      history <- Read.historyAt (cfgDatabase config)
      store <- openWritable (cfgDatabase config)
      let sendTools = map toolDefinitionName Send.listTools
          callTool session toolName
            | toolName `elem` sendTools = Send.callTool (cfgDaemon config) store session toolName
            | otherwise = Read.callTool history session toolName
      serve (Read.instructions <> " " <> Send.instructions) (Read.listTools <> Send.listTools) callTool
    Ingest -> openWritable (cfgDatabase config) >>= ingest (cfgDaemon config)
    ImportDesktop desktopDir -> do
      (added, held) <- openWritable (cfgDatabase config) >>= importDesktop desktopDir
      putStrLn ("Added " <> show added <> " of the " <> show held <> " messages Signal Desktop holds.")
  where
    parseMode = \case
      "ingest" -> pure Ingest
      "serve" -> pure Serve
      _ -> usage
    usage =
      die
        "Usage: signal-mcp (ingest | serve) [config.dhall]\n\
        \       signal-mcp import-desktop SIGNAL_DESKTOP_DIR [config.dhall]"
    serve serverInstructions toolList handler =
      runMcpServerStdio
        McpServerInfo {serverName = "signal", serverVersion = "0.1.0.0", serverInstructions = serverInstructions}
        McpServerHandlers
          { prompts = Nothing
          , resources = Nothing
          , resourceTemplates = Nothing
          , tools = Just (pure toolList, handler)
          , completions = Nothing
          }
