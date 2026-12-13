# Open Football API discovery

This document records routes verified in the pinned upstream source commit
`3e0766d26cab3bf959e1e5d5b5c2307ba545ed14`. It is a source-level inventory,
not a claim that the server has been built or run locally.

## Confirmed server behavior

- The Axum server binds to `0.0.0.0:18000`.
- The root route `GET /` redirects to a language-prefixed web page.
- The date endpoint `GET /api/date` returns JSON with `date`, `time`, and `iso`.
- The date endpoint returns the current world date when a world is loaded, otherwise UTC time.

## Confirmed API routes

| Method | Path | Source-level purpose |
|---|---|---|
| GET | `/api/date` | Current simulation date |
| GET | `/api/game/create` | Acknowledge game/session creation |
| POST | `/api/game/process` | Start/process world simulation |
| GET | `/api/game/processing` | Read simulation processing status |
| POST | `/api/game/cancel` | Cancel processing |
| GET | `/api/match/{match_id}/metadata` | Match metadata |
| GET | `/api/match/{match_id}/chunk/{chunk_number}` | Match data chunk |

The launcher currently uses only `GET /api/date` as a basic HTTP/JSON
connectivity check. No simulation-changing endpoint is called by the launcher.

## Integration rules

1. Inspect the handler and its request/response structs before adding a Godot API call.
2. Preserve numeric IDs and enum values exactly; do not derive them from display labels.
3. Treat match metadata and match chunks as separate resources. Inspect chunk ordering,
   compression/encoding, and timing before implementing playback.
4. Do not call `/api/game/process` automatically at client startup. It changes simulation
   state and must be behind an explicit user action.
5. Add fixtures from actual upstream responses before building typed GDScript models.
6. If an endpoint is not listed in the source, do not assume it exists.

## Source files inspected

- `src/web/src/lib.rs` — server bind address and startup.
- `src/web/src/routes.rs` — root redirect and route composition.
- `src/web/src/date/routes.rs` and `src/web/src/date/current_date.rs` — date API.
- `src/web/src/game/routes.rs` — game process API route registration.
- `src/web/src/match/routes.rs` — match metadata and chunk route registration.
