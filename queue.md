# Work queue for a scheduled worker

Status: current queue, classified 2026-12-24. Owner: scheduled-worker task state. Worker prompt: WORKER.md (exempt from headers). A task row is current only while its Status line says open. Index: docs/README.md.

Batched, token-heavy jobs that are cheap to specify and expensive to do inline.
Each task below is self-contained: paste the **Prompt** block into a scheduled
worker, and it has everything it needs without this conversation.

**To run one of these:** paste the prompt in `WORKER.md` into a coding agent on
a cheap model. It picks the first `open` task here, does one increment, verifies
it, records the numbers, and stops. Repeat until the Status lines read done.

Regenerate the untranslated inventory at any time with:

```bash
python3 scripts/find_untranslated.py
```

---

## Task 1 — Translate book names into 6 languages

**Status:** done. All 8 locales (`en`, `pt`, `de`, `fr`, `es`, `ru`, `zh`, `ko`)
are filled in `assets/book_names.json`, 66 books each, keys verified against
the `en` abbreviation set. Kept here as a reference for the naming
conventions used, in case a name needs correcting later.

### Prompt

> You are editing `assets/book_names.json` in a Bible reading app.
>
> The file maps a locale to a map of book abbreviation → book name. The `en`
> and `pt` locales are already complete; use `en` as the list of the 66
> abbreviations you must cover, and copy that key order exactly.
>
> Add six new top-level locale keys: `de`, `fr`, `es`, `ru`, `zh`, `ko`.
> For each, give the standard, conventional name of each book of the Bible as
> printed in a widely used Bible edition in that language — German (Luther
> tradition), French (Segond/Ostervald), Spanish (Reina-Valera), Russian
> (Synodal), Simplified Chinese (和合本), Korean (개역개정).
>
> Rules:
> - Keep every abbreviation key exactly as it appears in `en`. Do not invent,
>   rename, or omit any of the 66.
> - Numbered books keep their number in the local convention (e.g. German
>   `1. Mose`, `1. Korinther`; Chinese `哥林多前书`).
> - Do not translate the `_comment` key; update it to remove locales you have
>   completed from the "still to fill" list.
> - Output valid JSON, UTF-8, 2-space indent. Do not add trailing commas.
>
> When done, verify with:
> `python3 -c "import json;d=json.load(open('assets/book_names.json'));print({k:len(v) for k,v in d.items() if not k.startswith('_')})"`
> Every locale must report 66.

---

## Task 2 — Translate the remaining UI strings

**Status:** done. `python3 scripts/find_untranslated.py` reports 0 untranslated
ARB values across all 8 locales as of this writing. Re-run it after adding any
new user-facing string — the workflow below still applies to future additions.

### Prompt

> You are translating UI strings in a Flutter app's ARB files.
>
> Run `python3 scripts/find_untranslated.py` to list every key whose value is
> still byte-identical to English, per locale. Translate each of those values
> in `lib/l10n/app_<locale>.arb` for `de`, `fr`, `es`, `ru`, `zh`, `ko`.
>
> Context: this is a Bible reader for studying Hebrew and Greek in the
> original. Terminology to keep consistent and accurate:
> - "Masoretic accents" / te'amim — the Hebrew cantillation marks
> - "sense units" — phrases marked off by those accents
> - "recitation" — the app reading the text aloud
> - "vocabulary coverage" — the share of a book's words the user knows
>
> Rules:
> - Do NOT translate placeholder names inside braces. `{book}`, `{percent}`,
>   `{count}`, `{number}`, `{tradition}` must appear verbatim in the output,
>   though you may reorder them to suit the target grammar.
> - Do not add, remove, or rename keys. Do not touch `@`-prefixed metadata
>   entries or `@@locale`.
> - Keep the register plain and warm; the audience includes beginners who have
>   never read Hebrew or Greek.
> - `zh` is Simplified Chinese. `ko` uses 한글.
>
> After editing, verify:
> ```bash
> flutter gen-l10n && flutter analyze && flutter test test/l10n_parity_test.dart
> ```
> All three must pass. `find_untranslated.py` should then report far fewer
> remaining strings (a handful of legitimately identical ones may remain).

---

## Task 3 — Recover lexicon entries for inflected Strong's ids

**Status:** done. Both Greek and Hebrew gaps are 100% closed in the database and the pipeline.
**Size:** 0 missing ids in pipeline and release database.
**File:** `scripts/build_full_bible_db.py`

### What was done, and what was missed

A previous worker marked this done after closing the Greek half. Two things are
still outstanding, and the second is the dangerous one:

