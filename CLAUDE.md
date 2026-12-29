# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

**星屑割草 / Starfall Survivor** — a 2D top-down survival roguelike (Vampire Survivors-like) built with Godot 4.7 + GDScript. Auto-attacking weapons, build-driven progression, meta progression. ~95% complete (P0 + P1 + most of P2 done).

Project Root: `D:\agentwork\games\survivor-game`

## Commands

Godot 4.7 binary lives at the project root (`Godot.exe`). All commands run from the project root.

```powershell
# Run the game (opens editor play)
.\Godot.exe --path "D:\agentwork\games\survivor-game"

# Run module self-check (headless) — verifies autoloads, scripts, scenes, input, collision layers
.\Godot.exe --headless --script scripts/verify_modules.gd

# Syntax-check a single script (headless parse)
.\Godot.exe --headless --script scripts/player/player.gd

# Export Web
.\Godot.exe --headless --export-release "Web" export/web/index.html

# Export Android APK (signed)
.\Godot.exe --headless --export-debug "Android" export/android/starfall.apk
```

There is no separate test framework or linter — `verify_modules.gd` is the closest thing to a test (run via F6 in-editor or headlessly). The GDD references "headless 全链路 (语法/冒烟/单元/集成)" verification, all done through Godot's `--script` flag running scripts that assert and call `get_tree().quit()`.

## Architecture

### Autoload Singletons (registered in `project.godot`)

| Singleton | File | Role |
|-----------|------|------|
| `EventBus` | `scripts/managers/event_bus.gd` | Pure signal hub — zero logic, no state. All cross-system communication. |
| `GameState` | `scripts/managers/game_state.gd` | **Single source of truth** for all runtime player stats + persistent mirror + difficulty config. |
| `AudioManager` | `scripts/managers/audio_manager.gd` | 4-layer audio (BGM/SFX/UI/ambience). |
| `SaveSystem` | `scripts/managers/save_system.gd` | `user://` JSON save/load with SHA256 checksum + field-level schema migration. |

### Critical Design Constraints (violating these reintroduces known bugs)

**D-1 Single Source of Truth** — All player stats that passives/buffs/meta can modify live **only** in `GameState`. `Player` exposes proxy properties (`current_health`/`max_health`/`shield_health` → getters/setters to GameState) and reads `GameState.effective_move_speed()` each physics frame. Never cache a stat on Player. `recalc_stats()` is the one function that rebuilds derived stats from base + meta + passives + affixes.

**D-2 Pause via process_mode** — Pause is `get_tree().paused = true` plus node `process_mode`, NOT a boolean flag polled in `_process`. `Main` and game objects stay `PAUSABLE` (default); UI panels (PauseMenu, LevelUp, GameOver) are set to `ALWAYS` so they keep working while paused. ESC toggle lives on PauseMenu, not Main. Restore `Engine.time_scale = 1.0` on restart/revive (death slow-mo sets it to 0.3).

**D-3 Super Weapon Synthesis** — Every weapon has `max_level = 8`. Lv7 = MAX evolution; Lv8 = super weapon, unlocked only when weapon Lv7 + its paired passive Lv5. Super-weapon stats live in the Lv8 branch of `_apply_level_stats()`, not Lv7.

**D-4 Affix Scope** — Affixes are either `scope: "weapon"` (stored on the weapon instance: crit, attack speed, local lifesteal) or `scope: "global"` (written to `GameState.affix_*` fields and applied via `recalc_stats()`: move_speed, exp, armor, global lifesteal). `add_affix()`/`remove_affixes()` handle both and must stay balanced.

**D-5 Crit Resolution** — Final crit chance = `GameState.crit_chance` (global base from 锐眼 passive + character bonus) + weapon's local `crit_chance`. Computed by `BaseWeapon.get_total_crit_chance()`. Projectiles receive the final value, never read GameState directly.

### Inheritance Hierarchies

