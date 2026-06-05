<p align="center">
  <img src="logo.png" alt="Anki + KOReader" width="320">
</p>

# Anki — KOReader plugin

[![CI](https://github.com/hudsonbrendon/anki.koplugin/actions/workflows/ci.yml/badge.svg)](https://github.com/hudsonbrendon/anki.koplugin/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/hudsonbrendon/anki.koplugin)](https://github.com/hudsonbrendon/anki.koplugin/releases)

KOReader plugin that lets you **create Anki cards while reading** and **review due cards**
on your Kindle (or any KOReader device), talking to desktop Anki over the LAN through the
[AnkiConnect](https://foosoft.net/projects/anki-connect/) addon.

There is no cloud login — Anki has no official cloud API. The plugin makes outbound HTTP
calls to AnkiConnect (`http://host:8765`) on your network.

## How it works

- **Create** — "Add to Anki" appears in the highlight menu and the dictionary lookup
  popup. Word/selection becomes the front, definition (plus the reading context) the back.
  If Anki is unreachable the card is **queued locally** and flushed next time Anki is up
  (on plugin start or via **Sync queue now**).
- **Review** — the **Anki** menu offers **Review due cards**: it pulls the deck's due and
  new cards, shows question → answer, and you grade with **Again / Hard / Good / Easy**.
  Review requires Anki to be reachable.

> **e-ink note:** Lua HTTP is synchronous, so each AnkiConnect call briefly blocks the UI
> (short timeouts keep this bounded). Review needs WiFi on and the desktop reachable.

## Installation

Copy this folder into KOReader's plugins directory, keeping the `.koplugin` suffix:

```
koreader/plugins/anki.koplugin/
```

- **USB:** mount the device and copy to `/<device>/koreader/plugins/`.
- **SSH:** `scp -r` the folder to `/mnt/us/koreader/plugins/` (path may vary).

Then copy `anki_settings.sample.lua` to `anki_settings.lua` in KOReader's settings
directory and set `host` to your desktop's LAN IP. Restart KOReader.

## Desktop setup (AnkiConnect)

1. Install the **AnkiConnect** addon in desktop Anki (Tools → Add-ons → Get Add-ons →
   code `2055492159`).
2. Tools → Add-ons → AnkiConnect → **Config**, set it to accept LAN connections:
   ```json
   { "webBindAddress": "0.0.0.0" }
   ```
   Restart Anki. Allow port `8765` through the desktop firewall if needed.

## Configuration

`anki_settings.lua` (in KOReader's settings directory):

```lua
return {
    host = "192.168.0.10",   -- IP of the desktop running Anki + AnkiConnect
    port = 8765,
    deck = "Default",        -- target deck for new cards and review
    note_type = "Basic",     -- Anki note type (must exist)
    fields = { front = "Front", back = "Back" },
    -- Add context = "<FieldName>" ONLY if your note type has that field;
    -- otherwise reading context is appended to the back field automatically.
    tags = { "koreader" },
    allow_duplicate = false,
    timeout = 2,
}
```

`host`, `port` and `deck` are also editable at runtime from **Menu → Anki**.

## Known limitations

- Review shows all `is:due` **and** new (`is:new`) cards for the deck, bypassing Anki's
  daily new/review limits (cards are graded directly). Cards you create while reading are
  immediately reviewable.
- Cards render as plain text reduced from Anki's HTML — no card CSS, images, or audio.
- The dictionary-popup "Add to Anki" button depends on your KOReader version; if it does
  not appear, use **Add last lookup to Anki** in the Anki menu.
- Review is online-only; card creation works offline via the queue.

## Development

Pure modules are unit-tested with [busted](https://lunarmodules.github.io/busted/):

```
busted
```

KOReader-coupled code (`main.lua`, `ui/*`) is smoke-tested on device.
