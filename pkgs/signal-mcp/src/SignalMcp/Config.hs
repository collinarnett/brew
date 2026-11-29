{-# LANGUAGE DeriveAnyClass #-}
{-# LANGUAGE DeriveGeneric #-}

-- | Configuration. One file serves every mode; reading the history needs
-- only the database, so the server starts without a daemon to talk to.
-- Nothing is read from the environment: an MCP client may start the server
-- with almost none of it. The file is Dhall, typed by the @Config.dhall@
-- schema shipped beside this package; the record below decodes exactly
-- that schema's @Type@, so a field the schema lacks, or one it requires
-- and the file omits, fails the load.
module SignalMcp.Config
  ( Config (..)
  , DaemonSettings (..)
  , ConfigError (..)
  , defaultConfigPath
  , loadConfig
  , renderConfigError
  ) where

import Control.Exception (SomeAsyncException, SomeException (..), displayException, fromException, throwIO, try)
import Data.Bifunctor (first)
import Data.Text (Text)
import Data.Text qualified as T
import Dhall (FromDhall, auto, inputFile)
import GHC.Generics (Generic)
import System.Directory (XdgDirectory (XdgConfig), doesFileExist, getXdgDirectory)
import System.FilePath (isAbsolute, (</>))

import SignalMcp.Daemon (Account, parseAccount)

data Config = Config
  { cfgDatabase :: FilePath
  , cfgDaemon :: DaemonSettings
  }
  deriving stock (Eq, Show)

-- | What the ingester and signal_send need to reach signal-cli.
data DaemonSettings = DaemonSettings
  { daemonSocket :: FilePath
  , daemonAccount :: Maybe Account
  }
  deriving stock (Eq, Show)

data ConfigError
  = ConfigMissing FilePath
  | ConfigInvalid FilePath String
  | ConfigFieldUnusable Text Text
  deriving stock (Eq, Show)

renderConfigError :: ConfigError -> String
renderConfigError = \case
  ConfigMissing path ->
    "No config file at " <> path <> ". Create one from the Config.dhall schema, holding database and socket."
  ConfigInvalid path err -> "Invalid config file " <> path <> ":\n" <> err
  ConfigFieldUnusable field reason -> T.unpack field <> ": " <> T.unpack reason

-- | The field names are the schema's, which is what the generic decoder
-- matches them against.
data RawConfig = RawConfig
  { database :: Text
  , socket :: Text
  , account :: Maybe Text
  }
  deriving stock (Generic)
  deriving anyclass (FromDhall)

defaultConfigPath :: IO FilePath
defaultConfigPath = (</> "config.dhall") <$> getXdgDirectory XdgConfig "signal-mcp"

loadConfig :: FilePath -> IO (Either ConfigError Config)
loadConfig path = do
  exists <- doesFileExist path
  if not exists
    then pure (Left (ConfigMissing path))
    else do
      decoded <- tryDhall (inputFile auto path)
      pure (first (ConfigInvalid path) decoded >>= resolve)

-- | Dhall reports each way a file can be wrong (parsing, importing, type
-- checking, decoding) as an exception of its own type, so all of them are
-- caught here. An asynchronous exception says nothing about the file and is
-- rethrown.
tryDhall :: IO a -> IO (Either String a)
tryDhall action = do
  result <- try action
  case result of
    Right a -> pure (Right a)
    Left (err :: SomeException)
      | Just (_ :: SomeAsyncException) <- fromException err -> throwIO err
      | SomeException inner <- err -> pure (Left (displayException inner))

resolve :: RawConfig -> Either ConfigError Config
resolve raw = do
  databasePath <- absolute "database" (T.unpack (database raw))
  socketPath <- absolute "socket" (T.unpack (socket raw))
  signalAccount <- traverse (first (ConfigFieldUnusable "account") . parseAccount) (account raw)
  pure (Config databasePath (DaemonSettings socketPath signalAccount))
  where
    absolute field path
      | isAbsolute path = Right path
      | otherwise = Left (ConfigFieldUnusable field "must be an absolute path")
