# Visual and performance research notes

Date: 2026-12-14

## Scope and licensing boundary

eFootball, EA SPORTS FC Mobile and Dream League Soccer are commercial games. Their proprietary gameplay code, player likenesses, official club badges, kits, stadium branding and extracted game assets are not treated as reusable source. This project uses them as visual references only.

Public official pages:
- eFootball: https://www.konami.com/efootball/en-us/
- EA SPORTS FC Mobile: https://www.ea.com/games/ea-sports-fc/fc-mobile
- Dream League Soccer: https://www.ftgames.com/dream-league-soccer/

The current reusable character model is a fictional player asset from:
- https://github.com/ArjunD717/Web-Based-Football-Game
- Pinned source commit: 24f26bcd29d09d375867f1f9174e2d7bedf12dbb
- The upstream asset README identifies the character asset set as CC0 1.0.
- The match model has a 53-bone rig and 15 animation clips. A lighter mesh variant has the same animation set.
- It is not a real footballer likeness and does not grant rights to real players or clubs.

Godot rendering references:
- MultiMesh overview: https://docs.godotengine.org/en/4.3/tutorials/performance/using_multimesh.html
- 3D performance guide: https://docs.godotengine.org/en/4.3/tutorials/performance/optimizing_3d_performance.html
- Visibility ranges / HLOD: https://docs.godotengine.org/en/4.3/tutorials/3d/visibility_ranges.html

## What the visual references teach us

### eFootball
Use the broadcast-style proportions as a reference: the camera should show enough of the pitch to read passing lanes, but keep the controlled player large enough to read body direction and ball contact. The stadium should frame the pitch rather than dominate it. Turf and kits should have restrained colors so the ball and players remain easy to distinguish.

### EA SPORTS FC Mobile
Treat mobile readability as a separate design constraint. Action buttons must have stable touch targets, the movement stick must be easy to reach, and camera framing must not hide the ball or opponent pressure. Expensive effects should be optional rather than permanently enabled on every device.

### Dream League Soccer
The useful lesson is not to reproduce its assets. It is that a simpler rendering style can still look coherent when the camera, player scale, kit contrast, pitch markings, stadium proportions and HUD all follow one visual system.

## Problems observed in Football Rivals

The supplied device screenshot showed approximately 16 FPS and these visible issues:
- The pitch was too bright and uniform, with little turf character.
- Stands were built from many separate rectangular mesh nodes and read as stacked blocks.
- The spectator MultiMesh used capsule shapes, making the crowd resemble colored pegs.
- The touchline advertising label could be seen mirrored from the gameplay camera.
- The controlled player was too small in frame.
- The game was already drawing multiple animated skeletal players on a mobile device.

## Changes applied in this pass

1. Static box geometry is queued by material and emitted as a small number of MultiMeshes. This cuts scene-node and draw-call overhead without deleting the stadium.
2. The crowd uses a single quad silhouette mesh with per-instance color, instead of capsule spectators.
3. The pitch uses a small procedural shader for subtle mowing bands and fine variation; it does not generate a large NoiseTexture at runtime.
4. Player contact is indicated with a soft transparent ground shadow instead of six real-time shadow maps.
5. The camera is closer, with a narrower field of view, and can still be orbited by dragging the right side of the screen.
6. Mobile 3D render scale starts at 0.78 and adapts according to measured FPS. The game targets 30 FPS; it reduces resolution when performance falls and slowly restores it when headroom returns.
7. AI animation advancement is reduced to roughly 12 updates per second, while the controlled footballer remains fully updated.
8. Team-color assignment uses material names plus the source material's base color as a fallback.

## What must still be measured on a real phone

Headless CI cannot produce a meaningful Android GPU frame-rate result. It validates import, animation availability, movement, AI and bounds only. The adaptive scale is intended to help, but the user's phone must be used to confirm the actual FPS and image quality. If the game remains below 25 FPS at the minimum scale, the next step is to reduce stadium fill-rate, simplify the player rig, or use a lower-cost rendering backend rather than adding more effects.

## Sources and implementation links

- Main project: https://github.com/hazvreti-arch/football-rivals
- Player source/asset: https://github.com/ArjunD717/Web-Based-Football-Game/tree/24f26bcd29d09d375867f1f9174e2d7bedf12dbb/assets/characters
- eFootball official: https://www.konami.com/efootball/en-us/
- FC Mobile official: https://www.ea.com/games/ea-sports-fc/fc-mobile
- Dream League Soccer official: https://www.ftgames.com/dream-league-soccer
