# HighClassDistrict Streaming Migration

Use this document to restructure `CityAssets/HighClassDistrict` into a streaming-friendly layout without breaking everything at once.

## Goal

Make `HighClassDistrict` load in smaller local pieces instead of as one huge district with mixed buildings, decor, and roads.

## Automation (Use This First)

You can automate the first migration pass with:
- `TestScripts/HighClassDistrictChunker.luau`

How to run:
1. Open the script and keep `CONFIG.DRY_RUN = true`.
2. Copy script contents into Studio Command Bar or run from a temporary Script.
3. Review output lines: each item shows `source -> Chunk_HC_x_z/Category`.
4. If output looks correct, set `CONFIG.DRY_RUN = false` and run again.

What the script does:
- Creates `Chunk_HC_x_z` folders under `CityAssets/HighClassDistrict`.
- Creates `Buildings`, `Roads`, `Props`, `Gameplay` subfolders per chunk.
- Moves objects from district folders into local chunk/category folders.
- Flags very large objects with `NeedsManualSplit = true`.

What it does not do:
- It does not split one large mesh into smaller meshes automatically.
- It does not auto-separate a building into interior vs exterior.
- It does not process `Homes` unless `CONFIG.PROCESS_HOMES = true`.

## Current Problems Visible From Structure

Current structure appears to mix several concerns together:
- Buildings in one large folder
- Decor mixed alongside building folders
- Road/ground pieces stored at district level
- Homes separated, but likely still too broad for streaming
- Generic names like `Model` make auditing harder

That structure works early on, but it becomes expensive once the district grows.

## Target Structure

```text
CityAssets
  HighClassDistrict
    Chunk_HC_00
      Buildings
        BLD_ComezainaRestaurant_01
          Exterior
          Interior
        BLD_Dock_01
          Exterior
          Interior
        BLD_ApartmentBuilding_01
          Exterior
          Interior
        BLD_COB_11
          Exterior
          Interior
        BLD_HighClassApartment_01
          Exterior
          Interior
        BLD_HighEndDealership_01
          Exterior
          Interior
        BLD_Hospital_01
          Exterior
          Interior
        BLD_NightClub_01
          Exterior
          Interior
        BLD_OfficeBuilding_01
          Exterior
          Interior
      Roads
        StreetGround
        Sidewalks
        Curbs
        Decals
      Props
        StreetDecor
        Trees
        SmallClutter
      Gameplay
        Prompts
        NPCSpawns
        QuestTriggers
    Chunk_HC_01
    Chunk_HC_02
    Homes
      HM_High_01
        Exterior
        Interior
      HM_High_02
        Exterior
        Interior
```

## Main Rules

1. Each chunk should only contain content physically located in that local area.
2. Each building should be split into `Exterior` and `Interior`.
3. Roads should live in the same chunk as the nearby buildings, not in one global roads folder.
4. Decor should not sit loosely at district root if it belongs to one street or one building.
5. Gameplay objects should be grouped separately from visual art when possible.

## Step 1: Clean Names First

Rename vague entries before moving anything.

Rename these kinds of names:
- `Model` -> specific building name
- `Decor` -> `StreetDecor` or `BuildingDecor_<name>`
- `High` -> specific meaning, such as `HighStreetProps` or `HighRoadDetails`

Naming standard:
- Buildings: `BLD_<Type>_<Id>`
- Homes: `HM_<Type>_<Id>`
- Chunk: `Chunk_HC_<number>`
- Props: `PRP_<Area>_<Id>`

Do this first, because moving badly named objects makes the next steps harder.

## Step 2: Define HighClassDistrict Chunks

Split `HighClassDistrict` into local streaming cells.

Recommended size:
- 256 x 256 studs if the area is dense
- 512 x 512 studs if the area is more open

For first pass, do not overthink perfect grid math. Just create 3 to 6 logical chunks based on streets and blocks.

