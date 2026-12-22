-- Tests exercise the Publications, Research, Talks, Courses, Posts, and Prose modules
-- through their interfaces: bib/YAML/AST/front matter in, display-ready
-- values out. No Hakyll, no rebuild, no browser.
{-# LANGUAGE OverloadedStrings #-}
module Main (main) where

import           Test.Tasty
import           Test.Tasty.HUnit
import           Data.Either (isRight, isLeft)
import           Data.List (find, isInfixOf, sortOn)
import           Data.Time.Calendar (fromGregorian)
import qualified Data.Aeson as Aeson
import qualified Data.Aeson.Key as AKey
import qualified Data.Aeson.KeyMap as KeyMap
import qualified Data.Vector as V
import qualified Data.Text as T
import qualified Text.BibTeX.Entry as BibEntry
import           Text.Pandoc.Definition
                   (Pandoc(..), Block(..), Inline(..), Format(..)
                   , Caption(..), Citation(..), CitationMode(..), nullAttr, nullMeta)
import           Text.Pandoc.Walk (query)
import           Courses
import           Posts
import           Publications
import           Prose
import           Research
import           Talks

entry :: String -> [(String, String)] -> BibEntry.T
entry key fs = BibEntry.Cons
    { BibEntry.entryType  = "inproceedings"
    , BibEntry.identifier = key
    , BibEntry.fields     = fs
    }

main :: IO ()
main = defaultMain $ testGroup "site"
    [ testGroup "Publications"
        [ venueTests, authorTests, decodeTests, monthTests
        , classifyTests, buttonTests, sortTests, pipelineTests, identityTests
        , authorHtmlTests, titleAttrTests, paperYearTests
        ]
    , testGroup "Research"
        [ researchSelectionTests, researchIntegrityTests, researchValidationTests
        , researchPipelineTests ]
    , testGroup "Talks"
        [ talkGroupingTests, talkDisplayTests, talkPipelineTests ]
    , testGroup "Courses"
        [ courseTermTests, courseOrderTests, courseDisplayTests ]
    , testGroup "Posts"
        [ postDateTests, postMetaTests, postSortTests, postMathTests
        , postAlectryonDetectTests, postAlectryonConfigTests
        , postRocqTests, postAlectryonTests, postCrossRefTests, postSyntaxTests ]
    , testGroup "Prose" [ proseTests, aiNotesTests ]
    ]

venueTests :: TestTree
venueTests = testGroup "venue derivation"
    [ testCase "acronym+year extracted from DBLP booktitle" $
        extractAcronym "Programming Languages and Systems - 35th European Symposium on Programming, ESOP 2026, Held as Part of ETAPS 2026"
          @?= "ESOP 2026"
    , testCase "booktitle without acronym+year falls back whole" $
        extractAcronym "Workshop on Interesting Things" @?= "Workshop on Interesting Things"
    , testCase "journal with volume and number" $
        composeJournal "J. Funct. Program." (Just "34") (Just "2") @?= "J. Funct. Program., 34(2)"
    , testCase "journal with volume only" $
        composeJournal "J. Funct. Program." (Just "34") Nothing @?= "J. Funct. Program., 34"
    , testCase "journal alone" $
        composeJournal "J. Funct. Program." Nothing Nothing @?= "J. Funct. Program."
    , testCase "explicit venue override wins over booktitle" $
        deriveVenue (entry "k" [("venue", "ICFP 2025"), ("booktitle", "Something ESOP 2026")])
          @?= Just "ICFP 2025"
    , testCase "journal composition used when no override" $
        deriveVenue (entry "k" [("journal", "PACMPL"), ("volume", "9"), ("number", "ICFP")])
          @?= Just "PACMPL, 9(ICFP)"
    , testCase "metayear suppressed when venue embeds the year" $
        metaYear (entry "k" [("booktitle", "Blah, ESOP 2026, Blah"), ("year", "2026")])
          @?= Nothing
    , testCase "metayear shown for journal venues" $
        metaYear (entry "k" [("journal", "PACMPL"), ("volume", "9"), ("year", "2025")])
          @?= Just "2025"
    , testCase "metayear shown for drafts (no venue)" $
        metaYear (entry "k" [("draft", "true"), ("year", "2026")]) @?= Just "2026"
    ]

authorTests :: TestTree
authorTests = testGroup "author formatting"
    [ testCase "Last, First flipped" $
        formatAuthors "Li, Yao and Weirich, Stephanie" @?= "Yao Li, Stephanie Weirich"
    , testCase "First Last passes through" $
        formatAuthors "Yao Li and Stephanie Weirich" @?= "Yao Li, Stephanie Weirich"
    , testCase "DBLP disambiguation digits stripped" $
        formatAuthors "Yao Li 0004" @?= "Yao Li"
    ]

decodeTests :: TestTree
decodeTests = testGroup "LaTeX decoding"
    [ testCase "clean string passes through untouched" $
        decodeLaTeX "Don't Sweat Interaction Trees" @?= "Don't Sweat Interaction Trees"
    , testCase "protective braces removed" $
        decodeLaTeX "The {ESOP} Paper" @?= "The ESOP Paper"
    ]

monthTests :: TestTree
monthTests = testGroup "month parsing"
    [ testCase "named month" $ monthNum "may" @?= 5
    , testCase "capitalized"  $ monthNum "May" @?= 5
    , testCase "numeric"      $ monthNum "5"   @?= 5
    , testCase "garbage is 0" $ monthNum "soon" @?= 0
    ]

classifyTests :: TestTree
classifyTests = testGroup "published/draft partition"
    [ testCase "derivable venue means published" $
        classify (entry "k" [("booktitle", "Blah ESOP 2026")]) @?= Right Published
    , testCase "draft flag means draft" $
        classify (entry "k" [("draft", "true")]) @?= Right Draft
    , testCase "neither venue nor draft fails, naming the entry" $
        case classify (entry "lost2026" []) of
            Left msg -> assertBool "message names the entry" ("lost2026" `elem` words' msg)
            Right _  -> assertFailure "expected Left"
    , testCase "both venue and draft fails (half-finished promotion)" $
        assertBool "expected Left" (isLeft (classify (entry "k" [("booktitle", "Blah ESOP 2026"), ("draft", "true")])))
    , testCase "draft = {false} counts as unset" $
        assertBool "expected Left" (isLeft (classify (entry "k" [("draft", "false")])))
    ]
  where words' = words . map (\c -> if c == '\'' then ' ' else c)

buttonTests :: TestTree
buttonTests = testGroup "button visibility"
    [ testCase "openaccess drops the preprint key" $
        lookup "preprint" (toPaper (entry "k" [("openaccess", "true"), ("preprint", "https://x")]))
          @?= Nothing
    , testCase "preprint key kept without openaccess" $
        lookup "preprint" (toPaper (entry "k" [("preprint", "https://x")]))
          @?= Just "https://x"
    , testCase "primaryurl prefers link over preprint" $
        lookup "primaryurl" (toPaper (entry "k" [("link", "https://l"), ("preprint", "https://p")]))
          @?= Just "https://l"
    , testCase "primaryurl falls back to preprint even when openaccess" $
        lookup "primaryurl" (toPaper (entry "k" [("openaccess", "true"), ("preprint", "https://p")]))
          @?= Just "https://p"
    ]

sortTests :: TestTree
sortTests = testGroup "ordering"
    [ testCase "year desc, then month desc" $
        map (lookup "t") (sortPapers
            [ [("t", "a"), ("year", "2020"), ("_month", "3")]
            , [("t", "b"), ("year", "2024")]
            , [("t", "c"), ("year", "2020"), ("_month", "11")]
            ])
          @?= [Just "b", Just "c", Just "a"]
    ]

pipelineTests :: TestTree
pipelineTests = testGroup "parsePublications"
    [ testCase "partitions a small bib into published and drafts" $ do
        let bib = unlines
              [ "@inproceedings{pub1,"
              , "  author = {Doe, Jane},"
              , "  title = {A Title},"
              , "  year = {2026},"
              , "  booktitle = {Proceedings of Stuff, ESOP 2026, Somewhere},"
              , "}"
              , "@unpublished{dr1,"
              , "  author = {Doe, Jane},"
              , "  title = {A Draft},"
              , "  year = {2025},"
              , "  draft = {true},"
              , "}"
              ]
        case parsePublications bib of
            Left err -> assertFailure err
            Right ps -> do
                map (lookup "venue") (published ps) @?= [Just "ESOP 2026"]
                map (lookup "draft") (drafts ps)    @?= [Just "true"]
    , testCase "unclassifiable entry fails with its key" $ do
        let bib = "@misc{orphan2026,\n  title = {No Venue No Draft},\n  year = {2026},\n}\n"
        case parsePublications bib of
            Left msg -> assertBool "names orphan2026" ("orphan2026" `elem` words (map unquote msg))
            Right _  -> assertFailure "expected Left"
    , testCase "the real publications.bib parses, both lists non-empty, years sorted" $ do
        raw <- readFile "publications.bib"
        case parsePublications raw of
            Left err -> assertFailure err
            Right ps -> do
                assertBool "has published papers" (not (null (published ps)))
                assertBool "has drafts"           (not (null (drafts ps)))
                let years = map (maybe (0 :: Int) read . lookup "year") (published ps)
                assertBool "published years non-increasing" (and (zipWith (>=) years (drop 1 years)))
    ]
  where unquote c = if c == '\'' then ' ' else c

-- New publication behaviors are exercised through the parsed, display-ready
-- data, rather than the BibTeX normalization helpers.
bibPaper :: String -> [(String, String)] -> String
bibPaper key fs = unlines $
    ["@misc{" ++ key ++ ","]
    ++ ["  " ++ k ++ " = {" ++ v ++ "}," | (k, v) <- fs]
    ++ ["}"]

identityTests :: TestTree
identityTests = testGroup "stable publication IDs"
    [ testCase "citekey identifies published papers and drafts without using their titles" $
        case parsePublications
            (bibPaper "published-key" [("title", "Shared title"), ("venue", "Journal")]
             ++ bibPaper "draft-key" [("title", "Shared title"), ("draft", "true")]) of
            Left err -> assertFailure err
            Right ps -> do
                map (lookup "citekey") (published ps) @?= [Just "published-key"]
                map (lookup "citekey") (drafts ps) @?= [Just "draft-key"]
    ]

authorHtmlTests :: TestTree
authorHtmlTests = testGroup "author HTML"
    [ testCase "all authors render without emphasis, preserving normalization and order" $
        mapM_ checkName ["Yao Li", "Li, Yao", "Yao Li 0004", "Li 0004, Yao"]
    , testCase "author HTML escapes text while retaining accents and every author" $
        case parsePublications (bibPaper "escaped-authors"
            [ ("venue", "Journal")
            , ("author", "Wolf Honor{\\'{e}} and O'Neil, Zoë and A&B <Team> \"quoted\" and Yao Li")
            ]) of
            Left err -> assertFailure err
            Right ps -> do
                map (lookup "authors") (published ps)
                    @?= [Just "Wolf Honoré, Zoë O'Neil, A&B <Team> \"quoted\", Yao Li"]
                map (lookup "authorshtml") (published ps)
                    @?= [Just "Wolf Honoré, Zoë O&#39;Neil, A&amp;B &lt;Team&gt; &quot;quoted&quot;, Yao Li"]
    ]
  where
    checkName name = case parsePublications (bibPaper "authors"
        [ ("venue", "Journal")
        , ("author", "Yishuai Li and " ++ name ++ " and Li{-}yao Xia and Yao Liang and Yao Li Jr.")
        ]) of
        Left err -> assertFailure err
        Right ps -> do
            map (lookup "authors") (published ps)
                @?= [Just "Yishuai Li, Yao Li, Li-yao Xia, Yao Liang, Yao Li Jr."]
            map (lookup "authorshtml") (published ps)
                @?= [Just "Yishuai Li, Yao Li, Li-yao Xia, Yao Liang, Yao Li Jr."]

titleAttrTests :: TestTree
titleAttrTests = testGroup "title attributes"
    [ testCase "titleattr escapes quoted titles, including the real thesis, without changing title" $ do
        raw <- readFile "publications.bib"
        case parsePublications (raw ++ bibPaper "html-title"
            [ ("venue", "Journal")
            , ("title", "Tlön's \"quoted\" title & <tag>")
            ]) of
            Left err -> assertFailure err
            Right ps -> do
                let value key field = find ((== Just key) . lookup "citekey") (published ps)
                                      >>= lookup field
                value "thesis" "title"
                    @?= Just "Mechanized Reasoning about \"how\" Using Functional Programs and Embeddings"
                value "thesis" "titleattr"
                    @?= Just "Mechanized Reasoning about &quot;how&quot; Using Functional Programs and Embeddings"
                value "html-title" "title" @?= Just "Tlön's \"quoted\" title & <tag>"
                value "html-title" "titleattr"
                    @?= Just "Tlön&#39;s &quot;quoted&quot; title &amp; &lt;tag&gt;"
    ]

paperYearTests :: TestTree
paperYearTests = testGroup "year grouping"
    [ testCase "years and months descend, with stable ties and missing months last" $
        case parsePublications (concat
            [ paper "old-early" "2020" [("month", "3")]
            , paper "new" "2026" [("month", "1")]
            , paper "old-late" "2020" [("month", "11")]
            , paper "old-no-month" "2020" []
            , paper "old-tie" "2020" [("month", "11")]
            ]) of
            Left err -> assertFailure err
            Right ps -> do
                let input = reverse (published ps)
                map (fmap (map (lookup "citekey"))) (groupPapersByYear input)
                    @?= [ ("2026", [Just "new"])
                        , ("2020", [Just "old-tie", Just "old-late", Just "old-early", Just "old-no-month"])
                        ]
                groupPapersByYear [] @?= []
    ]
  where
    paper key year fs = bibPaper key ([("venue", "Journal"), ("year", year)] ++ fs)

--------------------------------------------------------------------------------
-- Research

researchPaper :: String -> Paper
researchPaper key =
    [ ("citekey", key), ("title", "Title from bibliography")
    , ("authors", "All Authors"), ("authorshtml", "All Authors")
    , ("titleattr", "Title from bibliography"), ("year", "2026")
    , ("venue", "Journal"), ("primaryurl", "https://example.org/" ++ key)
    ]

researchPublications :: Publications
researchPublications = Publications
    (map researchPaper ["newer", "middle", "older"])
    [researchPaper "draft-only"]

selectionYaml :: String -> String -> String
selectionYaml key summary = unlines
    [ "- title: Theme"
    , "  summary: Theme description."
    , "  works:"
    , "    - citekey: " ++ key
    , "      summary: " ++ summary
    ]

researchSelectionTests :: TestTree
researchSelectionTests = testGroup "selection by stable ID"
    [ testCase "theme and work order follow YAML, adding only summaries to bibliography Papers" $ do
        let yaml = unlines
              [ "- title: Z theme"
              , "  summary: First theme description."
              , "  works:"
              , "    - citekey: older"
              , "      summary: Older work summary."
              , "    - citekey: newer"
              , "      summary: Newer work summary."
              , "- title: A theme"
              , "  summary: Second theme description."
              , "  works:"
              , "    - citekey: middle"
              , "      summary: Middle work summary."
              ]
        parseResearch yaml researchPublications @?= Right
            [ ResearchTheme "Z theme" "First theme description."
                [ ("summary", "Older work summary.") : researchPaper "older"
                , ("summary", "Newer work summary.") : researchPaper "newer"
                ]
            , ResearchTheme "A theme" "Second theme description."
                [("summary", "Middle work summary.") : researchPaper "middle"]
            ]
    ]

researchIntegrityTests :: TestTree
researchIntegrityTests = testGroup "selection integrity"
    [ testCase "unknown and draft-only cite keys fail naming the key and selection file" $
        mapM_ checkUnknown ["missing-work", "draft-only"]
    , testCase "duplicate selections fail within and across themes, naming the key" $ do
        let first = selectionYaml "newer" "Work summary."
            withinTheme = first ++ unlines
                [ "    - citekey: newer", "      summary: Repeated work." ]
            acrossThemes = first ++ selectionYaml "newer" "Repeated work."
        mapM_ checkDuplicate [withinTheme, acrossThemes]
    , testCase "an ambiguous bibliography cite key fails instead of choosing one Paper" $
        case parsePublications
            (bibPaper "ambiguous-key" [("title", "First paper"), ("venue", "Journal")]
             ++ bibPaper "ambiguous-key" [("title", "Second paper"), ("venue", "Journal")]) of
            Left err -> assertFailure err
            Right ps -> case parseResearch (selectionYaml "ambiguous-key" "Work summary.") ps of
                Left msg -> do
                    assertBool "names the ambiguous key" ("ambiguous-key" `isInfixOf` msg)
                    assertBool "identifies the bibliography" ("publications.bib" `isInfixOf` msg)
                    assertBool "identifies ambiguity" ("ambiguous publications.bib" `isInfixOf` msg)
                Right _ -> assertFailure "expected Left"
    ]
  where
    checkUnknown key =
        case parseResearch (selectionYaml key "Work summary.") researchPublications of
            Left msg -> do
                assertBool "names the key" (key `isInfixOf` msg)
                assertBool "names the selection file" ("research/selected.yaml" `isInfixOf` msg)
            Right _ -> assertFailure "expected Left"
    checkDuplicate yaml = case parseResearch yaml researchPublications of
        Left msg -> do
            assertBool "names the duplicate key" ("newer" `isInfixOf` msg)
            assertBool "identifies a duplicate selection" ("duplicate" `isInfixOf` msg)
        Right _ -> assertFailure "expected Left"

researchValidationTests :: TestTree
researchValidationTests = testGroup "YAML validation"
    [ testCase "citekey must be a non-empty string without whitespace" $
        mapM_ checkKey ["\"\"", "\"   \"", "\"new er\"", "[]", "{}", "null", "42", "true"]
    , testCase "theme and work summaries must be non-empty strings" $ do
        let invalid = ["\"\"", "\"   \"", "[]", "{}", "null", "42", "true"]
            themeYaml summary = unlines
                [ "- title: Theme", "  summary: " ++ summary
                , "  works: [{citekey: newer, summary: Work summary.}]"
                ]
        mapM_ (\value -> mapM_ checkSummary
            [selectionYaml "newer" value, themeYaml value]) invalid
        mapM_ checkSummary
            [ "- title: Theme\n  summary: Theme description.\n  works: [{citekey: newer}]\n"
            , "- title: Theme\n  works: [{citekey: newer, summary: Work summary.}]\n"
            ]
    ]
  where
    checkKey value =
        case parseResearch (selectionYaml value "Work summary.") researchPublications of
            Left msg -> do
                assertBool "identifies a parse error" ("parse error" `isInfixOf` msg)
                assertBool "names citekey" ("citekey" `isInfixOf` msg)
            Right _ -> assertFailure ("accepted invalid citekey: " ++ value)
    checkSummary yaml = case parseResearch yaml researchPublications of
        Left msg -> assertBool "names summary" ("summary" `isInfixOf` msg)
        Right _ -> assertFailure "accepted an invalid or empty summary"

researchPipelineTests :: TestTree
researchPipelineTests = testGroup "parseResearch on the real selected.yaml"
    [ testCase "the approved themes resolve five published Papers without duplicating bibliography facts" $ do
        bib <- readFile "publications.bib"
        yaml <- readFile "research/selected.yaml"
        case parsePublications bib of
            Left err -> assertFailure err
            Right ps -> case parseResearch yaml ps of
                Left err -> assertFailure err
                Right themes -> do
                    map themeTitle themes @?=
                        [ "Building and verifying reliable software systems"
                        , "Mechanized cost analysis of lazy programs"
                        , "AI-assisted verification and reliable generated code"
                        ]
                    map (map (lookup "citekey") . themeWorks) themes @?=
                        [ [Just "freer-arrow", Just "lvl-itrees"]
                        , [Just "demand", Just "memorist"]
                        , [Just "llm-fm"]
                        ]
                    mapM_ (checkSource ps) (concatMap themeWorks themes)
    ]
  where
    checkSource ps paper =
        case find ((== lookup "citekey" paper) . lookup "citekey") (published ps) of
            Nothing -> assertFailure "selected Paper has no published source"
            Just source -> filter ((/= "summary") . fst) paper @?= source

--------------------------------------------------------------------------------
-- Talks

talkYaml :: [String] -> String
talkYaml = unlines

talkGroupingTests :: TestTree
talkGroupingTests = testGroup "year grouping"
    [ testCase "years descending, file order preserved within a year" $ do
        let yaml = talkYaml
              [ "- title: Old A"
              , "  year: 2022"
              , "  venues: [{text: \"X\"}]"
              , "- title: New"
              , "  year: 2026"
              , "  venues: [{text: \"Y\"}]"   -- quoted: bare Y is YAML for true
              , "- title: Old B"
              , "  year: 2022"
              , "  venues: [{text: \"Z\"}]"
              ]
        case parseTalks yaml of
            Left err -> assertFailure err
            Right ys -> map (fmap (map talkTitle)) ys
                @?= [(2026, ["New"]), (2022, ["Old A", "Old B"])]
    , testCase "malformed YAML fails naming talks.yaml" $
        case parseTalks "- title: Broken\n  venues: notalist\n" of
            Left msg -> assertBool "message names talks.yaml" ("talks.yaml" `isInfixOf` msg)
            Right _  -> assertFailure "expected Left"
    ]

talkDisplayTests :: TestTree
talkDisplayTests = testGroup "display decisions"
    [ testCase "two venues render as a list" $
        multiVenue (Talk "t" 2026 Nothing [TalkVenue "a" Nothing, TalkVenue "b" Nothing])
          @?= True
    , testCase "a single venue renders inline" $
        multiVenue (Talk "t" 2026 Nothing [TalkVenue "a" Nothing]) @?= False
    , testCase "venue url and talk note are optional" $ do
        let yaml = talkYaml
              [ "- title: T"
              , "  note: Discussion"
              , "  year: 2026"
              , "  venues:"
              , "    - text: Linked"
              , "      url: https://x"
              , "    - text: Plain"
              ]
        case parseTalks yaml of
            Left err -> assertFailure err
            Right ys -> do
                let [(_, [t])] = ys
                talkNote t @?= Just "Discussion"
                map venueUrl (talkVenues t) @?= [Just "https://x", Nothing]
    ]

--------------------------------------------------------------------------------
-- Courses

courseTermTests :: TestTree
courseTermTests = testGroup "term parsing"
    [ testCase "all four seasons parse" $
        traverse parseTerm ["Winter, 2023", "Spring, 2024", "Summer, 2025", "Fall, 2026"]
          @?= Right [ Term 2023 Winter, Term 2024 Spring
                    , Term 2025 Summer, Term 2026 Fall ]
    , testCase "bad season fails naming the string" $
        case parseTerm "Sprang, 2025" of
            Left msg -> assertBool "message names the term" ("Sprang, 2025" `isInfixOf` msg)
            Right _  -> assertFailure "expected Left"
    , testCase "bad year fails" $
        assertBool "expected Left" (isLeft (parseTerm "Spring, soon"))
    , testCase "missing comma fails" $
        assertBool "expected Left" (isLeft (parseTerm "Spring 2025"))
    ]

courseOrderTests :: TestTree
courseOrderTests = testGroup "term ordering"
    [ testCase "later year wins" $
        assertBool "2026 Winter after 2025 Fall" (Term 2026 Winter > Term 2025 Fall)
    , testCase "within a year: Winter < Spring < Summer < Fall" $
        assertBool "season order"
            (  Term 2025 Winter < Term 2025 Spring
            && Term 2025 Spring < Term 2025 Summer
            && Term 2025 Summer < Term 2025 Fall )
    , testCase "latestTerm is the maximum regardless of authored order" $
        case parseTerms ["Fall, 2024", "Winter, 2023", "Fall, 2025", "Winter, 2024"] of
            Left err -> assertFailure err
            Right ts -> latestTerm ts @?= Term 2025 Fall
    ]

courseDisplayTests :: TestTree
courseDisplayTests = testGroup "terms display and validation"
    [ testCase "a single term displays as authored" $
        fmap displayTerms (parseTerms ["Spring, 2024"]) @?= Right "Spring, 2024"
    , testCase "multiple terms joined with a middle dot, latest first" $
        fmap displayTerms (parseTerms ["Winter, 2023", "Fall, 2025"])
          @?= Right "Fall, 2025 · Winter, 2023"
    , testCase "display sorts by the parsed term, not merely reversing input" $
        fmap displayTerms (parseTerms ["Fall, 2024", "Winter, 2023", "Fall, 2025"])
          @?= Right "Fall, 2025 · Fall, 2024 · Winter, 2023"
    , testCase "empty terms list fails" $
        assertBool "expected Left" (isLeft (parseTerms []))
    , testCase "one bad term fails the whole list naming it" $
        case parseTerms ["Spring, 2025", "Sprong, 2026"] of
            Left msg -> assertBool "message names the bad term" ("Sprong, 2026" `isInfixOf` msg)
            Right _  -> assertFailure "expected Left"
    ]

--------------------------------------------------------------------------------
-- Prose

proseTests :: TestTree
proseTests = testGroup "bold renders as <b>"
    [ testCase "Strong becomes raw <b>…</b>" $
        boldToB (Pandoc nullMeta [Para [Strong [Str "Instructor:"], Space, Str "Yao"]])
          @?= Pandoc nullMeta
                [ Para [ RawInline (Format "html") "<b>"
                       , Str "Instructor:"
                       , RawInline (Format "html") "</b>"
                       , Space, Str "Yao" ] ]
    , testCase "markup nested inside the bold span survives" $
        boldToB (Pandoc nullMeta [Para [Strong [Emph [Str "hi"]]]])
          @?= Pandoc nullMeta
                [ Para [ RawInline (Format "html") "<b>"
                       , Emph [Str "hi"]
                       , RawInline (Format "html") "</b>" ] ]
    ]

aiNotesTests :: TestTree
aiNotesTests = testGroup "AI Notes"
    [ testCase "jump links follow the authored group order and IDs" $
        jumps @?= [("watch", "Talks"), ("read", "Posts")]
    , testCase "title and credit links survive alongside the entry permalinks" $
        query links notes @?= ["https://example.org/video", "#talk",
                               "https://example.org/series", "#essay", "#next"]
    , testCase "only annotated entries have prose, ending at the next entry" $
        query commentary notes @?= [[first, second], [third]]
    ]
  where
    first  = Para [Str "One"]
    second = Para [Str "Two"]
    third  = Para [Str "Three"]
    (jumps, notes) = aiNotesTransform $ Pandoc nullMeta
        [ Header 2 ("watch", [], []) [Str "Talks"]
        , Header 3 ("talk", [], []) [Link nullAttr [Str "Video"] ("https://example.org/video", "")]
        , Para [Emph [Str "Speaker", Space, Link nullAttr [Str "Series"] ("https://example.org/series", "")]]
        , Header 2 ("read", [], []) [Str "Posts"]
        , Header 3 ("essay", [], []) [Str "Essay"]
        , Para [Emph [Str "Author"]], first, second
        , Header 3 ("next", [], []) [Str "Next"]
        , third ]
    links (Link _ _ (url, _)) = [url]
    links _ = []
    commentary (Div (_, classes, _) body) | "post-body" `elem` classes = [body]
    commentary _ = []

talkPipelineTests :: TestTree
talkPipelineTests = testGroup "parseTalks on the real talks.yaml"
    [ testCase "parses, non-empty, years strictly descending" $ do
        raw <- readFile "talks.yaml"
        case parseTalks raw of
            Left err -> assertFailure err
            Right ys -> do
                assertBool "has talks" (not (null ys))
                let years = map fst ys
                assertBool "years strictly descending" (and (zipWith (>) years (drop 1 years)))
    ]

--------------------------------------------------------------------------------
-- Posts

-- Front matter as an assoc list, queried the way site.hs queries Hakyll
-- metadata.
postMeta :: [(String, String)] -> Either String PostMeta
postMeta = parsePostMeta . stringMeta

-- | Build metadata from string fields.
stringMeta :: [(String, String)] -> KeyMap.KeyMap Aeson.Value
stringMeta fs = KeyMap.fromList [(AKey.fromString k, Aeson.String (T.pack v)) | (k, v) <- fs]

-- | Add fields (any value type) to a metadata object.
withFields :: [(String, Aeson.Value)] -> KeyMap.KeyMap Aeson.Value -> KeyMap.KeyMap Aeson.Value
withFields extra meta = foldr (\(k, v) m -> KeyMap.insert (AKey.fromString k) v m) meta extra

validMeta :: [(String, String)]
validMeta = [("title", "T"), ("date", "2026-08-12"), ("description", "D")]

postDateTests :: TestTree
postDateTests = testGroup "date parsing and formatting"
    [ testCase "ISO date parses" $
        parsePostDate "2026-08-12" @?= Right (fromGregorian 2026 8 12)
    , testCase "single-digit month rejected" $
        assertBool "expected Left" (isLeft (parsePostDate "2026-8-12"))
    , testCase "invalid calendar day rejected" $
        assertBool "expected Left" (isLeft (parsePostDate "2026-02-30"))
    , testCase "non-ISO rejected naming the string" $
        case parsePostDate "Aug 12 2026" of
            Left msg -> assertBool "message names the date" ("Aug 12 2026" `isInfixOf` msg)
            Right _  -> assertFailure "expected Left"
    , testCase "formats as Month Day, Year" $
        formatPostDate (fromGregorian 2026 8 12) @?= "August 12, 2026"
    , testCase "day of month not zero-padded" $
        formatPostDate (fromGregorian 2026 8 1) @?= "August 1, 2026"
    ]

postMetaTests :: TestTree
postMetaTests = testGroup "front-matter validation"
    [ testCase "title, date, description parse" $
        case postMeta validMeta of
            Left err -> assertFailure err
            Right pm -> do
                postTitle pm       @?= "T"
                postDate pm        @?= fromGregorian 2026 8 12
                postDescription pm @?= "D"
                postDraft pm       @?= False
    , testCase "missing title fails naming the field" $
        case postMeta [("date", "2026-08-12"), ("description", "D")] of
            Left msg -> assertBool "message names title" ("title" `isInfixOf` msg)
            Right _  -> assertFailure "expected Left"
    , testCase "missing date fails naming the field" $
        case postMeta [("title", "T"), ("description", "D")] of
            Left msg -> assertBool "message names date" ("date" `isInfixOf` msg)
            Right _  -> assertFailure "expected Left"
    , testCase "missing description fails naming the field" $
        case postMeta [("title", "T"), ("date", "2026-08-12")] of
            Left msg -> assertBool "message names description" ("description" `isInfixOf` msg)
            Right _  -> assertFailure "expected Left"
    , testCase "empty required field fails" $
        assertBool "expected Left"
            (isLeft (postMeta [("title", "T"), ("date", "2026-08-12"), ("description", "")]))
    , testCase "malformed date fails" $
        assertBool "expected Left"
            (isLeft (postMeta [("title", "T"), ("date", "soon"), ("description", "D")]))
    , testCase "draft: true marks a draft" $
        fmap postDraft (postMeta (validMeta ++ [("draft", "true")])) @?= Right True
    , testCase "draft: false counts as unset" $
        fmap postDraft (postMeta (validMeta ++ [("draft", "false")])) @?= Right False
    , testCase "draft: true as a YAML boolean marks a draft" $
        fmap postDraft (parsePostMeta
            (withFields [("draft", Aeson.Bool True)] (stringMeta validMeta)))
            @?= Right True
    , testCase "draft: false as a YAML boolean counts as unset" $
        fmap postDraft (parsePostMeta
            (withFields [("draft", Aeson.Bool False)] (stringMeta validMeta)))
            @?= Right False
    , testCase "draft as a non-scalar value fails" $
        assertBool "expected Left"
            (isLeft (parsePostMeta
                (withFields [("draft", Aeson.Array V.empty)] (stringMeta validMeta))))
    , testCase "unrecognized draft value fails naming it" $
        case postMeta (validMeta ++ [("draft", "banana")]) of
            Left msg -> assertBool "message names the value" ("banana" `isInfixOf` msg)
            Right _  -> assertFailure "expected Left"
    ]

postSortTests :: TestTree
postSortTests = testGroup "ordering"
    [ testCase "date descending, title ascending breaks ties" $ do
        let Right old  = postMeta [("title", "B"), ("date", "2025-01-01"), ("description", "D")]
            Right new  = postMeta [("title", "A"), ("date", "2026-01-01"), ("description", "D")]
            Right tie1 = postMeta [("title", "A"), ("date", "2025-01-01"), ("description", "D")]
            Right tie2 = postMeta [("title", "C"), ("date", "2025-01-01"), ("description", "D")]
        map postTitle (sortOn postSortKey [old, new, tie2, tie1])
            @?= ["A", "A", "B", "C"]
    ]

postMathTests :: TestTree
postMathTests = testGroup "math detection in rendered HTML"
    [ testCase "inline math span" $
        postHasMath "<p><span class=\"math inline\">x^2</span></p>" @?= True
    , testCase "display math span" $
        postHasMath "<span class=\"math display\">x</span>" @?= True
    , testCase "no math" $
        postHasMath "<p>nothing to see</p>" @?= False
    ]

postAlectryonDetectTests :: TestTree
postAlectryonDetectTests = testGroup "alectryon detection in rendered HTML"
    [ testCase "alectryon-io block present" $
        postHasAlectryon "<pre class=\"alectryon-io highlight\">code</pre>" @?= True
    , testCase "no alectryon" $
        postHasAlectryon "<pre class=\"sourceCode coq\">code</pre>" @?= False
    ]

postAlectryonConfigTests :: TestTree
postAlectryonConfigTests = testGroup "alectryon front-matter validation"
    [ testCase "absent alectryon field yields Nothing" $
        case postMeta validMeta of
            Left err -> assertFailure err
            Right pm -> postAlectryon pm @?= Nothing
    , testCase "non-empty args list + cache validated" $
        case parsePostMeta (withFields
            [ ("alectryon", Aeson.Array (V.fromList
                [Aeson.String (T.pack "-Q"), Aeson.String (T.pack "dir,Lib")]))
            , ("alectryon-cache", Aeson.String (T.pack "cache/demo"))
            ] (stringMeta validMeta)) of
            Left err -> assertFailure err
            Right pm -> case postAlectryon pm of
                Nothing -> assertFailure "expected Alectryon config"
                Just cfg -> do
                    alectryonArgs cfg  @?= ["-Q", "dir,Lib"]
                    alectryonCache cfg @?= "cache/demo"
    , testCase "empty args list + cache validated" $
        case parsePostMeta (withFields
            [ ("alectryon", Aeson.Array V.empty)
            , ("alectryon-cache", Aeson.String (T.pack "cache/demo"))
            ] (stringMeta validMeta)) of
            Left err -> assertFailure err
            Right pm -> case postAlectryon pm of
                Nothing -> assertFailure "expected Alectryon config"
                Just cfg -> alectryonArgs cfg @?= []
    , testCase "malformed scalar alectryon fails naming the field" $
        case parsePostMeta (withFields
            [ ("alectryon", Aeson.Bool True) ] (stringMeta validMeta)) of
            Left msg -> assertBool "message names alectryon" ("alectryon" `isInfixOf` msg)
            Right _  -> assertFailure "expected Left"
    , testCase "missing cache fails naming the field" $
        case parsePostMeta (withFields
            [ ("alectryon", Aeson.Array V.empty) ] (stringMeta validMeta)) of
            Left msg -> assertBool "message names alectryon-cache" ("alectryon-cache" `isInfixOf` msg)
            Right _  -> assertFailure "expected Left"
    , testCase "non-string array elements fail mentioning strings" $
        case parsePostMeta (withFields
            [ ("alectryon", Aeson.Array (V.fromList [Aeson.Number 1]))
            , ("alectryon-cache", Aeson.String (T.pack "cache/demo"))
            ] (stringMeta validMeta)) of
            Left msg -> assertBool "message mentions strings" ("strings" `isInfixOf` msg)
            Right _  -> assertFailure "expected Left"
    ]

postRocqTests :: TestTree
postRocqTests = testGroup "rocq fence normalization"
    [ testCase "rocq block becomes coq" $
        normalizeRocq (Pandoc nullMeta [CodeBlock ("", ["rocq"], []) "Theorem t."])
          @?= Pandoc nullMeta [CodeBlock ("", ["coq"], []) "Theorem t."]
    , testCase "other languages untouched" $
        normalizeRocq (Pandoc nullMeta [CodeBlock ("", ["haskell"], []) "main"])
          @?= Pandoc nullMeta [CodeBlock ("", ["haskell"], []) "main"]
    ]

postAlectryonTests :: TestTree
postAlectryonTests = testGroup "alectryon fence normalization"
    [ testCase "coq block becomes alectryon" $
        normalizeAlectryon (Pandoc nullMeta [CodeBlock ("", ["coq"], []) "Theorem t."])
          @?= Pandoc nullMeta [CodeBlock ("", ["alectryon"], []) "Theorem t."]
    , testCase "rocq block becomes alectryon" $
        normalizeAlectryon (Pandoc nullMeta [CodeBlock ("", ["rocq"], []) "Theorem t."])
          @?= Pandoc nullMeta [CodeBlock ("", ["alectryon"], []) "Theorem t."]
    , testCase "other languages untouched" $
        normalizeAlectryon (Pandoc nullMeta [CodeBlock ("", ["haskell"], []) "main"])
          @?= Pandoc nullMeta [CodeBlock ("", ["haskell"], []) "main"]
    , testCase "identifier, key-values, extra classes preserved" $
        normalizeAlectryon (Pandoc nullMeta [CodeBlock ("cb1", ["coq","numberLines"], [("foo","bar")]) "x."])
          @?= Pandoc nullMeta [CodeBlock ("cb1", ["alectryon","numberLines"], [("foo","bar")]) "x."]
    ]

postCrossRefTests :: TestTree
postCrossRefTests = testGroup "numbered cross-references"
    [ testCase "figure numbered and @fig: reference resolved" $ do
        -- pandoc 3 reads a standalone image paragraph as a Figure block;
        -- pandoc-crossref numbers Figure blocks, not bare image paragraphs.
        let doc = Pandoc nullMeta
                [ Figure ("fig:hello", [], [])
                    (Caption Nothing [Plain [Str "A caption"]])
                    [Plain [Image ("", [], []) [Str "A caption"] ("images/hello.png", "")]]
                , Para [Cite [Citation "fig:hello" [] [] NormalCitation 0 0] [Str "@fig:hello"]]
                ]
            out = stringify (applyCrossRef doc)
        assertBool ("expected \"Figure 1\" in: " ++ out) ("Figure 1" `isInfixOf` out)
    ]

postSyntaxTests :: TestTree
postSyntaxTests = testGroup "vendored Coq syntax definition"
    [ testCase "syntax/coq.xml parses" $ do
        raw <- readFile "syntax/coq.xml"
        assertBool "expected Right" (isRight (parseCoqSyntax (T.pack raw)))
    ]
