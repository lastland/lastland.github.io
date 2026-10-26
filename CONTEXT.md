# Academic Website

Domain language for Yao Li's personal academic site: a Hakyll build that turns
`publications.bib`, `research/selected.yaml`, `talks.yaml`, `courses/*`, and
`posts/*` into static pages.

## Language

**Paper**:
One entry in `publications.bib`, normalized into a display-ready assoc-list by
the Publications module. Every field a template sees is already decoded and
decided — templates only test presence.
Its `citekey` is the bibliography key, not a title-derived slug. `authorshtml`
escapes author names and wraps only the exact normalized name `Yao Li` in `<b>`;
`titleattr` escapes the title for quoted HTML attributes. Plain `authors` and
`title` remain available.
_Avoid_: post, article, entry

**Published / Draft partition**:
Every Paper is exactly one of **published** (has a derivable Venue) or a
**draft** (`draft = {true}`). A Paper that is neither, or both, fails the
build with its cite key.
_Avoid_: filtering in templates

**Venue**:
The displayed publication venue, derived in the Publications module: explicit
`venue` override → composed journal string → acronym+year extracted from
`booktitle`. Its presence is what makes a Paper published.

**Promotion**:
Moving a draft to published: remove `draft`, ensure a Venue derives (and drop
`submitted`). Mid-promotion states (both or neither) are build errors.

**Pub entry**:
The rendered `<li>` for one Paper — title, authors, meta line, resource
buttons. One template (`templates/pub-entry.html`) renders every Pub entry in
the complete homepage and standalone lists, published or draft. Its
`paper-$citekey$` anchor identifies the Paper. The shared `pub-title.html`,
`pub-meta.html`, and `pub-resources.html` partials also render titles, metadata,
and links for selected works.

**PaperYear**:
A year and its Papers, derived by `Publications.groupPapersByYear`. Grouping
preserves the existing `(year, month)` descending chronology and tie order.
Hakyll exposes `publishedyears` and `draftyears`; each year has a `year` field
and a nested `papers` list.

**Publications module**:
The deep module (`src/Publications.hs`) owning all bib semantics: parsing,
LaTeX decoding, citekey identity, author formatting, Venue derivation, the
partition, ordering/year grouping, and button visibility. Its interfaces —
display-ready Papers and derived PaperYears — are the test surface.

**Research theme / selected work**:
A theme in `research/selected.yaml` has a title, summary, and ordered `works`.
Each work supplies a `citekey` and authored summary for one published Paper;
bibliographic facts and resource links stay in `publications.bib`. The homepage
exposes themes as `researchthemes` and presents them in the `#research` overview.
The Research Group roster is at `#group`.

**Research module**:
The deep module (`src/Research.hs`) owning selection parsing and the join to
published Papers. It preserves theme/work order and rejects unknown or
draft-only keys, duplicate selections within or across themes, and keys that
match multiple published Papers. Its interface is
`parseResearch :: String -> Publications -> Either String [ResearchTheme]`.

**Talk venue**:
A place a talk was given: display text plus an optional link; a talk may have
several. Not a Venue — that word is reserved for a Paper's publication venue.
_Avoid_: bare "venue" when talking about talks

**Talks module**:
The deep module (`src/Talks.hs`) owning all talks.yaml semantics: decoding,
year grouping, ordering, and the single/multi-venue display decision. Its
interface — display-ready TalkYears — is the test surface, mirroring the
Publications module.

**Course**:
One file in `courses/*`, covering all offerings through its `terms` list.
Front-matter `summary` describes the course on the homepage; `materials-note`
is optional. The detail page puts the description before any decorative figure
and links back to Teaching. Canvas remains the source of truth for logistics.

**Blogpost**:
One file in `posts/`, rendered to its own page through `templates/post.html`.
Body is Pandoc Markdown or Org (reader chosen by extension); YAML front matter
carries `title`, `date`, `description`, and the optional `draft` flag (site
boolean convention: `true` sets it, `false` or absent unsets it, any other
value fails the build). Drafts compile to a page with `noindex` but stay off
`/blog.html`, the Atom feed, and the sitemap until promotion (deleting the
`draft` line). The Blog navigation link appears only when source metadata
identifies a published post; `/blog.html` remains available when empty.
The word "post" belongs to blogposts — a Paper is never called a post.
_Avoid_: article, entry

**Posts module**:
The deep module (`src/Posts.hs`) owning every blogpost semantic: front-matter
validation, date parsing/formatting, ordering, math detection (gating KaTeX),
rocq→coq fence normalization, pandoc-crossref numbering, and the KaTeX/Coq
writer options. Its interface — `parsePostMeta` takes Hakyll's Metadata object directly (returning validated PostMeta plus the pandoc pipeline) —
is the test surface.

## Example dialogue

> **Dev:** ESOP 2026 shows no year chip but the TOPLAS paper does — where do I look?
> **Domain expert:** The Publications module. The Venue for a conference embeds
> the year, so the meta-year is suppressed; a journal Venue doesn't, so the year
> renders. Templates never decide this — they just test presence.
> **Dev:** And to promote the Parkour draft once it's accepted?
> **Domain expert:** Edit its bib entry: drop `draft` and `submitted`, add the
> fields a Venue derives from. If you leave it half-promoted, the build fails
> and names the entry.
