-- | Imports the history Signal Desktop keeps, which reaches back to when
-- Desktop was linked. Reading goes through the sqlcipher command, since
-- Desktop encrypts its database; deciding what each row means is pure and
-- lives in 'desktopEvents'.
module SignalMcp.Desktop
  ( DesktopKey
  , parseDesktopKey
  , DesktopConversation (..)
  , DesktopMessage (..)
  , DesktopReaction (..)
  , DesktopAttachment (..)
  , DesktopSnapshot (..)
  , Known (..)
  , desktopEvents
  , readDesktop
  , importDesktop
  ) where

import Control.Exception (throwIO)
import Data.Aeson (FromJSON (..), Value (..), withObject, (.!=), (.:), (.:?))
import Data.Aeson qualified as Aeson
import Data.Aeson.Types (parseEither)
import Data.Char (isHexDigit)
import Data.Int (Int64)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.ByteString.Lazy qualified as LBS
import Data.Text.Lazy qualified as TL
import Data.Text.Lazy.Encoding qualified as TLE
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.Process.Typed (byteStringInput, proc, readProcess, setStdin)

import SignalMcp.Store (Store, applyEvents, namedGroups, namedPeople, storedKeys, storedSelf)

import SignalMcp.Conversation
import SignalMcp.Envelope

-- | The raw key Desktop encrypts its database with, as 64 hex digits.
newtype DesktopKey = DesktopKey Text

parseDesktopKey :: Text -> Either Text DesktopKey
parseDesktopKey raw
  | T.length raw == 64 && T.all isHexDigit raw = Right (DesktopKey raw)
  | otherwise = Left "Desktop's config.json key is not 64 hex digits"

data DesktopConversation = DesktopConversation
  { dcId :: Text
  , dcType :: Text
  , dcServiceId :: Maybe Text
  , dcE164 :: Maybe Text
  , dcGroupId :: Maybe Text
  , dcGroupVersion :: Maybe Int
  , dcName :: Maybe Text
  , dcProfileName :: Maybe Text
  }
  deriving stock (Eq, Show)

instance FromJSON DesktopConversation where
  parseJSON = withObject "conversation" $ \o ->
    DesktopConversation
      <$> o .: "id"
      <*> o .: "type"
      <*> o .:? "serviceId"
      <*> o .:? "e164"
      <*> o .:? "groupId"
      <*> o .:? "groupVersion"
      <*> o .:? "name"
      <*> o .:? "profileFullName"

data DesktopReaction = DesktopReaction
  { drEmoji :: Text
  , drFromConversation :: Text
  }
  deriving stock (Eq, Show)

instance FromJSON DesktopReaction where
  parseJSON = withObject "reaction" $ \o -> DesktopReaction <$> o .: "emoji" <*> o .: "fromId"

data DesktopMessage = DesktopMessage
  { dmId :: Text
  , dmConversation :: Text
  , dmOutgoing :: Bool
  , dmSentAt :: Timestamp
  , dmSourceServiceId :: Maybe Text
  , dmSourceNumber :: Maybe Text
  , dmBody :: Maybe Text
  , dmExpireSeconds :: Int64
  , dmViewOnce :: Bool
  , dmQuote :: Maybe (Text, Timestamp, Maybe Text)
  , dmEdited :: Bool
  , dmDeleted :: Bool
  , dmReactions :: [DesktopReaction]
  }
  deriving stock (Eq, Show)

instance FromJSON DesktopMessage where
  parseJSON = withObject "message" $ \o -> do
    quoteAuthor <- o .:? "quoteAuthor"
    quoteId <- o .:? "quoteId"
    quoteText <- o .:? "quoteText"
    -- Desktop keeps a message's reactions as a JSON array in its own JSON.
    reactions <-
      o .:? "reactions" >>= \case
        Nothing -> pure []
        Just encoded -> either fail pure (Aeson.eitherDecodeStrict (TE.encodeUtf8 encoded))
    DesktopMessage
      <$> o .: "id"
      <*> o .: "conversationId"
      <*> ((== ("outgoing" :: Text)) <$> o .: "type")
      <*> (Timestamp <$> o .: "sent_at")
      <*> o .:? "sourceServiceId"
      <*> o .:? "source"
      <*> o .:? "body"
      <*> o .:? "expireTimer" .!= 0
      <*> ((== (1 :: Int)) <$> o .:? "isViewOnce" .!= 0)
      <*> pure ((,,) <$> quoteAuthor <*> (Timestamp <$> quoteId) <*> pure quoteText)
      <*> ((== (1 :: Int)) <$> o .: "edited")
      <*> ((== (1 :: Int)) <$> o .: "deleted")
      <*> pure reactions

data DesktopAttachment = DesktopAttachment
  { daMessage :: Text
  , daSticker :: Bool
  , daAttachment :: Attachment
  }
  deriving stock (Eq, Show)

