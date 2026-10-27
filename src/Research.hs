{-# LANGUAGE OverloadedStrings #-}
-- | Ordered research themes select display-ready Papers by bibliography key.
module Research
    ( ResearchTheme(..)
    , parseResearch
    ) where

import           Data.Aeson (FromJSON(..), withObject)
import           Data.Aeson.Types (Parser)
import           Data.Char (isSpace)
import qualified Data.Set as Set
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import qualified Data.Yaml as Yaml
import           Data.Yaml ((.:))
import           Publications (Paper, Publications(..))

data ResearchTheme = ResearchTheme
    { themeTitle   :: String
    , themeSummary :: String
    , themeWorks   :: [Paper]
    } deriving (Eq, Show)

-- The YAML stores descriptions and keys only. Publication facts and resources
-- come from the already-normalized bibliography.
data ThemeSelection = ThemeSelection String String [WorkSelection]
data WorkSelection = WorkSelection String String

instance FromJSON ThemeSelection where
    parseJSON = withObject "research theme" $ \o ->
        ThemeSelection <$> o .: "title"
                       <*> (o .: "summary" >>= nonEmptySummary)
                       <*> o .: "works"

instance FromJSON WorkSelection where
    parseJSON = withObject "selected work" $ \o -> do
        key <- o .: "citekey"
        if null key || any isSpace key
            then fail "citekey must be a non-empty string without whitespace"
            else WorkSelection key <$> (o .: "summary" >>= nonEmptySummary)

nonEmptySummary :: String -> Parser String
nonEmptySummary s
    | all isSpace s = fail "summary must not be empty"
    | otherwise = pure s

-- | Decode and validate selections, preserving theme and work order. Each
-- selected published Paper gains its authored summary; all other fields come
-- from the bibliography unchanged.
parseResearch :: String -> Publications -> Either String [ResearchTheme]
parseResearch s publications = do
    themes <- either (Left . ("research/selected.yaml parse error: " ++)
                           . Yaml.prettyPrintParseException) Right
                     (Yaml.decodeEither' (TE.encodeUtf8 (T.pack s)))
    checkKeys Set.empty
        [key | ThemeSelection _ _ works <- themes, WorkSelection key _ <- works]
    mapM resolveTheme themes
  where
    checkKeys _ [] = Right ()
    checkKeys seen (key:rest)
        | key `Set.member` seen =
            Left ("research/selected.yaml duplicate selection citekey '" ++ key ++ "'")
        | otherwise = checkKeys (Set.insert key seen) rest
    resolveTheme (ThemeSelection title summary works) =
        ResearchTheme title summary <$> mapM resolveWork works
    resolveWork (WorkSelection key summary) =
        case filter ((== Just key) . lookup "citekey") (published publications) of
            [] -> Left ("research/selected.yaml unknown published citekey '" ++ key ++ "'")
            [paper] -> Right (("summary", summary) : paper)
            _ -> Left ("research/selected.yaml ambiguous publications.bib citekey '" ++ key ++ "'")
