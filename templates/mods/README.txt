Rocket Engine mods folder
=========================

Drop mods here! They load automatically at game startup.

Desktop builds:
  - One folder per mod (V-Slice mods carry a _polymod_meta.json manifest,
    Psych Engine format mods use a pack.json).
  - Mods can also be placed in the "assets/mods" folder next to the executable.
  - This folder is created automatically if missing.

Web builds:
  - Put each mod in a single .zip file named after the mod.
  - List every zip in "mods/modsList.txt", one file name per line.
    Lines starting with ";" or "#" are ignored.
  - Example modsList.txt:
        MyMod.zip
        AnotherMod.zip

Mod formats and layouts are documented in docs/INSTALLING_MODS.md.
