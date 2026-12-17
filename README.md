# FC_Sim

FC_Sim is a Godot 4.7.1 game client integrating the Open Football Rust simulation core in-process through GDExtension. The target runtime does not require a separately launched HTTP server.

## Project structure

- `project.godot` — Godot project configuration.
- `scenes/main.tscn` — editable native-engine status screen.
- `scripts/main.gd` — loads the native GDExtension.
- `native/` — Rust GDExtension adapter crate and Windows build helper.
- `fc_sim_native.gdextension` — native library manifest.
- `vendor/open-football` — pinned upstream Open Football source.
- `docs/NATIVE_INTEGRATION.md` — serverless architecture and next integration steps.

## Requirements

- Windows 10 or later
- Godot 4.7.1
- Git
- Rust stable toolchain with Cargo

## First setup

Clone with submodules:

```bat
git clone --recurse-submodules https://github.com/nexthsy100/FC_Sim.git
cd FC_Sim
```

For an existing clone:

```bat
git submodule update --init --recursive
native\build_windows.bat
```

Then open the project in Godot 4.7.1. The native extension is loaded by the Godot client; no server process is started.

## Versioning

- FC_Sim project version: see [`VERSION`](VERSION).
- Component versions, pinned upstream revision, and data baseline: see [version policy](docs/VERSION.md).
- Release history: see [CHANGELOG.md](CHANGELOG.md).

## Upstream source and license

Open Football is pinned as a Git submodule at
`3e0766d26cab3bf959e1e5d5b5c2307ba545ed14`.
Its Apache-2.0 license and copyright notices must be preserved.

## Current status

The GDExtension scaffold links the upstream `core` crate and exposes a native
load probe. The world/session adapter, match stepping, data bridge, and match
renderer are not complete yet. See [native integration](docs/NATIVE_INTEGRATION.md).
