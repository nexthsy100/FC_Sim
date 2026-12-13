# FC_Sim integration plan

The project is transitioning to an in-process Rust GDExtension. The HTTP/Axum
server is no longer the target runtime architecture.

- Godot 4.7.1 owns UI, input, and rendering.
- The upstream Open Football `core` crate remains authoritative for simulation.
- A Rust GDExtension adapter exposes simulation operations directly to Godot.
- The upstream `web` crate is not embedded because it is an HTTP application.

Pinned upstream source: `3e0766d26cab3bf959e1e5d5b5c2307ba545ed14`.
Preserve its Apache-2.0 license and notices.

See [NATIVE_INTEGRATION.md](NATIVE_INTEGRATION.md) for build instructions,
current limitations, and staged implementation gates.

## Completion gates

1. Build and load the GDExtension on Windows/Godot 4.7.1.
2. Map upstream database and world initialization APIs.
3. Expose create/load/advance/query operations through a native session object.
4. Add deterministic smoke tests for world creation and match stepping.
5. Render Rust-produced match snapshots in editable Godot scenes.
6. Remove obsolete HTTP bridge scaffolding after native parity is demonstrated.