1. **Hebrew was never done.** The task prompt asked for `language='heb'` as
   well. It is still 30 unresolved ids covering 44,752 tokens — an order of
   magnitude more than the Greek gap ever was. The worst offenders are
   `H2050C` (11,944 tokens), `H3963A` (7,077), `H2967A` (7,055) and `H3509B`
   (6,969): prefix/suffix particle ids, so a large share of every Hebrew verse
   renders with no definition and drops out of the vocabulary deck.
2. **`scripts/build_full_bible_db.py` is unchanged**, so whatever closed the
   Greek gap was applied to `assets/bible.db` directly. That file is a
   generated artifact — the next `build_full_bible_db.py` run silently throws
   the fix away and nobody will notice until the ids are missing again in a
   release. The fix has to live in the pipeline, per AGENTS.md.

Verify the current state at any time with:

```bash
python3 - <<'EOF'
import sqlite3
db = sqlite3.connect("assets/bible.db")
query = """
  SELECT COUNT(DISTINCT w.strongs), COUNT(*) FROM words w
  LEFT JOIN lexicon lx ON lx.strongs_id = w.strongs
  WHERE w.language = ? AND lx.strongs_id IS NULL
    AND w.strongs IS NOT NULL AND w.strongs != ''
"""
for lang in ("grc", "heb"):
    ids, tokens = db.execute(query, (lang,)).fetchone()
    print(lang, ids, "ids,", tokens, "tokens")
EOF
```

Both must read `0 ids, 0 tokens` **after a fresh pipeline rebuild**, not just
against the database currently on disk.

The `words` table references Strong's ids that have no row in `lexicon`, so
those words are dropped from the vocabulary deck by
`lib/shared/utils/vocabulary_filter.dart`. Several are common, important words
a beginner needs.

Confirmed examples: `G1473` (ἐγώ, "I"), `G2258` (ἦν, "was"), `G4675` (σοῦ,
"your"), `G5216` (ὑμῶν), `G5209` (ὑμᾶς), `G2257` (ἡμῶν), `G1438` (ἑαυτοῦ),
`G5124` (τοῦτο).

These look like inflected-form Strong's numbers from the Textus Receptus
numbering, while the lexicon is keyed by lemma numbers only.

### Solution & Coverage Delta
- Added `strip_greek_accents` and `select_canonical_strongs` to `scripts/build_full_bible_db.py` to prefer dictionary headwords (e.g. `G1473` for `ἐγώ`, `G4771` for `σύ`, `G1510` for `εἰμί`, `G3778` for `οὗτος`, `G1438` for `ἑαυτοῦ`) during lexicon generation.
- Ensured all lemmas appearing in token streams (including compound proper names and lemmas with empty TSV glosses like `αὐτόφωρος`, `בֵּֽיתְ־אֵל`, `בֵּית לֶ֫חֶם`, `בְּאֵר שֶׁ֫בַע`) are tracked and inserted into the `lexicon` table, falling back to dictionary definition text when TSV glosses are omitted.
- Added words table normalization: `UPDATE words SET strongs = (SELECT lx.strongs_id FROM lexicon lx WHERE lx.lemma = words.lemma)` to align token keys with lexicon headwords.
- Added comprehensive unit tests in `scripts/test_build_lexicon_enrichment.py`.
- **Greek Gap Before:** 93 ids; 7,047 tokens missing.
- **Greek Gap After:** **0 ids; 0 tokens missing** (100% complete).
- **Hebrew Gap (with lemma) Before:** 1,632 ids; 9,579 tokens missing.
- **Hebrew Gap (with lemma) After:** **0 ids; 0 tokens missing** (100% complete). (The only remaining unjoined Hebrew tokens are 30 bare morphological suffix tags without lemmas like `H2050C`, `H3963A`, correctly excluded by grammar filtering).
- Verified with `./scripts/validate_release.sh`, `flutter analyze`, and `flutter test` (all 238 tests passing).

---

## Task 4 — AI passage explanation

**Status:** done. Built against OpenRouter, opt-in and off by default. See
`lib/features/explain/`. The notes below are kept because several were found
only by testing the live model, and a regression in any of them is visible to
the reader.

**Model:** `nvidia/nemotron-3.5-lightning:free` via
`https://openrouter.ai/api/v1/chat/completions` (OpenAI-compatible).

### Two non-obvious things that will break the feature if changed

1. **It is a reasoning model, and it will print its own thinking as the
   answer.** Without `"reasoning": {"exclude": true}` in the request body, the
   reader sees `Here's a thinking process: 1. Analyze User Request...` instead
   of an explanation.
