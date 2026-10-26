# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

Personal academic website for Yao Li (Assistant Professor at Portland State). Built with **Hakyll 4.16** (Haskell static site generator), deployed to **GitHub Pages by CI**: on every push to `master`, the `build` job in `.github/workflows/ci.yml` runs `stack exec site build` and the `deploy` job publishes the result via `actions/deploy-pages`. `/docs` is gitignored local build output. There is no JS framework, no CSS framework — vanilla CSS + ~150 lines of inline JS.

## Commands

```bash
stack build                  # recompile (only needed after editing site.hs / src/*.hs)
stack test                   # run the pure module tests, including Publications and Research (no Coq)
stack exec site rebuild      # full rebuild → writes to /docs (local preview; publishing = push to master, CI deploys)
stack exec site watch        # autocompile + local dev server on :8000
stack exec site clean        # nuke _cache and /docs
stack exec site -- build --run-alectryon   # regenerate Alectryon proof-state caches (needs Coq + SerAPI + Alectryon on PATH; see "Alectryon" below)
hlint site.hs src/ test/     # Haskell style check — keep it at "No hints" (prefer <> over mappend)
```

For browser verification (headless Chrome Beta is installed):

```bash
cd docs && python3 -m http.server 8765 &
CHROME='/Applications/Google Chrome Beta.app/Contents/MacOS/Google Chrome Beta'
"$CHROME" --headless --disable-gpu --hide-scrollbars --no-sandbox \
  --window-size=1280,7000 --virtual-time-budget=6000 \
  --screenshot=/tmp/page.png http://localhost:8765/index.html
# then Read /tmp/page.png to inspect
pkill -f 'http.server 8765'
```

`--virtual-time-budget` is essential: without it Chrome screenshots before fonts and the IntersectionObserver fire.

## Architecture

**`src/Publications.hs`** is the Publications module: it owns every bib semantic (parsing via the `bibtex` library, citekey identity, LaTeX decoding via pandoc, author formatting, venue derivation, the published/draft partition, ordering/year grouping, button visibility). Its parsing interface is `parsePublications :: String -> Either String Publications` — bib text in, display-ready papers out, every failure as a `Left`. `test/Spec.hs` tests it through this interface and `groupPapersByYear` (`stack test`), including a check that the real `publications.bib` parses and partitions.

**`src/Research.hs`** is the Research module: `parseResearch :: String -> Publications -> Either String [ResearchTheme]` parses `research/selected.yaml` and joins its selections to published Papers by `citekey`. It preserves YAML theme/work order and adds only an authored `summary` to each selected Paper; bibliographic facts and resource links come unchanged from Publications. Unknown or draft-only keys, duplicate selections within or across themes, and keys matching multiple published Papers return a `Left` and fail the build. Also tested via `test/Spec.hs`.

