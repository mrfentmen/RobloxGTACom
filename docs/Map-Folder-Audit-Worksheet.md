# Map Folder Audit Worksheet

Purpose:
- You fill this out with your real folder data.
- I review it and tell you exactly what is missing, risky, or should be reorganized for streaming/performance.

How to use:
1. Duplicate the "Folder Entry" block for each folder you want reviewed.
2. Fill every Required field.
3. Keep Unknown if you are not sure (do not guess).
4. Send me the completed document content.

---

## Folder Entry (Copy This Block Per Folder)

Folder path (Required):
- 

Role (Required):
- Exterior
- Interior
- Decor
- Roads
- Terrain
- Gameplay triggers
- Mixed

Contains (Required):
- 

Approx counts (Required):
- Models:
- BaseParts:
- MeshParts:
- Unions:
- Terrain-heavy area: yes/no

Home/building split (Required):
- Building shell in same folder as interior: yes/no
- Decor inside same folder: yes/no
- Separate interior model exists: yes/no

Streaming intent (Required):
- Should load from far away: yes/no
- Should only load near player: yes/no
- Must be always available for gameplay logic: yes/no

Gameplay dependencies (Required):
- Prompts/triggers/NPC spawns inside folder: yes/no
- If yes, list object names or tags:

Visibility and distance (Required):
- Typical first visible distance (studs):
- Can player enter this area: yes/no
- Is any content permanently hidden behind other geometry: yes/no

Physics and collision (Required):
- Decorative objects with CanCollide on: many/some/none/unknown
- Decorative objects with CanTouch on: many/some/none/unknown
- Decorative objects with CanQuery on: many/some/none/unknown
- Uses simple blocker colliders instead of detail colliders: yes/no/unknown

Asset reuse (Required):
- Mostly repeated meshes/materials: yes/no/unknown
- Many one-off unique meshes: yes/no/unknown

Known problems (Required):
- Lag spikes near this folder: yes/no
- Pop-in is noticeable: yes/no
- Missing collision or bad collision: yes/no
- Extra notes:

Decision target (Leave blank, I fill this):
- Keep as is
- Split Exterior/Interior
- Move decor to streamed interior
- Replace detailed collision with simple blockers
- Move gameplay logic objects out to lightweight folder
- Merge/simplify assets

---

## Missing-Data Checklist (Global)

I cannot accurately audit if these are missing:
- [ ] No approximate counts per folder
- [ ] No visibility distance estimate
- [ ] No gameplay dependency list
- [ ] No collision behavior info
- [ ] No known lag/pop-in notes
- [ ] No indication whether folder should be near-load or far-load
- [ ] No interior vs exterior split status

---

## City Chunk Layout Snapshot (One-Time)

Fill once for the entire map:

Chunk size used (example 256 or 512 studs):
-

Chunk naming style (example C_x0_z0):
-

Top-level structure:
- Map root folder:
- Chunk folders location:
- Global Interiors folder location:
- Global Gameplay folder location:

Are any models crossing chunk boundaries?
- yes/no/unknown
- If yes, list them:

Are long roads/fences/pipes split by chunk?
- yes/no/unknown

---

## Quick Priority List (Fill After Entries)

Top 5 heaviest folders by impact (your guess is fine):
1.
2.
3.
4.
5.

Folders you want fixed first:
1.
2.
3.

---

## What You Send Me

Send either:
- The completed document text, or
- A message with 3 to 5 filled Folder Entry blocks first

After you send it, I will return:
1. What is missing (data gaps)
2. What is structurally wrong for streaming
3. What to change first for biggest FPS/memory gain
4. A safe migration order so nothing gameplay-critical breaks
