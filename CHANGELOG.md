# Rescue Agency — Changelog

All notable changes and upgrades from `version-1-prototype` (`7c376b9`) to `version-2`.

## [Version 2] — 2026-12-20

### Vehicles & Traffic Overhaul
- **Primary Player Vehicle — Kia Pickup Truck (`scripts/rescue_car.gd`, `scenes/RescueCar.tscn`):**
  - Replaced the legacy player SUV model with the **Kia pickup** from `generic_passenger_car_pack` (`CC-BY-4.0`, Comrade1280) via `CarPackFactory.build_car_rig("pickup", false)`.
  - Fixed inverted `W`/`S` driving controls (`W` drives forward along `-Z`, `S` brakes/reverses).
  - Tuned suspension (`stiffness=42`, `damping_compression=2.8`, `damping_relaxation=3.6`, low center of mass) to eliminate bouncing.
  - Added **1st-person Cockpit Cam** (`C`/`V` toggle) with clamped head-look (`±75°` yaw, `±35°` pitch), hidden driver head mesh, and tinted transparent windshield glass override for clear visibility over the hood.
  - Upgraded **3rd-person Chase Cam** with world-only `SpringArm3D`, mouse orbit, auto-centering, and speed-reactive FOV (`68°–84°`).
  - Configured split chassis/cab collision hulls leaving the rear pickup bed physically open, plus a **toggleable hinged tailgate (`[T]`)** when standing behind the truck.
- **Car Pack Audit & Alignment (`scripts/car_pack_factory.gd`):**
  - Removed leftover `rescue_car.glb` reference from `RescueCar.tscn` and placeholder `BoxMesh` headlight/taillight slabs from AI cars.
  - Fixed `coupe` yaw alignment (`107.68°`) and added `_transformed_mesh_aabb()` for tight vertex-based collision hulls across all 10 variants (`sedan`, `suv`, `pickup`, `hatchback`, `minivan`, `offroad`, `compact`, `coupe`, `sport`, `wagon`).
- **Physics-Based AI Traffic (`scripts/ai_traffic_car.gd`, `scripts/world_population.gd`):**
  - Replaced legacy ground vehicles (18 groups) with `generic_passenger_car_pack` models.
  - Rebuilt traffic into **28 physics-based `VehicleBody3D` cars** across **6 distinct `Path3D` road loops** with strict right-hand-drive lane separation (zero head-on deadlocks), `>= 18 m` spawn spacing, forward lane-corridor obstacle braking, and anti-deadlock yield/stuck recovery.
- **Road Barriers & Legacy Asset Cleanup:**
  - Stripped **1,632** road-blocking curb triangles from `TownCurbs_All` across all 16 town intersections and road ends, rebuilding `TownCurbs_All_ColBody` while keeping **7,464** outer sidewalk curb triangles.
  - Clipped **358 MainPass + 169 EastRamp** junction-blocking guardrail triangles at the highway Y-junction and rebuilt their colliders.
  - Disabled collision on `RoadBerm_HQ_DrivewayRamp` and `RoadBerm_Road_HQ_To_Highway`.
  - Removed **26 legacy baked static `AW101` / `Model_RescueHeli_*` nodes** from the HQ helipad while keeping the playable `RescueHeli` (`Flight Care 2`) intact.
  - Removed `FireBrigade.glb` and `Medic.glb` character models/references; kept `SWAT` and `Businessman` playable (`[F7]` / `[F8]`).

### Truck-Bed Cargo & 30-Model Tool/Weapon System
- **Imported All 30 `.glb` Models** from *Weapons Pack 002 – In Case of Zombies* into `res://assets/tools_weapons/` (`scripts/item_catalog.gd`):
  - **Rescue & Clearing Tools (10):** `Axe`, `Chainsaw pole`, `Spade`, `Pickaxe`, `Sledge Hammer`, `Crowbar`, `Wrench` (repairs Kia pickup), `Pitchfork`, `Poker`, `Sickle`.
  - **Defensive Shields (3):** `Police Shield`, `Stop Sign Shield`, `Garbage Lid Shield`.
  - **Melee (6):** `Baseball Bat`, `Pipe`, `Police Baton`, `Dagger`, `Hunters Knife`, `Machete`.
  - **Throwable / Heat (1):** `Gasoline Bomb` (parabolic throw arc, creates timed `FireMeltZone` flames + `OmniLight3D`).
  - **Firearms (7) & Ammo (3):** `Revolver`, `Shotgun`, `Shotgun Double Barrel`, `Shotgun Serrated`, `Rifle`, `Rifle-yyW7pc4MG0`, `Sniper` (with scoped overlay on `RMB`), plus `Pistol Ammo`, `Ammo Shotgun`, and `Ammo Sniper`.
- **Anti-Jitter Truck-Bed Cargo (`scripts/pickupable_item.gd`, `scripts/rescue_car.gd`):**
  - Every item is a `RigidBody3D` with continuous collision detection, highlight overlay, and close-range `[E] Pick Up` tag.
  - Dropping/placing (`[F]` or throwing into `BedCargoZone`) smoothly stabilizes items into 9 stacked cargo slots locked to the Kia chassis so they ride bump-free over hills and bridges without jitter.
