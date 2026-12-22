--------------------------------------------------------------------------------
{-# LANGUAGE OverloadedStrings #-}
-- | Rendering conventions for the site's Pandoc pages.
module Prose
    ( -- * Interface
      boldToB
    , aiNotesTransform
    ) where

import qualified Data.Text as T
import Text.Pandoc.Definition (Pandoc(..), Block(..), Inline(..), Format(..))
import Text.Pandoc.Shared (makeSections, stringify)
import Text.Pandoc.Walk (walk)

-- | Bold draws attention without claiming extra importance. Render Strong
-- as <b> on the parsed Pandoc AST so nested markup survives.
boldToB :: Pandoc -> Pandoc
boldToB = walk go
  where
    go :: [Inline] -> [Inline]
    go = concatMap expand
    expand (Strong is) = RawInline (Format "html") "<b>"
                       : is ++ [RawInline (Format "html") "</b>"]
    expand i           = [i]

-- | The Markdown outline is the index: ## groups the sources by format,
-- ### links to a source. Let Pandoc group blocks and assign section IDs so
-- jump links and permalinks use the same anchors as the HTML writer.
aiNotesTransform :: Pandoc -> ([(String, String)], Pandoc)
aiNotesTransform (Pandoc meta blocks) =
    (jumps, boldToB $ Pandoc meta (walk note sections))
  where
    sections = makeSections False Nothing blocks
    jumps = [ (T.unpack ident, T.unpack (stringify name))
            | Div (ident, _, _) (Header 2 _ name : _) <- sections ]

    -- Only a leading italic paragraph is attribution. The rest is ordinary
    -- Markdown, including any subheadings, and may be absent altogether.
    note (Div (ident, classes, attrs) (heading@(Header 3 _ title) : rest)) =
        let (credit, body) = case rest of
                Para [Emph xs] : more -> ([Para xs], more)
                _                     -> ([], rest)
            label = "Permalink to " <> stringify title
            link = Link ("", ["notes-permalink"], [("aria-label", label)])
                        [Str "#"] ("#" <> ident, "Permalink")
        in Div (ident, classes ++ ["card"], attrs) $
            [heading, Plain [link]] ++ credit
            ++ [Div ("", ["post-body"], []) body | not (null body)]
    note block = block
