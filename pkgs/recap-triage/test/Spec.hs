{-# LANGUAGE FieldSelectors #-}

module Main (main) where

import Data.Aeson (Value, encode, object, (.=))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.ByteString.Lazy qualified as LBS
import Data.Either (isLeft)
import Data.Int (Int64)
import Data.Maybe (catMaybes, listToMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time (UTCTime (..), addUTCTime, defaultTimeLocale, formatTime, fromGregorian)
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.Hedgehog (testProperty)

import RecapTriage
import RecapTriage.Query

main :: IO ()
main =
  defaultMain $
    testGroup
      "recap-triage"
      [ testProperty "a row agrees with a list model of the log" propModel
      , testProperty "adjacent windows partition the records" propPartition
      , testProperty "cutting the last line short drops only that record" propTruncated
      , testProperty "a malformed line is counted and costs only itself" propMalformed
      , testProperty "a window needs its start before its end" propWindowOrder
      ]

-- | A record described by what it means, encoded into either schema.
data Entry = Entry
  { entrySecond :: Int
  , entryCwd :: Maybe Text
  , entryContent :: Content
  }
  deriving stock (Show)

data Content = Typed [Text] | Injected | ToolOutput | Assistant
  deriving stock (Show)

genEntry :: Gen Entry
genEntry =
  Entry
    <$> Gen.int (Range.linear 0 100)
    <*> Gen.maybe (("/srv/" <>) <$> Gen.text (Range.linear 0 5) Gen.alpha)
    <*> Gen.choice
      [ Typed <$> Gen.list (Range.linear 1 3) genTyped
      , Gen.element [Injected, ToolOutput, Assistant]
      ]

genTyped :: Gen Text
genTyped =
  Gen.text (Range.linear 1 60) (Gen.frequency [(5, Gen.alphaNum), (2, Gen.element ("\t\n\r \"'" :: String)), (1, Gen.unicode)])

genLog :: Gen [Entry]
genLog = Gen.list (Range.linear 0 12) genEntry

timeAt :: Int -> UTCTime
timeAt second = addUTCTime (fromIntegral second) (UTCTime (fromGregorian 2026 1 1) 0)

iso :: Int -> String
iso = formatTime defaultTimeLocale "%FT%T%3QZ" . timeAt

encodeEntry :: Source -> Entry -> Value
encodeEntry Claude (Entry second cwd content) =
  object
    [ "timestamp" .= iso second
    , "cwd" .= cwd
    , "type" .= (case content of Assistant -> "assistant"; _ -> "user" :: Text)
    , "message" .= object ["content" .= claudeContent]
    ]
  where
    block kind text = object ["type" .= (kind :: Text), "text" .= (text :: Text)]
    claudeContent = case content of
      Typed texts -> map (block "text") texts
      Injected -> [block "text" "<command-name>/clear"]
      ToolOutput -> [block "tool_result" "output"]
      Assistant -> [block "text" "reply"]
encodeEntry Codex (Entry second cwd content) =
  object
    [ "timestamp" .= iso second
    , "type" .= ("session_meta" :: Text)
    , "payload" .= object ["cwd" .= cwd, "role" .= role, "content" .= blocks]
    ]
  where
    role = case content of Assistant -> "assistant"; _ -> "user" :: Text
    block kind text = object ["type" .= (kind :: Text), "text" .= (text :: Text)]
    blocks = case content of
      Typed texts -> map (block "input_text") texts
      Injected -> [block "input_text" "<environment_context>"]
      ToolOutput -> [block "output_text" "output"]
      Assistant -> [block "input_text" "reply"]

encodeLog :: Source -> [Entry] -> ByteString
encodeLog source = BC.unlines . map (LBS.toStrict . encode . encodeEntry source)

-- | Triage of several logs at once, with paths relative to their directory.
triageOf :: Source -> (Int, Int) -> [ByteString] -> PropertyT IO ([[Text]], [Int64])
triageOf source (start, end) logs = do
  window <- evalEither (parseWindow (iso start) (iso end))
  evalIO . withSystemTempDirectory "recap-triage" $ \dir -> do
    let paths = [dir </> show number <> ".jsonl" | number <- [1 .. length logs]]
    sequence_ (zipWith BS.writeFile paths logs)
    result <- triageLogs source window paths
    pure
      ( map (T.splitOn "\t" . T.replace (T.pack dir <> "/") "" . renderSession source) result.sessions
      , map (.malformedLines) result.damagedLogs
      )

modelRow :: Source -> (Int, Int) -> Int -> [Entry] -> Maybe [Text]
modelRow source (start, end) number entries
  | null inside = Nothing
  | otherwise =
      Just
        [ T.toLower (T.pack (show source))
        , maybe "" (T.drop 5) (listToMaybe [cwd | Entry _ (Just cwd) _ <- entries])
        , T.pack (iso (minimum seconds))
        , T.pack (iso (maximum seconds))
        , T.pack (show (length inside))
        , T.pack (show (length turns))
        , T.take 80 (maybe "" collapse (listToMaybe turns))
        , T.pack (show number) <> ".jsonl"
        ]
  where
    inside = [entry | entry <- entries, entrySecond entry >= start, entrySecond entry < end]
    seconds = map entrySecond inside
    turns = [T.unwords texts | Entry _ _ (Typed texts) <- inside]
    collapse = T.pack . go . T.unpack
    go (c : rest)
      | c `elem` breaks = ' ' : go (dropWhile (`elem` breaks) rest)
      | otherwise = c : go rest
    go [] = []
    breaks = "\t\n\r" :: String

genBounds :: Gen (Int, Int)
genBounds = do
  start <- Gen.int (Range.linear 0 99)
  end <- Gen.int (Range.linear (start + 1) 101)
  pure (start, end)

propModel :: Property
propModel = property $ do
  source <- forAll Gen.enumBounded
  logs <- forAll (Gen.list (Range.linear 1 5) genLog)
  bounds <- forAll genBounds
  let expected = catMaybes (zipWith (modelRow source bounds) [1 ..] logs)
  cover 20 "has a row" (not (null expected))
  (rows, damaged) <- triageOf source bounds (map (encodeLog source) logs)
  rows === expected
  damaged === []

propPartition :: Property
propPartition = property $ do
  source <- forAll Gen.enumBounded
  entries <- forAll genLog
  middle <- forAll (Gen.int (Range.linear 1 100))
  let recordsIn bounds = sum . map (read @Int . T.unpack . (!! 4)) . fst <$> triageOf source bounds [encodeLog source entries]
  earlier <- recordsIn (0, middle)
  later <- recordsIn (middle, 101)
  earlier + later === length entries

propTruncated :: Property
propTruncated = property $ do
  source <- forAll Gen.enumBounded
  entries <- forAll genLog
  final <- forAll genEntry
  let settled = encodeLog source entries
      whole = encodeLog source [final]
  kept <- forAll (Gen.int (Range.linear 0 (BS.length whole - 2)))
  let triageWith ending = triageOf source (0, 101) [settled <> ending]
  cut <- triageWith (BS.take kept whole)
  without <- triageWith ""
  cut === without
  unterminated <- triageWith (BS.dropEnd 1 whole)
  terminated <- triageWith whole
  unterminated === terminated

propMalformed :: Property
propMalformed = property $ do
  source <- forAll Gen.enumBounded
  earlier <- forAll genLog
  later <- forAll (Gen.list (Range.linear 1 5) genEntry)
  bad <- forAll (Gen.element ["{\"timestamp\n", "{\"timestamp\":\"yesterday\"}\n"])
  (rows, damaged) <- triageOf source (0, 101) [encodeLog source earlier <> bad <> encodeLog source later]
  (intact, _) <- triageOf source (0, 101) [encodeLog source (earlier <> later)]
  rows === intact
  damaged === [1]

propWindowOrder :: Property
propWindowOrder = property $ do
  start <- forAll (Gen.int (Range.linear 0 100))
  end <- forAll (Gen.int (Range.linear 0 100))
  isLeft (parseWindow (iso start) (iso end)) === (start >= end)
