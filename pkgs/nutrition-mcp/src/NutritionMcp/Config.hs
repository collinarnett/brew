{-# LANGUAGE DeriveAnyClass #-}
{-# LANGUAGE DeriveGeneric #-}

-- | Configuration loading. The one setting is the User-Agent Open Food
-- Facts asks clients to send. The file is Dhall, typed by the
-- @Config.dhall@ schema shipped beside this package; the record below
-- decodes exactly that schema's @Type@, so a field the schema lacks, or
-- one it requires and the file omits, fails the load.
module NutritionMcp.Config
  ( Config (..)
  , ConfigError (..)
  , defaultConfigPath
  , loadConfig
  , renderConfigError
  ) where

import Control.Exception (SomeAsyncException, SomeException (..), displayException, fromException, throwIO, try)
import Data.Text (Text)
import Dhall (FromDhall, auto, inputFile)
import GHC.Generics (Generic)
import System.Directory (XdgDirectory (XdgConfig), doesFileExist, getXdgDirectory)
import System.FilePath ((</>))

import OpenFoodFacts (UserAgent (..))

newtype Config = Config
  { cfgUserAgent :: UserAgent
  }

data ConfigError
  = ConfigMissing FilePath
  | ConfigInvalid FilePath String
  deriving stock (Show)

renderConfigError :: ConfigError -> String
renderConfigError (ConfigMissing path) =
  "No config file at " <> path
  <> ". Create one from the Config.dhall schema, holding userAgent."
renderConfigError (ConfigInvalid path err) =
  "Invalid config file " <> path <> ":\n" <> err

-- | The field name is the schema's, which is what the generic decoder
-- matches it against.
newtype RawConfig = RawConfig { userAgent :: Text }
  deriving stock (Generic)
  deriving anyclass (FromDhall)

defaultConfigPath :: IO FilePath
defaultConfigPath = do
  configDir <- getXdgDirectory XdgConfig "nutrition-mcp"
  pure (configDir </> "config.dhall")

loadConfig :: FilePath -> IO (Either ConfigError Config)
loadConfig path = do
  exists <- doesFileExist path
  if not exists
    then pure (Left (ConfigMissing path))
    else do
      decoded <- tryDhall (inputFile auto path)
      pure $ case decoded of
        Left err -> Left (ConfigInvalid path err)
        Right raw -> Right Config { cfgUserAgent = UserAgent (userAgent raw) }

-- | Dhall reports each way a file can be wrong (parsing, importing, type
-- checking, decoding) as an exception of its own type, so all of them
-- are caught here. An asynchronous exception says nothing about the file
-- and is rethrown.
tryDhall :: IO a -> IO (Either String a)
tryDhall action = do
  result <- try action
  case result of
    Right a -> pure (Right a)
    Left (err :: SomeException)
      | Just (_ :: SomeAsyncException) <- fromException err -> throwIO err
      | SomeException inner <- err -> pure (Left (displayException inner))
