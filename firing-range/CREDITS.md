# Credits

Every third-party asset used in the game is listed here with its source and license.

## Assets

None from third parties.

- **Geometry:** original to this project, built in-engine. Original greybox scenes remain as the low-detail fallback.
- **Milestone 23 models:** original procedural low-poly geometry in `visuals/detail_geometry.gd`: chamfered weapon hardware, ventilated handguards, cylindrical barrels, helmets/visors, vests/pouches, limb pads/gloves/boots, reinforced crates and hooped barrels. Models are baked from primitive meshes; no third-party model, texture or asset pack is used. Source: this repository. Rights/license: project-original; repository-wide license remains TBD.
- **World surfaces and markings:** original procedural concrete/seam shader and code-built architectural/team markings. No texture files or normal maps are used.
- **Sound effects:** placeholder gunshots, melee swishes, explosions, clicks, impact ticks, steel rings and hit / armor-break / kill confirmation chirps are synthesised at startup from noise and sine tones by `weapons/effects/sfx_factory.gd`. Melee swishes use filtered noise with a smooth sine envelope; explosions use the gunshot noise / falling-thump synthesis. Confirmation chirps use swept sine tones with an inharmonic overtone; steel rings use decaying tones. They are original to this project; no recordings or samples are used.

## Tooling (not shipped in the game)

- [GUT 9.7.1](https://github.com/bitwes/Gut) by Butch Wesley, MIT. Unit test framework, vendored in `addons/gut/`.

The 3.5× hybrid optic uses an original shortened primitive tube model and an original procedural etched reticle / scope housing. Its experimental lens mask is an original shader; no external art is used.
