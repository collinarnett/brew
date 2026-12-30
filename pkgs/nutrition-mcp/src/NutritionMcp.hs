{-# LANGUAGE TemplateHaskell #-}

-- | MCP tools over the openfoodfacts library.
module NutritionMcp
  ( NutritionTool (..)
  , nutritionTools
  ) where

import Data.Aeson qualified as Aeson
import Data.ByteString.Lazy qualified as LBS
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Language.Haskell.TH (mkName)
import MCP.Server.Derive
import MCP.Server.Types

import OpenFoodFacts qualified
import OpenFoodFacts (Barcode (..), OffError (..))

-- | The tools, one constructor each. The constructor and field names become
-- the tool and argument names, in snake case for the constructor.
newtype NutritionTool = NutritionByBarcode { barcode :: Text }

-- Ends the declaration group, so the splice below can look the type up.
$(pure [])

nutritionTools :: OpenFoodFacts.Env -> (ToolListHandler, ToolCallHandler)
nutritionTools env =
  -- The splice refers to the handler by name, which finds the local binding
  -- that already holds the environment.
  $(deriveToolHandlerWithOptions ''NutritionTool (mkName "answer")
      [ ( "NutritionByBarcode"
        , defaultDefinitionOptions
            { optTitle = Just "Nutrition by barcode"
            , optDescription = Just
                "Look a package barcode (UPC-A or EAN-13) up in Open Food Facts\
                \ and return the label: name, brand, package quantity, serving\
                \ size, ingredient statement, and nutrients per 100 g and per\
                \ serving (calories in kcal, everything else in grams). A\
                \ nutrient the database lacks is null, never zero. An unknown\
                \ barcode answers found: false."
            , optFieldDescriptions =
                [("barcode", "The barcode digits, e.g. the upc from walmart_get_product.")]
            }
        )
      ])
  where
    answer :: ClientContext -> NutritionTool -> IO ToolResult
    answer _context (NutritionByBarcode raw) = lookupBarcode env raw

lookupBarcode :: OpenFoodFacts.Env -> Text -> IO ToolResult
lookupBarcode env raw
  | T.null digits = pure (toolError ("barcode must be digits, got: " <> raw))
  | otherwise = do
      result <- OpenFoodFacts.lookupProduct env (Barcode digits)
      pure $ case result of
        Left err -> toolError (renderError err)
        Right Nothing -> jsonResult (Aeson.object [ "found" Aeson..= False, "barcode" Aeson..= digits ])
        Right (Just p) -> jsonResult (Aeson.object [ "found" Aeson..= True, "product" Aeson..= p ])
  where digits = T.filter (`elem` ['0' .. '9']) raw

jsonResult :: Aeson.Value -> ToolResult
jsonResult = toToolResult . TE.decodeUtf8Lenient . LBS.toStrict . Aeson.encode

renderError :: OffError -> Text
renderError (OffNetworkError msg) = "Could not reach Open Food Facts: " <> msg
renderError (OffHttpError code body) = "Open Food Facts returned HTTP " <> T.pack (show code) <> ": " <> body
renderError (OffParseError err) = "Could not parse the Open Food Facts response: " <> T.pack err
