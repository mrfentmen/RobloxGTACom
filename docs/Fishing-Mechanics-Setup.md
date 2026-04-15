# Fishing Mechanics Setup and Usage

This document explains the GDD-based fishing minigame system and how to set it up in-game.

## Files involved
- src/shared/FishingConfig.luau
- src/server/FishingService.luau
- src/client/Fishing.client.luau
- src/server/InventoryService.luau
- src/shared/InventoryConfig.luau

## 1. Fishing area setup in Studio

Each fishing zone should be a BasePart.

Required:
- Add attribute `IsFishingArea = true`

Recommended:
- Add attribute `FishingAreaType` with one of:
  - `low`
  - `middle`
  - `high`

Notes:
- If `FishingAreaType` is missing, server infers it from part name:
  - Names with "high" or "vip" become `high`
  - Names with "middle" or "mid" become `middle`
  - Otherwise `low`
- Fishing zones are automatically tagged as `FishingArea` at runtime

## 2. Rod setup in Studio

Rods are identified by item id and tool attributes.

Supported rod item ids:
- `fishingrod_basic`
- `fishingrod_2`
- `fishingrod_3`
- `fishingrod_4`
- `fishingrod_ultimate`

Recommended Tool attributes:
- `InventoryItemId`: One of the rod ids above

Optional fallback:
- `ItemId`: Rod id
- Tool name matching rod id

## 2.1 Rod economy configuration

Rods should have `baseValue` in `InventoryConfig.Items`.

Current rod prices:
- `fishingrod_basic`: 350
- `fishingrod_2`: 900
- `fishingrod_3`: 1700
- `fishingrod_4`: 2900
- `fishingrod_ultimate`: 4600

Store purchases use these values directly through `InventoryConfig.getItemBaseValue`.

## 2.2 Fish item configuration

Fish are regular inventory resources and should be defined in `InventoryConfig.Items` with:
- `itemType`: "resource"
- `category`: "fish"
- `maxStack`
- `baseValue`: Sell payout per fish

If adding a new fish type, define it in both:
- `FishingConfig.FishByItemId`: Catch behavior/weight/rarity
- `InventoryConfig.Items`: Inventory + sell value

### Tip setup for cast origin

To cast from rod tip and anchor the line correctly:
- Add a BasePart under the Tool named `tip`
- Tag that part with CollectionService tag `tip`

Behavior:
- Client first looks for a BasePart tagged `tip`
- If not found, it looks for a part named `tip`
- If not found, it falls back to `Handle`

## 3. Player requirements to fish

A player must:
- Equip a valid rod tool
- Be close enough to a tagged `FishingArea`
- Meet level requirements for area and rod

Rod and area unlocks are in `FishingConfig`.

## 4. Fishing minigame mechanics

The fishing system uses a **bite window minigame** with zone-based success/luck outcomes.

### Cast phase
1. Player holds LMB to charge cast
2. Visual indicator shows cast power (0-100%)
3. At desired power level, player releases LMB
4. Server sends lure to water with cast force applied
5. Lure lands and bobs in the water (waiting for fish)

### Bite phase
When a fish bites:
1. Server generates a **bite window** with random start time (2-6 seconds into cast)
2. Bite window has:
   - **Green zone** (optimal bite reaction window)
   - **Yellow zone** (luck bonus zone nested inside green)
   - **Duration**: Configured per area/fish type (typically 1.5-2 seconds)

3. Player must click LMB during the bite window
   - If click lands in **yellow zone**: Success with luck bonus
   - If click lands in **green zone** (not yellow): Success with standard reward
   - If click lands outside green: Failure (fish gets away, line snaps)

### Success outcomes (by zone)
- **Yellow zone**: Caught fish with **luck bonus** (better fish size/quality roll)
- **Green zone**: Caught fish with standard reward tier
- **Outside green**: Failure—fish gets away, line snaps

### Luck impact on catch

Luck affects the **fish type and size rolls**, not the base catch rate.

When clicking in yellow zone:
- Luck multiplier boosted (higher chance of rare fish types)
- Fish size tiers weighted toward larger sizes

When clicking in green zone (not yellow):
- Standard luck multiplier applied
- Normal fish size distribution

## 5. Fishing HUD (Fishing.client.luau)

The client displays a minigame UI when a fish bites:

**HUD Components:**
- **Bite indicator** (visual feedback when fish starts biting)
- **Green zone frame** (green-colored region showing optimal click window)
- **Yellow zone frame** (gold-colored region nested inside green, showing luck bonus zone)
- **Click marker** (white vertical line showing where player clicked)
- **Status text** (instructions: "Click for bite!" during bite window)
- **Rod durability meter** (shows current rod condition)

**Behavior:**
- HUD appears when bite window opens
- Visual zones shown for 1-2 seconds or until player clicks
- On click: Zone detection happens, result resolved
- HUD hides after result

## 6. Server flow (FishingService.luau)

### Cast initiation
Player releases LMB while holding rod:
1. Server validates: rod equipped, level gate, fishing area proximity
2. If valid: starts fishing session with random bite spawn time
3. Sends "CastStarted" event to client
4. Lure object created and animated in water

### Bite generation
Server timer triggers after bite spawn time:
1. Server generates random bite window (1.5-2 second duration)
2. Bite window includes random green zone position and size
3. Yellow zone generated inside green with offset constraints
4. Server sends "BiteStarted" event to client with zone data
5. Client displays bite UI

### Player clicks during bite
When client sends click action:
1. Server checks: is click position in green zone?
   - If **yes, in green**: Check if also in yellow for luck bonus
     - If in yellow: Resolve success with luck bonus (boosted multiplier)
     - If not in yellow: Resolve success with standard multiplier
   - If **no**: Resolve failure (line snaps, no catch)

