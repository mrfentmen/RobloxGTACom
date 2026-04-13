# Fishing Mechanics Setup and Usage

This document explains how fishing is configured and how to use it in-game based on the current scripts.

## Files involved
- src/shared/FishingConfig.luau
- src/server/FishingService.luau
- src/client/Fishing.client.luau
- src/client/WeaponDurabilityHud.client.luau
- src/server/InventoryService.luau
- src/client/Store.client.luau
- src/shared/InventoryConfig.luau

## 1. Fishing area setup in Studio

Each fishing zone should be a BasePart.

Required:
- Add attribute IsFishingArea = true

Recommended:
- Add attribute FishingAreaType with one of:
  - low
  - middle
  - high

Notes:
- If FishingAreaType is missing, server infers it from part name:
  - names with high or vip become high
  - names with middle or mid become middle
  - otherwise low
- Fishing zones are automatically tagged as FishingArea at runtime.

## 2. Rod setup in Studio

Rods are identified by item id and tool attributes.

Supported rod item ids:
- fishingrod_basic
- fishingrod_2
- fishingrod_3
- fishingrod_4
- fishingrod_ultimate

Recommended Tool attributes:
- InventoryItemId = one of the rod ids above

Optional fallback:
- ItemId = rod id
- Tool name matching rod id

## 2.1 Rod economy configuration

Rods should have `baseValue` in `InventoryConfig.Items`.

Current rod prices:
- fishingrod_basic = 350
- fishingrod_2 = 900
- fishingrod_3 = 1700
- fishingrod_4 = 2900
- fishingrod_ultimate = 4600

Store purchases use these values directly through `InventoryConfig.getItemBaseValue`.

## 2.2 Fish item configuration

Fish are regular inventory resources and should be defined in `InventoryConfig.Items` with:
- `itemType = "resource"`
- `category = "fish"`
- `maxStack`
- `baseValue` (sell payout per fish)

If adding a new fish type, define it in both:
- `FishingConfig.FishByItemId` (catch behavior/weight/rarity)
- `InventoryConfig.Items` (inventory + sell value)

### Tip setup for cast origin
To cast from rod tip and anchor the line correctly:
- Add a BasePart under the Tool named tip
- Tag that part with CollectionService tag tip

Behavior:
- Client first looks for a BasePart tagged tip
- If not found, it looks for a part named tip
- If not found, it falls back to Handle

## 3. Player requirements to fish

A player must:
- Equip a valid rod tool
- Be close enough to a tagged FishingArea
- Meet level requirements for area and rod

Rod and area unlocks are in FishingConfig.

## 4. Fishing loop (runtime behavior)

1. Player arms and charges cast with LMB.
2. Cast is sent to server with target position.
3. Lure animates with a curved throw arc.
4. On bite, fish fight phase begins.
5. Clicking LMB adds reel power.
6. Fish resistance and stamina are simulated server-side.
7. Distance to fish decreases when reel power beats resistance.
8. Tension rises from both fish pull and over-reeling.
9. If tension exceeds rod capacity, line snaps.
10. If fish reaches catch distance, fish item is granted.

## 5. HUD behavior

Fishing HUD:
- Only visible while a rod is equipped
- Shows status text
- Shows pull progress bar
- Shows tension meter
- Shows rod durability meter

Visual effects:
- Bobber uses math.noise while waiting and fighting
- Splash particle bursts trigger on hook and heavy struggle

## 6. Rod durability behavior

Rod durability is now a persistent durable tool stat.

Durability wear:
- Every cast applies base wear
- Successful catch applies normal wear
- Failed fight or line snap applies severe wear

Persistence:
- Durability is saved and restored through inventory save/load
- Durability follows tool cloning and drop/pickup paths

If durability reaches 0:
- Rod is broken
- Fishing cast is denied until replaced/repaired by your game flow

## 7. Balancing values

Tune these in src/shared/FishingConfig.luau:
- Rod luck and level gates
- Rod durability and tension capacity
- Cast/fight timing
- Fish rarity weights
- Resistance/stamina/fatigue values
- Tension growth/recovery constants

## 8. Luck system (what it affects)

Luck is only used by fishing reward selection.

Sources of luck:
- Area luck (`FishingConfig.AreaLuck[areaType]`)
- Rod luck (`FishingConfig.RodByItemId[rodItemId].luck`)

Combined luck used for fish roll:
- `luck = areaLuck * rodLuck`

Per-fish weighted roll formula:
- `tierBoost = 1 + ((fish.tier - 1) * (luck - 1) * 0.24)`
- `effectiveWeight = max(1, floor((baseWeight * tierBoost) + 0.5))`

What this means:
- Higher-tier fish gain more relative weight as luck increases.
- Tier 1 fish are mostly unchanged (their `(tier - 1)` term is 0).
- Luck does not guarantee rarity; it changes probabilities.

Current scope:
- Applies to `FishingConfig.rollFish(...)` only.
- Does not change fish fight tension, stamina, durability wear, or XP.

## 9. What luck does not affect

- Weapon case rewards in inventory use fixed configured weights and no luck multiplier.
- Burglary, hacking, ATM payouts, and other inventory categories do not use a global luck stat.

## 9.1 Store tag integration

To let players buy rods and sell fish:
- Tag a part/model with `Store`
- Interact with its prompt to open the Store UI

Store actions:
- `BuyStoreItem` buys rod items (requires fishing level for that rod)
- `SellFish` sells carried fish stacks using item `baseValue`

## 10. Quick troubleshooting

If fishing does not start:
- Verify rod has InventoryItemId set to a valid rod id
- Verify player is near a BasePart with IsFishingArea = true
- Verify FishingAreaType and job level unlocks

If cast point is wrong:
- Verify rod has a tip BasePart
- Verify tip BasePart has CollectionService tag tip

If V durability does not show:
- Equip rod and press V
- Check tool has Durability and MaxDurability attributes
- Confirm WeaponDurabilityHud.client is running
