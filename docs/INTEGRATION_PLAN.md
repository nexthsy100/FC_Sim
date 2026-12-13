# FC_Sim integration plan

## Current architecture

- Godot 4.7.1 is the native client and presentation layer.
- Open Football is retained as a separate Rust codebase at `vendor/open-football`.
- The initial client starts the Rust server and opens its local web interface.
- The bridge script is a small HTTP boundary; it does not duplicate simulation rules in GDScript.

## Pinned upstream source

- Repository: https://github.com/ZOXEXIVO/open-football
- Upstream branch checked: `master`
- Pinned commit: `3e0766d26cab3bf959e1e5d5b5c2307ba545ed14`
- Keep the upstream Apache-2.0 license and copyright notices intact.
- Record FC_Sim-specific changes separately; do not silently rewrite upstream attribution.

## Setup on Windows

1. Install Git.
2. Install Rust stable with rustup (including Cargo).
3. Clone FC_Sim with submodules:
   `git clone --recurse-submodules https://github.com/nexthsy100/FC_Sim.git`
4. If the repository was cloned without submodules:
   `git submodule update --init --recursive`
5. Open the repository folder in Godot 4.7.1 and run the project.
6. Press **시뮬레이션 서버 실행**. The upstream server is expected to listen on port 18000.

## Integration phases

### Phase 1 — project foundation
- Godot project and editable launcher scene.
- Rust source tracked as a pinned Git submodule.
- Local server process launch and basic HTTP reachability check.

### Phase 2 — API contract discovery
- Inspect upstream Axum routes, request/response models, authentication, and error behavior.
- Add typed Godot data models and API methods based on real upstream contracts.
- Do not invent endpoints or assume that the web UI routes are JSON APIs.

### Phase 3 — game data
- Map competitions, clubs, squads, players, tactics, fixtures, and standings.
- Keep upstream data and FC_Sim presentation-specific data clearly separated.
- Add reproducible import/export fixtures and schema-version handling.

### Phase 4 — native match presentation
- Determine which match engine outputs are available and at what simulation cadence.
- Implement a Godot pitch scene with editable player markers, ball, camera, and match clock.
- Connect match events and player positions only after the upstream data contract is verified.
- Keep simulation authoritative in Rust unless a deliberate architecture decision changes this.

### Phase 5 — validation
- Build and test the Rust workspace.
- Run Godot headless project validation.
- Test server startup, API reachability, graceful shutdown, and failure states.
- Add repeatable Windows scripts and record exact commands/results.

## Current limitations

This is a starter client, not a completed football game. The launcher and bridge scaffold do not yet provide a native 2D/3D match renderer, live player coordinates, tactical controls, or a career UI. Those require inspection and implementation against the actual upstream engine and API.
