{-# LANGUAGE DeriveAnyClass #-}
{-# LANGUAGE DeriveGeneric #-}

-- | Configuration loading. The password and the pinned certificate enter
-- as paths and are resolved here, once, so the server never starts with
-- settings it cannot use. The file is Dhall, typed by the @Config.dhall@
-- schema shipped beside this package; the record below decodes exactly
-- that schema's @Type@, so a field the schema lacks, or one it requires
-- and the file omits, fails the load.
module ProtonMailMcp.Config
  ( Config (..)
  , BridgeEndpoint (..)
  , ConfigError (..)
  , defaultConfigPath
  , loadConfig
  , renderConfigError
  , parseConfig
  , RawConfig (..)
  ) where

import Control.Exception (IOException, SomeAsyncException, SomeException (..), displayException, fromException, throwIO, try)
import Data.Bifunctor (first)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO qualified as T.IO
import Data.X509 (SignedCertificate)
import Data.X509.File (readSignedObject)
import Data.MIME (Mailbox)
import Dhall (FromDhall, auto, inputFile)
import GHC.Generics (Generic)
import Network.Socket (PortNumber)
import Numeric.Natural (Natural)
import System.Directory (XdgDirectory (XdgConfig), doesFileExist, getXdgDirectory)
import System.FilePath ((</>))

import ProtonMailMcp.Message (parseSender)

data BridgeEndpoint = BridgeEndpoint
  { endpointHost :: String
  , endpointImapPort :: PortNumber
  }
  deriving stock (Eq, Show)

data Config = Config
  { cfgEndpoint :: BridgeEndpoint
  , cfgUsername :: Text
  , cfgPassword :: Text
  , cfgPinnedCertificate :: SignedCertificate
  , cfgDraftSender :: Mailbox
  }

data ConfigError
  = ConfigMissing FilePath
  | ConfigInvalid FilePath String
  | ConfigFieldUnusable Text Text
  deriving stock (Show)

renderConfigError :: ConfigError -> String
renderConfigError (ConfigMissing path) =
  "No config file at " <> path
    <> ". Create one from the Config.dhall schema, holding username,\
       \ passwordFile, certificateFile and draftFrom."
renderConfigError (ConfigInvalid path err) =
  "Invalid config file " <> path <> ":\n" <> err
renderConfigError (ConfigFieldUnusable field reason) =
  T.unpack field <> ": " <> T.unpack reason

-- | The field names are the schema's, which is what the generic decoder
-- matches them against.
data RawConfig = RawConfig
  { host :: Maybe Text
  , imapPort :: Maybe Natural
  , username :: Text
  , passwordFile :: Text
  , certificateFile :: Text
  , draftFrom :: Text
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromDhall)

defaultConfigPath :: IO FilePath
defaultConfigPath = do
  configDir <- getXdgDirectory XdgConfig "proton-mail-mcp"
  pure (configDir </> "config.dhall")

-- | Decode the file without resolving the paths it names.
parseConfig :: FilePath -> IO (Either String RawConfig)
parseConfig path = do
  result <- try (inputFile auto path)
  case result of
    Right raw -> pure (Right raw)
    -- Dhall reports each way a file can be wrong (parsing, importing,
    -- type checking, decoding) as an exception of its own type, so all
    -- of them are caught here. An asynchronous exception says nothing
    -- about the file and is rethrown.
    Left (err :: SomeException)
      | Just (_ :: SomeAsyncException) <- fromException err -> throwIO err
      | SomeException inner <- err -> pure (Left (displayException inner))

loadConfig :: FilePath -> IO (Either ConfigError Config)
loadConfig path = do
  exists <- doesFileExist path
  if not exists
    then pure (Left (ConfigMissing path))
    else do
      decoded <- parseConfig path
      case first (ConfigInvalid path) decoded of
        Left err -> pure (Left err)
        Right raw -> resolve raw

resolve :: RawConfig -> IO (Either ConfigError Config)
resolve raw = do
  password <- readPassword (T.unpack (passwordFile raw))
  certificate <- readCertificate (T.unpack (certificateFile raw))
  pure $ do
    port <- bridgePort (toInteger <$> imapPort raw)
    sender <- first (ConfigFieldUnusable "draftFrom") (parseSender (draftFrom raw))
    Config
      (BridgeEndpoint (maybe "127.0.0.1" T.unpack (host raw)) port)
      (username raw)
      <$> password
      <*> certificate
      <*> pure sender

bridgePort :: Maybe Integer -> Either ConfigError PortNumber
bridgePort Nothing = Right 1143
bridgePort (Just port)
  | port < 1 || port > 65535 = Left (ConfigFieldUnusable "imapPort" "must be between 1 and 65535")
  | otherwise = Right (fromInteger port)

readPassword :: FilePath -> IO (Either ConfigError Text)
readPassword path = do
  contents <- try @IOException (T.IO.readFile path)
  pure $ case T.strip <$> contents of
    Left err -> Left (ConfigFieldUnusable "passwordFile" (T.pack (show err)))
    Right password
      | T.null password -> Left (ConfigFieldUnusable "passwordFile" (T.pack path <> " is empty"))
      | otherwise -> Right password

readCertificate :: FilePath -> IO (Either ConfigError SignedCertificate)
readCertificate path = do
  certificates <- try @IOException (readSignedObject path)
  pure $ case certificates of
    Left err -> Left (ConfigFieldUnusable "certificateFile" (T.pack (show err)))
    Right (certificate : _) -> Right certificate
    Right [] -> Left (ConfigFieldUnusable "certificateFile" (T.pack path <> " holds no certificate"))
