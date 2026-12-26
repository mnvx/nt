# nt — technical specification

| | |
|---|---|
| Author | Nick Bunker |
| Date | 2026-12-26 |
| Status | draft, not valid for implementation. The engine changes from Unreal to Godot 4.8 with GDScript. Go stays for the city generator. The rewrite follows the test yard |
| Depth | D2 |
| Baselines applied | baseline-common.md, baseline-go.md, baseline-python.md (12-project-spec 1.27.6), with the deviations in section 14 |

## 1. Goal

`nt` is a realistic 3D simulation of a real Moscow district for the author and friends. The player drives a car, walks and enters buildings. The first version covers 1 × 1 km around улица Вилиса Лациса 33 к1. The design must let the map grow without a rewrite.

## 2. Non-goals

- No moving traffic, no pedestrians, no traffic light logic.
- No weather, no seasons, no automatic day cycle.
- No interiors other than one residential entrance and one shop. No apartments.
- No multiplayer, no missions, no money, no car damage.
- No `Smooth60` tuning. Only the switch for it exists.
- No Windows, iOS or web build. No store release.
- No code that downloads Google or Yandex maps or panoramas.
- No Go code inside the Unreal process.
- No gameplay logic in Blueprints. No fork of the engine.
- No server, no database, no Docker service.

## 3. Stack

| Part | Choice |
|---|---|
| Engine | Unreal Engine 5.9, launcher build, not built from source |
| Game code | C++, one module `Nt` |
| Blueprints | data-only subclasses and UMG widget layouts |
| City generator | Go 1.27, `cobra` v1.10.2, `qmuntal/gltf` v0.29.0, `ctessum/polyclip-go` v1.1.0, `x/sync` v0.25.0 |
| Editor import | Python of the engine, standard library and `unreal` only |
| Vehicle physics | Chaos Vehicles plugin |
| Input | Enhanced Input |
| Map streaming | World Partition with HLOD |
| Target | macOS, MacBook Air M5, 24 GB, about 489 GB free on disk |
| Xcode | 27.x, the latest version from the App Store. The Mac runs macOS 27 |
| Repository | git with Git LFS for `*.uasset`, `*.umap`, `*.glb`, `*.png` |

