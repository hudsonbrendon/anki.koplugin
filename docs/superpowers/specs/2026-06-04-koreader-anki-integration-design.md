# KOReader ↔ Anki Integration — Design

**Date:** 2026-06-04
**Status:** Approved design (pre-plan)
**Repo:** `anki.koplugin`

## Goal

A KOReader plugin that lets the user create Anki cards while reading and review
due cards on the e-reader, talking directly to a desktop Anki instance over the
LAN via the AnkiConnect addon.

## Decisions (locked)

- **Use case:** both create cards and review them (full plugin).
- **Backend:** AnkiConnect (desktop Anki addon, HTTP `:8765`) over LAN. No cloud
  login — Anki has no official cloud API. AnkiWeb / self-host / AnkiDroid were
  rejected (fragile reverse-engineered sync, extra infra, or wrong device).
- **Architecture:** pure-Lua koplugin talking AnkiConnect directly. No middleware.
  Mirrors the proven `koremote.koplugin` pattern. AnkiConnect *is* the middleware.
- **Offline:** card creation always works — if Anki is unreachable, the note is
  queued locally and flushed later. Review is online-only (needs live SRS state).
- **Creation trigger:** "Add to Anki" button in BOTH the dictionary lookup popup
  and the highlight menu (covers vocabulary and phrases).
- **Card back (a):** definition PLUS the sentence/context from the reading. By
  default the context is appended to the back field (works with the stock `Basic`
  note type, which has no extra field). If the user configures a dedicated context
  field that exists on their note type, the context is written there instead.
- **Review scope (b):** show ALL cards matching `deck:X is:due`. The Anki daily
  new/review limits are a scheduler concept AnkiConnect's `answerCards` bypasses;
  this is documented as a known limitation, not enforced by the plugin.

## Architecture

Single Lua plugin, outbound HTTP only (no listening server, unlike koremote).
Each AnkiConnect call is a `POST` of `{action, version=6, params}` to
`http://host:port`, returning `{result, error}`.

### File structure

```
anki.koplugin/
  _meta.lua                 -- name "anki", fullname, version, description
  main.lua                  -- entry: menu, hook registration, lifecycle, init flush
  anki_connect.lua          -- AnkiConnect HTTP client: invoke(action, params)
  queue.lua                 -- offline queue: append / load / flush / dedup
  card_builder.lua          -- PURE: lookup/highlight -> note payload (field map, tags)
  review.lua                -- PURE-ish: pair cardIds->display, build grade payload
  ui/add_dialog.lua         -- confirm/edit a card before sending
  ui/review_dialog.lua      -- review screen: question -> reveal answer -> 4 grade buttons
  config.lua                -- load/save settings
  anki_settings.sample.lua  -- documented sample config
  spec/                     -- busted unit tests for pure modules
  README.md
```

Each module has one responsibility and the pure modules (`card_builder`,
`queue`, `review`, request-building in `anki_connect`) are unit-testable without
KOReader globals — same split koremote uses (pure helpers vs KOReader adapters).

## Components

### `anki_connect.lua`
- `invoke(action, params) -> result, err` — POST JSON, parse `{result, error}`,
  surface `error` string as `err`. Uses `socket.http` + `ltn12` + `rapidjson`.
- `is_reachable() -> bool` — `invoke("version")` with a short timeout (~2s) so the
  UI never hangs.
- The HTTP transport is injectable so request-building can be unit-tested with a
  fake (assert action name, `version=6`, params JSON shape).
- Actions used: `version`, `deckNames`, `modelNames`, `modelFieldNames`,
  `findCards`, `cardsInfo`, `addNote`, `addNotes`, `answerCards`, `sync`.

### `card_builder.lua` (pure)
- Input: `{kind="lookup"|"highlight", text, definition?, context?}` plus config
  (`deck`, `note_type`, `fields`, `tags`, `allow_duplicate`).
- Output: an AnkiConnect note payload:
  `{deckName, modelName, fields={...}, tags, options={allowDuplicate=...}}`.
- Back composition: `back = definition`; if a `context` is present and no dedicated
  context field is configured, append it to the back field
  (`definition .. "\n\n— " .. context`). If `fields.context` is set, write context
  to that field instead and leave back as the definition alone.
- Field mapping is config-driven; missing optional fields (no definition on a raw
  highlight, no context field configured) are omitted, not sent empty.

### `add_dialog.lua`
- Shows the built note (front / back / deck / tags) for confirm or edit.
- On confirm, calls the add path in `main.lua`.

### `queue.lua`
- File: `anki_queue.jsonl` in `DataStorage:getSettingsDir()`, one JSON note/line.
- `append(note)` — append one line.
- `load() -> {note,...}` — read all lines.
- `flush(invoke) -> {added, kept}` — if reachable, `addNotes` in one batch;
  AnkiConnect returns `null` for each duplicate/failed note. Remove successfully
  added lines, keep the rest. Dedup also via `allow_duplicate=false` + first-field
  hash so re-flushing never double-adds.
