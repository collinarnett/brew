-- | What the read and send tools share: argument decoding and turning
-- failures into tool errors.
module SignalMcp.Tool
  ( Arguments
  , argumentTexts
  , tool
  , textProperty
  , integerProperty
  , attachmentsProperty
  , requiredArgument
  , optionalArgument
  , parseInt
  , parseJsonArgument
  , run
  , jsonResult
  , currentTime
  , renderTime
  ) where

import Control.Exception (SomeAsyncException, SomeException, fromException, throwIO, try)
import Data.Aeson (FromJSON, ToJSON)
import Data.Aeson qualified as Aeson
import Data.ByteString.Lazy qualified as LBS
import Data.Map (Map)
import Data.Map qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.Read qualified as TR
import Data.Time (UTCTime)
import Data.Time.Clock.POSIX (getPOSIXTime, posixSecondsToUTCTime)
import Data.Time.Format.ISO8601 (iso8601Show)
import MCP.Server.Types

import SignalMcp.Conversation (Timestamp (..))

type Arguments = [(ArgumentName, ArgumentValue)]

-- | The arguments as text, which is what the parsers read: strings as they
-- are, anything else as its JSON encoding. A null counts as left out.
argumentTexts :: Map ArgumentName Aeson.Value -> Arguments
argumentTexts = Map.toList . Map.mapMaybe asText
  where
    asText = \case
      Aeson.Null -> Nothing
      Aeson.String t -> Just t
      value -> Just (TE.decodeUtf8Lenient (LBS.toStrict (Aeson.encode value)))

tool :: Text -> Text -> Text -> [(Text, Schema)] -> [Text] -> ToolDefinition
tool name title description schemaProperties schemaRequired =
  (mkToolDefinition name description (schema (SchemaObject schemaProperties schemaRequired)))
    { toolDefinitionTitle = Just title }

textProperty :: Text -> Text -> (Text, Schema)
textProperty name description = (name, describedSchema description (SchemaString Nothing))

integerProperty :: Text -> Text -> (Text, Schema)
integerProperty name description = (name, describedSchema description SchemaInteger)

attachmentsProperty :: Text -> Text -> (Text, Schema)
attachmentsProperty name description = (name, describedSchema description (SchemaArray (schema attachment)))
  where
    attachment =
      SchemaObject
        [ textProperty "filename" "The name recipients see."
        , textProperty "base64" "The file's bytes in standard base64."
        ]
        ["filename", "base64"]

requiredArgument :: ArgumentName -> (Text -> Either Text a) -> Arguments -> Either Text a
requiredArgument name parse args = maybe (Left (name <> " is required")) parse (lookup name args)

optionalArgument :: ArgumentName -> (Text -> Either Text a) -> Arguments -> Either Text (Maybe a)
optionalArgument name parse args = traverse parse (lookup name args)

-- | A list or object argument, which arrives as its JSON encoding.
parseJsonArgument :: FromJSON a => Text -> Text -> Either Text a
parseJsonArgument name raw = case Aeson.eitherDecodeStrict (TE.encodeUtf8 raw) of
  Right value -> Right value
  Left err -> Left (name <> " has the wrong shape: " <> T.pack err)

parseInt :: Integral a => Text -> Text -> Either Text a
parseInt name raw = case TR.signed TR.decimal raw of
  Right (value, "") -> Right value
  _ -> Left (name <> " must be a whole number, got: " <> raw)

-- | Runs a tool, reporting bad arguments and failures to the caller as
-- tool errors carrying the reason.
run :: Text -> Either Text a -> (a -> IO ToolResult) -> IO (Either Error (Outcome ToolResult))
run failurePrefix decoded action = case decoded of
  Left err -> pure (Right (Complete (toolError err)))
  Right request ->
    try (action request) >>= \case
      Right result -> pure (Right (Complete result))
      Left err -> case fromException @SomeAsyncException err of
        Just async -> throwIO async
        Nothing -> pure (Right (Complete (toolError (failurePrefix <> T.pack (show (err :: SomeException))))))

jsonResult :: ToJSON a => a -> ToolResult
jsonResult = toToolResult . TE.decodeUtf8Lenient . LBS.toStrict . Aeson.encode

currentTime :: IO Timestamp
currentTime = Timestamp . floor . (* 1000) <$> getPOSIXTime

renderTime :: Timestamp -> Text
renderTime = T.pack . iso8601Show . toUTC
  where
    toUTC :: Timestamp -> UTCTime
    toUTC (Timestamp ms) = posixSecondsToUTCTime (fromIntegral ms / 1000)
