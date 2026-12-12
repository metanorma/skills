# Flavour setup reference

Verified against the live stack (2026-12, metanorma 3.0.1 consolidated
gem): metanorma-bsi v1.8.1, metanorma-generic, metanorma-iho, the
pubid/relaton monorepos, metanorma-document 0.5.31, metanorma-core
0.2.16. Required = every flavour; Optional = flavour's choice; Decision
= owner gate. How-the-document-reads architecture:
metanorma/standoc-models#77.

## How the document reads — DocumentStyle, kaleidl, rhoella, CitationStyle

Four pieces decide how a document reads. Keep them MECE; the ground
rules in standoc-models#77 are laws.

| Concern | Home | Never in |
|---|---|---|
| Numbering/labels/xrefs/placement | standoc-models `document-style/*.yml` | flavour gems, isodoc, XSL |
| Autonumbering evaluation | kaleidl | metanorma core, renderers |
| Locale punctuation (quotes, terminators, spacing) | rhoella `profiles/punctuation/*.yml` | DocumentStyle, relaton packs |
| Citation assembly + citation punctuation | relaton (CitationStyle packs/facades) | isodoc i18n overlays |
| Numbers convention (decimal sign) | DocumentStyle `numbers:` slot | rhoella profiles |
| Name forms (CJK joining, initials) | relaton NameFormRules | renderers |