### Resolution
On success:
- Roll fish type via weighted distribution (boosted by luck)
- Roll fish size via tier roll
- Add fish to inventory
- Grant fishing XP (scaled by fish rarity)
- Apply rod durability wear
- Send "CatchResolved" event to client

On failure:
- Line snaps (visual effect on client)
- Apply severe durability wear to rod
- Set casting cooldown
- Send "CastFailed" event to client

## 7. Rod durability behavior

Rod durability is a persistent durable tool stat.

Durability wear:
- Every cast applies base wear (configurable per rod)
- Successful catch applies normal wear
- Failed catch or line snap applies severe wear (2x normal)

Persistence:
- Durability is saved and restored through inventory save/load
- Durability follows tool cloning and drop/pickup paths

If durability reaches 0:
- Rod is broken
- Fishing cast is denied until replaced/repaired by your game flow

## 8. Fish rarity and luck system

### Fish types and rarity
Each fish in `FishingConfig.FishByItemId` has:
- `rarity`: Tier level (1 = common, 2 = uncommon, 3 = rare, 4 = legendary)
- `weight`: Base probability weight
- `tier`: Used for luck calculation

### Luck sources
- Area luck (`FishingConfig.AreaLuck[areaType]`)
- Rod luck (`FishingConfig.RodByItemId[rodItemId].luck`)

Combined luck for fish roll:
- `luck = areaLuck * rodLuck`

### Weighted roll formula
Per-fish adjusted weight formula:
- `tierBoost = 1 + ((fish.tier - 1) * (luck - 1) * 0.24)`
- `effectiveWeight = max(1, floor((baseWeight * tierBoost) + 0.5))`

What this means:
- Higher-tier fish gain more relative weight as luck increases
- Tier 1 fish are mostly unchanged (their `(tier - 1)` term is 0)
- Luck does not guarantee rarity; it changes probabilities

Applies to:
- `FishingConfig.rollFish(...)` fish type selection only
- Does not change bite window timing, durability wear, or XP grants

## 9. Store integration

### Selling fish
To let players sell fish they've caught:
- Tag a part/model with `Store` CollectionService tag
- Interact with its prompt to open the Store UI

Store action `SellFish`:
- Sells carried fish stacks using item `baseValue`
- Multiple fish types can be sold in one transaction

### Buying rods
Store action `BuyStoreItem`:
- Buys rod items (requires fishing level for that rod)
- Rod is added to player inventory

## 10. Configuration tuning (FishingConfig.luau)

To adjust fishing difficulty and rewards, edit these values in `src/shared/FishingConfig.luau`:

### Bite window timing
- `Minigame.biteWindowDurationSeconds`: How long player has to click (default 1.8)
  - Increase for easier play, decrease for harder
- `Minigame.biteSpawnMinSeconds` / `biteSpawnMaxSeconds`: Random delay before bite (default 2-6)
  - Lower min/max for faster fishing, increase for slower

### Zone geometry
- `Minigame.greenMinSize` / `greenMaxSize`: Green zone size range
  - Larger = easier to hit
- `Minigame.yellowRatio`: Yellow zone size as fraction of green
  - Increase for bigger luck bonus zone

### Luck multipliers
- `Minigame.yellowLuckBonus`: Multiplier when clicking in yellow zone
- `Minigame.greenLuckBonus`: Multiplier when clicking in green zone

### Rod settings
Edit `RodByItemId` to adjust per-rod:
- `luck`: Luck multiplier this rod provides (0.8 to 1.2 range)
- `baseDurability`: Starting durability
- `durabilityWearPerCast`: Wear per attempt
- `severeDurabilityWear`: Wear multiplier on failure

### Fish weights and timing
Edit `FishByItemId` to adjust:
- `weight`: Base probability weight in rolls
- `tier`: Rarity tier (affects luck multiplier impact)
- `minSize` / `maxSize`: Size range when caught

### Reward amounts
Edit `RewardsByAreaAndRarity` to adjust money payouts per area and fish rarity tier.

### XP rewards
Edit `FishingConfig.XpByAreaAndRarity` to adjust how much fishing XP each area/rarity grants.

## 11. Quick troubleshooting

**Casting doesn't work:**
- Verify rod is equipped (hand visible in viewport)
- Verify player is within 20 studs of a `FishingArea`
- Verify player meets level requirement for rod and area

**Bite window never appears:**
- Verify `Minigame.biteSpawnMinSeconds` and `biteSpawnMaxSeconds` are set (default 2-6)
- Check if bite spawn time is very long (waiting many seconds for bite)
- Verify client is receiving "BiteStarted" event from server

**Clicks don't register:**
- Verify player clicked during the visible bite window (should show green/yellow zones)
- Check if click happened outside the green zone (this is intentional failure)
- Verify client HUD is visible during bite (should see zones on screen)

**Rod durability depletes too fast:**
- Check `RodByItemId[rodId].durabilityWearPerCast` value
- Check `severeDurabilityWear` multiplier (applied on failed catches)
- Adjust `baseDurability` if needed to start with more durability

**Fish rewards seem low:**
- Check `RewardsByAreaAndRarity` money values
- Verify area type is set correctly on fishing zones (determines reward tier)
- Check if luck multiplier is boosting as expected (yellow zone vs green)

**Not catching desired fish types:**
- Check `FishByItemId` weights (higher weight = more common)
- Verify `tier` values affect luck boost (tier 1 fish less affected by luck)
- Increase luck or adjust weights to favor higher-tier fish

**Lure doesn't appear or disappears:**
- Verify cast animation completes (may be instant if cast distance is 0)
- Check if lure is being created on server side (verify `BiteStarted` events fire)
- Check tool has Durability and MaxDurability attributes
- Confirm WeaponDurabilityHud.client is running
