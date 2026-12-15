Custom Fonts Directory
======================

Drop any TrueType (.ttf) or OpenType (.otf) font files into this folder!

When `autoDiscoverFolder` is `true` in `config/fonts.json`, the build script
(`python tools/build.py`) will automatically:
1. Bundle every `.ttf` / `.otf` file in this folder into your addon's `fonts/` directory.
2. Register each font in `Data/Manifest.lua` so you can pick it inside WoW under
   `/ffx` -> Appearance -> Font, or reference its font ID (the lowercase filename stem)
   in any action JSON file (`"font": "myfont"`).
