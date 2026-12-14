# Football Rivals

A third-person 3v3 mobile football prototype built with Godot 4.3 Mobile renderer.

## Gameplay foundation
- Third-person follow camera behind the controlled footballer.
- Analog movement stick, sprint, charged shot, pass, tackle and player switching.
- 3v3 match with striker, support and goalkeeper roles; teammate spacing and keeper reactions.
- Ball physics, close-control dribble assist, pass targeting, shots and goal detection.
- Stadium bowl with batched instanced geometry, low-cost silhouette crowd, grass shader, pitch markings and netted goals.
- Static stadium boxes grouped into material-based MultiMeshes to reduce draw calls.
- Per-player soft contact shadows instead of six real-time shadow maps.
- Adaptive mobile render scale (starts at 0.78 and scales down/up based on measured FPS).
- High-detail animated model for the human-controlled player; lower-detail animated LOD for five AI players.
- Mobile target is 30 FPS; AI animation updates are throttled and expensive glow/fog/realtime shadows are disabled.
- Fictional club identities: Northbridge Athletic vs Riverside Rovers.

## Player assets and licensing
The match player model is Avery Cole, a fictional player, from the CC0 1.0 character asset set in ArjunD717/Web-Based-Football-Game. The source commit is pinned in scripts/fetch_assets.sh. The imported match model includes a 53-bone rig and 15 animation clips (idle, jog, dribble, sprint, pass, shoot, tackle, header, volley, celebration and goalkeeper dives). Run:

\`bash scripts/fetch_assets.sh\`

This project does not currently include licensed real-world player likenesses, club badges or official kits. Those require appropriate rights; the current squad names and visual identities are fictional.

## Build and test
- Open \`project.godot\` with Godot 4.3.
- Install Android export templates and Android SDK/JDK.
- Run \`bash scripts/fetch_assets.sh\` before opening/exporting the project.
- GitHub Actions imports the project, validates its scripts, checks animation availability, simulates analog movement and verifies that tactical AI moves at least one opponent.
- Android debug APK is built by the \`Android debug APK\` workflow.

## Current scope and limitations
This is a playable local 3v3 vertical slice, not a finished commercial football simulation. The online manager is still a networking scaffold and no public match server is configured. The character asset is a single reusable fictional player model with team-colour material variants; it is not a library of unique real-player likenesses.

The build size is content-led. Do not pad the APK with unused files to reach an arbitrary size. A 200 MB class release needs additional original/licensed player models, stadiums, animations, commentary, crowd and match audio, UI art and QA-verified content packs.
