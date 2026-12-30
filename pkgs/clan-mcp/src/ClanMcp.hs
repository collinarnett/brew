{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE RecordWildCards #-}

module ClanMcp
  ( ClanCommand (..)
  , ClanArgument (..)
  , loadCommands
  , listTools
  , callTool
  , cliArguments
  , summarizeNarration
  , narrationTailLines
  , narrationErrorLines
  , narrationLineChars
  ) where

import Control.Concurrent.Async (concurrently)
import Control.Concurrent.MVar (modifyMVar_, newMVar)
import Data.Aeson (FromJSON (..), Value (..), decodeStrict, eitherDecodeFileStrict, encode, withObject, (.:), (.:?), (.!=))
import Data.ByteString.Char8 qualified as BS
import Data.ByteString.Lazy qualified as LBS
import Data.Foldable (find, toList)
import Data.List (partition)
import Data.Map (Map)
import Data.Map qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import MCP.Server.Types
import System.Exit (ExitCode (..))
import System.IO (Handle, hIsEOF)
import System.Process (CreateProcess (..), StdStream (..), proc, waitForProcess, withCreateProcess)

data ClanCommand = ClanCommand
  { path :: [Text]
  , description :: Text
  , helpText :: Text
  , arguments :: [ClanArgument]
  }

data ClanArgument = ClanArgument
  { name :: Text
  , help :: Text
  , required :: Bool
  , positional :: Bool
  , argType :: Text
  , flags :: [Text]
  , choices :: [Text]
  , array :: Bool
  }

instance FromJSON ClanCommand where
  parseJSON = withObject "ClanCommand" $ \o ->
    ClanCommand
      <$> o .: "path"
      <*> o .: "description"
      <*> o .: "help_text"
      <*> o .:? "arguments" .!= []

instance FromJSON ClanArgument where
  parseJSON = withObject "ClanArgument" $ \o ->
    ClanArgument
      <$> o .: "name"
      <*> o .:? "help" .!= ""
      <*> o .:? "required" .!= False
      <*> o .:? "positional" .!= False
      <*> o .:? "type" .!= "string"
      <*> o .:? "flags" .!= []
      <*> o .:? "choices" .!= []
      <*> o .:? "array" .!= False

loadCommands :: FilePath -> IO [ClanCommand]
loadCommands fp = either fail pure =<< eitherDecodeFileStrict fp

toolName :: ClanCommand -> Text
toolName cmd = T.intercalate "_" ("clan" : path cmd)

listTools :: [ClanCommand] -> [ToolDefinition]
listTools = map toToolDef
  where
    toToolDef cmd =
      (mkToolDefinition (toolName cmd) (description cmd <> "\n\n" <> helpText cmd) (inputSchema cmd))
        { toolDefinitionTitle = Just ("clan " <> T.intercalate " " (path cmd)) }

    inputSchema cmd =
      schema $ SchemaObject
        (map toProperty (filter (not . isCommonFlag) (arguments cmd)))
        [name a | a <- arguments cmd, required a]

    toProperty ClanArgument{..} =
      ( name
      , describedSchema help $ case (argType, array) of
          ("boolean", _) -> SchemaBoolean
          ("integer", _) -> SchemaInteger
          ("number", _) -> SchemaNumber
          (_, True) -> SchemaArray (schema (SchemaString Nothing))
          _ -> SchemaString Nothing
      )

    isCommonFlag a = name a `elem` ["debug", "option"]

callTool :: [ClanCommand] -> ToolCallHandler
callTool cmds context toolN given =
  case find ((== toolN) . toolName) cmds of
    Nothing -> pure $ Left $ UnknownTool toolN
    Just cmd -> do
      reportLine <- lineReporter context
      (code, stdoutLines, stderrLines) <- runClan reportLine (cliArguments cmd given)
      let narration = summarizeNarration stderrLines
          body =
            T.unlines stdoutLines
              <> (if null narration then "" else "\n" <> T.unlines narration)
              <> case code of
            ExitSuccess -> ""
            ExitFailure n -> "\n[exit code " <> T.pack (show n) <> "]"
      pure $ Right $ Complete $ case code of
        ExitSuccess -> toToolResult body
        ExitFailure _ -> toolError body

-- | Sends each line to the client as a progress message, counting lines. The
-- protocol wants the count to rise with every message, so the lock covers
-- sending as well as counting.
lineReporter :: ClientContext -> IO (Text -> IO ())
lineReporter context = do
  sent <- newMVar 0
  pure $ \line -> modifyMVar_ sent $ \n -> do
    reportProgress context (n + 1) Nothing (Just line)
    pure (n + 1)

-- | Run @clan@ with the given argv, reporting each line of stdout and stderr
-- as it arrives and returning both streams. Cancelling the call terminates
-- the process.
runClan :: (Text -> IO ()) -> [Text] -> IO (ExitCode, [Text], [Text])
runClan reportLine argv =
  withCreateProcess (proc "clan" (map T.unpack argv)) { std_out = CreatePipe, std_err = CreatePipe } $
    \_ stdoutPipe stderrPipe process -> case (stdoutPipe, stderrPipe) of
      (Just hOut, Just hErr) -> do
        (stdoutLines, stderrLines) <- concurrently (drainHandle reportLine hOut) (drainHandle reportLine hErr)
        code <- waitForProcess process
        pure (code, stdoutLines, stderrLines)
      _ -> fail "clan was started without output pipes"

-- | The part of clan's stderr that goes into the tool result. clan prints its
-- answer on stdout and narrates on stderr, and a deploy narrates the whole
-- @nix build -L@ log. Clients cut an oversized result from the end, which
-- drops the outcome of the run, so the result keeps every nix @error:@ line
-- from earlier in the run and the final lines, each clipped to a fixed
-- width.
summarizeNarration :: [Text] -> [Text]
summarizeNarration narration
  | omitted <= 0 = map clip narration
  | otherwise =
      map clip earlyErrors
        <> ["[" <> T.pack (show omitted) <> " earlier lines omitted]"]
        <> map clip finalLines
  where
    (earlier, finalLines) = splitAt (length narration - narrationTailLines) narration
    earlyErrors = take narrationErrorLines (filter isNixError earlier)
    omitted = length earlier - length earlyErrors
    clip line
      | T.length line > narrationLineChars = T.take narrationLineChars line <> "…"
      | otherwise = line
    -- clan tags the lines of a remote command with "[machine] ".
    isNixError line = "error:" `T.isPrefixOf` untagged
      where
        untagged = case T.breakOn "] " line of
          (tag, rest) | "[" `T.isPrefixOf` tag, not (T.null rest) -> T.drop 2 rest
          _ -> line

-- | How many final narration lines a tool result keeps.
narrationTailLines :: Int
narrationTailLines = 60

-- | How many nix @error:@ lines from before the final lines a result keeps.
narrationErrorLines :: Int
narrationErrorLines = 20

-- | The width a narration line is clipped to, before its ellipsis.
narrationLineChars :: Int
narrationLineChars = 400

-- | Read a handle to its end, passing each line on as it arrives.
drainHandle :: (Text -> IO ()) -> Handle -> IO [Text]
drainHandle reportLine h = go []
  where
    go reversed = do
      eof <- hIsEOF h
      if eof
        then pure (reverse reversed)
        else do
          line <- TE.decodeUtf8Lenient <$> BS.hGetLine h
          reportLine line
          go (line : reversed)

-- | The argv for a command. clan reads positional arguments by position, so
-- they come first, in the order the command declares them. Options that take
-- several values come last, because @clan ssh --remote-command@ absorbs every
-- word after it.
cliArguments :: ClanCommand -> Map ArgumentName Value -> [Text]
cliArguments cmd given = path cmd <> concatMap render (positionals <> singleOptions <> listOptions)
  where
    (positionals, options) = partition positional (arguments cmd)
    (listOptions, singleOptions) = partition array options
    render argument = maybe [] (argumentWords argument) (Map.lookup (name argument) given)

argumentWords :: ClanArgument -> Value -> [Text]
argumentWords _ Null = []
argumentWords ClanArgument{..} value
  | argType == "boolean" = [pickFlag flags | scalarText value == "true"]
  | positional = values
  | otherwise = pickFlag flags : values
  where
    values = if array then listTexts value else [scalarText value]

-- | Clients sometimes send a list as the text of a JSON array.
listTexts :: Value -> [Text]
listTexts (Array items) = map scalarText (toList items)
listTexts (String t) | Just items <- decodeStrict (TE.encodeUtf8 t) = items
listTexts value = [scalarText value]

scalarText :: Value -> Text
scalarText (String t) = t
scalarText value = TE.decodeUtf8Lenient (LBS.toStrict (encode value))

pickFlag :: [Text] -> Text
pickFlag fs = case filter ("--" `T.isPrefixOf`) fs of
  (f : _) -> f
  [] -> case fs of
    (f : _) -> f
    [] -> ""