- Pure logic with `invoke` injected; testable with a fake invoke.

### `review.lua` (pure-ish)
- `due_cards(invoke, deck) -> {cardId,...}` — `findCards "deck:<deck> is:due"`.
- `display_for(invoke, cardIds) -> {{cardId, question, answer}, ...}` — `cardsInfo`,
  with the rendered Q/A HTML reduced to plain text for the e-ink screen.
- `grade(invoke, cardId, ease)` — `answerCards [{cardId, ease}]`, ease 1..4 =
  Again/Hard/Good/Easy.
- HTML-to-text reduction is a pure helper (unit-tested).

### `review_dialog.lua`
- Iterates the display list: show question → "Show answer" → reveal → 4 grade
  buttons → `grade` → next. Shows a remaining counter. Closes when the list empties
  or the user exits.

### `config.lua` + `anki_settings.sample.lua`
- Settings file in the settings dir (same approach as koremote's
  `koremote_settings.lua`):
  ```lua
  return {
    host = "192.168.31.x", port = 8765,
    deck = "Default", note_type = "Basic",
    fields = { front = "Front", back = "Back" }, -- add context = "<FieldName>" only if your note type has it
    tags = { "koreader" }, allow_duplicate = false,
  }
  ```
- `config.load()` returns defaults merged with the file; `config.save()` persists
  runtime edits (host / port / deck) made from the menu.

### `main.lua`
- `WidgetContainer:extend` plugin. Registers:
  - dictionary popup button + highlight menu button → build note → `add_dialog`.
  - menu entries: "Revisar (Anki)", "Sincronizar fila agora", host/port/deck edit.
- On init: if `is_reachable()`, `queue.flush()`.
- Add path: `is_reachable()` ? `addNote` : `queue.append`, with an `InfoMessage`
  result either way ("adicionado" / "enfileirado").

## Data flow

**Create (online):** trigger → `card_builder` → `add_dialog` confirm →
`is_reachable()` true → `anki_connect.invoke("addNote")` → toast.

**Create (offline):** same until `is_reachable()` false/timeout → `queue.append` →
toast "enfileirado". Later, on init or "Sincronizar fila agora" with Anki up →
`queue.flush` → `addNotes` batch → lines removed.

**Review:** menu → deck chooser → `review.due_cards` → `review.display_for` →
`review_dialog` loops show/reveal/grade → `review.grade` per card → done.

## Error handling

- Every `invoke` returns `(result, err)`; non-nil `err` (AnkiConnect's `error`
  string: deck not found, model not found, duplicate) → `InfoMessage`.
- Short timeout on every call; a timeout on the add path is treated as
  unreachable → queue instead of failing the user's card.
- `queue.flush` partial failure keeps unflushed lines for the next attempt.
- Review with zero due cards shows "nada para revisar" and closes.

## Testing (busted)

Unit tests for pure modules (no KOReader globals), mirroring koremote's `.busted`
setup:
- `card_builder` — field mapping, tag injection, omission of empty optional fields,
  `allow_duplicate` option.
- `queue` — append/load round-trip, flush removes added & keeps failed (fake
  invoke), dedup by first-field hash.
- `anki_connect` — request shape (`action`, `version=6`, params) with injected http;
  error surfacing from `{error}`.
- `review` — `findCards` query string, cardIds→display pairing, grade payload
  (ease mapping), HTML-to-text reduction.

KOReader globals (dict/highlight hooks, dialogs, UIManager) are smoke-tested
on-device (Kindle Oasis), not unit-tested — same boundary koremote draws.

## Network gotchas (README)

- AnkiConnect binds `localhost` by default. The user must set
  `"webBindAddress": "0.0.0.0"` in the AnkiConnect addon config to accept LAN
  connections, and may need to allow `:8765` through the desktop firewall.
- AnkiConnect's origin check passes for non-browser clients (KOReader sends no
  `Origin`), so `webCorsOriginList` needs no change — documented to avoid confusion.
- Kindle outbound needs no iptables hole (only inbound is dropped); WiFi must be on
  and the desktop reachable for online actions.

## Known limitations

- Review bypasses Anki's daily new/review limits (`answerCards` grades directly);
  all `is:due` cards are shown.
- Card rendering is plain-text reduced from AnkiConnect's HTML — no card CSS,
  images, or audio on the e-reader.
- Lua HTTP is synchronous; calls briefly block the UI (mitigated by short timeouts).

## Out of scope (YAGNI)

- AnkiWeb / cloud login, self-hosted sync server, AnkiDroid path.
- Bulk export via the existing `generate-anki` / `makedecksforanki` repos.
- Full Anki card styling / media on the e-reader.
- Offline review.
