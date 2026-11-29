{-# LANGUAGE LambdaCase #-}

module Main (main) where

import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

import NutritionMcp.Config
import OpenFoodFacts (UserAgent (..))

main :: IO ()
main =
  defaultMain $
    testGroup
      "nutrition-mcp config"
      [ -- The example is written by record completion against the shipped
        -- schema, so it loads only while the schema's Type and the decoder
        -- agree on every field.
        testCase "the example config loads" $
          loadConfig "example.dhall" >>= \case
            Left err -> assertFailure (renderConfigError err)
            Right config ->
              unUserAgent (cfgUserAgent config) @?= "nutrition-mcp/0.1 (https://example.org/contact)"
      , testCase "a field the schema does not have fails the load" $
          withSystemTempDirectory "nutrition-mcp-config" $ \dir -> do
            let path = dir </> "config.dhall"
            writeFile path "{ userAgent = \"x\", useragent = \"y\" }"
            loadConfig path >>= \case
              Left (ConfigInvalid _ _) -> pure ()
              Left err -> assertFailure ("expected ConfigInvalid, got " <> show err)
              Right _ -> assertFailure "expected ConfigInvalid, got a loaded config"
      ]
