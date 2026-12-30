{-# LANGUAGE LambdaCase #-}

module Main (main) where

import Data.Aeson (object, toJSON, (.=))
import Data.Aeson qualified as Aeson
import Data.Map qualified as Map
import Data.Text (Text)
import MCP.Server.Types
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

import NutritionMcp (nutritionTools)
import NutritionMcp.Config
import OpenFoodFacts (UserAgent (..), newEnv)

main :: IO ()
main =
  defaultMain (testGroup "nutrition-mcp" [toolTests, configTests])

toolTests :: TestTree
toolTests =
  testGroup
    "tools"
    [ -- Titles and descriptions are attached by constructor and field name
      -- as strings, and a name that matches nothing is ignored.
      testCase "the definition carries its title and argument description" $ do
        (list, _) <- nutritionTools <$> newEnv (UserAgent "test")
        definitions <- list anonymousContext
        map toolDefinitionName definitions @?= ["nutrition_by_barcode"]
        map toolDefinitionTitle definitions @?= [Just "Nutrition by barcode"]
        map (toJSON . toolDefinitionInputSchema) definitions
          @?= [ object
                  [ "type" .= ("object" :: Text)
                  , "required" .= ["barcode" :: Text]
                  , "properties" .= object
                      [ "barcode" .= object
                          [ "type" .= ("string" :: Text)
                          , "description" .= ("The barcode digits, e.g. the upc from walmart_get_product." :: Text)
                          ]
                      ]
                  ]
              ]
    , testCase "a barcode without digits is an error the model can read" $ do
        (_, call) <- nutritionTools <$> newEnv (UserAgent "test")
        outcome <- call anonymousContext "nutrition_by_barcode" (Map.singleton "barcode" (Aeson.String "none"))
        outcome @?= Right (Complete (toolError "barcode must be digits, got: none"))
    ]

configTests :: TestTree
configTests =
    testGroup
      "config"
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