Example first pass:
- `Chunk_HC_00` = nightclub block
- `Chunk_HC_01` = hospital block
- `Chunk_HC_02` = dealership block
- `Chunk_HC_03` = apartment and office block
- `Chunk_HC_04` = dock and waterfront edge

## Step 3: Move Buildings Into Chunks

For each building under `Buildings`:
1. Decide which chunk the building physically belongs to.
2. Create a dedicated folder for that building inside that chunk.
3. Split into `Exterior` and `Interior`.
4. Put only outdoor-visible shell parts into `Exterior`.
5. Put furniture, room decor, lights, and clutter into `Interior`.

If a building has no enterable inside, keep only `Exterior`.

## Step 4: Pull Decor Out Of Mixed Building Folders

Decor should be separated by purpose.

Use this rule:
- If decor belongs inside one building, move it to that building's `Interior`.
- If decor belongs outside one building, move it to that building's `Exterior`.
- If decor belongs to the street/block, move it to chunk `Props`.

Examples:
- Lobby couch -> building `Interior`
- Exterior planters at apartment entrance -> building `Exterior`
- Street lamps, benches, signs -> chunk `Props`

## Step 5: Split Roads By Chunk

Do not keep all major road pieces under one district-wide folder.

For each road object:
1. Cut long roads into shorter segments if needed.
2. Put each segment in the chunk it passes through.
3. Keep small road details with the same chunk.

Recommended chunk road folders:
- `Roads/StreetGround`
- `Roads/Sidewalks`
- `Roads/Curbs`
- `Roads/Markings`

## Step 6: Separate Homes The Same Way

Your `Homes` folder is already a good concept. Keep it, but standardize it.

For each home:
- `HM_High_01/Exterior`
- `HM_High_01/Interior`

If homes are grouped by neighborhood block, you can also place them inside chunks later. For now, if homes are already separated, keep them there and just do the interior/exterior split.

## Step 7: Move Gameplay Objects Out Of Art Folders

If a building contains prompts, NPC spawns, or triggers, decide whether they are:
- building-specific gameplay, or
- district/system gameplay

Preferred:
- Building-specific prompt can stay near that building.
- Shared district triggers should go into chunk `Gameplay`.

This makes future optimization safer because you can simplify visuals without accidentally deleting gameplay.

## Step 8: Collision Simplification Pass

After the folder move, do a collision cleanup.

Priority targets:
- Decorative meshes
- Small props
- Interior clutter
- Fence details
- Plants

Rules:
- Use simple invisible blockers for navigation.
- Turn off collision on details that do not need it.
- Turn off touch/query on decorative items where valid.

## Step 9: First Validation Pass

After reorganizing one chunk, test these things:
1. Walk in from far away and watch loading behavior.
2. Enter an interior and watch for pop-in.
3. Drive through the district at speed.
4. Confirm prompts, triggers, and NPCs still work.
5. Confirm there are no missing blockers or holes.

## What To Do First In HighClassDistrict

Recommended order:
1. Rename vague folders and models.
2. Create 3 to 6 chunk folders.
3. Move major buildings into chunks.
4. Split each major building into `Exterior` and `Interior`.
5. Move road pieces into matching chunks.
6. Move street decor into chunk `Props`.
7. Clean collision after structure is stable.

## First Buildings To Tackle

Based on what is visible, start with these:
1. `Apartment Building`
2. `Hospital`
3. `Night Club`
4. `HighEndDealerShip`
5. `Office Building`

These are likely to be some of the heavier assets and will give you the clearest streaming gains.

## Safe Migration Rule

Do not reorganize the entire district in one pass.

Use this order:
1. One building
2. One chunk
3. One district

If something breaks, the blast radius stays small.

## Completion Checklist

- [ ] All vague names replaced
- [ ] Chunk folders created
- [ ] Buildings assigned to chunks
- [ ] Major buildings split into exterior/interior
- [ ] Roads split per chunk
- [ ] Street props moved into chunk props
- [ ] Gameplay objects separated where needed
- [ ] Decorative collisions simplified
- [ ] Playtest completed
