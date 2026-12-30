module Main (main) where

import Data.Aeson (Value (..))
import Data.Map qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Vector qualified as V
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.Hedgehog

import ClanMcp

main :: IO ()
main =
  defaultMain (testGroup "clan-mcp" [cliArgumentsTests, summarizeNarrationTests])

cliArgumentsTests :: TestTree
cliArgumentsTests =
    testGroup
      "cliArguments"
      [ testProperty "positionals come first in declared order, and list options last" $ property $ do
          positionals <- forAllWith (show . map name) (map (`argument` Positional) <$> Gen.shuffle ["machine", "name", "provider"])
          singles <- forAllWith (show . map name) (map (`argument` SingleOption) <$> Gen.subsequence ["alpha", "flake", "zone"])
          lists <- forAllWith (show . map name) (map (`argument` ListOption) <$> Gen.subsequence ["command", "tags"])
          declared <- forAllWith (show . map name) (interleave [positionals, singles, lists])
          let command = ClanCommand { path = ["group", "verb"], description = "", helpText = "", arguments = declared }
              value a
                | array a = Array (V.fromList [String (name a <> "-1"), String (name a <> "-2")])
                | otherwise = String (name a <> "-1")
          cliArguments command (Map.fromList [(name a, value a) | a <- declared])
            === ["group", "verb"]
              <> [name a <> "-1" | a <- positionals]
              <> concat [["--" <> name a, name a <> "-1"] | a <- singles]
              <> concat [["--" <> name a, name a <> "-1", name a <> "-2"] | a <- lists]
      ]

data Placement = Positional | SingleOption | ListOption
  deriving stock (Eq)

argument :: Text -> Placement -> ClanArgument
argument n placement =
  ClanArgument
    { name = n
    , help = ""
    , required = False
    , positional = placement == Positional
    , argType = "string"
    , flags = ["--" <> n | placement /= Positional]
    , choices = []
    , array = placement == ListOption
    }

-- | Mix the lists together, keeping the order within each.
interleave :: [[a]] -> Gen [a]
interleave lists = case filter (not . null) lists of
  [] -> pure []
  remaining -> do
    picked <- Gen.int (Range.constant 0 (length remaining - 1))
    case splitAt picked remaining of
      (earlier, (x : rest) : later) -> (x :) <$> interleave (earlier <> (rest : later))
      _ -> pure []

summarizeNarrationTests :: TestTree
summarizeNarrationTests =
    testGroup
      "summarizeNarration"
      [ testProperty "the result stays within its line and width bounds" $ property $ do
          narration <- forAll (genNarration genAnyLine)
          let summary = summarizeNarration narration
          assert (length summary <= narrationErrorLines + 1 + narrationTailLines)
          assert (all ((<= narrationLineChars + 1) . T.length) summary)
      , testProperty "the final line of the narration is the final line of the result" $ property $ do
          narration <- forAll (genNarration genShortLine)
          case (narration, summarizeNarration narration) of
            ([], summary) -> summary === []
            (_, summary) -> last summary === last narration
      , testProperty "narration that fits is returned unchanged" $ property $ do
          narration <- forAll (Gen.list (Range.linear 0 narrationTailLines) genShortLine)
          summarizeNarration narration === narration
      , testProperty "every nix error before the final lines is kept" $ property $ do
          errors <- forAll (Gen.list (Range.linear 0 narrationErrorLines) genErrorLine)
          noise <- forAll (Gen.list (Range.linear 0 200) genNoiseLine)
          shuffled <- forAll (Gen.shuffle (errors <> noise))
          finalLines <- forAll (Gen.list (Range.singleton narrationTailLines) genNoiseLine)
          let summary = summarizeNarration (shuffled <> finalLines)
          assert (all (`elem` summary) errors)
      , testProperty "earlier noise leaves the final lines of the result unchanged" $ property $ do
          narration <- forAll (Gen.list (Range.linear narrationTailLines 300) genShortLine)
          noise <- forAll (Gen.list (Range.linear 1 300) genNoiseLine)
          let finalOf = reverse . take narrationTailLines . reverse . summarizeNarration
          finalOf (noise <> narration) === finalOf narration
      ]

genNarration :: Gen Text -> Gen [Text]
genNarration = Gen.list (Range.linear 0 400)

genAnyLine :: Gen Text
genAnyLine =
  Gen.choice
    [ genShortLine
    , Gen.text (Range.linear 0 (3 * narrationLineChars)) Gen.alphaNum
    ]

genShortLine :: Gen Text
genShortLine = Gen.choice [genNoiseLine, genErrorLine]

-- | A build-log line that is not a nix error.
genNoiseLine :: Gen Text
genNoiseLine = (\tag body -> tag <> "building " <> body) <$> genTag <*> genWord

genErrorLine :: Gen Text
genErrorLine = (\tag body -> tag <> "error: " <> body) <$> genTag <*> genWord

genTag :: Gen Text
genTag = Gen.element ["", "[alice] ", "[bob.example.test] "]

genWord :: Gen Text
genWord = Gen.text (Range.linear 1 40) Gen.alphaNum
