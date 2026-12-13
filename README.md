# FC_Sim

FC_Sim is a Godot 4.7.1 client project being built around the Open Football simulation engine.

## Project structure

- `project.godot` — Godot project configuration.
- `scenes/main.tscn` — editable launcher scene.
- `scripts/main.gd` — launcher and local server process controls.
- `scripts/open_football_bridge.gd` — initial HTTP bridge scaffold.
- `vendor/open-football` — pinned Open Football Rust submodule.
- `docs/INTEGRATION_PLAN.md` — architecture, setup, and staged integration plan.

## Requirements

- Windows 10 or later
- Godot 4.7.1
- Git
- Rust stable toolchain with Cargo

## First setup

Clone the repository including its pinned engine source:

```bat
git clone --recurse-submodules https://github.com/nexthsy100/FC_Sim.git
cd FC_Sim
```

If the repository was already cloned without submodules:

```bat
git submodule update --init --recursive
```

You can also run `setup_submodule.bat` from the repository root.

Open the folder in Godot 4.7.1 and run the project. Use **시뮬레이션 서버 실행** to start the upstream Rust server, then **웹 관리 화면 열기** to open its local interface.

## Upstream source and license

Open Football is included as a Git submodule, pinned to commit
`3e0766d26cab3bf959e1e5d5b5c2307ba545ed14` from
https://github.com/ZOXEXIVO/open-football.

The upstream project is licensed under Apache-2.0. Its license and copyright notices must be preserved when distributing or modifying the upstream source. FC_Sim-specific code is maintained separately.

## Current status

The repository now contains the Godot client foundation and a pinned upstream engine reference. This is not yet a finished football game: native match rendering, typed API integration, tactics UI, and career screens remain to be implemented against verified upstream API contracts. See [the integration plan](docs/INTEGRATION_PLAN.md).