- `BaseWeapon` (`class_name`) → all weapons. Subclasses only override `_initialize()` (base stats), `_attack()` (firing behavior), `_apply_level_stats()` (per-level values), optionally `can_synthesize_super()`. Targeting (`_find_target`) and attack timing are inherited.
- `BaseEnemy` (`class_name`) → slime/bat/skeleton/ghost. `boss_shadow_lord` is a standalone `CharacterBody2D` (not subclassed) with its own 3-phase logic.
- `Player` (`class_name`) — single class, no subclasses; character differences (`mage`/`argo`/`selene`/`little_fried_egg`) applied via `apply_character_passive()` switching on `GameState.current_character`.

### Scene Tree (main.tscn)

```
Main (Node2D, PAUSABLE) — game loop, boss timer, screen shake, camera zoom, background draw
├── Player (CharacterBody2D) + Camera2D [group:camera] + PickupArea
├── EnemySpawner
├── ObjectPool [group:projectile_pool] — pre-warmed projectile pool
├── HUD / LevelUpPanel / GameOverPanel / PauseMenu / DamageNumbers (CanvasLayer)
└── WorldEnvironment (glow) + Vignette (CanvasLayer)
```

UI is **built entirely in code** (nodes created via `new()` in `_ready`, no `.tscn` node references) to avoid missing-node breakage. Scenes (`.tscn`) are only used for Player, enemies, weapons, and menus that need editor-placed collision shapes.

### Object Pool

`ObjectPool` pre-warms scenes and provides `acquire()`/`release()`. Projectiles are pooled (`_acquire_projectile()`); enemies and gems still instantiate directly. Pooled nodes implement `reset_for_pool()` and route death animation callbacks to `release(self)` instead of `queue_free()`.

### Damage Pipeline

`BaseWeapon.get_damage_with_bonus()` → applies `GameState` damage multiplier, weapon affixes, ±10% random variance (applied **once** here only — D-8 forbids double application). Crit/split/lifesteal passed to projectile. Enemy `take_damage()` → emits `enemy_damaged`, handles reflect/knockback, calls `_die()` on zero HP. Player `take_damage()` → shield-first, then Shield Gate (break-shield micro-invincibility + knockback wave), then HP, then armor reduction, then `_die()`.

### Signal Flow (EventBus)

Systems never call each other directly. Example kill flow: enemy `_die()` → `EventBus.enemy_killed` → `Main._on_boss_killed` (achievements/unlocks), `GameState` kill streak, `HUD` updates, `ExpGem` spawner. When adding a feature, emit/connect on EventBus rather than adding cross-references.

## Key Constants

- `MAP_RADIUS = 800.0` (main.gd) — circular map boundary; player + enemies clamped to it.
- `BOSS_SPAWN_TIME = 600.0` (10 min), `TOTAL_GAME_TIME = 900.0` (15 min level-clear).
- `max_player_level = 50`, `max_weapon_slots = 6`.
- 9 physics layers: player(1), enemy(2), projectile(3), obstacle(4), exp_pickup(5), item(6), boss_body(7), boss_projectile(8), boundary(9).

## Save / Meta

Save file: `user://starfall_save.json` + `.checksum`. `SaveSystem.data` is the live dict; `GameState` mirrors the persistent fields (`total_gold`, `unlocked_*`, etc.) and is refreshed by `apply_meta_to_go_state()` at game start. `buy_upgrade()` / `unlock_character()` / `buy_skin()` mutate `data` and sync back to GameState.

## Conventions

- Scripts use `class_name` for instanced types (Player, BaseWeapon, BaseEnemy, Main, Projectile, EnemySpawner, ExpGem) so they're reachable globally and in `.tscn` files.
- `extends "res://..."` (string path) used for subclassing weapons to avoid load-order issues with `class_name`.
- Type annotations required — GDScript strict mode treats inference failures as compile errors (B-15). Use explicit `var x: Type = expr`.
- `call_deferred("add_child", node)` when adding physics/collision nodes inside physics callbacks (B-10 "flushing queries" fix).
- `VFX` (`scripts/utils/vfx.gd`) provides procedural particles/effects — prefer it over instantiating scene-based VFX.
