-- | The send tool, which delivers a message through the daemon and adds it
-- to the history, since signal-cli reports nothing back about messages
-- this device sends.
module SignalMcp.Send
  ( instructions
  , listTools
  , Sender
  , newSender
  , callTool
  , RequestedFile (..)
  , parseOutgoing
  ) where

import Control.Concurrent.Async (async, wait)
import Control.Concurrent.MVar (MVar, newMVar, withMVar)
import Data.Aeson (FromJSON (..), object, withObject, (.:), (.=))
import Data.Bits (toIntegralSized)
import Data.ByteString qualified as BS
import Data.ByteString.Base64 qualified as Base64
import Data.Char (isSpace)
import Data.List.NonEmpty (nonEmpty)
import Data.List.NonEmpty qualified as NE
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import MCP.Server.Types

import SignalMcp.Config (DaemonSettings (..))
import SignalMcp.Conversation
import SignalMcp.Daemon
import SignalMcp.Envelope (Attachment (..), Event (..), Message (..), MessageKey (..), expiresAt)
import SignalMcp.Store (Store, applyEvents)
import SignalMcp.Tool

instructions :: Text
instructions =
  "signal_send sends as the owner. Every message goes to real people\
  \ immediately and cannot be recalled from here, so send only text and files\
  \ the owner asked for, to the conversation they meant."

listTools :: [ToolDefinition]
listTools =
  [ tool
      "signal_send"
      "Send a message"
      "Send a message, as the owner, to a person or group: text, files, or both. Delivery is immediate."
      [ textProperty "conversation" "A conversation id from signal_list_conversations or signal_find."
      , textProperty "message" "The text to send. May be left out when attaching files."
      , attachmentsProperty
          "attachments"
          "Files to attach, each an object {\"filename\": name recipients see, \"base64\": the file's bytes in standard base64}. Up to 100 MB each."
      ]
      ["conversation"]
  ]

-- | Delivers messages one at a time, so messages requested together go out
-- in the order they were asked for.
data Sender = Sender DaemonSettings Store (MVar ())

newSender :: DaemonSettings -> Store -> IO Sender
newSender settings store = Sender settings store <$> newMVar ()

-- | Runs the action to its end even when the caller is cancelled, so a
-- message that reached signal-cli is always recorded.
uncancelled :: IO a -> IO a
uncancelled action = async action >>= wait

callTool :: Sender -> ToolCallHandler
callTool (Sender settings store turn) _context toolName given = case toolName of
  "signal_send" ->
    run "Sending through signal-cli failed: " sendRequest $ \(conversation, outgoing) -> uncancelled $ withMVar turn $ \() -> do
      sentAt <- withDaemon (daemonSocket settings) $ \conn -> do
        identity <- resolveIdentity conn (daemonAccount settings)
        timer <- disappearingTimer conn (identityAccount identity) (target conversation)
        sentAt <- sendMessage conn (identityAccount identity) (target conversation) outgoing
        applyEvents store [Posted (sent conversation (identitySelf identity) sentAt timer outgoing)]
        pure sentAt
      pure (jsonResult (object ["sent_at" .= renderTime sentAt, "conversation" .= renderConversation conversation]))
  _ -> pure (Left (UnknownTool toolName))
  where
    args = argumentTexts given
    sendRequest = do
      conversation <- requiredArgument "conversation" parseConversation args
      message <- optionalArgument "message" Right args
      files <- optionalArgument "attachments" (parseJsonArgument "attachments") args
      (conversation,) <$> parseOutgoing message files
    target = \case
      Direct sid -> ToPerson sid
      Group gid -> ToGroup gid
    sent conversation self sentAt timer outgoing =
      Message
        { messageConversation = conversation
        , messageKey = MessageKey self sentAt
        , messageBody = outgoingText outgoing
        , messageAttachments = map recorded (outgoingFiles outgoing)
        , messageViewOnce = False
        , messageQuote = Nothing
        , messageExpiresAt = expiresAt sentAt timer
        }
    recorded file =
      Attachment
        { attachmentContentType = fileContentType file
        , attachmentFilename = Just (fileName file)
        , attachmentSize = toIntegralSized (BS.length (fileContent file))
        }

-- | A file as the caller hands it over, before its content is decoded.
data RequestedFile = RequestedFile
  { requestedName :: Text
  , requestedBase64 :: Text
  }
  deriving stock (Eq, Show)

instance FromJSON RequestedFile where
  parseJSON = withObject "attachment" $ \o ->
    RequestedFile <$> o .: "filename" <*> o .: "base64"

-- | Signal refuses attachments larger than this.
maxFileBytes :: Int
maxFileBytes = 100 * 1024 * 1024

-- | What signal_send was asked to deliver. Text, when given, must say
-- something; each file needs a name without a path and valid base64
-- content within Signal's size limit; and a message carries at least one
-- of the two.
parseOutgoing :: Maybe Text -> Maybe [RequestedFile] -> Either Text Outgoing
parseOutgoing message requested = do
  text <- traverse nonBlank message
  files <- traverse decodeFile (concat requested)
  case (text, nonEmpty files) of
    (_, Just attached) -> Right (OutgoingFiles text attached)
    (Just body, Nothing) -> Right (OutgoingText body)
    (Nothing, Nothing) -> Left "give a message, attachments, or both"
  where
    nonBlank raw
      | T.null (T.strip raw) = Left "message must not be empty; leave it out to send only files"
      | otherwise = Right raw
    decodeFile (RequestedFile name encoded)
      | T.null (T.strip name) = Left "every attachment needs a filename"
      | T.any (`elem` ['/', '\\', '\0']) name = Left ("an attachment filename is a name, not a path: " <> name)
      | otherwise = case Base64.decode (TE.encodeUtf8 (T.filter (not . isSpace) encoded)) of
          Left _ -> Left ("the content of " <> name <> " is not valid base64")
          Right bytes
            | BS.length bytes > maxFileBytes -> Left (name <> " is larger than Signal's 100 MB limit")
            | otherwise -> Right (OutgoingFile name bytes)

outgoingText :: Outgoing -> Maybe Text
outgoingText = \case
  OutgoingText body -> Just body
  OutgoingFiles body _ -> body

outgoingFiles :: Outgoing -> [OutgoingFile]
outgoingFiles = \case
  OutgoingText _ -> []
  OutgoingFiles _ files -> NE.toList files
