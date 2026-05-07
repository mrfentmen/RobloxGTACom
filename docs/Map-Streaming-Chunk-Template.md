# Map Streaming Chunk Template (City-Scale)

Use this template to organize the world so buildings and props load only when players are near them.

## 1) Target Chunk Size

Pick one standard and keep it consistent:
- Preferred: 512 x 512 studs (city districts)
- Dense downtown alternative: 256 x 256 studs

If chunk size is inconsistent, streaming behavior becomes unpredictable.

## 2) Workspace Layout

Use a strict folder structure:

```text
Workspace
  Map
    Chunks
      C_x0_z0
        Exterior
        Props
        Roads
        FX
        Gameplay
      C_x0_z1
      C_x1_z0
      ...
    Interiors
      BLD_Bank_01_Interior
      BLD_Hospital_01_Interior
      ...
```

Rules:
- Every chunk folder contains only objects physically inside that chunk.
- Do not place cross-city content inside a single model.
- Interiors are not mixed with exterior chunk content.

## 3) Naming Standard

Chunk naming:
- `C_x{gridX}_z{gridZ}`
- Example: `C_x3_z-2`

Building naming:
- Exterior shell: `BLD_<Type>_<Id>_Ext`
- Interior: `BLD_<Type>_<Id>_Interior`
- Example: `BLD_Bank_01_Ext`, `BLD_Bank_01_Interior`

Prop set naming:
- `PRP_<StreetOrArea>_<Id>`

## 4) Model Boundaries (Critical)

Streaming checks model bounds. Keep bounds tight:
- One building model = that building only.
- Do not include far-away props in the same model.
- Split long objects (roads/fences/pipes) per chunk.

Bad:
- One model with multiple buildings spread across a block.

Good:
- One model per building, one model per local prop cluster.

## 5) Exterior vs Interior Split

Exterior chunk includes:
- Building shells
- Near-street props
- Basic collision for outdoor navigation

Interior model includes:
- Furniture
- Interior clutter
- Interior lights and decals
- Interior-only triggers

Recommended activation flow:
1. Player enters building trigger.
2. Enable/load interior model for that building.
3. Player leaves trigger or floor volume.
4. Disable/unload interior model after short delay.

## 6) Gameplay Object Placement

Inside chunk `Gameplay` folder only place objects needed in that area:
- Proximity prompts
- Quest/job triggers
- NPC spawns
- Region triggers

For global systems, keep only lightweight references globally; do not place heavy visual content there.

## 7) Foliage and Small Props

Put foliage into per-chunk groups:
- `Props/Trees`
- `Props/GroundClutter`

Do not use one global foliage folder for the whole map.

If a prop is decorative only, disable expensive physics interactions where possible:
- `CanTouch = false`
- `CanQuery = false`
- `CanCollide = false` (if not needed for gameplay)

## 8) Streaming Modes Guidance

- Use default streaming behavior for most world models.
- Use atomic behavior only when needed to prevent partial building loads.
- Avoid making large areas persistent/always-loaded.

## 9) Builder Checklist (Per New Area)

1. Place assets into correct chunk folder by coordinates.
2. Verify no model crosses chunk boundaries unnecessarily.
3. Keep building model bounds tight.
4. Split interior into dedicated interior model.
5. Keep long roads/fences split per chunk.
6. Group props by local area, not global folders.
7. Mark decorative objects as non-collidable/non-query where valid.
8. Playtest by driving quickly across chunks and watch for pop-in issues.

## 10) Quick Audit Script Targets

During optimization passes, audit for:
- Models with very large bounding boxes
- Parts parented to wrong chunk
- Interiors accidentally stored inside exterior chunks
- Global folders holding per-area content

Fixing these four issues usually gives the biggest streaming improvement.
