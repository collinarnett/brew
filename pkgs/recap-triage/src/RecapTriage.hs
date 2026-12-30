-- | What a triage run asks for and what it prints.
module RecapTriage
  ( Source (..)
  , Window (start, end)
  , parseWindow
  , Session (..)
  , DamagedLog (..)
  , renderSession
  , renderDamagedLog
  ) where

import Data.Function (on)
import Data.Int (Int64)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time (UTCTime, defaultTimeLocale, formatTime)
import Data.Time.Format.ISO8601 (iso8601ParseM)
import GHC.Generics (Generic)

-- | The program that wrote a log, which decides its record schema.
data Source = Claude | Codex
  deriving stock (Eq, Show, Enum, Bounded)

-- | A half-open interval: the start is inside it, the end is not.
data Window = Window
  { start :: UTCTime
  , end :: UTCTime
  }
  deriving stock (Eq, Show)

parseWindow :: String -> String -> Either String Window
parseWindow startText endText = do
  start <- parseTime startText
  end <- parseTime endText
  if start < end
    then Right (Window start end)
    else Left "START_ISO must be before END_ISO_EXCL"
  where
    parseTime text =
      maybe (Left ("not a UTC time like 2026-01-31T00:00:00Z: " <> text)) Right (iso8601ParseM text)

-- | A log with at least one record in the window. The field names are the
-- query's column names in camel case.
data Session = Session
  { path :: Text
  , cwd :: Maybe Text
  , firstTime :: UTCTime
  , lastTime :: UTCTime
  , records :: Int64
  , userTurns :: Int64
  , openingTurn :: Maybe Text
  }
  deriving stock (Eq, Show, Generic)

-- | A log with lines that could not be read as records.
data DamagedLog = DamagedLog
  { path :: Text
  , malformedLines :: Int64
  }
  deriving stock (Eq, Show, Generic)

-- | Tab-separated: source, cwd basename, first and last time, records, user
-- turns, opening turn preview, path.
renderSession :: Source -> Session -> Text
renderSession source session =
  T.intercalate
    "\t"
    [ case source of
        Claude -> "claude"
        Codex -> "codex"
    , maybe "" (oneLine . T.takeWhileEnd (/= '/')) session.cwd
    , isoTime session.firstTime
    , isoTime session.lastTime
    , T.show session.records
    , T.show session.userTurns
    , maybe "" (T.take 80 . oneLine) session.openingTurn
    , session.path
    ]
  where
    isoTime = T.pack . formatTime defaultTimeLocale "%FT%T%3QZ"

-- | Each run of tabs and line breaks becomes one space.
oneLine :: Text -> Text
oneLine = T.concat . map squash . T.groupBy ((==) `on` isBreak)
  where
    isBreak = (`elem` ['\t', '\n', '\r'])
    squash run
      | T.all isBreak run = " "
      | otherwise = run

renderDamagedLog :: DamagedLog -> Text
renderDamagedLog log' = log'.path <> ": " <> T.show log'.malformedLines <> " malformed lines"