- **Item Controller & HQ Gear Rack (`scripts/item_controller.gd`, `scripts/hq_gear_rack.gd`):**
  - 9-slot rounded hotbar (`1–9` / mouse wheel) with procedural 1st-person viewmodel animations (equip, idle sway, walk bob, swing, recoil, muzzle flash, ADS/Sniper scope, shield block, reload/rev).
  - Controls: `[LMB]` use/fire/auto/saw, `[RMB]` ADS/scope/block, `[R]` reload/rev, `[G]` drop, `[Q]` charged throw with trajectory arc preview, `[E]` pick up, `[F]` place in truck bed, `[T]` toggle tailgate.
  - Spawned an organized **HQ Gear Rack** beside the Kia pickup holding all 30 physical items.

### Endless 10-Mission RNG System & 3D Blender Scenarios
- Exported **`M01.glb`–`M10.glb`** directly from `winter_rescue_world_updated.blend` (`08_Mission_Scenarios/*`) into `res://assets/models/missions/` and copied `data/missions_manifest.json` + 20 rendered day/dusk preview PNGs into `res://assets/missions/previews/`.
- Added **`scripts/mission_generator.gd`** (1:1 port of the endless progression engine):
  - Fisher-Yates non-repeating 10-mission deck with wave-boundary anti-repeat.
  - Continuous difficulty scaling (`LVL 1 → ∞`): capped `fog_multiplier` (`0.85×–2.40×`), `wind_strength` (`0.60–2.50`), `avalanche_chance` (`0%–95%` / `100%` ambush), `time_limit_sec` (`240s–75s`), and ₹ payouts.
  - **Wave 2+ paired combos (`Mission A × Mission B`)** and **Wave 3+ guaranteed `DOUBLE_SIGNAL`** 2-victim chain rescues.
  - Persistent progress saved to `user://mission_progress.json`.
- Added **`scripts/mission_manager.gd`** wiring live weather (`BLIZZARD`, `NIGHT_SQUALL`, `BLACK_ICE` tire grip reduction, `AVALANCHE_AMBUSH` falling snow boulders + dust plume, `RADIO_BLACKOUT` / `THERMAL_GLITCH`), pulsing SOS beacon pillar, bottom-left SOS preview toast, and `[U]` Dispatch Command Board (`[F9]` quick dispatch, `[J]` warp to SOS, Wave 2 Demo button, Reset).

### Atmosphere, Post-Processing, Foliage & Lighting
- **20-Minute Day/Night Cycle (`scripts/day_night_system.gd`, `shaders/day_night_sky.gdshader`):**
  - 10 min Day + 10 min Night with golden-hour/evening/aurora transitions, camera-centered `SkySphere` (fixed far-clip octagon hole), dynamic night lamps, and shaded AI rim highlights.
  - Enabled `ACES` tonemapping, `SOFTLIGHT` HDR glow/bloom, color grading adjustments, `fog_aerial_perspective`, and `fog_sun_scatter`.
- **5-Layer Atmospheric FX (`scripts/atmosphere_fx.gd`, `shaders/post_process_grade.gdshader`, `shaders/valley_mist.gdshader`):**
  - Procedural soft radial alpha particles (no black square edges): `SnowMid`, `SnowPowder`, `GroundSpindrift`, `AmbientDustMotes`, and 12 drifting `ValleyMistBanks`.
  - Full-screen GL Compatibility post-processing overlay with adaptive vignette, wind-swept edge frost, directional light wash, film grain, avalanche impact flash, and radio/thermal glitch scanlines.
- **White Alpine Grass & Foliage (`scripts/winter_foliage.gd`, `shaders/white_grass.gdshader`):**
  - Spawned **6,511 white grass tufts**, **965 frosted flower clusters**, and **553 winter shrubs** via GPU `MultiMeshInstance3D` with wind-wave vertex sway synced to storm wind (strictly excluding roads, intersections, HQ pad, and helipads).
- Disabled shadow casting on `HQ_PerimeterFence` to remove dark shadow diamonds near the HQ helipad.

### UI, Minimap, Name Tags & Interiors
- **Rounded Frosted-Glass In-Game HUD (`scripts/ui_theme.gd`, `scripts/game_world.gd`, `scripts/fps_player.gd`, `scripts/mission_manager.gd`):**
  - Added `make_rounded_glass()`, `make_rounded_pill()`, `make_rounded_progress_bar()`, and `style_rounded_button()` helpers while keeping the main menu sharp and styled to reference.
  - Updated all in-game cards, bars, modifier chips, and modals; widened the bottom-right vehicle telemetry card to `344px` to eliminate text clipping.
- **HUD Minimap (`scripts/hud_minimap.gd`):**
  - Bottom-left rounded orthographic `SubViewport` minimap with North (`N`) compass label, color-coded blips (`HQ`, `Kia Pickup`, `Rescue Heli`, active `SOS`), and **`[M]`** expand toggle.
- **World-Space 3D Name Tags (`scripts/world_name_tag.gd`, `scenes/WorldNameTag.tscn`):**
  - Crisp translucent rounded billboard pills with smooth distance fade and live distance counters for landmarks, vehicles, HQ Gear Rack, randomized NPCs, and close-range (`< 4 m`) dropped/bed items.
- **Walkable HQ Interior & Pause/Cursor Safety (`scripts/hq_interior.gd`, `scripts/cursor_guard.gd`, `scripts/pause_menu.gd`):**
  - Walkable lobby, briefing area, and garage access with collision fixes so the doorway is completely open, plus `CursorGuard` + `RescuePauseMenu` so the cursor never gets stuck in menus.