instance FromJSON DesktopAttachment where
  parseJSON = withObject "attachment" $ \o -> do
    sticker <- (== ("sticker" :: Text)) <$> o .: "attachmentType"
    DesktopAttachment
      <$> o .: "messageId"
      <*> pure sticker
      <*> ( Attachment
              <$> o .:? "contentType" .!= "application/octet-stream"
              <*> o .:? "fileName"
              <*> o .:? "size"
          )

data DesktopSnapshot = DesktopSnapshot
  { snapshotSelf :: ServiceId
  , snapshotConversations :: [DesktopConversation]
  , snapshotMessages :: [DesktopMessage]
  , snapshotAttachments :: [DesktopAttachment]
  }
  deriving stock (Eq, Show)

-- | What the history already holds. Those messages and names were recorded
-- live, so they are newer than anything Desktop last saw.
data Known = Known
  { knownMessages :: Set MessageKey
  , knownPeople :: Set ServiceId
  , knownGroups :: Set GroupId
  }
  deriving stock (Eq, Show)

desktopEvents :: Known -> DesktopSnapshot -> [Event]
desktopEvents known snapshot = names <> concatMap messageEvents (snapshotMessages snapshot)
  where
    conversations = Map.fromList [(dcId c, c) | c <- snapshotConversations snapshot]
    attachments =
      Map.fromListWith (flip (<>)) [(daMessage a, [shown a]) | a <- snapshotAttachments snapshot]
    shown a
      | daSticker a = stickerAttachment
      | otherwise = daAttachment a

    names =
      concat
        [ case conversationOf c of
            Just (Direct sid)
              | not (Set.member sid (knownPeople known)) ->
                  [ContactNamed sid n | Just n <- [nonEmpty (dcName c)]]
                    <> [PersonNamed sid n | Just n <- [nonEmpty (dcProfileName c)]]
            Just (Group gid)
              | not (Set.member gid (knownGroups known)) ->
                  [GroupNamed gid n | Just n <- [nonEmpty (dcName c)]]
            _ -> []
        | c <- snapshotConversations snapshot
        ]

    messageEvents m = fromMaybe [] $ do
      conversation <- Map.lookup (dmConversation m) conversations >>= conversationOf
      author <-
        if dmOutgoing m
          then Just (snapshotSelf snapshot)
          else serviceId (dmSourceServiceId m) `orElse` serviceId (dmSourceNumber m)
      let key = MessageKey author (dmSentAt m)
          files = if dmViewOnce m then [] else Map.findWithDefault [] (dmId m) attachments
          body = if dmViewOnce m then Nothing else nonEmpty (dmBody m)
          message =
            Message
              { messageConversation = conversation
              , messageKey = key
              , messageBody = body
              , messageAttachments = files
              , messageViewOnce = dmViewOnce m
              , messageQuote = do
                  (quoteAuthor, quoteSentAt, quoteText) <- dmQuote m
                  quoteAuthorId <- serviceId (Just quoteAuthor)
                  pure (Quote quoteAuthorId quoteSentAt (nonEmpty quoteText))
              , messageExpiresAt = expiresAt (dmSentAt m) (dmExpireSeconds m)
              }
          hasContent = maybe False (const True) body || not (null files) || dmViewOnce m
      if Set.member key (knownMessages known) || not (hasContent || dmDeleted m)
        then Nothing
        else
          Just $
            [Posted message]
              <> [Edited key body | dmEdited m, not (dmDeleted m)]
              <> [Deleted key | dmDeleted m]
              <> [ Reacted reactor key (drEmoji r)
                 | not (dmDeleted m)
                 , r <- dmReactions m
                 , Just (Direct reactor) <- [Map.lookup (drFromConversation r) conversations >>= conversationOf]
                 ]

    conversationOf c = case dcType c of
      "private" -> Direct <$> (serviceId (dcServiceId c) `orElse` serviceId (dcE164 c))
      "group"
        | dcGroupVersion c == Just 2 -> Group <$> (dcGroupId c >>= either (const Nothing) Just . parseGroupId)
      _ -> Nothing
    -- Desktop's "PNI:"-prefixed phone-number identities do not parse,
    -- so only ACIs and phone numbers name people, as in signal-cli.
    serviceId raw = raw >>= either (const Nothing) Just . parseServiceId
    orElse (Just x) _ = Just x
    orElse Nothing y = y

nonEmpty :: Maybe Text -> Maybe Text
nonEmpty = \case
  Just t | not (T.null (T.strip t)) -> Just t
  _ -> Nothing

