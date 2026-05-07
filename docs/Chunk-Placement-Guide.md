# Chunk Placement Guide (Buildings and Roads)

Use this when placing new map content so runtime chunk streaming works predictably.

## Required Hierarchy

```text
Workspace
  CityAssets
    HighClassDistrict
      Chunk_HC_x_z
        Buildings
        Roads
        Props
        Gameplay
    LowClassDistrict
      Chunk_LC_x_z
        Buildings
        Roads
        Props
        Gameplay
    MidClassDistrict
      Chunk_MC_x_z
        Buildings
        Roads
        Props
        Gameplay
```

## Where Assets Should Go

Buildings:
- Put building shells and enterable structures in `Buildings`.
- Keep one building per model when possible.
- Use names like `BLD_<Type>_<Id>`.

Road assets:
- Put driveable road geometry, curbs, and sidewalks in `Roads`.
- Split long roads by chunk so each segment belongs to the local chunk.
- Use names like `RD_<Area>_<Id>`.

Props:
- Put foliage, lake decoration, signs, benches, masks, fish, clutter in `Props`.
- Use names like `PRP_<Area>_<Id>`.

Gameplay:
- Put prompts, NPC spawns, interact triggers in `Gameplay`.
- Keep gameplay-critical objects out of `Props` if they must always be active.
- Use names like `GMP_<Feature>_<Id>`.

## Chunk Boundary Rules

1. A chunk should only contain content physically inside that area.
2. Do not let one model span many chunks.
3. If a model crosses chunk boundaries, split it manually.
4. If a model gets `NeedsManualSplit = true`, split it soon.

## Roads and Intersections

1. Straight roads: split into local segments per chunk.
2. Intersections: store intersection mesh in the chunk where its center lies.
3. Lane decals and tiny road details: keep in same chunk as parent road segment.

## Runtime Streaming Service

Script:
- `src/server/MapChunkStreamingService.luau`

How it works:
- Keeps `Roads` and `Gameplay` loaded.
- Loads/unloads `Buildings` and `Props` by player chunk distance.

Enable it:
1. In Studio, set workspace attribute `EnableChunkRuntimeStreaming` to `true`.
2. Start play test.

Safety note:
- If anything gameplay-critical disappears, move that object from `Props`/`Buildings` to `Gameplay`.

## Quick Placement Checklist

1. Correct district folder (High/Low/Mid).
2. Correct chunk folder by coordinates.
3. Correct category folder (`Buildings`, `Roads`, `Props`, `Gameplay`).
4. Name with prefix (`BLD_`, `RD_`, `PRP_`, `GMP_`).
5. Ensure no oversized cross-chunk models remain.
