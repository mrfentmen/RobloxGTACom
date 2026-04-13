# Inventory & Money System Setup Guide

## Overview
The Inventory and Money systems handle all player item storage, currency management, persistence, and cash drop simulation. Built on Roblox DataStores for automatic server-side persistence and includes durability tracking for tools and weapons.

**Key Features:**
- Per-player inventory with item stacking and slot limits
- Dual currency (wallet + bank account)
- Cash drop physics simulation with recovery mechanics
- Automatic save/load from DataStore
- Tool durability tracking and persistence
- Safe/vendor/repair/pawn/store proximity access control
- Weapon/rod durability via shared config
- Fish as standard sellable inventory resources

## Core Files

| File | Purpose |
|------|---------|
| `src/server/InventoryService.luau` | Main inventory server logic and persistence |
| `src/server/MoneyService.luau` | Currency, cash drops, ATM, death mechanics |
| `src/shared/InventoryConfig.luau` | Item definitions, stacking rules, weapon stats |
| `src/shared/InventoryRemotes.luau` | Remote event names for client communication |
| `src/shared/MoneyRemotes.luau` | Money-related remote event names |
| `src/client/SafeInventory.client.luau` | Inventory UI and item interaction |
| `src/client/MoneyHud.client.luau` | Wallet/bank display and ATM UI |

## Data Structure

### Player Inventory State
```lua
playerData[userId] = {
	carried = {
		["knife"] = 1,
		["bandage"] = 5,
		["cash"] = 150,
	},
	tools = {
		-- Held Tool instances (tracked separately)
	}
}
```

### Player Money State
```lua
playerData[userId] = {
	walletMoney = 500,  -- On-hand cash
	bankMoney = 2000,   -- Bank account
}
```

### Durability Structure
```lua
weaponMeta[itemId] = {
	maxDurability = 100,
	durability = 75,
}
-- Stored as tool attributes during runtime
-- Serialized/deserialized with InventoryService on save/load
```

## Setup Instructions

### 1. Item Configuration

Edit [`src/shared/InventoryConfig.luau`](../src/shared/InventoryConfig.luau) to add new items:

```lua
InventoryConfig.Items = {
	myitem = {
		displayName = "My Item",           -- Shown in UI
		dropColor = Color3.fromRGB(255, 0, 0),  -- Pickup visual
		itemType = "tool" | "resource",   -- Tool uses hand slot, resource stacks
		category = "weapons" | "medical" | "fishing" | "burglary",  -- Used for UI sorting
		maxStack = 50,                     -- Max per slot (1 = unique item)
		useRule = "heal_or_self_revive",   -- Optional: special interaction rule
	},
}
```

**Common Item Types:**
- `"tool"` - Weapons, fishing rods, bandages (one per hand slot)
- `"resource"` - Stackable items (cash, ammo, lockpicks)

**Durability Setup** (Weapons + Fishing Rods):
```lua
-- Weapons: Define in InventoryConfig
InventoryConfig.Weapons[weaponId] = {
	displayName = "Knife",
	durability = 100,          -- Max durability value
	value = 250,               -- Sell price
	...
}

-- Fishing Rods: Define in FishingConfig
FishingConfig.RodByItemId[rodId] = {
	maxDurability = 200,
	tensionCapacity = 80,
	wearPerCast = 2,
	wearOnCatch = 8,
	failWearMultiplier = 2.5,
}
```

### 2. Configure Inventory Limits

In [`src/server/InventoryService.luau`](../src/server/InventoryService.luau), adjust at the top:

```lua
local InventoryService = {}
local AUTOSAVE_SECONDS = 60           -- How often to persist to DataStore
local PICKUP_TOUCH_COOLDOWN_SECONDS = 0.15  -- Spam protection on pickups
local BANDAGE_HEAL_AMOUNT = 50        -- Bandage healing value
local MAX_DROP_STACK = 10             -- Max items in one dropped stack
local SAFE_ACCESS_SECONDS = 120       -- Time to access safe after prompt
```

### 3. Configure Money System

In [`src/server/MoneyService.luau`](../src/server/MoneyService.luau), adjust constants:

```lua
local MAX_MONEY_AMOUNT = 1_000_000_000  -- Hard cap on wallet+bank
local MAX_MONEY_DROP_STACK = 250        -- Max cash in one drop
local DEATH_WALLET_LOSS_FRACTION = 0.5  -- Lose 50% of wallet on death
local ATM_ACCESS_SECONDS = 8            -- Time window for ATM access
local ATM_PROXIMITY_DISTANCE = 12       -- Radius to detect ATM

-- Cash drop spawning physics
local CASH_SPAWN_HORIZONTAL_IMPULSE_MIN = 8
local CASH_SPAWN_HORIZONTAL_IMPULSE_MAX = 16
local CASH_SPAWN_VERTICAL_IMPULSE_MIN = 20
local CASH_SPAWN_VERTICAL_IMPULSE_MAX = 30
```

