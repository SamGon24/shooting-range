# SHOOTER — Firing Range

An original first-person shooter built in Godot 4.7.2, with simulated projectile ballistics, nine weapons, configurable loadouts, bots, scored challenges and three match modes.

The Godot project lives in [`firing-range/`](firing-range/). Open [`project.godot`](firing-range/project.godot) and press **F5**, or run:

```sh
/Applications/Godot.app/Contents/MacOS/Godot --path firing-range
```

## Current state

- Phase 1 (milestones 1–6): movement, shooting, ballistics, targets, HUD and physics polish complete.
- Phase 2 (7–12): full arsenal, attachments, handling animations, Armory and saved loadouts complete.
- Phase 3 (13–23): controller support, optics, player health, challenges, bots, game modes, equipment, mantling/leaning, progression, Breaker Yard map selection and original procedural visual upgrades implemented. Final owner review follows automated verification.
- The owner confirms controller input and mouse settings work as intended (2026-12-29). Controller model/connection and individual rumble checks were not supplied.
- Choose **Map: Firing Range / Breaker Yard** in the main menu. The choice applies to Play, Bot Practice and Game Modes; Challenges use the range.
- **Settings → Low detail** restores the original models and grid surfaces live and saves with the other settings.

The [developer guide](firing-range/README.md) contains controls, numbered play-test checklists, tuning and verification status. [DECISIONS](firing-range/docs/DECISIONS.md) records measurements and limitations. Read [project instructions](firing-range/CLAUDE.md) for working rules and [the phase plan](CLAUDE.md) for milestone requirements.

**Verification:** 585/585 GUT tests pass. Rendered capped range and scoped stress runs hold 60 fps; see DECISIONS for uncapped results and known first-use limits.

## Technical baseline

Compatibility/OpenGL renderer, Jolt physics at 60 Hz, 1280×720 and a 60 fps cap. Target hardware: Intel MacBook Pro, i5-8259U, 8 GB RAM, Iris Plus 655. Gameplay collisions and hit zones stay independent of visual meshes. All art is original procedural geometry; credits are in [CREDITS](firing-range/CREDITS.md).

```sh
# Refresh Godot's class and asset cache after a clean checkout.
/Applications/Godot.app/Contents/MacOS/Godot --headless --path firing-range --import

# Full GUT regression suite.
/Applications/Godot.app/Contents/MacOS/Godot --headless --path firing-range -s addons/gut/gut_cmdln.gd -gdir=res://tests -gexit
```

Web export remains future work. No network service or account is required to play. License: TBD.
