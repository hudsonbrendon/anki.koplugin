# anki.koplugin

Create Anki cards while reading in KOReader and review due cards on your
e-reader, via the [AnkiConnect](https://foosoft.net/projects/anki-connect/)
addon on your desktop Anki.

## How it works

- The plugin makes outbound HTTP calls to AnkiConnect (`http://host:8765`) on
  your LAN. There is no cloud login — Anki has no official cloud API.
- **Create:** "Add to Anki" appears in the highlight menu and the dictionary
  lookup popup. If Anki is unreachable the card is queued locally and flushed
  next time Anki is reachable (on plugin start or via "Sync queue now").
- **Review:** the Anki menu offers "Review due cards" — it pulls `is:due` cards
  for your configured deck, shows question → answer, and you grade with
  Again / Hard / Good / Easy. Review requires Anki to be reachable.

## Setup

1. Install the AnkiConnect addon in desktop Anki.
2. In Anki: Tools → Add-ons → AnkiConnect → Config, set:
   ```json
   { "webBindAddress": "0.0.0.0" }
   ```
   so it accepts LAN connections (default is localhost-only). Restart Anki.
3. Allow port `8765` through the desktop firewall if needed.
4. Copy `anki_settings.sample.lua` to your KOReader settings dir as
   `anki_settings.lua` and set `host` to your desktop's LAN IP.
5. Copy this plugin folder to `koreader/plugins/anki.koplugin/` and restart
   KOReader.

## Known limitations

- Review shows all `is:due` cards **and** all new (`is:new`) cards for the deck,
  bypassing Anki's daily new/review limits (cards are graded directly). This means
  cards you create while reading are immediately reviewable.
- Cards render as plain text reduced from Anki's HTML — no card CSS, images,
  or audio on the e-reader.
- Lua HTTP is synchronous; calls briefly block the UI (short timeouts mitigate).
- Review is online-only; card creation works offline via the queue.

## Development

Pure modules are unit-tested with [busted](https://lunarmodules.github.io/busted/):

```
busted
```

KOReader-coupled code (`main.lua`, `ui/*`) is smoke-tested on device.