Facts from the [macOS requirements of Epic](https://dev.epicgames.com/documentation/en-us/unreal-engine/macos-development-requirements-for-unreal-engine), read on 2026-12-26:

- Epic recommends Xcode 26.1.1 and macOS 15 for 5.9. It says nothing about macOS 27.
- Nanite and Virtual Shadow Maps are Beta on M2 and later.
- Lumen with software ray tracing runs on M1 and later.
- Hardware ray tracing and MegaLights are Experimental.
- Epic recommends 32 GB of memory. The minimum is 16 GB.

> [!WARNING]
> AI default: Unreal Engine 5.9, released in December 2026.
> Trade-off: newer tools for AI agents, but a young release. If stage 1 fails on the Mac, use 5.8 and record it in `decisions.md`. Do not open a 5.9 project in 5.8.

> [!CAUTION]
> Unreal Engine 5.9 on macOS 27 with Xcode 27.x is not confirmed by Epic. Xcode 26.1.1 does not start on macOS 27.
> Stage 1 must first compare the installed Xcode with the version range in `Engine/Config/Apple/Apple_SDK.json`, then build and package an empty project.

> [!CAUTION]
> Unreal MCP is Experimental. Its transport and its work from a Docker container on macOS are not verified.
> No stage may depend on it. If it works, it only replaces manual clicks in the editor.

## 4. Architecture

```mermaid
flowchart TB
  subgraph sources [Open data]
    direction TB
    osm[(Overpass API<br/>OpenStreetMap)]
    dem[(AWS Terrain Tiles)]
    mly[(Mapillary)]
  end
  subgraph gen [citygen, Go]
    direction TB
    fetch[fetch] --> cache[(data/cache)]
    cache --> build[build]
    author[(district.json, cards,<br/>kits, interiors)] --> build
    build --> out[(build/city)]
    out --> validate[validate]
    photos[photos] --> refs[(photos/)]
    refs -->|"viewed for cards"| author
  end
  osm --> fetch
  dem --> fetch
  mly --> photos
  assets[(assets/manifest.csv)] --> imp
  subgraph ue [Unreal project, Mac]
    direction TB
    imp[nt_import.py] --> content[(Content/City)]
    content --> wp[World Partition<br/>and HLOD]
    wp --> game[Nt module, C++]
  end
  validate -->|"valid manifest.json"| imp
```

- `citygen` decides all geometry and all placement. Unreal only imports, renders and simulates.
- The contract between the two sides is `build/city` and `assets/manifest.csv`. Nothing else crosses the border.
- `citygen` runs in the container or on the Mac. Everything in `unreal/` runs only on the Mac.
- The same inputs must give byte-identical output. All random placement uses the seed of `district.json` and a stable object ID.

**Coordinates.** `citygen` uses a local plane in meters: X east, Y north, Z up. The origin is 55.8599, 37.4097 at 0 m above sea level. Yaw is counter-clockwise from east.

- A `.glb` vertex is `(x, z, −y)` in meters, by the glTF convention. The glTF importer of Unreal converts the axes and units of meshes.
- `nt_import.py` converts only actor transforms: `X = x·100`, `Y = −y·100`, `Z = (z − z_offset_m)·100`, `Yaw = −yaw`. It checks the bounds of each imported tile against `manifest.json`.
- The pivot of a tile mesh is the south-west corner of the tile at `z = 0`. The pivot of a module is its bottom-left outer corner. The pivot of an interior is the center of the door threshold, and the interior extends along +x.

**Tiles.** The map is a grid of 200 × 200 m tiles, 25 in the first version. `t_<ix>_<iy>` names a tile by integer indexes from the south-west corner. A building belongs to the district if the center of its footprint is inside the square. The tile that holds this center owns the building. Terrain and roads are cut at tile borders, and the border vertices of two neighbors must be equal.

## 5. Data model

All authored data is JSON in git. Unknown fields are an error. Lengths are in meters, angles in degrees.

```mermaid
erDiagram
  DISTRICT ||--|{ TILE : "is cut into"
  TILE ||--o{ ROAD : contains
  TILE ||--o{ BUILDING : owns
  KIT ||--o{ BUILDING : "gives modules to"
  CARD |o--|| BUILDING : overrides
  BUILDING ||--o{ ENTRANCE : has
  INTERIOR |o--o{ ENTRANCE : "opens from"
```

**`data/district.json`**

| Field | Type | Value in the first version |
|---|---|---|
| `id` | string | `tushino` |
| `origin` | `{lat, lon}` | 55.8599, 37.4097 |
| `half_size_m` | int | 500 |
| `tile_m` | int | 200 |
| `seed` | int | 33 |
| `z_offset_m` | float | 160. It keeps Unreal heights near zero and never changes when the map grows |
| `spawn` | `{osm_id, entrance_node}` | building `w27479545`, entrance 11592294147 |

The modeled entrance of 33 к1 is OSM node 11592294147. The house has four entrances, all on the north side. This one is the second from the right for a person who faces them.

**Building** (built from OSM, written to the tile file)

| Field | Type | Rule |
|---|---|---|
| `osm_id` | string | `w<id>` or `r<id>` |
| `footprint` | list of rings | outer ring first, counter-clockwise |
| `levels` | int | card, else `building:levels`, else the default below |
| `kit` | string | card, else the kit whose `design_refs` holds `design:ref`, else the generic kit below. `design:ref` is split on `;`, and the first known value wins |
| `base_z` | float | terrain height at the first entrance, else the highest terrain height under the footprint |
| `entrances` | list | `{node_id, x, y, z, yaw, interior_id?}` |
| `instances` | list | facade modules, see the instance record below |

| Building type | Default levels | Generic kit |
|---|---|---|
| `apartments` | 9 | `generic_panel` |
| `university` | 4 | `generic_brick` |
| `industrial`, `warehouse` | 2 | `generic_utility` |
| `service`, `guardhouse` | 1 | `generic_utility` |
| every other type, `yes` included | 1 | `generic_brick` |

In the raw data 40 buildings have no `building:levels`. `build` lists each building that got default levels, so that a card can fix it.

**`data/cards/<osm_id>.json`** — what a person or Claude sees on a photo of the house. Every field except `osm_id` and `source` is optional.

| Field | Type |
|---|---|
| `osm_id`, `source` | string. `source` is `own_photo`, `commons`, `mapillary` or `viewed` |
| `photos` | list of `{source, id, author}`: the open photos that a person or Claude used for this card |
| `levels`, `kit` | overrides |
| `colors` | `{wall, accent, balcony, door}`, each `#RRGGBB` |
| `balcony` | `none`, `open`, `glazed`, `mixed` |
| `signs` | list of `{text, x, y, z, yaw, width_m, height_m, color, background, image?}` |
| `entrances` | list of `{node_id, interior_id}` |

`image` is a path under `data/signs/`. It may point only to a photo that the author took or to a photo with an open license. Mapillary photos are not allowed here.

**`data/kits/<kit>.json`** — one house series.

| Field | Type |
|---|---|
| `kit`, `design_refs` | string, list of strings |
| `level_height_m`, `plinth_m`, `parapet_m` | float |
| `bay_m` | list of allowed bay widths |
| `modules` | map of role to parameters: `wall`, `window`, `balcony`, `corner`, `plinth`, `parapet`, `entrance` |
| `pattern` | list of roles repeated along a facade |

`citygen` builds the module meshes from these parameters. A window has a real recess and frame. Its glass is an opaque reflective material, because Nanite does not render translucent materials. Only interiors have transparent glass, as separate meshes without Nanite. The first version has the three generic kits and these series:

| `kit` | `design_refs` |
|---|---|
| `1605am_12` | `1605АМ/12` |
| `1_515_3` | `1-515-3/Ю37` |
| `p47_12` | `П47/12` |
| `p43_16` | `П43/16` |
| `p3m_17` | `П3М-1/17`, `П3М-6/17` |

A kit name holds only `a-z`, `0-9` and `_`, because it is a part of file names.

**`data/interiors/<id>.json`** — the first version has `entrance_1605am` and `shop_small`.

| Field | Type |
|---|---|
| `id`, `type` | string. `type` is `entrance` or `shop` |
| `levels`, `level_height_m` | int, float |
| `rooms` | list of `{name, level, x, y, width_m, depth_m, height_m, floor, wall, ceiling, openings[]}`. The last three before `openings` are material names |
| `props` | list of instances |
| `actors` | list of `{type, x, y, z, yaw, params}` |

An actor `type` is `door` (`{locked}`), `lift` (`{floors, floor_height_m}`), `stairs` (`{from_level, to_level}`) or `light` (`{color, lumens}`). `citygen` turns `stairs` into geometry and passes the other actors to Unreal.

**Roads** come from OSM ways with `highway`. If `width` is missing, the width is `lanes` × 3.25 m. If `lanes` is also missing, the width comes from this table:

| `highway` | Width, m |
|---|---|
| `trunk` | 14 |
| `secondary` | 13 |
| `tertiary` | 9 |
| `residential` | 7 |
| `service` | 4.5 |
| `footway`, `path`, `cycleway`, `steps` | 2 |
| `track` | 3 |

`citygen` skips any other `highway` value with a warning.

**`build/city/`** — generated, not in git.

| File | Content |
|---|---|
| `manifest.json` | `{schema: 1, district, z_offset_m, tiles: [{id, hash, bounds}], skipped: [{osm_id, reason}], credits: [{source, id, author}], modules: [{id, hash}], interiors: [{id, hash}]}` |
| `tiles/<id>.json` | `{id, buildings[], props[], signs[]}`. `props` holds the instances of trees, lamps and parked cars |
| `tiles/<id>.glb` | nodes `terrain`, `roads`, `sidewalks`, `water`, and one node `b_<osm_id>` per building with its roof, plinth and filler walls |
| `modules/<kit>_<role>_<width>.glb` | facade modules |
| `interiors/<id>.glb`, `interiors/<id>.json` | interior meshes, and the list of `props` and `actors` |
| `road_graph.json` | lane centerlines, directions and junctions, for later traffic |

One instance is `{ref, x, y, z, yaw, scale, color?, lit?}`. `ref` is a module, or an asset name from `assets/manifest.csv`. `lit` marks a window that glows at evening and night.

Material names in `.glb` and JSON files: `asphalt`, `road_marking`, `curb`, `sidewalk`, `dirt`, `grass`, `water`, `concrete`, `panel`, `brick`, `plaster`, `roof`, `metal`, `glass_opaque`, `glass_clear`, `door`, `tile_floor`, `paint_wall`. Unreal has one material instance `MI_<name>` for each.

`citygen build` fills `credits` from `photos` of all cards, without duplicates.

**`assets/manifest.csv`** — `name,ue_path,source_url,license,author`. Every third-party asset must have a row. The first version needs `car_player`, `character_player`, `car_parked_01` to `car_parked_04`, `tree_01` to `tree_05`, `lamp_01`, `shelf_01`, `counter_01`, `goods_01` to `goods_04`, and the textures of the materials above. They live in `Content/ThirdParty/`, gitignored, and the author downloads them from `source_url`.

## 6. Project layout

```
Makefile, README.md, AGENTS.md, CLAUDE.md
docs/                     frozen_spec.md, decisions.md
data/                     district.json, cards/, kits/, interiors/, signs/
data/cache/               raw OSM and terrain answers, gitignored
photos/<osm_id>/          reference photos, gitignored
assets/manifest.csv
citygen/
  main.go                 cobra wiring
  command/                fetch, build, validate, photos, card
  app/source/             client/ (Overpass, terrain, Mapillary), service/ (cache)
  app/terrain/service/    height grid, smoothing, road carving
  app/road/service/       road surfaces, junctions, graph
  app/building/service/   footprints, kits, facade layout
  app/interior/service/   rooms, stairs, lift shaft
  app/scatter/service/    trees, lamps, parked cars
  app/export/service/     glTF, tile files, manifest
build/city/               generated, gitignored
unreal/nt.uproject
unreal/Source/Nt/         Vehicle/, Character/, Interaction/, World/, Quality/, UI/, Bench/
unreal/Content/Python/nt_import.py
unreal/Content/Nt/        committed: DA_Car, quality profiles, widgets, materials
unreal/Content/ThirdParty/  downloaded assets, gitignored
unreal/Content/City/      generated map and meshes, gitignored
unreal/Content/__ExternalActors__/City/  generated, gitignored
```

Allowed calls in `citygen`: `command → service`, `service → service` of another domain, `source/service → source/client`. Only `app/source/client` opens a network connection. Only `command` reads environment variables.

## 7. Interfaces

### `citygen` commands

| Command | Input | Result |
|---|---|---|
| `citygen fetch [--force]` | `district.json` | fills `data/cache`. Without `--force`, a cached answer is not requested again |
| `citygen build [--tile <id>]` | cache and authored data | writes `build/city`. `--tile` rebuilds one tile and the manifest |
| `citygen validate` | `build/city`, cache and authored data | prints each violation and its object ID |
| `citygen photos <osm_id> [--max <n>]` | cache, Mapillary | saves reference photos to `photos/<osm_id>/<image_id>.jpg` and their authors to `photos/<osm_id>/credits.csv`. `--max` is 12 by default and at most 50 |
| `citygen card <osm_id>` | cache | creates a card template from OSM tags. It never overwrites a card |

Exit codes: `0` success, `1` failure, `2` invalid authored data or configuration, `3` network failure, `4` failed validation or more than 2 skipped buildings.

`make fetch`, `make build` and `make validate` run these commands. `make import` runs `nt_import.py` in the editor, saves and closes it, then runs the `WorldPartitionHLODsBuilder` commandlet. `make package` builds the packaged game. `make install` downloads the Go modules. `make run` opens the project. `make bench` runs the benchmark. `make test` runs the Go tests. `make test-ue` runs the Unreal automation tests on the Mac.

### External services

| Service | Use | Facts and grounding |
|---|---|---|
| Overpass API, `https://overpass-api.de/api/interpreter` | one `POST` for the district: ways, multipolygon relations and tagged nodes, with full geometry | no key. A request for this area answered `200` on 2026-12-26 |
| AWS Terrain Tiles, `https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png` | zoom 14 | no key. Height = `R·256 + G + B/256 − 32768`. Checked on 2026-12-26: 145 to 178 m in the district |
| Mapillary API, `https://graph.mapillary.com` | `GET /images` by `bbox` for metadata, then `GET /<image_id>` for `thumb_2048_url` | needs a token in the header `Authorization: OAuth <token>`. At most 2000 images per answer. Checked on 2026-12-26: 8720 images in the district, 3 of them panoramas. License [CC BY-SA](https://help.mapillary.com/hc/en-us/articles/115001770409-Licenses) |

`citygen photos` picks images that stand 25 to 120 m from the center of the building and point at it within 35°. The `bbox` is a square of 240 m around the building. If an answer holds 2000 images, `citygen` splits the `bbox` into four and asks again. It takes the newest first, at most 2 per Mapillary sequence. It downloads at most 4 files at a time. Mapillary photos are references only: most are taken through a car window, and trees hide many facades. They must not become textures.

The client uses a 90 s timeout and at most 3 attempts with waits of 5 s and 20 s, on `429`, `5xx` and timeouts. The `User-Agent` is `nt-citygen/1.0`. It must not contain personal data.

### `nt_import.py`

- It imports only tiles, modules and interiors whose `hash` changed since the last import.
- It creates the World Partition map `Content/City/Tushino`, with the sky, light and spawn actors. Nobody edits this map by hand.
- It replaces all actors of a changed tile.
- It creates one instanced mesh component per module and building.
- It enables Nanite on opaque meshes and assigns materials by name.
- Terrain, roads, buildings and interiors use the render mesh as the collision mesh (`Use Complex Collision As Simple`).
- If a `ref` or a material is missing, it stops before the first change and lists all missing names.

### Keys

| Action | On foot | In the car |
|---|---|---|
| Move | `W` `A` `S` `D` | `W` gas, `S` brake then reverse, `A` `D` steer |
| Look | mouse or arrow keys | mouse or arrow keys. The camera returns behind the car after 2 s |
| `Shift` | run | — |
| `Space` | jump | handbrake |
| `E` | open a door, call the lift, press a floor button, enter the car | leave the car below 5 km/h |
| `C` | first or third person | hood, chase or cabin camera |
| `L` | flashlight | headlights |
| `R` | — | put the car back on its wheels on the nearest road |
| `Esc` | menu | menu |

## 8. Behavior

**B1. Terrain and roads.**
- `citygen` smooths the terrain, because the source holds noise from buildings and trees. Then it fits a height profile to each road and carves the road into the terrain.
- Road grade is at most 10% on car roads. The height of two roads at a junction differs by at most 1 cm.
- The terrain is cut out under each road and shares the edge vertices of the road.
- `steps` become stairs with risers of 0.15 m. The grade limit does not apply to them.
- A way with `bridge` becomes a separate deck and is not carved. A way with `tunnel=building_passage` or `covered` cuts an opening 4 m high through the building. A way with `tunnel=yes` is a surface road.
- `waterway` lines become a carved channel with flat water: `river` 6 m wide, `stream` 1.5 m wide.
- Acceptance: `citygen validate` confirms the grade and the junction rule. It samples each road every 0.5 m and finds no terrain above it. The road height range of the district is at least 15 m.

> [!WARNING]
> AI default: Gaussian smoothing with a sigma of 40 m, terrain grid step 2 m.
> Trade-off: gives smooth roads but removes small real slopes. To change: two constants in `app/terrain`.

**B2. Buildings.**
- Every OSM building in the district exists with its footprint and its number of levels.
- The facade layout follows the kit. A bay that does not fit is replaced by `wall`.
- On a slope the plinth extends down to the terrain. An entrance above the ground gets outside steps. An entrance below the ground gets a cut in the terrain.
- Acceptance: `validate` reports 0 missing buildings, except the ones under `skipped`. House `w27479545` has 12 levels and the kit `1605am_12`.

**B3. Street objects.**
- OSM has no trees and no lamps here, so `citygen` places them by rule.
- Lamps stand every 35 m along car roads. Trees stand at least 3 m from a road and 5 m from a building. Density: `natural=wood` one per 40 m², `leisure=park` one per 100 m², `landuse=grass` one per 250 m².
- Parked cars stand along `residential` and `service` roads and never block an entrance.
- Acceptance: two runs of `citygen build` give the same `manifest.json`. No tree or lamp stands on a road.

**B4. Driving.**
- The car has weight, suspension, slip and an automatic gearbox. It loses speed on a climb and rolls on a slope without the brake.
- Steering turns smoothly with a key press. The maximum steering angle decreases as speed grows. Traction control and ABS are always on.
- All driving parameters live in the data asset `DA_Car`, so a change needs no C++ build.
- Physics runs with a fixed step of 1/60 s, independent of the frame rate.
- Acceptance: at 60 km/h a full `A` press for 1 s does not spin the car. The same scripted input at 30 and 60 frames per second ends within 0.5 m after 10 s.

**B5. Walking.**
- The player climbs curbs, stairs and slopes up to 40°.
- Acceptance: the player walks from the street to the 12th floor of the modeled entrance without a jump and without a loading screen.

**B6. Entering buildings.**
- `E` opens a door that has an `interior_id`. The interior is a level instance inside the building shell. `UNtInteriorSubsystem` loads it within 30 m of the door, measured horizontally. It unloads the interior beyond 50 m, and never while the player is inside.
- The entrance has a hall, stairs, a working lift and closed apartment doors on 12 floors. The shop has shelves, a counter and lit signs.
- In the lift cabin the player looks at a floor button and presses `E`.
- Every other door shows the text "Закрыто".
- Acceptance: the lift takes the player from floor 1 to floor 12 and back.
- Acceptance: a new interior needs only a file in `data/interiors` and a card entry, with no C++ change.

```mermaid
sequenceDiagram
  participant P as Player
  participant D as ANtDoor
  participant S as UNtInteriorSubsystem
  participant W as ULevelStreamingDynamic
  P->>S: comes within 30 m of the door
  S->>W: load interior_id
  W-->>S: interior visible
  P->>D: E
  alt interior loaded
    D-->>P: door opens
  else still loading
    D-->>P: door opens when loading ends
  end
```

**B7. The shop** is attached to the building that contains or is nearest to the Пятёрочка node 3642483380. Its door is the entrance node of this building nearest to the shop node. If the building has no entrance node, `citygen` puts the door on the wall point nearest to the shop node, with the `node_id` 3642483380. Its interior is invented. Acceptance: the player walks in from the street and reaches the counter.

**B8. Time of day.** The menu sets morning, day, evening or night, and the light changes within 2 s. At evening and night, lamps, signs, entrances and a seeded 40% of windows are lit. The sky is clear.

**B9. Quality profile.** `UNtQualityProfile` is a data asset that holds every render setting. The first version has `Beauty30`:

| Setting | `Beauty30` |
|---|---|
| Frame limit | 30 per second |
| Global light and reflections | Lumen, software ray tracing |
| Geometry and shadows | Nanite, Virtual Shadow Maps |
| Upscaling | TSR, render scale 60% |
| Hardware ray tracing, MegaLights | off |

A `Smooth60` asset must be addable without a C++ change. No game code may read a render setting outside the profile.

**B10. Menu.** Continue, time of day, quality profile, mouse sensitivity, volume, sources, quit. "Sources" shows the OpenStreetMap and terrain attribution, every row of `assets/manifest.csv` and the `credits` of `manifest.json`.

> [!WARNING]
> AI default: the rules for missing map data: default levels, road widths, tree density, lamp spacing, water width, 40% lit windows.
> Trade-off: these places look plausible but do not match reality. To change: a card for a house, or one constant in `citygen`.

> [!NOTE]
> AI default: one local save slot holds the position, the car position, time of day and settings.
> The game writes it on exit and every 60 s. Cheap to change: one class.

> [!NOTE]
> AI default: the interface language is Russian only.
> Texts use the localization system of the engine, so another language is an added file.

## 9. Edge cases

| Case | Behavior |
|---|---|
| Overpass or terrain is down | `fetch` exits with `3` and keeps the old cache |
| A footprint crosses itself or has an area below 4 m² | `build` skips it and lists it under `skipped`. More than 2 skips is exit code `4` |
| A card names an unknown building, kit or interior | `build` exits with `2` and names the file and field |
| A road leaves the district | the road ends at the border with a barrier. An invisible wall stops the player |
| The player falls below the terrain by 20 m | the game returns the player to the last ground position |
| The tile ahead is not loaded | the game slows the car smoothly and never drops it through the ground |
| The driver's door is blocked | the player leaves on the other side. If both sides are blocked, the player stands on the roof |
| The save file is broken | the game starts at `spawn` and renames the file to `.bad` |

## 10. Non-functional

`make bench` drives a fixed route of the district and walks into both interiors. It runs for 20 min first, because the MacBook Air has no fan. It then records 5 min to a CSV file.

| Metric on the MacBook Air M5, `Beauty30`, packaged build | Limit |
|---|---|
| Average frame rate, with the cap of 30 on | at least 29.5 per second |
| 99th percentile of frame time | at most 40 ms |
| Longest frame | at most 100 ms |
| Memory of the game process | at most 12 GB |
| Key press to visible reaction, median of 10 presses on a 240 fps phone video | at most 120 ms |

- If a limit fails, reduce settings in this order: render scale to 50%, Lumen quality, shadow resolution, foliage density, view distance.
- Tiles load within 400 m of the player. HLOD replaces them beyond that distance.
- Textures are at most 2K, except the car and the modeled entrance at 4K.
- `citygen build` for the full district takes at most 60 s. A build of one tile takes at most 5 s.
- The first start prepares the shader pipeline states. Stage 1 checks whether pipeline precaching works on Metal. If it does not, the package includes a pipeline cache that `make bench` records.

> [!WARNING]
> AI default: the limits above are targets. No published frame rate for Unreal on this Mac was found.
> Trade-off: stage 3 measures them early. If the reduction order is not enough, the author decides what to cut.

## 11. Config and run

`citygen` reads `NT_ROOT`, `NT_LOG_LEVEL` and `NT_MAPILLARY_TOKEN`. The `Makefile` reads `NT_UE_ROOT`. All are optional. Values come from the environment, then from the gitignored `.env`.

| Variable | Default | Use |
|---|---|---|
| `NT_ROOT` | current directory | root of the repository |
| `NT_LOG_LEVEL` | `info` | log level |
| `NT_MAPILLARY_TOKEN` | none | secret, only for `citygen photos`. Without it, this command exits with `2`. It must not appear in logs or errors |
| `NT_UE_ROOT` | `/Users/Shared/Epic Games/UE_5.9` | engine path for every `make` target that starts Unreal |

First start on the Mac:

1. Install Xcode 27.x from the App Store and open it once. Then run `xcodebuild -downloadComponent MetalToolchain`.
2. Install Unreal Engine 5.9 through the Epic Games Launcher.
3. Install Git LFS and Go 1.27.
4. Run `make install fetch build validate`.
5. Download the assets of `assets/manifest.csv` into `Content/ThirdParty/`.
6. Run `make import`, then `make run`.

## 12. Testing

**Go tests** (`go test -race`), on a small committed OSM extract:

- conversion of coordinates both ways, with an error of at most 1 cm
- terrain decoding, road grade, equal vertices at tile borders
- choice of kit, levels and card overrides, plinth on a slope
- identical output of two builds
- rejection of unknown fields and broken references

**Unreal automation tests** (`make test-ue`): the two scripted checks of B4, the walk of B5, the opening of both interiors, recovery from a broken save.

Do not test the look of the picture automatically. The author checks it on screenshots from five fixed cameras, which `make bench` saves.

## 13. Build order

Each stage leaves the repository runnable. "Mac" marks work that the author runs or checks on the Mac.

1. **Skeleton.** Repository, `citygen` commands, empty Unreal project. Mac: the project opens, a test map runs with `Beauty30`, and the pipeline precaching check is done.
2. **Ground.** `fetch`, terrain, roads, `validate`, `nt_import.py`. Mac: a gray district with hills opens.
3. **Driving and first measurement.** Car, cameras, streaming, HLOD, gray buildings, `make package`, `make bench` with the driving part only. Mac: tune `DA_Car` and read the first benchmark.
4. **Walking.** Character, entering the car, save, recovery cases.
5. **House 33 к1.** Kit `1605am_12`, card, entrance interior, lift. This is the quality reference for all other houses.
6. **District.** Other kits, cards, trees, lamps, parked cars, signs, the shop. `make bench` now includes both interiors.
7. **Light.** Four times of day, lit windows, menu, sources.
8. **Performance.** Reduction order of section 10, final benchmark.

If the spec is silent on a detail, choose the simplest option consistent with the stack above and append it to `decisions.md`. Do not invent features not listed in Behavior. Callouts marked AI default are decisions, not suggestions — follow them.

## 14. Decisions

**From the author:**

- Unreal Engine 5. Go for the city generator, C++ for the game core, Blueprints for simple parts.
- For the author and friends, on the author's Mac. Neighboring projects are not a reference.
- The first place is улица Вилиса Лациса 33 к1. The map grows later, with streaming and simplified far objects.
- Maximum beauty first. The design leaves room for 60 frames per second.
- One entrance and one shop first. Later, all houses and shops.
- The modeled entrance is the second from the right for a person who faces the entrances.
- An empty city first. Realistic driving with assistance from the keyboard.
- Only free models. Four times of day, clear sky.

**How facades are made:** the author collects reference photos, Claude or the author fills the cards from them, and `citygen` builds the facade from clean materials. [Wikimedia Commons](https://commons.wikimedia.org) had 101 photos within 900 m on 2026-12-26. Mapillary has 8720 images here, mostly from 2019 to 2021. The author photographs the entrance of 33 к1 from inside, because no open source has it.

> [!WARNING]
> AI default: gameplay logic that the author allowed in Blueprints lives in C++. Blueprints hold only data and widget layouts.
> Trade-off: an AI agent can read and change it as text, but a logic change needs a short C++ build.

**Deviations from the baselines:**

- Deviates from baseline-common.md: no Dockerfile, compose files, `.gitlab-ci.yml`, vera, `/health`, database, LICENSE of the company — this is a personal desktop game, not a company service.
- Deviates from baseline-go.md: module path `nt/citygen`, target `darwin/arm64` and `linux`, no `core-go`, gin, DI container, viper or Sentry — a local command without a server.
- Deviates from baseline-go.md: layers in a domain are only `service` and `client` — no database and no HTTP endpoints.
- Deviates from baseline-python.md: only the Python inside the engine — `nt_import.py` runs in the editor.

> [!WARNING]
> AI default: the company rules for services do not apply to this repository, as listed above.
> Trade-off: no automatic checks on a server. To change: add a CI job that runs `make test`.

## 15. Definition of Done

- [ ] `make install fetch build validate` succeeds on a clean checkout.
- [ ] All acceptance criteria of section 8 pass.
- [ ] A drive across the full district shows no hole, no loading screen and no fall through the ground.
- [ ] The player reaches the 12th floor by stairs and by lift, and enters the shop.
- [ ] The benchmark meets section 10 in the packaged build.
- [ ] Every third-party asset has a row in `assets/manifest.csv` with a license that allows this use.