-- | Reads Desktop's account, conversations, messages and attachment list,
-- opening its database read-only.
readDesktop :: FilePath -> IO DesktopSnapshot
readDesktop desktopDir = do
  key <-
    Aeson.eitherDecodeFileStrict (desktopDir </> "config.json") >>= \case
      Left err -> failWith ("cannot read " <> desktopDir </> "config.json: " <> err)
      Right config -> case parseEither (withObject "config" (.:? "key")) config of
        Right (Just raw) -> either (failWith . T.unpack) pure (parseDesktopKey raw)
        _ ->
          failWith
            "Desktop's config.json holds no plain key; a key sealed in the system\
            \ keyring (encryptedKey) cannot be read here"
  let database = desktopDir </> "sql" </> "db.sqlite"
  selfRows <- query key database "SELECT json_extract(json, '$.value') AS value FROM items WHERE id = 'uuid_id'"
  self <- case selfRows of
    [row] | Right raw <- parseEither (withObject "self" (.: "value")) row -> do
      let aciText = T.takeWhile (/= '.') raw
      either (failWith . T.unpack) pure (parseServiceId aciText)
    _ -> failWith "Desktop's database names no account (items.uuid_id)"
  DesktopSnapshot self
    <$> (query key database conversationsQuery >>= decodeAll "conversation")
    <*> (query key database messagesQuery >>= decodeAll "message")
    <*> (query key database attachmentsQuery >>= decodeAll "attachment")
  where
    failWith :: String -> IO a
    failWith = throwIO . userError
    decodeAll :: FromJSON a => String -> [Value] -> IO [a]
    decodeAll what = traverse (either (failWith . (("unexpected Desktop " <> what <> ": ") <>)) pure . parseEither parseJSON)
    conversationsQuery =
      "SELECT id, type, serviceId, e164, groupId, json_extract(json, '$.groupVersion') AS groupVersion,\
      \ name, profileFullName FROM conversations"
    messagesQuery =
      "SELECT id, conversationId, type, sent_at, sourceServiceId, source, body, expireTimer, isViewOnce,\
      \ json_extract(json, '$.quote.authorAci') AS quoteAuthor, json_extract(json, '$.quote.id') AS quoteId,\
      \ json_extract(json, '$.quote.text') AS quoteText,\
      \ json_extract(json, '$.editMessageTimestamp') IS NOT NULL AS edited,\
      \ COALESCE(json_extract(json, '$.deletedForEveryone'), 0) AS deleted,\
      \ json_extract(json, '$.reactions') AS reactions\
      \ FROM messages WHERE type IN ('incoming', 'outgoing') AND sent_at IS NOT NULL"
    -- An edit history index of -1 marks the message's current version.
    attachmentsQuery =
      "SELECT messageId, attachmentType, contentType, fileName, size FROM message_attachments\
      \ WHERE editHistoryIndex = -1 AND attachmentType IN ('attachment', 'sticker')\
      \ ORDER BY messageId, orderInMessage"

-- | One query through the sqlcipher command, rows as JSON objects. The key
-- goes in on standard input, never on the command line.
query :: DesktopKey -> FilePath -> Text -> IO [Value]
query (DesktopKey key) database sql = do
  let script =
        T.unlines
          [ ".bail on"
          , ".output /dev/null"
          , "PRAGMA key = \"x'" <> key <> "'\";"
          , ".output stdout"
          , ".mode json"
          , sql <> ";"
          ]
  (code, out, err) <-
    readProcess (setStdin (byteStringInput (TLE.encodeUtf8 (TL.fromStrict script))) (proc "sqlcipher" ["-readonly", database]))
  case code of
    ExitFailure _ ->
      throwIO (userError ("sqlcipher could not read " <> database <> ": " <> TL.unpack (TLE.decodeUtf8With (\_ _ -> Just '?') err)))
    ExitSuccess
      | LBS.all (`elem` [10, 32]) out -> pure []
      | otherwise ->
          either (throwIO . userError . ("sqlcipher printed something other than JSON rows: " <>)) pure (Aeson.eitherDecode out)

-- | Adds Desktop's messages the history lacks, and returns how many it added
-- out of how many Desktop holds. Desktop must belong to the same account.
importDesktop :: FilePath -> Store -> IO (Int, Int)
importDesktop desktopDir store = do
  snapshot <- readDesktop desktopDir
  storedSelf store >>= \case
    Nothing -> throwIO (userError "the history names no account yet: run signal-mcp ingest first")
    Just self
      | self /= snapshotSelf snapshot ->
          throwIO (userError "Signal Desktop is linked to a different account than this history")
      | otherwise -> pure ()
  known <- Known <$> storedKeys store <*> namedPeople store <*> namedGroups store
  let events = desktopEvents known snapshot
  mapM_ (applyEvents store) (chunks events)
  pure (length [() | Posted _ <- events], length (snapshotMessages snapshot))
  where
    -- One transaction per chunk keeps the ingester's writes from waiting
    -- on the whole import.
    chunks = \case
      [] -> []
      events -> let (chunk, rest) = splitAt 2000 events in chunk : chunks rest