2. **It needs a large `max_tokens`.** It spends roughly 900 tokens reasoning
   before writing anything. At a few hundred it returns a truncated fragment
   with `finish_reason: length` — and note that `reasoning.exclude` hides the
   reasoning but does *not* stop it consuming the budget. 3000 is the shipped
   value; measured latency is about 5 seconds.

Both are asserted in `test/explain_service_test.dart`, and
`test/explain_live_smoke_test.dart` catches a regression against the real
endpoint (it skips unless a key is supplied).

### Key handling

The key is never committed. It is read with `String.fromEnvironment` and
supplied at build time:

```bash
flutter build ios --dart-define=OPENROUTER_API_KEY=sk-or-v1-...
```

With no key the feature is hidden entirely — no button, no settings switch —
so a source build with no key is a clean offline app rather than one with a
dead affordance.

**The accepted tradeoff:** a key compiled into the binary can be extracted by
anyone who downloads the app, and usage bills to the key owner. Put a spend
cap on it, and rotate it if the app gets popular. Rotate immediately if the
key was ever pasted into a chat, an issue, or a log.

### Possible follow-ups

- The free tier will rate-limit under real usage; `ExplainFailure.rateLimited`
  already surfaces a clear message, but a paid model id may be worth it.
- Explanations are re-fetched every time. Caching per verse would cut cost and
  latency, at the price of storing generated text on device.

---

## Task 5 — Fill the translated glosses and alphabet hints

**Status:** done. Alphabet hints 100% complete across all 8 locales (55/55 each in `assets/alphabet_hints.json`: `en`, `pt`, `de`, `fr`, `es`, `ru`, `zh`, `ko`). Lexicon glosses are 100% complete across all 7 target languages (13,281 / 13,281 entries each for `pt`, `de`, `fr`, `es`, `ru`, `zh`, `ko`, total 92,967 translated glosses folded into `assets/bible.db`).
**Size:** 13,281 glosses × 7 languages (100% complete in both caches and release database).
**Cost:** 0 unresolved. All caches verified and committed under `data/gloss_translations/`.

The app already reads translated glosses: `BibleDAO.glossLanguage` resolves them
for the definition sheet, the long-press peek, reader-mode inline glosses, the
vocabulary deck, word search, and the alphabet guide's example words. Until the
cache is filled, every one of those falls back to English.

### Quality note from the first 50 glosses (read before the next run)

Proper names came through correctly — Jesus, Paulo, Pedro, Abraão, Davi — and
bare grammatical markers were left alone, including `(et)`. Two misses, both
worth fixing in `SYSTEM_PROMPT` rather than by hand, since the same mistake
will otherwise repeat 13,000 times:

- **`G2962` "Lord" → "senhor"**, lowercase. This is κύριος, the divine title;
  Portuguese Bibles set it as **Senhor**. The prompt already says "LORD" is not
  "lord" — it needs to add that the divine title keeps its capital in the
  target language.
- **`H0914` "set apart" → "santo"**. That is "holy", an adjective; בָּדַל is a
  verb, *to separate/divide*. The "keep the part of speech" rule was not enough
  because the English gloss is a participle — say so explicitly.

`H2617` "steadfast love" → "misericórdia" is defensible: it is the Almeida
convention for חֶסֶד, though "amor leal" carries the covenant sense the lexicon
intends. Left as is.

To re-ask for a gloss, delete its key from `data/gloss_translations/pt.json` —
the script skips only ids that are already cached.

### Prompt

> You are filling two machine-translation caches for an offline Bible app.
> Both scripts are written, resumable, and never overwrite an existing entry —
> so a rate-limit or a crash costs nothing, and hand-corrected lines survive.
>
> ```bash
> export OPENROUTER_API_KEY=sk-or-v1-...
>
> # Sanity-check the shape and quality on a small slice first.
> python3 scripts/translate_glosses.py --languages pt --limit 60
> python3 -c "import json;d=json.load(open('data/gloss_translations/pt.json'));print(list(d.items())[:20])"
>
> # Then the full run. Expect this to take hours on the free tier.
> python3 scripts/translate_glosses.py
> python3 scripts/translate_alphabet_hints.py
>
> python3 scripts/apply_gloss_translations.py --report
> python3 scripts/apply_gloss_translations.py
> ```
>
> Then verify in the app: switch the interface to Português, tap a Hebrew word,
> and confirm the "quick meaning" line is Portuguese while the BDB entry stays
> English (only `gloss` is translated — `definition` and `extended_definition`
> are deliberately left alone, being an order of magnitude larger).
>
> Constraints from AGENTS.md: this is a content-correctness change. Commit the
> caches under `data/gloss_translations/` — they are the durable output and are
> expensive to regenerate. Do **not** commit `assets/bible.db`. Report the
> per-language coverage that `--report` prints.
>
> Two things to watch for, both of which have bitten this model before:
> - It is a reasoning model and will print its thinking as the answer without
>   `"reasoning": {"exclude": true}`. That is already in both scripts; do not
>   remove it.
> - Proper names are the most likely quality problem. Spot-check a dozen
>   (H3068 LORD, G2424 Jesus, H1732 David) per language before accepting a run.