### 4. Set Up Safe Access Points

Tag a Part with `"Safe"` in Studio and set attributes:

```
Part named "Safe1"
├─ Tag: "Safe" (use CollectionService tagging in Studio)
├─ Attribute: OwnerUserId = [the owner's User ID]
└─ Part hierarchy:
   └─ ProximityPrompt (optional: for visual feedback)
```

**Script to Auto-Setup:**
```lua
local part = workspace:FindFirstChild("Safe1")
local CollectionService = game:GetService("CollectionService")
CollectionService:AddTag(part, "Safe")
part:SetAttribute("OwnerUserId", 12345)  -- Replace with actual User ID
part:SetAttribute("MaxItems", 30)        -- Optional: inventory limit
```

### 5. Set Up ATM Access

Tag ATM Part and configure:

```
Part named "ATM1"
├─ Tag: "ATM" (or proximity check by game design)
└─ ProximityPrompt
   └─ ActionText = "Open ATM"
```

When prompted, fire remote to `MoneyService.Action` action:

```lua
moneyActionRemote:FireServer("openATM", atmInstanceName)
```

### 6. Set Up Vendor Tables

Tag with `"WeaponVendor"` for weapon shops:

```
Part named "WeaponShop1"
├─ Tag: "WeaponVendor"
└─ ProximityPrompt
   └─ ActionText = "Visit Armory"
```

### 6.1 Set Up Pawn Shops

Tag with `"PawnShop"` for weapon pawn selling:

```
Part named "PawnShop1"
├─ Tag: "PawnShop"
└─ ProximityPrompt
	└─ ActionText = "Open Pawn Shop"
```

### 6.2 Set Up General Stores

Tag with `"Store"` for fishing economy interactions:

```
Part named "Store1"
├─ Tag: "Store"
└─ ProximityPrompt
	└─ ActionText = "Open Store"
```

Store behavior:
- Buy rods via `InventoryAction` with `action = "BuyStoreItem"`
- Sell fish via `InventoryAction` with `action = "SellFish"`
- Close store via `InventoryAction` with `action = "CloseStore"`

### 7. Set Up Repair Tables

Tag with `"RepairTable"` for durability repairs:

```
Part named "RepairStation1"
├─ Tag: "RepairTable"
└─ ProximityPrompt
   └─ ActionText = "Repair Equipment"
```

## Runtime Mechanics

### Item Pickup
```
Player walks near dropped item
  ↓
Proximity trigger fires (0.15s cooldown)
  ↓
If inventory has space:
  ✓ Item added to carried map
  ✓ Drop instance removed
  ✗ Drop sits in world (wait for more space)
```

### Cash Drop Physics
When player earns money:
```
MoneyService.spawnCashFromTemplate(amount, playerPosition)
  ↓
Spawn random offset 10-18 studs from drop point
  ↓
Apply random impulse (8-16 horizontal, 20-30 vertical)
  ↓
Drop falls and bounces
  ↓
Every 0.4 seconds: Check if stuck below map
  ↓
If stuck >1.2 seconds: Respawn at original height with new offset
```

### Durability Wear
**Weapons:** Wear occurs on attack via CombatService  
**Fishing Rods:** Wear occurs via FishingService on:
- Cast: `2 durability`
- Successful catch: `8 durability`
- Failed catch: `8 × 2.5 = 20 durability`

### Fish Selling Value

Fish payout is driven by item `baseValue` in `InventoryConfig.Items`.

Examples:
- `fish_small` = 20
- `fish_medium` = 35
- `fish_big` = 75
- `fish_rare` = 150
- `fish_golden` = 450
- `fish_mythical` = 1000

### Death Sequence
```
Player health → 0
  ↓
Trigger DownedService.forceDown(player)
  ↓
MoneyService.handleDeath(player)
    ├─ Wallet reduced by 50%
    ├─ Lost cash spawned near death location
    └─ Bank untouched
  ↓
Player enters downed state (auto-revive or stomp)
```

### Persistence (Auto-Save)
Every 60 seconds (configurable `AUTOSAVE_SECONDS`):
```
For each connected player:
  ├─ Serialize carried inventory
  ├─ Serialize tool durability→attributes
  ├─ Serialize wallet/bank money
  └─ Write to DataStore under key "u_{userId}"
```

On join:
```
Player joins
  ↓
InventoryService.playerAdded(player) fires
  ↓
Read DataStore key "u_{userId}"
  ↓
Sanitize and apply defaults (handle corrupted data)
  ↓
Distribute items to player tools and backpack
  ↓
Apply weapon durability attributes to tools
```

## Common Workflows

### Adding A New Stackable Item
```lua
-- 1. Define in InventoryConfig
InventoryConfig.Items["mystack"] = {
	displayName = "My Stackable",
	itemType = "resource",
	maxStack = 99,
	category = "misc",
}

-- 2. Spawn via admin panel or code:
InventoryService.AddCarried(player, "mystack", 50)

-- 3. Item appears in inventory UI sorted by category
```

