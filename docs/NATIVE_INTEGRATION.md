# Native Rust integration (serverless direction)

## Decision

FC_Sim is moving from the local HTTP-server architecture to an in-process Rust
GDExtension. The Godot client will own presentation and input; Rust remains the
authoritative simulation implementation.

## Current implementation step

- Added an isolated Rust cdylib crate under `native/`.
- The crate uses `godot-rust` / GDExtension and links the upstream
  `vendor/open-football/src/core` crate directly.
- Added a Windows debug build helper and a `.gdextension` manifest.
- The HTTP launcher is being retired from the primary startup path.

This is an integration scaffold, not yet a complete simulation adapter.
The extension currently exposes a load/status probe. It does not yet create
or advance a football world, return match frames, or replace every web-layer
feature.

## Why the upstream web crate is not embedded

The upstream `web` crate is an Axum HTTP application. Embedding it would keep
the server dependency and is contrary to the serverless goal. The extension
therefore links the upstream `core` simulation crate, while data loading,
world construction, scheduling, and match stepping are being mapped to a
small native API.

## Build on Windows

1. Install Rust stable and Cargo.
2. Initialize the upstream submodule:
   `git submodule update --init --recursive`
3. Run `native\\build_windows.bat`.
4. Open the project in Godot 4.7.1.

The helper builds the extension only. The first successful build still needs
to be followed by a Godot load test. Do not treat the scaffold as validated
until both steps pass.

## Next engineering gates

1. Inspect and expose the upstream database and world constructors.
2. Define a stable Godot-facing data contract for clubs, squads, players,
   fixtures, and match snapshots.
3. Add a native simulation session object with create/load/advance/query APIs.
4. Add deterministic smoke tests around world creation and one match.
5. Render snapshots in editable Godot scenes; keep match rules in Rust.
6. Remove obsolete HTTP launcher code after native parity is established.

## Licensing

The upstream Open Football Apache-2.0 license and notices remain intact in
the Git submodule. The godot-rust binding is a separate dependency; preserve
its license obligations when distributing the extension.