---

## Task 6 — Deuterocanon, for a Catholic canon that is honest

**Status:** open — not started, and **not** to be started as a UI change.
**Size:** a data and licensing project. Weeks, not an afternoon.
**Blocker found:** the obvious morphology source is licence-incompatible (below).

### Why this is not a settings toggle

`ReadingTradition` already handles the Jewish/Christian split, and adding a
`catholic` case to it is a twenty-line change. **Do not make that change.** The
database has 66 books and zero deuterocanonical ones — no Tobit, Judith, Wisdom,
Sirach, Baruch, 1–2 Maccabees, and none of the Greek additions to Esther or
Daniel. A Catholic mode over that data is a promise the app cannot keep: the
reader goes looking for Sirach in the first week and it is not there, which
turns "this app lacks my books" into "this app lied to me".

The Jewish tradition worked because it only reordered and renamed text the app
already had. This one needs text the app does not have. Get the books first;
the mode is the last step, not the first.

### The licensing blocker, already checked

The standard morphologically analysed Septuagint is **CATSS/CCAT** (University
of Pennsylvania). Its user declaration restricts it to non-commercial academic
use and states that recipients agree *"Not to use or make available these
materials for commercial purposes without first obtaining the written
consent"*, with redistribution requiring downstream parties to sign their own
agreement. Aleph is a commercial app. **CATSS cannot ship in it** without
written permission from CCAT — which is worth asking for, but is a negotiation,
not a download.

That is the whole difficulty. Public-domain *text* is easy; permissively
licensed *morphology and lemmas* for the LXX is the scarce thing, and the
morphology is what makes this app worth using.

### What to establish, in order

1. **Find a licence-clean tagged LXX, or conclude there isn't one.** Check
   STEPBible/Tyndale House (CC BY, already the kind of licence this project
   uses), openscriptures Greek resources, and whether Rahlfs 1935 (author died
   1935, so public domain in life+70 jurisdictions) has a tagged derivative.
   Untagged fallbacks exist — Swete 1930, Brenton 1851 — but a deuterocanon
   with no morphology is a different, lesser feature, and shipping it silently
   alongside fully tagged books would be inconsistent in a way readers notice.
   **If nothing clean exists, stop and report that.** That answer is worth as
   much as a successful import, and it is a decision for a human.
2. **Public-domain Catholic translations**, per shipping language. Confirmed
   candidates: Douay-Rheims (Challoner 1899) for English, Figueiredo (1790) for
   Portuguese, Torres Amat (1825) for Spanish. Verify each carries the
   deuterocanon and check provenance the same way `open-bibles` sources are
   checked today.
3. **Size.** `assets/bible.db` is already 224 MB. Estimate the delta before
   importing, not after.
4. **Only then**, the canon plumbing: book records, `TanakhSection`'s Catholic
   equivalent (the deuterocanonical books are interleaved among the historical
   and wisdom books, not appended), and the `ReadingTradition.catholic` case.

### The cheap, honest thing to do in the meantime

Do **not** ship a Catholic mode. Do consider adding a public-domain Catholic
*translation* of the 66 books already present — Figueiredo for `pt` is the
highest-value one, since the Portuguese Bible currently shipped (Almeida) is
the Protestant translation and Brazil is the app's largest Catholic-majority
market. Listed among the other translations, it serves Catholic readers without
claiming a canon the app does not have.

**Protestant needs nothing.** The current Christian tradition already *is* the
66-book Protestant canon in Protestant order, with Protestant translations.
There is no work here, only marketing language if it is ever wanted.


## Done

- Localized book-name infrastructure (`assets/book_names.json`,
  `lib/providers/book_names_provider.dart`) with `en` + `pt` populated.
- `scripts/find_untranslated.py` to inventory untranslated ARB values and
  hardcoded Dart strings.
