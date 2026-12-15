# ForeverFX

Repository: https://github.com/brianodeen/wowforeveraddon

A customizable, JSON-driven combat sound, floating text, and visual effects addon for **World of Warcraft: Forever** (`## Interface: 16001`).

Edit simple JSON files to define your own sounds, captions, colors, fonts, icons, and streak animations — then run one build command to test locally in WoW or package a release zip for CurseForge, Wago Addons, and WoWInterface.

---

## Features

- **No-Lua Customization via JSON:** Configure every combat action (`crit`, `small`, `hurt`, `kill`, `dodge`, `death`, `milestone`, `streak`) in `config/packs/<pack>/actions/*.json`.
- **Multiple Packs + Mix Mode:** Ships with four packs — `robot` (**Robot**, 80s computer/robot default pack), `cat` (**Cat**, cute meows/purrs/hisses, `Bubblegum Sans` font, and 3 AM Zoomies streak sprite), `default` (**Modern**), and `arcade` (**Arcade**) — plus in-game **Mix** mode.
- **Custom Fonts & Styling:** Includes bundled SIL OFL 1.1 fonts (`PressStart2P.ttf`, `VT323.ttf`, and `BubblegumSans.ttf`), plus auto-discovery for any `.ttf`/`.otf` dropped into `assets/fonts/`. Pick fonts per action in JSON or globally in **Appearance**.
- **Hybrid Audio Pipeline:**
  - `levels` (default): `ffmpeg` peak-normalizes clips and pre-renders `20%–100%` `.ogg` volume levels so the in-game volume slider works cleanly.
  - `direct`: Copies raw `.ogg`/`.mp3` files directly (converting `.wav` if needed) for minimal addon size, controllable via WoW's sound channels (`Master`, `SFX`, `Dialog`, `Ambience`).
  - Individual clips can also set `"mode": "direct"` in JSON.
- **WoW: Forever Engine Support:** Safely detects player crits, crit heals, killing blows, big hits taken, dodges, parries, deaths, and crit streaks without touching restricted combat log events, guarding all protected/secret values.
- **In-Game Options (`/ffx`):**
  - **General:** Volume, sound channel, pack switcher, quick test buttons, trigger toggles, cooldown sliders, crit counter, and live preview.
  - **Sounds:** Browse and toggle individual clips or groups, preview clips, and set tanking clips to Dodge / Parry / Both.
  - **Appearance:** Override font family, global text scale (`0.50x–2.00x`), and outline style across all packs.
  - **Position Editor (`/ffx move`):** Drag floating text anchors (`Crit`, `Hurt`, `Tanking`, `Kill`) anywhere on screen.

---

## Project Layout

```text
config/
  addon.json              # Addon name, slash command, version, CurseForge/Wago IDs, audio mode
  fonts.json              # Built-in WoW fonts + auto-discovery of assets/fonts/
  packs/<pack>/
    pack.json             # Pack metadata, accent color, and clip groups
    actions/*.json        # Per-action style, captions, triggers, and clips
assets/
  fonts/                  # Drop custom .ttf / .otf fonts here
  sounds/<pack>/<action>/ # Drop .ogg / .mp3 / .wav clips here
  textures/               # Icon.tga, spark.tga, custom icons & flipbook sprite sheets
src/                      # Clean-room WoW Lua modules
tools/
  build.py                # Validate, process audio, generate Manifest.lua & .toc, install, zip
  generate_samples.py     # Optional helper to regenerate starter sample .ogg & .tga assets
```

---

## Quick Start

### 1. Rename & Personalize Your Addon
Edit `config/addon.json`:
- Change `"name"`, `"title"`, `"author"`, `"slashCommand"` (e.g., `"/myfx"`), and `"savedVariables"` (e.g., `"MyFXDB"`).
- Add your `"curseProjectId"`, `"wagoId"`, or `"wowiId"` when ready to publish.

### 2. Add Your Own Sounds, Text, and Fonts
- **Sounds:** Drop `.ogg`, `.mp3`, or `.wav` files into `assets/sounds/<pack>/<action>/` (e.g. `assets/sounds/default/crit/`). Any file dropped there is auto-discovered if `"autoDiscoverFolder": true`, or you can declare exact labels, captions, colors, and groups in `config/packs/<pack>/actions/<action>.json`:

```json
{
  "file": "my_big_crit.ogg",
  "label": "My Big Crit",
  "caption": "OBLITERATED!",
  "color": [1.0, 0.3, 0.8],
  "group": "core",
  "enabledByDefault": true
}
```

- **Fonts:** Drop any `.ttf` or `.otf` file into `assets/fonts/` and reference its lowercase filename stem (e.g. `"my_font"`) in `"style": { "font": "my_font" }` or select it in-game under `/ffx` → **Appearance**.
- **Textures / Flipbooks:** Place 32-bit uncompressed RGBA `.tga` textures (power-of-two dimensions) in `assets/textures/` and reference them via `"icon"`, `"accentIcon"`, or `"sprite"`.

### 3. Build & Install to WoW: Forever
Run from the project root (requires Python 3.10+ and `ffmpeg` on `PATH` for `"levels"` mode):

```powershell
# Validate JSON configs and asset paths
python tools/build.py --validate

# Build and install straight to your WoW _forever_\Interface\AddOns folder
python tools/build.py --install

# Or build in direct audio mode (no volume-level copies)
python tools/build.py --direct --install
```

Then in World of Warcraft: Forever, type `/reload` and `/ffx` (or `/ffx crit`, `/ffx move`, `/ffx streak`).

---

## Publishing to CurseForge, Wago & WoWInterface

### Option A: Manual Zip Upload
```powershell
python tools/build.py --clean --zip
```
Upload the generated archive at `dist/<AddonName>-<version>.zip` to CurseForge, Wago Addons, or WoWInterface.

### Option B: Automated Release via GitHub Actions
1. Push your changes to `https://github.com/brianodeen/wowforeveraddon`.
2. Add your project IDs to `config/addon.json` (`curseProjectId`, `wagoId`, `wowiId`).
3. In your GitHub repo (`brianodeen/wowforeveraddon`) **Settings → Secrets and variables → Actions**, add:
   - `CF_API_KEY` (CurseForge API token)
   - `WAGO_API_TOKEN` (Wago Addons API token, optional)
   - `WOWI_API_TOKEN` (WoWInterface API token, optional)
4. Tag a release and push (or run **Actions → Release Addon → Run workflow** with `dry_run` checked first to test):
   ```bash
   git tag v0.1.0
   git push origin v0.1.0
   ```
   The workflow in `.github/workflows/release.yml` automatically builds the addon and publishes it via `BigWigsMods/packager@v2`.
