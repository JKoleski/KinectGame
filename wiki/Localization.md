[Português](Idiomas)

Energy Slice ships in English, German and Brazilian Portuguese. With nothing
saved, it starts in Brazilian Portuguese.

## Where the words live

Every word on screen and every spoken line comes from a JSON file:

| Folder | Holds |
| --- | --- |
| `locales/` | the game's words: `en.json`, `de.json`, `pt-br.json` |
| `addons/utfpr_kinect/locales/` | the module's words for calibration, settings and the lobby |

`locales/en.json` is the authoritative key set. Files are nested by domain and
flattened to dot keys at load, so `{"ui": {"energy_slice": {"start": ...}}}`
becomes `ui.energy_slice.start`. There are two domains:

- `ui.*` for labels, hints and settings, such as `ui.energy_slice.*` and
  `ui.accessibility.tiles.<tile_id>`.
- `calibration.*` for the calibration prompts and labels.

`LocalizationManager` merges the module's tables under the game's, so a game
key with the same name wins. That is how the game renames the module's "More
settings" tile to "Difficulty, sound and language". Game code asks for a key and
never holds a sentence.

## Fallback

Each key resolves in this order:

1. the active language
2. English
3. the key itself, logged once per run

A half-finished translation still shows real words.

## Add a language

1. Copy `locales/en.json` and save it as `locales/<code>.json`, for example
   `locales/es.json`.
2. Translate the values. Keep every key.
3. Set `ui.accessibility.tiles.acc_lang` to the language's own name, such as
   "Español". The picker shows each language in its own words, so a player
   can find theirs whatever language is active.
4. Run the localization suite:

   ```bash
   godot --headless --path . --script tests/test_localization.gd
   ```

   It fails if the key sets differ.

The game picks the file up by its name. No code change is needed.

The module merges its words only for the codes the game ships, and its own
`locales/` folder has `en`, `de` and `pt-br`. For a new code, calibration and
settings text falls back to English until the module repository gets a file
for that code, or you add those keys to your game file.

Locales that need CJK or right-to-left scripts need a font first, and the font
needs an entry in [docs/ASSETS.md](https://github.com/lucthesloth/KinectGame/blob/main/docs/ASSETS.md).
The default Godot font covers Latin, Cyrillic and Greek.

## Change the language in the game

Open Settings, go to Difficulty, sound and language, hold your hand on the
language tile, then on your language. The game saves the choice to
`user://settings.cfg`, section `game`, key `locale`.

Narration follows the same tables. The text-to-speech voice is picked per line
to match the language that supplied the words.

The `F1` debug overlay and the developer "scene missing" notice stay in
English on purpose.

Full details: the "Localization" section of
[ARCHITECTURE.md](https://github.com/lucthesloth/KinectGame/blob/main/docs/ARCHITECTURE.md)
and `LocalizationManager` in
[CONTRACTS.md](https://github.com/lucthesloth/KinectGame/blob/main/docs/CONTRACTS.md).
