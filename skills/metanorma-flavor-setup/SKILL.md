---
name: metanorma-flavor-setup
description: Set up a new Metanorma flavour end to end — gather the client inputs (branding guides, fonts, document types, sample documents in multiple input and output formats, pubid requirements, relaton data location), choose the repo set (metanorma-{id}, mn-samples-{id}, mn-templates-{id}, private-assets-{id}), develop the pubid, relaton-metadata and metanorma document models, and roadmap the build. Use when a new client or organization flavour is created, scoped, or onboarded, or when flavour work stalls on missing inputs or undecided gates.
---

# Setting up a Metanorma flavour

A flavour is a multi-repo component stack grounded in the client's real
materials. The workflow is: inputs → gates → repos → models → phases.
`references/flavor-setup.md` carries the verified component inventory
and the roadmap template; this file carries the decisions that make or
break the setup.

## The workflow

1. **Inputs.** Collect the client inputs in the table below. Missing
   inputs stall specific phases — record which gate each input
   unblocks, and start the public-site research (step 2) with whatever
   is already published.

| Input | Unblocks | Lands in |
|---|---|---|
| Branding guide (colours, typography, logo rules, accessibility) | rendering phase | private-assets repo |
| Fonts (families, licence, source files) | rendering phase; fontist formulas | private-assets repo (release zips + sha256) |
| Document types (the client's document classes and their structures) | document model; mn-templates doctypes | flavour gem |
| Sample documents — input formats (DOCX, PDF, legacy) AND output formats (published editions to validate against) | migration phase; golden validation | mn-samples repo |
| pubid requirements (identifier series, prefixes, edition conventions) | pubid decision (D5) | pubid monogem (if any) |
| relaton data location (client catalogue site, existing datasets) | relaton decision (D6) | relaton dataset (private), relaton monogem (if any) |
| Reading conventions per language — numbering/label scheme, punctuation (quote/terminator forms), citation forms | DocumentStyle profile, rhoella punctuation profile, relaton citation pack | standoc-models `document-style/`, rhoella `profiles/punctuation/`, relaton `i18n/` |

2. **Ground pubid/relaton in client reality.** Before D5/D6 are
   answerable: enumerate the client's identifier series from their
   public catalogue/correction-service pages, and scrape the
   publication catalogue into a relaton dataset. Guardrails: public
   data only, robots.txt/ToS, rate limits, records cite source URL +
   fetch date, dataset stays in the designated private repo.

3. **Owner gates.** STOP until answered: base flavour chain
   (metanorma-iso vs metanorma-generic), `required_ruby_version` and
   every dependency constraint, output formats, languages, repo
   visibility (client work private), version numbers/releases. Never
   decide these yourself.

4. **Repos.**

| Repo | Purpose | Visibility |
|---|---|---|
| `metanorma-{id}` | the flavour gem (processor, converter, models, rendering) | private for clients |
| `mn-samples-{id}` | sample documents: source pair + converted encodes + rendered outputs | private when client material |
| `mn-templates-{id}` | authoring templates for `metanorma new -t {id} -d <doctype>` | per fleet convention |
| `private-assets-{id}` (or `{client}-brand-assets`) | ALL source/provided files: brand guides, fonts, logos, source documents | always private |

   All under the `metanorma` org — never personal accounts.

5. **Models.** Four model layers, current architecture (2026-12):

- **DocumentStyle** — how the document *reads*: numbering, labels, xrefs,
  placement of clauses/figures/tables/notes/lists. Pure data in the
  **standoc-models** profiles (`document-style/*.yml` against the
  `document_style/*.lml` schema), evaluated by the **kaleidl** engine.
  This is where a flavour's numbering scheme lives (e.g. the Handbuch's
  lettered parts `A`, `A 1`, `A 1.1` = a named `clause_prefixed`-style
  alternative with `ancestor_join` and part-scoped restart). Laws: it is
  data evaluated by generic renderers — never flavour code, never XSL;
  punctuation bytes live in **rhoella**, never DocumentStyle; the decimal
  sign lives in DocumentStyle's `numbers:` slot, never rhoella.