- Schema (`standoc/models/standard_document/document_style/*.lml`):
  **NumberingRule** (`pattern` `%1`..`%n`, `ancestor_join` to
  `max_depth`, `restart` scopes, named `alternative` numbering systems —
  the document selects by name, e.g. ISO's `clause_prefixed`);
  **LabelRule** (`template`, `title_separator`, `standalone_line`,
  `unnumbered_when_single`, `continuation`); **ListHierarchy**;
  `note_to_entry` is its own object everywhere.
- Provenance tiers on every rule: `prescribed` (cite the clause),
  `current_flavour`, `authored_default`, `document` (the instance
  selects among admitted forms; it never invents names).
- Profiles shipped: DocumentStyle `gb-2020.yml`, `jis-2019.yml`,
  `en-iso.yml` (+ flavour-private `de-bsh.yml`). rhoella punctuation:
  `jpn-Jpan`, `zho-Hans`, `zho-Hant-*`, `eng-Latn`, `fra-Latn`,
  `spa-Latn`, `rus-Cyrl`, `ara-Arab`, `est-Latn`, `deu-Latn`.
  relaton packs: `ja`, `zh`, `zh-Hant`, `de`. A German-language flavour
  now grounds itself in: `standoc-models document-style/de-bsh.yml`
  (flavour-private DocumentStyle), rhoella `deu-Latn` (DIN 5008 quotes
  „ “ / ‚ ‘, Gedankenstrich, boundary spacing), relaton `de.yml` (Aufl.,
  Bd., H., S., Hrsg., Monate). Cite the governing authority (DIN 820 /
  the DIR 2 German edition) in provenance comments; verify with
  `make verify` in standoc-models.
- **LADL labelling wiring is LIVE (metanorma-document ≥ 0.5.19,
  kaleidl ≥ 0.1.14):** the harness auto-loads the flavour's
  `lib/metanorma/<id>/label_style.lml` via
  `Metanorma::Html::LabelProfile.path_for(<id>)` and labels the parsed
  document model through `Metanorma::Html::Labeller` →
  `Kaleidl::Engine` (a native gem). The projection is typed (model
  classes, not feature probes). Two gates keep isodoc's numbers in
  place until parity: `LabelProfile::KALEIDL_FLAVORS` (in
  metanorma-document; membership is an upstream parity decision, do
  not self-add) and the template join — LADL patterns join ancestors
  with `%pn` (uniform `.`); a printed mixed join like BSH's
  `A 1` / `Abb. B 1.1` (letter + space + dot chain) is not yet
  expressible — record it as an `authored_default` provenance note in
  both the DocumentStyle profile and the `.lml` header comment.
- **rhoella punctuation binding (metanorma ≥ 3.0.1):**
  `Converter#punctuation_binding(node)` (standoc,
  `lib/metanorma/converter/init.rb`) reads the document attributes
  `:punctuation-profile:` / `:punctuation-variant:`. A flavour whose
  language needs a default profile overrides it and falls back to
  `super` when the document sets its own:
  `def punctuation_binding(node); super ||
    { "de" => { profile: "deu-Latn" } }[(node.attr("language") || @lang).to_s]; end`.
  The binding flows `Metanorma::Core::Isodoc.init(punctuation:)` →
  `init_i18n` → `IsoDoc::I18n#merge_punctuation` (rhoella marks overlay
  the i18n pack under the caller's i18nyaml — the document always
  wins).
- **Placement policy (owner)**: a DocumentStyle profile can be private
  to the flavour gem; a CitationStyle pack prefers public (relaton),
  private only when too strange to be common; a rhoella locale
  punctuation profile is likely public. Private flavour gems must not
  become the home of conventions other flavours need.

## The new-style flavour skeleton (the only flavour shape since 2026-12)

**A new-style flavour has NO `lib/isodoc` directory at all** — no
`IsoDoc::<Id>::*Convert` classes, no `init.rb`/`i18n.rb` plumbing, no
isodoc converter inheritance. Ronald's ruling (2026-12-11) while
reviewing metanorma-bsh: "you are not supposed to have lib/isodoc at
all in metanorma-bsh because this is new style". Reference
implementations, both working end to end: **metanorma-oiml** (the
pattern) and **metanorma-bsh** (generic-chain, specs green, full sample
build). Everything lives under `lib/metanorma/<id>/`:

- gemspec: the **consolidated `metanorma` gem** (`~> 3.0.1` — folds
  `isodoc`, `metanorma-standoc`, `metanorma-core`, `metanorma-generic`,
  `metanorma-utils`; do not add those folded gems separately) + `pubid`
  + `uniword` (DOCX) constraints = OWNER; `allowed_push_host` =
  `https://rubygems.pkg.github.com/metanorma`; `rubygems_mfa_required`.
- **`metanorma.yml` at the gem repo root — load-bearing**:
  `Metanorma::<Id>::Configuration < Metanorma::Generic::Configuration`
  auto-loads it on initialize (the `inherited` hook records the
  subclass's `_file` and looks for `metanorma.yml` two directories up).
  `metanorma_name: <id>` is what makes `Registry.register` key the
  processor — `Metanorma::Generic::Processor#initialize` derives
  `short` from `configuration.metanorma_name`, falling back to
  `:generic`, which silently collides with the generic processor. Set
  `formats` as an explicit hash (a hash short-circuits the default
  `%w(html doc)` + DummyProcessor merge).
- entry `lib/metanorma-<id>.rb`: requires `metanorma/<id>`, triggers
  autoload of `Converter`/`Cleanup`/`Validate`/`Document`, then
  registers `Processor` with `Metanorma::Registry` behind
  `if defined? Metanorma::Registry`.
- `lib/metanorma/<id>.rb`: `Configuration` subclass + `configure {}`
  + `autoload` entries for every child module/class (never
  `require_relative` inside library code).
- `converter.rb`: `< Metanorma::Generic::Converter`,
  `register_for "<id>"`, includes `Front`, overrides
  `punctuation_binding(node)` for locale defaults; its converter
  factories return the flavour's own render slices (never IsoDoc
  classes).
- `registers.rb` + `document.rb` + `document/`:
  `Metanorma::<Id>::Registers.setup` registers `:<id>_document`
  (fallback `[:standoc_document]`) with any flavour `<ext>` type
  substitutions (pure lutaml-model, never hand-rolled `to_h`/`from_h`);
  `Document::Root < Metanorma::Generic::Document::Root` sets
  `lutaml_default_register :<id>_document`; `document.rb` registers the
  one `Metanorma::Core::Flavors.register(Flavor.new(name:, gem:,
  model_root:, processor:, renderers: { html:, doc:, pdf: },
  html_engine: :document))` + `Metanorma::Html::Theme.register_themes_dir`.
- `docx.rb` + `docx/render.rb`: Word output through **uniword**
  (`Uniword::Builder::DocumentBuilder` → `Uniword::DocumentWriter`),
  the presentation XML parsed with **moxml** — never Nokogiri. The
  `doc` format symbol keeps the house extension; the bytes are the
  DOCX package.
- `pdf.rb` + `pdf/render.rb` + `pdf/xsl/<id>.xsl`: print output via the
  shared XSL-FO engine (`Metanorma::Output::XslfoPdf` → mn2pdf jar:
  Saxon + FOP; Java on build machines); `--param baseassetpath=` and
  `options.dig(:mn2pdf, :font_manifest)` passed through.
- `html.rb` + `html/renderer.rb` + `themes/<id>/theme.yaml`: the
  model-driven renderer `< Metanorma::Html::StandardRenderer` with
  `@theme_dir = THEME_DIR`, `resolve_theme`, and
  `register_render "Metanorma::<Id>::Document::Root",
  :render_standard_document`.
- `output.rb`: HTML routes through the **document-model engine**
  (`Metanorma::Core::Isodoc.create(:<id>, presxml: false, html_engine:
  :document, lang:, script:)` → `DocumentHtmlConverter` →
  `Metanorma::<Id>::Html::Renderer` — `IsoDoc::Generic::HtmlConvert`
  has been removed); presentation XML calls the shared
  `IsoDoc::Generic::PresentationXMLConvert` configured with the
  flavour's `i18nyaml` paths.
- `label_style.lml`: canonical flavour LADL profile discovered by
  `Metanorma::Html::LabelProfile.path_for(:<id>)` and evaluated by
  `Kaleidl` / `Metanorma::Html::Labeller`.
- `citation_style.rb`: optional `Metanorma::<Id>::CitationStyle <
  ::Relaton::Render::General` delegating to
  `::Relaton::Render::Iso690::Renderer` (which loads the language pack
  from `relaton`).
- `i18n/<lang>.yaml`: the flavour's document strings, referenced from
  `metanorma.yml i18nyaml:` and `output.rb`.
- `document-style/<lang>-<id>.yml`: the DocumentStyle profile —
  **may be private to the flavour gem** (owner policy).
- Compile legs route through `Processor#output` per format; HTML runs
  live on the document-model Liquid harness.

The legacy iho/generic layout — `lib/isodoc/<id>/` thin converter
subclasses + `Init#i18n_init` + i18n YAMLs under isodoc — is the OLD
architecture; do not copy it into new flavours.

## Component inventory

### Repositories

| Component | Status | Repo | Notes |
|---|---|---|---|
| Flavour gem | Required | `metanorma/metanorma-<id>` (private for clients) | templates: metanorma-bsi (ISO-chain), metanorma-generic (minimal), metanorma-iho (generic-chain) |
| Samples repo | Required | `metanorma/mn-samples-<id>` | source pair + converted encodes + `metanorma.yml` |
| Templates repo | Required | `metanorma/mn-templates-<id>` | authoring templates for `metanorma new -t <id> -d <doctype>` (per-doctype dirs; see mn-templates-iho) |
| Private assets | Decision | `metanorma/private-assets-<id>` or `<client>-brand-assets` | ALL provided files: brand guides, fonts, logos, source documents; always private; releases hold font zips + sha256 |
| Fontist formulas | Decision (corporate fonts) | `metanorma/fontist-formulas-private` | per-family formula; `resources` → GitHub API asset URL + `Accept: application/octet-stream` + Bearer token (bsi_gesta.yml pattern); declared-weights canary |
| pubid namespace | Decision | in-tree in the pubid monogem (`pubid/pubid`): `lib/pubid/<id>.rb` + dir + `Pubid::Registry.register(:<id>, Pubid::<Id>)` | per-org gems frozen legacy at 1.15.x |
| relaton adapter | Decision (usually NO) | in-tree in the relaton monogem (`relaton/relaton`): autoload in `lib/relaton.rb` + `lib/relaton/<id>/` with `Relaton::<Id>::Processor < Relaton::Core::Processor` | relaton-bib / relaton-render stay separate gems; pubid module feeds `@pubid_flavor` |
| metanorma-model-<id> | NEVER | — | dead pattern; models live in the owning gem + standoc-models LML monorepo |
| Docker | Optional | metanorma-docker-private | reproducible builds |

### Flavour gem

| Artifact | Status | Notes |
|---|---|---|
| gem `metanorma.yml` (repo root) | Required | `metanorma_name`, org names, `formats` hash, `i18nyaml` map, doctypes, `fonts_manifest`; later: `document_namespace`, `xml_root_tag`, `validate_rng_file`, html/word stylesheets, boilerplate, docid_template |
| entry + module + version | Required | Registry registration in both, guarded |
| `processor.rb` | Required | `< Generic::Processor`; routes each format to the flavour's render slices (`Metanorma::<F>::{Docx,Pdf}::Render`, `Output.*`) |
| `converter.rb` | Required | `< Generic::Converter`, `register_for`, converter wiring |
| `front.rb`, `front_id.rb` | Required when metadata/identifiers are custom | pubid monogem namespace via `base_pubid` |
| `cleanup.rb`, `validate.rb` | Required (may start thin) | + `validation_profile/house-style.yml`, `<id>-style.yml` |
| `boilerplate.adoc` (+ languages) | Required | selected per document language |
| RNG set | Required eventually | root grammar + copied base set; declared via `validate_rng_file` |
| `document.rb` + `document/` | Required | lutaml-model `Serializable` classes; ends with `Metanorma::Core::Flavors.register(Flavor.new(name:, gem:, model_root:, pubid_module:, renderers:))`; mapping blocks only, never hand-rolled to_h/from_h |
| `registers.rb` | Required | `Lutaml::Model::Register.new(:<id>_document, fallback: [...])` |
| `html.rb` + renderer | Required for flavour HTML | `< <Base>::Html::Renderer < Metanorma::Html::StandardRenderer`; registered in Flavors renderers |
| `citation_style.rb`, `label_style.lml` | Optional | relaton-render ISO 690 facade; canonical LADL profile (`LabelProfile.path_for`) |

### Client publication data (grounds pubid/relaton)

- Identifier-scheme research BEFORE the pubid decision: enumerate the
  client's series from their public catalogue / correction-service
  pages. BSH example: bsh.de's Berichtigungsservice Bücher page
  enumerates the BSH-Nr. series (20061 Nordsee-Handbuch SO, 20031
  Ostsee-Handbuch SW, 20001 Brücke und Kartenhaus, 4001/4003
  Leuchtfeuerverzeichnisse, 5000 Funkdienst, 2155, 2011, 2010, 20005).
- Relaton dataset: scrape the publication catalogue into the
  designated private repo; records cite source URL + fetch date.
  Guardrails: public data only; robots.txt/ToS; rate limits; client
  copyright stays with the client.

### Rendering methodology (2026-12)

- HTML (latest): `Metanorma::Html` Liquid harness in metanorma-document
  — `BaseRenderer.register_render` exact-class dispatch, Drops,
  per-flavour `Theme`, renderer chain
  `<Id>::Html::Renderer < <Base>::Html::Renderer <
  Metanorma::Html::StandardRenderer`. Complementary to the legacy
  isodoc fileset, in transition.
- PDF: XSL-FO `<id>.xsl` per doctype via the mn2pdf gem →
  `java -jar mn2pdf.jar` (bundles Saxon + FOP); fonts via fontist per
  `fonts_manifest`; selected by `pdf_stylesheet(docxml)`.
- DOCX: uniword adapters — model → `Docx::Adapter` → Uniword builders
  → DOCX/MHTML (`style_mapping.yml` OCP point; see
  metanorma-iso `lib/isodoc/iso/docx.rb`). Legacy MHTML WordConvert
  kept through the transition. A flavour may ship no Word output at
  all (bsi precedent).
- Phantom repos: `isodoc-html`, `isodoc-word` do not exist.

### CI / release

- `.github/workflows/rake.yml` → `metanorma/ci generic-rake.yml@v1`
  with `submodules: true`, `pat_token: METANORMA_CI_PAT_TOKEN`.
- `.github/workflows/release_github_packages.yml` →
  `metanorma/ci ghpkg-release.yml@v1.1.0`, workflow_dispatch with
  `next_version` (OWNER supplies; never hand-bump versions).
- `.github/workflows/automerge.yml` → `generic-automerge.yml@v1`.
- Rakefile: `bundler/gem_tasks` + RSpec + `IsoDoc::GemTasks.install`.

### Discovery

- metanorma-cli auto-requires any bundled `metanorma-*` gem — private
  flavours need no allowlist edit.
- `Metanorma::Core::Flavors` (metanorma-core) is the newer registry;
  flavours self-register from `document.rb`.
- Consumers add `gem "metanorma-<id>"` to their Gemfile (+ `gem
  "rexml"` on Ruby 4 — moxml requires it lazily; Gemfile composition
  is the owner's call).

## Roadmap template

Phase 0 — owner decision gates (BLOCKING): base chain; ruby version +
all dep constraints; output formats; languages; pubid/relaton
contributions (answerable only after client-data research); visibility;
versions/releases.

Phases: 1 Foundations (repos + skeleton) → 2 Client data research &
scraping → 3 Document model (front/front_id/cleanup/validate, RNG,
style, boilerplate, i18n, document/ + registers + Flavors) → 4
Rendering (isodoc fileset, XSL-FO per doctype, fonts, Liquid theme) →
5 Ingestion (ceradoc/Coradoc mapping, prototype) → 6 Validation &
acceptance (roundtrip specs, golden edition match, accessibility) → 7
CI/release.

Each phase: repos | artifacts | PR sequence | validation gate. Gates:
rake green incl. roundtrip specs; RNG validation; house-style lint;
Registry + Flavors smoke tests; per-language builds; font canary;
golden PDF match.

Rules: never fill owner-only gates yourself; client materials appear
only as pointers into the designated private repo; every repo under
the owner org; each phase ends at its gate before the next begins.
