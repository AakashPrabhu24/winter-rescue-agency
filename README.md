# Winter Rescue Agency — Version 1 Prototype

Initial prototype upload (`version-1-prototype` branch, prepared to be merged into `main` later).

## What's in Version 1 Prototype
- **Engine:** Godot 4.8 (`GL Compatibility`)
- **Main Rescue Centre HQ:** Replaced the generic HQ main office and plinth with the custom concrete-panel **`jp_rescue_centre.glb`** (`JP_Duplex_Villa`), complete with baked panel seams, dark glass curtain walls, mullions, balcony railings, twin wood doors, lavender planter box, trimesh collision, and the crimson `WINTER RESCUE HQ` sign.
- **HQ Compound Cleanup:** Removed the 3 flanking generic HQ side buildings (`CommandAnnex_West`, `QuonsetHangar_West`, `GarageBay_East`) so the compound pad stays open around the rescue centre, vehicles, and helipads.
- **World Building Replacements (58 total):** Replaced 10 `HillHome_*`, 32 `Town_Home_*`, 9 `Town_*_Comm*`, and 6 `Outpost_*` generic buildings via `scripts/world_buildings.gd` + `data/building_replacements.json` (with residential models prioritized and businesses kept minimal: only 1 diner and 2 small stores).
- **Scale:** All new building models are exported at **1.15× game scale** to fit the `1.80 m` `Swat.glb` player character and third-person camera (`~2.4–2.6 m` doorways).

## Note on Large Files (Git LFS)
`assets/worlds/winter_rescue_world_large.glb` (`107.8 MB`) exceeds GitHub's standard 100 MB limit and is tracked with **Git LFS**. After cloning, run:
```bash
git lfs install
git lfs pull
```

## Controls
- **Move:** `WASD` | **Sprint:** `Shift` | **Crouch:** `Ctrl` | **Jump:** `Space`
- **View:** `V` or `Tab` (1st / 3rd person) | **Menu:** `Esc`
- **Playable Roles:** `[1]` SWAT (All Weaponry) | `[2]` Businessman (`FireBrigade` and `Medic` removed)
- **Zones:** `[F1]` HQ | `[F2]` Town | `[F3]` Pass | `[F4]` Waterfall | `[F5]` Factory | `[F6]` Bridge