**`src/Talks.hs`** is the Talks module: it owns every `talks.yaml` semantic (YAML decoding, year grouping, ordering, the single/multi-venue display decision). Its interface is `parseTalks :: String -> Either String [TalkYear]` — YAML text in, display-ready year groups out, every failure as a `Left`. The talk-venue type is `TalkVenue` (bare "Venue" means a Paper's publication venue; see CONTEXT.md). Also tested via `test/Spec.hs`.

**`src/Courses.hs`** is the Courses module: it owns every course-term semantic (parsing `"Spring, 2025"`-style strings — PSU quarters, Winter < Spring < Summer < Fall within a year — validating a course's `terms:` list, the homepage sort key, the joined display string). Its interface is `parseTerms :: [String] -> Either String CourseTerms` — front-matter strings in, display-ready terms out, every failure as a `Left`. Also tested via `test/Spec.hs`.

**`site.hs`** defines the Hakyll build: per-route `match` rules plus thin adapters (`loadPaperYears`/`paperYearContext`/`paperContext`, `loadResearch`/`researchContext`, `loadTalkYears`/`talkContext`, `loadCourseTerms`/`courseContext`/`sortCourses`, `loadPostMeta`/`postContext`/`sortPosts`/`publishedPosts`) from the Publications, Research, Talks, Courses, and Posts modules to Hakyll contexts. `index.html` and `publication.html` share `pubsContext` and the `renderPage` helper.

- `publications.bib` (repo root) is the **single source of truth for all publications**. `pubsContext` exposes `listField "publishedyears"` and `listField "draftyears"`, each year with a `year` field and a nested `papers` list. Both `index.html` and `publication.html` consume these complete lists. There are no per-paper markdown files or detail pages. **Every entry must be exactly one of published (derivable venue) or draft (`draft = {true}`)** — neither, or both, fails the build naming the entry.
- `courses/*` → through `templates/course.html` then `templates/default.html`. **One file = one course**, slug-named (`courses/fp.markdown`, no date prefix), covering every term it was taught via a front-matter `terms:` list. The `$term$` template field is the joined display string, latest term first (`"Spring, 2026 · Spring, 2025"`); a missing or malformed `terms` list fails the build naming the file. Homepage cards use the front-matter `summary` and optional `materials-note`. Detail pages put the description before any decorative figure and include a “Back to Teaching” link to `/index.html#teaching`.
- `posts/*` → through `templates/post.html` then `templates/default.html`. **One file = one blogpost**, slug-named, body in Pandoc Markdown (`.md`) or Org (`.org`) — the reader is chosen by extension; both carry YAML front matter with required `title`, `date: YYYY-MM-DD`, `description` and an optional `draft: true` (site boolean convention: `true` sets it, `false` or absent unsets it, any other value fails the build; YAML booleans and quoted strings both work). A missing/malformed required field fails the build naming the file. `/blog.html` lists published posts newest first (date descending, title breaking ties); drafts still compile to a page but are excluded from `/blog.html`, `/feed.xml`, and the sitemap, and their pages carry a `noindex` robots meta (the presence-based `noindex` field on `postContext`, gated in `default.html`). Post images live in `images/posts/<slug>/` (the copy rule is `images/**`).
- `/sitemap.xml` and `/robots.txt` are `create`d like the feed: the sitemap lists the canonical public pages only — home, blog, publications, course pages, published posts, mirroring the order of the pages that list them — while drafts, the feed, the copied assets, and the deliberately unlinked `mysteries/` apps stay out. robots.txt allows all crawlers and points at the sitemap. Absolute URLs build on `siteRoot` in `site.hs`, which also feeds `feedRoot`.
- `index.html` and `publication.html` are templates themselves; both render their publications section via `$partial("templates/pub-sections.html")$` with the section heading supplied by a `pubsheading:` front-matter field. The homepage additionally gets `listField "courses"` (sorted by most recent term descending via `sortCourses`, title breaking ties), `listField "talkyears"` from the Talks module, and `listField "researchthemes"` (theme `title`/`summary` plus a nested `works` list using `paperContext`). `#research` presents the research overview and selections; the Research Group roster is at `#group`. The homepage never lists posts.
- `images/**`, `pdfs/*`, `css/*` are copied wholesale to `/docs/`.

**Per-paper context** (`paperContext` in `site.hs`) exposes each paper's fields to templates. Every optional/boolean field is implemented with `field` + `noResult`, so `$if(field)$` tests **presence** — a key is in the assoc-list only when it applies; all decisions (venue, meta-year, button visibility) are made in the Publications module, never in templates. `$year$` comes from the bib `year` field; ordering is `(year, month)` descending (`sortPapers`). `Publications.groupPapersByYear :: [Paper] -> [PaperYear]` adds year groups without changing that chronology, including tie order. The displayed `venue` is **auto-derived** (`deriveVenue`): a `venue = {…}` field wins if present, else a journal string is composed from `journal`/`volume`/`number`, else the conference acronym+year is extracted from `booktitle`. The title links to `primaryurl` (`link`, else `preprint`, else plain text). Author names are reordered to "First Last" and DBLP disambiguation digits (`Yao Li 0004`) are stripped. `openaccess = {true}` removes the `preprint` key (hiding the Pre-print button) while `primaryurl` may still fall back to the preprint URL.

`citekey` is the original bibliography key, used for `paper-$citekey$` anchors in complete lists and `selected-$citekey$` anchors in the research overview. `authors` remains plain text; `authorshtml` escapes author names and wraps only the exact normalized name `Yao Li` in `<b>`. `titleattr` escapes the decoded title for quoted HTML attributes, including resource-link `aria-label`s; `title` remains unchanged.

**Publication templates**: `templates/pub-entry.html` renders each paper in both complete listings (`<li>` with title/authors/meta/buttons). `templates/pub-sections.html` renders the heading, year navigation, and published/draft year groups with an `<ol>` per year. `templates/pub-title.html`, `templates/pub-meta.html`, and `templates/pub-resources.html` render the title, metadata, and resource links shared by Pub entries and selected works.

**Navigation** (`loadNavContext` in `site.hs`) shows the Blog link only when the presence-based `hasposts` field finds a non-draft post in source metadata. It reads metadata rather than compiled post pages to avoid a dependency cycle. The query runs before template field evaluation so Hakyll retains its dependencies even when Blog is absent; adding the first published post or changing a draft flag rebuilds navigation. There are currently no posts; `/blog.html` still builds with an empty state. Presence-based `teachingnav`, `publicationsnav`, and `blognav` fields mark the corresponding navigation links with `aria-current="location"` on course, publication, and blog/post pages.

**`src/Prose.hs`** is the Prose module: it owns the rendering semantics of pandoc-compiled prose (currently the course pages). Site policy: bold in prose draws attention without claiming importance, so `**bold**` renders as `<b>`, not `<strong>` (`boldToB`, applied via `pandocCompilerWithTransform` in the `courses/*` rule; styled by the `b, strong, .fw-bold` rule in `css/custom.css`). Don't be surprised that markdown bold doesn't produce `<strong>` in the output. Tested in `test/Spec.hs`.

**`src/Posts.hs`** is the Posts module: it owns every blogpost semantic (front-matter validation — `title`/`date`/`description` required, `draft` flag under the site boolean convention: `true` sets, `false`/absent unsets, garbage fails; strict `YYYY-MM-DD` date parsing; the display date string; listing order; math detection that gates KaTeX loading; Alectryon-block detection that gates the Alectryon stylesheet; `rocq`→`coq` fence normalization for plain highlighting and `coq`/`rocq`→`alectryon` rewriting for Alectryon-enabled posts; pandoc-crossref numbering; the KaTeX/Coq writer options). Its interface is `parsePostMeta :: KeyMap Value -> Either String PostMeta` (taking Hakyll's Metadata directly, so it can distinguish an absent optional field from a present-but-malformed one) plus the pandoc pipeline pieces, every failure as a `Left`. `site.hs` adapts it (`loadPostMeta`/`postContext`/`sortPosts`/`publishedPosts`), failing the build naming the post file. Also tested via `test/Spec.hs`.

**Templates** use Pandoc-style `$field$` interpolation. `$partial("templates/X.html")$` works only when X.html is registered under `match "templates/*"` (it already is). `$for(publishedyears)$ … $for(papers)$ … $endfor$ … $endfor$` iterates year groups and their papers; `draftyears` has the same shape. `$if(field)$` tests presence/truthiness.

## Adding content

**A new paper:** add one entry to `publications.bib`. Easiest path: copy the entry from DBLP (`https://dblp.org/rec/<KEY>.bib`), strip the `DBLP:` key prefix, then add the website-only fields. Standard bib fields used: `author`, `title`, `year`, `month` (for ordering), and `journal`/`volume`/`number` or `booktitle` (the venue is derived from these — add a `venue = {…}` field to override when the derived string is wrong/ugly).

Website-only custom fields (all optional):

```bibtex
@inproceedings{slug,
  author    = {Last, First and First Last},   % either ordering works
  title     = {...},
  booktitle = {... ACRONYM YEAR ...},          % or journal/volume/number
  year      = {2026},
  month     = {5},                             % numeric or "may"; for sort order only
  venue     = {ACRONYM YEAR},                  % optional override of derived venue
  link      = {https://doi.org/...},           % canonical published URL → Paper button + title link
  openaccess= {true},                          % optional; if set, the Pre-print button is hidden
  preprint  = {https://...},                   % optional
  artifact  = {https://doi.org/...},           % optional
  talk      = {https://youtu.be/...},          % optional
  award     = {Distinguished Paper}            % optional; renders as accent chip
}
```

**A draft** (not yet peer-reviewed): same, but add `draft = {true}` and omit the venue (`@unpublished` is conventional). It appears in the Drafts sections. An optional `submitted = {ACM TOPLAS ...}` field renders as "Submitted to …" on the meta line; use it only on drafts. **Promotion**: remove `draft`, add the venue (and drop `submitted`) — do it in one edit; an entry with both `draft` and a venue, or neither, fails the build with its cite key. Booleans (`openaccess`/`draft`) are presence-based — write `{true}`; omit the field to turn it off. There are no abstracts.

**A selected work:** edit `research/selected.yaml`, an ordered list of themes. Each theme has `title`, a non-empty `summary`, and `works`; each work has a non-empty, whitespace-free `citekey` and a non-empty `summary`. Select each published Paper at most once across all themes. Keep publication titles, authors, venues, and resource URLs in `publications.bib`, not in the selection YAML.

**A course taught again (the common case):** append one line to the existing course file's `terms:` list, e.g. `- "Spring, 2026"`, and rebuild. Nothing else changes.

**A new course:** drop `courses/slug.markdown` (no date prefix) with `title`, a homepage `summary`, and a `terms:` list of `"<Winter|Spring|Summer|Fall>, <year>"` strings. Add `show: true` to link the homepage course title to its detail page; omit `show` to leave the title unlinked. An optional `materials-note` explains materials availability on the homepage card. If you supply an `image` filename under `images/`, also supply `image-width`, `image-height`, `caption`, `source` (the credit URL), and `image-credit` (its link text). The figure follows the description and uses empty alt text because it is decorative.

Content policy: Canvas is the source of truth for logistics, and the website only records what was taught and what the course is — so a course page carries the course description (plus a topics list if useful), **no** Instructor/Office/Office Hours/Syllabus/Credit Hours lines, and no TBA placeholders.

**A new blogpost:** drop `posts/slug.md` (Pandoc Markdown) or `posts/slug.org` (Org) with YAML front matter `title`, `date: YYYY-MM-DD`, `description`, and optionally `draft: true`. Markdown is primary: it unlocks the full pipeline — figures (`![caption](/images/posts/slug/img.svg){#fig:label}`), tables with captions, `@fig:`/`@tbl:`/`@eq:` cross-references (auto-numbered by pandoc-crossref), and `$…$`/`$$…$$` math rendered by KaTeX. Org covers prose/math/tables/code but not figure labeling. Code fences highlight via skylighting; `coq` and `rocq` fences both use the vendored `syntax/coq.xml`. Bold renders as `<b>` (site policy). A draft compiles to a page but stays off `/blog.html` and `/feed.xml`; **promotion** is deleting the `draft: true` line (or writing `draft: false`).

**A post with proof goals (Alectryon):** add `alectryon: []` to the front matter (the list may carry Alectryon load-path args like `["-Q", "dir,Lib"]`). Every `coq`/`rocq` fence in that post is then executed by Coq in one shared session and annotated with the proof state after each sentence; the goals appear inline beneath each step, revealed on hover or click. Ordinary posts (no `alectryon` field) keep plain skylighting and need no Coq. The proof states are generated into a committed cache (see "Alectryon" below) so Coq-free builds stay fast; the Atom feed snapshot deliberately keeps the plain Coq-highlighted version, since folded goals degrade without the stylesheet. See `posts/alectryon-demo.md` for a worked example.

## CSS / JS conventions

- **No Bootstrap, no icon font.** A minimal utility-shim layer in `css/custom.css` covers the small set of legacy utility classes still in markup (`.d-flex`, `.row/.col`, `.card`, `.btn`, `.badge`, etc.) — it is not a Bootstrap reimplementation. Add to it only if you need a class that's already used 3+ times.
- **Design tokens** live at the top of `css/custom.css` as CSS custom properties: `--primary` (PSU green), `--accent` (terracotta), `--accent-cool` (slate blue), `--font-display` (Instrument Serif), `--font-cjk-serif` (Chinese-name serif fallbacks), `--font-body` (Inter Tight), `--fs-xs … --fs-display`, `--space-1 … --space-6`, `--shadow-soft`, `--shadow-elevated`. Always use the tokens; never hardcode colors or sizes. The Chinese name uses `.hero-name-cjk` with upright text and `font-synthesis: none`.
- **Icons** are an inline SVG sprite at `images/icons.svg`. Reference: `<svg class="icon"><use href="/images/icons.svg#name"/></svg>`. Each `<symbol>` must declare its `fill` / `stroke` / `stroke-width` as **presentation attributes** — internal `<style>` blocks do not propagate through external `<use>` reliably across browsers.
- **Path-self-closing inside the sprite is critical**: `<path .../>`, never `<path ...></path>`. A stray `</path>` breaks XML parsing of every subsequent symbol.
- **Motion is additive, never gating.** Sections default to visible. Only when JS confirms motion is permitted AND the section is below the fold does it get a `.js-fx` class that hides it; the IntersectionObserver then adds `.is-visible` to reveal. If JS / IO fails, content is still visible. Pattern is in `templates/default.html` inline script + `css/custom.css` `.js-fx` rules.
- **Navigation and theme controls progressively enhance the page.** Without JS, navigation remains visible and CSS follows the system color scheme. JS adds `nav-ready`/`theme-ready` after attaching the respective control listeners; only then does the mobile menu collapse and the controls appear. Escape closes the mobile menu and returns focus to its toggle. JS measures the sticky navigation into `--nav-height` for anchor offsets.
- **Standalone images embed their own colors.** A post figure loaded through `<img>` is its own document: it cannot read the page's CSS custom properties. So SVGs under `images/posts/` carry an internal palette and flip it with `@media (prefers-color-scheme: dark)` — the one sanctioned exception to the design-token rule (they follow the system scheme, not a manual toggle).
- **KaTeX loads only where math is.** The posts pipeline writes pandoc's KaTeX-method spans (`class="math inline|display"`); `postHasMath` turns that into the presence-based `hasmath` field, and `templates/default.html` gates the KaTeX CDN `<link>`/`<script>` (version interpolated from the Posts module's `katexVersion` via `$katexversion$` — one pin) plus the tiny `katex.render` bootstrap on `$if(hasmath)$`. Math-free pages load no KaTeX. Code highlighting is class-only (no inline styles) so one token palette serves both themes; the palette maps skylighting token classes to design tokens.
- **Alectryon loads only where proof goals are.** `postHasAlectryon` detects an `alectryon-io` block in the rendered page and exposes the presence-based `hasalectryon` field; `templates/default.html` gates the `/css/alectryon.css` `<link>` on `$if(hasalectryon)$`. That stylesheet is a token-restyled, inline-layout adaptation of Alectryon's MIT-licensed CSS (goals reveal beneath each sentence on hover/click); it also maps Alectryon's Pygments token classes (`kn`/`kt`/`bp`/…) to the same design tokens as the skylighting palette.
- **Hakyll re-copies `/css/*` and `/images/*` from source on every rebuild.** Deleting a file from `/docs/css/` alone won't stick — also delete the source under `/css/` (and likewise for `/images/`).

## Alectryon (proof-state generation)

Posts opt into Alectryon with an `alectryon:` front-matter field (a YAML list, possibly empty, of Alectryon args). On an enabled post, `site.hs` rewrites every `coq`/`rocq` block to `alectryon` (`normalizeAlectryon`), a present-but-non-list `alectryon:` value fails the build naming the post, numbers cross-references and applies bold, then runs the prover via the `hakyll-alectryon` package (`Alectryon.transformAlectryon`), which shells out to the `alectryon` executable (Coq 8.20.1 + `coq-serapi.8.20.0+0.20.0` + Alectryon 2.0.0). The web page carries the proof-state HTML; the Atom feed snapshot is taken *before* Alectryon runs, so the feed keeps plain Coq-highlighted source (folded goals degrade without the stylesheet).

**Two build modes** (the `hakyll-alectryon` CLI flag, wired through `Alectryon.hakyllWith`):
- `stack exec site build` (default) reads committed proof-state caches — no Coq install needed. An enabled post **must** name its cache directory via `alectryon-cache:` (a missing or empty cache field fails the build naming the post); the cache file `alectryon-cache/<dir>/alectryon.html` must exist or the build fails, telling you to regenerate.
- `stack exec site -- build --run-alectryon` executes Coq and (re)writes the caches — needs Coq + SerAPI + Alectryon + python3 (for Pygments) on PATH. Run this after editing any `coq`/`rocq` block in an enabled post, then commit the regenerated cache.

CI (`build` job in `.github/workflows/ci.yml`) installs the pinned toolchain via `ocaml/setup-ocaml` + pip and builds with `--run-alectryon`, so a pushed change that breaks a proof fails CI. Locally, `stack test` never invokes Coq (it tests the pure module functions only).

## Pitfalls that have bitten

- The `$partial("…")$` directive errors silently if the referenced template isn't registered via `match "templates/*"`.
- `git add -A` will sweep `.claude/settings.local.json` (Claude Code session settings) into commits. `.gitignore` includes `.claude/`; stage explicit paths instead of `-A`.
- When restructuring/redesigning templates, treat the visible text, aria-labels, and content-shape choices (abbreviation vs spelled-out, icon-only vs labeled, ordering) as read-only. Restructure markup, not strings.
- `/docs/` is gitignored build output — never commit it. Deployment happens in CI on every `master` push (Pages source is "GitHub Actions", not the branch). The CI `build` job must check out with `submodules: true`, or the `mysteries/` content silently drops out of the site.