### Adding A New Tool Item (Non-Durable)
```lua
-- 1. Define in InventoryConfig (maxStack = 1)
InventoryConfig.Items["mytool"] = {
	displayName = "My Tool",
	itemType = "tool",
	maxStack = 1,
	category = "utility",
}

-- 2. Create tool template in ServerStorage/InventoryTemplates
-- 3. Script detects template and clones on pickup

-- 4. Custom interaction:
-- Listen for tool.Equipped, add custom logic
```

### Adding A New Durable Tool (Weapon)
```lua
-- 1. Define in InventoryConfig.Weapons
InventoryConfig.Weapons["mysword"] = {
	displayName = "Mysword",
	durability = 120,
	value = 500,
	itemType = "weapon",
}

-- 2. Create tool model in ServerStorage/InventoryTemplates/mysword
-- 3. On spawn: durability attributes auto-applied
-- 4. On wear: CombatService calls applyRodWear() logic (shared pattern)
```

### Adding A New Durable Tool (Fishing Rod)
```lua
-- 1. Define in FishingConfig.RodByItemId
FishingConfig.RodByItemId["myrod"] = {
	maxDurability = 250,
	tensionCapacity = 90,
	wearPerCast = 3,
	wearOnCatch = 10,
	failWearMultiplier = 2.0,
}

-- 2. Create rod model in ServerStorage/FishingTemplates/myrod
-- 3. On spawn: durability auto-applied via InventoryService
-- 4. FishingService auto-detects and wears via applyRodWear()
```

### Testing Inventory Persistence
```
1. Spawn item via admin panel: "Spawn cash amount 500"
2. Check /console: "Added 500 cash"
3. Wait 60+ seconds (AUTOSAVE_SECONDS)
4. Completely close game
5. Reopen game and rejoin
6. Check inventory: cash should be 500
7. If not: DataStore write failed, check console for errors
```

### Testing Cash Drop Physics
```
1. Earn money from job (e.g., 500 cash)
2. Watch cash spawn near you with physics impulse
3. If cash falls through floor: Check DOWNED_HARD_FALLBACK_Y in DownedService
4. Monitor recovery: If stuck >1.2 sec, should respawn at original height
5. Pickup cash: Should add to inventory (0.15s cooldown per grab)
```

## Troubleshooting

| Issue | Cause | Solution |
|-------|-------|----------|
| Items don't persist after logout | Auto-save not firing or DataStore disabled | Check server output for "PlayerMoney_v1" errors; restart server |
| Durability shows as nil/0 | Tool spawned without durability setup | Ensure template has durability attributes OR code applies them on equip |
| Cash spawn in underground | Negative spawn Y calculation | Check DOWNED_GROUND_BUFFER and DOWNED_HARD_FALLBACK_Y values |
| Can't pickup items (proximity too far) | PICKUP_TOUCH_COOLDOWN_SECONDS too high | Lower value to <0.3s for faster successive pickups |
| Safe access prompt stuck | Player moved away or OwnerUserId mismatch | Ensure player is still in SAFE_ACCESS_SECONDS range and owner is set |
| ATM window closes too fast | ATM_ACCESS_SECONDS too low | Increase to 12-15 for slower players |
| Inventory full, items won't pickup | Inventory at MAX_CARRIED_TOTAL (50 slots) | Drop some items or sell/use consumables |
| Death loss is wrong (not 50%) | DEATH_WALLET_LOSS_FRACTION value changed | Check value is 0.5 for 50%, 0.25 for 25%, etc. |

## Integration with Other Systems

### JobService
- InventoryService grants items/money per job completion
- Jobs unlock new inventory items/areas based on level
- Burglary/Fishing grant items with JobService XP

### CombatService
- Weapon durability wear called from combat hit resolution
- Broken weapon auto-drops from hand when durability = 0

### DownedService
- Death triggers MoneyService.handleDeath (wallet loss + cash drop)
- Revival restores player to normal state

### FishingService
- Rod durability wear on cast/catch/fail
- Models durability like weapons (shared pattern via FishingConfig)

## Performance Considerations

- **DataStore writes**: Every 60 seconds per player (adjust AUTOSAVE_SECONDS)
- **Cash pickups**: 0.15s cooldown prevents spam (adjust PICKUP_TOUCH_COOLDOWN_SECONDS)
- **Cash drop spawns**: Async spawning with random offsets (no frame lag)
- **Durability serialization**: Only saves tools with durability (lightweight)

## Next Steps

- Set up Safe/Vendor/Repair stations with correct tagging
- Test inventory persistence: spawn items and check after reload
- Configure item stacking limits per your game balance (MAX_CARRIED_TOTAL)
- Tune cash drop physics (impulse, recovery timing) to match map scale
- Create admin commands to inspect/reset player inventory if needed