- **rhoella** — locale punctuation grammar per written-language code
  (quote kinds, terminator placement, nesting, spacing;
  `profiles/punctuation/{jpn-Jpan,zho-Hans,eng-Latn,…}.yml`), consumed as
  l10n config, never render logic.
- **CitationStyle** — how bibliographic references are assembled:
  relaton engine styles + per-language packs (`relaton/relaton
  i18n/*.yml`); the flavour adds a facade only when it must deviate
  (`Metanorma::<F>::CitationStyle < Relaton::Render::General`, bsi/iho
  precedent).
- **pubid** — in-tree contribution to the pubid monogem:
  `lib/pubid/<id>.rb` + `lib/pubid/<id>/` + `Pubid::Registry.register`.
  Per-org gems are frozen legacy.
- **relaton** — in-tree adapter in the relaton monogem: autoload in
  `lib/relaton.rb` + `lib/relaton/<id>/` with
  `Relaton::<Id>::Processor < Relaton::Core::Processor`; the pubid
  module feeds `@pubid_flavor`. Only when bib fetching is required.
- **metanorma** — lutaml-model `Serializable` classes in the flavour
  gem (`Metanorma::<Id>::Document`, global register `:<id>_document`
  with base fallback) + LML sources in the `standoc-models` monorepo +
  `Metanorma::Core::Flavors.register`. `metanorma-model-<id>` gems are
  dead — never create one.

  Profile gaps are normal and are real work: check shipped profiles
  first (`rhoella` ships `eng-Latn`, `deu-Latn`, `est-Latn`, `fra-Latn`,
  `spa-Latn`, `rus-Cyrl`, `ara-Arab`, `jpn-Jpan`, `zho-*`; `relaton`
  ships `ja`, `zh`, `zh-Hant`, `de`). Where a language is missing,
  author the missing profiles and verify (`make verify` in
  standoc-models), citing the governing authority (e.g. DIN 820 / the
  DIR 2 edition) in provenance comments.

  **Profile placement (owner policy):** a DocumentStyle profile may be
  **private to the flavour gem**; a CitationStyle pack **prefers public**
  (relaton), private only when too flavour-strange to be common; a
  locale punctuation profile (rhoella) is **likely public**. Flavour
  gems may be private; profile data shared across flavours should not
  be locked inside them.

6. **Phases.** Foundations (repos + gem skeleton) → client data
   research & scraping → document model → rendering → ingestion →
   validation & acceptance → CI/release. Each phase ends at its
   validation gate (rake green incl. roundtrip specs, RNG validation,
   house-style lint, per-language builds, font canary, golden PDF
   match, Registry/Flavors smoke tests). See
   `references/flavor-setup.md` for the full inventory and roadmap
   template.

## Rules that decide success

- **"How the document reads" is data, never code.** Numbering, labels,
  xref placement, caption forms: a DocumentStyle profile in
  standoc-models, evaluated by kaleidl in generic renderers — never
  flavour code, isodoc overlays, or XSL. Punctuation bytes: rhoella
  profiles. Citations: relaton packs/facades. Ground rules and the
  provenance tiers (prescribed / current_flavour / authored_default /
  document) are laws — see metanorma/standoc-models#77.
- **Ground identifiers in the client's site, not imagination.** The
  catalogue and correction-service pages enumerate the series; scrape
  before you model.
- **Monogems take in-tree contributions** — no new per-org
  pubid/relaton gems; no `metanorma-model-<id>` gems; no phantom
  `isodoc-html`/`isodoc-word` references (HTML = `Metanorma::Html`
  Liquid harness in metanorma-document; DOCX = uniword adapters; the
  legacy isodoc fileset still powers CLI compile + mn2pdf PDF).
- **Owner-only decisions stay owner-only** — versions, gemspec
  requirements, Gemfile composition of consumers, releases via the
  workflow, not hand-bumps.
- **Client material stays in the designated private repos** — brand
  guides, fonts, source documents live in private-assets only;
  everything else carries pointers.
- **All work lands via branch + PR** — never commit to main, never
  push tags, explicit-path staging, no AI attribution or invented
  commit identities.
- **Never hand-roll `to_h`/`from_h`** on model classes — lutaml-model
  attributes + `mapping` blocks only.
