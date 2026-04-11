# Gun Setup Guide

This document explains how to set up and configure guns in the RobloxGTACom combat system.

## Overview

Guns in this system are configured through multiple files:
1. **InventoryConfig.luau** – Item definitions (display name, durability, value)
2. **CombatService.luau** – Combat profiles (damage, range, fire rate, magazine size, reload time)
3. **Client Combat Scripts** – Input handling and visual feedback (e.g., `PistolCombat.client.luau`)
4. **Tool Models** – In-game 3D model with attachments/parts for muzzle detection

---

## Step-by-Step Gun Additions

### 1. Define Item in InventoryConfig.luau

Add a new entry to `InventoryConfig.Items` table:

```lua
InventoryConfig.Items = {
  -- ... existing items
  
  mygun = {
    displayName = "My Gun Name",
    dropColor = Color3.fromRGB(100, 120, 140),
    itemType = "tool",
    category = "weapon",
    maxStack = 1,
    maxDurability = 250,         -- Total durability before requiring repair
    baseValue = 1500,            -- Sell/trade value
    repairCostPerDurability = 3, -- Cost to repair 1 durability point
  },
}
```

**Key Fields:**
- `displayName`: Shows in inventory/UI
- `maxStack`: Always 1 for weapons
- `maxDurability`: How much wear the weapon can take before breaking
- `baseValue`: Base value for trading/selling
- `repairCostPerDurability`: How much money costs to restore durability

### 2. Add Corresponding Ammo Item

If your gun uses ammo, add an ammo entry to `InventoryConfig.Items`:

```lua
mygunammo = {
  displayName = "My Gun Rounds",
  dropColor = Color3.fromRGB(255, 176, 60),
  itemType = "tool",
  category = "ammo",
  maxStack = 30,                    -- Max rounds per stack in inventory
  requireFreeSlotForAdd = true,     -- Requires free inventory slot
  useRule = "requires_equipped_weapon",
  requiredWeaponItemId = "mygun",   -- Links to gun ID
  baseValue = 500,                  -- Sell value per stack
},
```

**Key Fields:**
- `maxStack`: Rounds per inventory stack
- `requireFreeSlotForAdd`: If true, each ammo type needs its own slot
- `requiredWeaponItemId`: Gun this ammo works with (validation only)

### 3. Add Gun Profile to CombatService.luau

Add entry to the `WEAPON_PROFILES` table in `src/server/CombatService.luau`:

```lua
WEAPON_PROFILES = {
  -- ... existing profiles
  
  mygun = {
    displayName = "My Gun Name",
    category = "rifle",                          -- Used for sound/feedback
    damage = 35,                                 -- Damage per shot
    cooldownSeconds = 0.08,                      -- Time between shots
    range = 300,                                 -- Raycast distance
    ammoItemId = "mygunammo",                    -- Links to ammo item ID
    magazineSize = 25,                           -- Rounds per magazine
    reloadTime = 2.1,                            -- Seconds to reload full mag
    accuracy = 0.85,                             -- 0-1 (1 = perfect aim)
    bulletsPerShot = 1,                          -- 1 for rifles; 8+ for shotguns
    spreadAngle = 2,                             -- Spread in degrees (0 = laser)
  },
}
```

**Key Fields:**
- `damage`: Damage dealt per shot
- `cooldownSeconds`: Time between shots (1/fire-rate)
- `range`: Maximum raycast distance
- `ammoItemId`: Ammunition item ID from InventoryConfig
- `magazineSize`: Rounds per full magazine
- `reloadTime`: Duration of reload animation in seconds
- `accuracy`: Accuracy multiplier (lower = more spread)
- `bulletsPerShot`: 1 for rifles/pistols, 2+ for shotguns
- `spreadAngle`: Bullet spread in degrees; 0 = no spread

### 4. Link Ammo in Combat Remotes

In `src/shared/CombatRemotes.luau`, ensure the ammo is referenced in payload validation (if custom validation exists).

### 5. Create Client Combat Script

Create a new file (e.g., `src/client/MyGunCombat.client.luau`):

```lua
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatRemotes = ReplicatedStorage:WaitForChild("CombatRemotes")
local actionRemote = CombatRemotes:WaitForChild("Action")

local localPlayer = Players.LocalPlayer
local mouse = localPlayer:GetMouse()
local UserInputService = game:GetService("UserInputService")

local function getEquippedMyGun()
  local character = localPlayer.Character
  if not character then return nil end
  local tool = character:FindFirstChild("MyGun")
  if not tool or not tool:IsA("Tool") then return nil end
  return tool
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
  if gameProcessed then return end
  
  -- Reload with R or Gamepad X
  if input.KeyCode == Enum.KeyCode.R or input.KeyCode == Enum.KeyCode.ButtonX then
    if localPlayer:GetAttribute("IsDowned") == true then return end
    if not getEquippedMyGun() then return end
    actionRemote:FireServer({ action = "ReloadWeapon" })
    return
  end
  
  -- Fire with Mouse1 or Gamepad RT
  if input.UserInputType == Enum.UserInputType.MouseButton1 or input.KeyCode == Enum.KeyCode.ButtonR2 then
    if localPlayer:GetAttribute("IsDowned") == true then return end
    local tool = getEquippedMyGun()
    if not tool then return end
    actionRemote:FireServer({
      action = "Fire",
      weapon = "mygun",
      origin = tool.Handle.Position,
      direction = (mouse.Hit.Position - tool.Handle.Position).Unit,
    })
    return
  end
end)
```

**Key Points:**
- Match script name to gun name (e.g., `MyGunCombat.client.luau`)
- Bind R / ButtonX for reload
- Bind Mouse1 / ButtonR2 for firing
- Send correct `weapon` ID to server

### 6. Configure Tool Model

In Studio:

1. **Create tool in StarterPack or ServerStorage**
   - Tool name must match gun ID (e.g., "mygun")
   - Parent structure:
     ```
     Tool (mygun)
     ├── Handle (Part)
     │   └── Mesh or Humanoid attachment
     ├── Grip (set via Tool.Grip property)
     └── Any other parts
     ```

2. **Add Muzzle Attachment** to the tool's Handle:
   - Create `Attachment` named `MuzzleAttachment` on the barrel
   - This is where bullets originate and tracers spawn
   - Scoring: `MuzzleAttachment` = 1000 points (highest priority)
   - Alternative names: `BarrelTip` = 980 points, `Barrel` = 900 points

3. **Muzzle Scoring System** (in CombatService):
   - Names with "Muzzle" → 1000 points
   - Names with "Barrel" + "Tip" → 980 points
   - Names with "Barrel" → 900 points
   - Names with "End" → 850 points
   - Names with "Fire" → 800 points
   - Generic names (anything else) → Penalized
   - **Acceptance threshold: score >= 100**

   **Recommendation:** Use `MuzzleAttachment` for clarity.

---

## Configuration Examples

### Pistol (Fast, Weak)
```lua
pistol = {
  damage = 15,
  cooldownSeconds = 0.12,
  range = 150,
  ammoItemId = "pistolammo",
  magazineSize = 12,
  reloadTime = 1.35,
  accuracy = 0.9,
  bulletsPerShot = 1,
  spreadAngle = 3,
},
```

### Shotgun (Slow, Spread)
```lua
shotgun = {
  damage = 60,
  cooldownSeconds = 0.8,
  range = 80,
  ammoItemId = "shotgunammo",
  magazineSize = 8,
  reloadTime = 2.1,
  accuracy = 0.6,
  bulletsPerShot = 8,     -- 8 pellets per shot
  spreadAngle = 15,       -- Wide spread
},
```

### Assault Rifle (Balanced)
```lua
ar = {
  damage = 28,
  cooldownSeconds = 0.075,
  range = 250,
  ammoItemId = "arammo",
  magazineSize = 30,
  reloadTime = 2.0,
  accuracy = 0.8,
  bulletsPerShot = 1,
  spreadAngle = 4,
},
```

### Sniper (Slow, Powerful)
```lua
sniper = {
  damage = 120,
  cooldownSeconds = 2.5,
  range = 500,
  ammoItemId = "sniperAmmo",
  magazineSize = 5,
  reloadTime = 2.6,
  accuracy = 0.95,
  bulletsPerShot = 1,
  spreadAngle = 0.5,      -- Very tight
},
```

---

## Magazine & Reload System

### How Magazines Work

1. **Gun is equipped** → Server initializes magazine state on tool:
   - `AmmoInMag` attribute set to magazine capacity
   - `MagCapacity` attribute set from profile
   - `IsReloading` attribute set to false

2. **Player shoots** → Ammo consumed from magazine, not inventory:
   - Shot only fires if `IsReloading == false`
   - Shot only fires if `AmmoInMag > 0`
   - `AmmoInMag` decremented by `bulletsPerShot`
   - If mag reaches 0, server emits `"weaponEmpty"` feedback

3. **Player presses R** → Reload action triggered:
   - Server checks if already reloading (blocks if true)
   - Server sets `IsReloading = true`
   - Server waits `reloadTime` seconds
   - Server checks inventory for reserve ammo (via `InventoryService.GetCarriedCount`)
   - Server transfers ammo from inventory to magazine
   - Server sets `AmmoInMag` to min(magazine capacity, reserve ammo)
   - Server sets `IsReloading = false`
   - Server emits reload feedback events to client

### Reserve Ammo Tracking

- Reserve ammo lives in **inventory** (tracked by InventoryService)
- When you reload, ammo transfers from inventory slots into magazine
- Magazine and inventory tracked separately:
  - Magazine: tool attributes (AmmoInMag, MagCapacity)
  - Reserve: inventory carried items (InventoryService.GetCarriedCount)
- UI shows: `"mag_ammo / reserve_ammo"` format

### Ammo Consumption

- When reserve ammo reaches 0, it automatically disappears from inventory
- A cleanup function ensures no zero-quantity items persist
- Both magazine and inventory are checked during reloads

---

## Client-Side Feedback

### Tracer System

Bullet tracers spawn at the **live muzzle position** (not server origin):
- Client finds equipped tool's best muzzle attachment/part
- Tracer position updated in real-time (follows player movement)
- Muzzle flash spawns at live muzzle position

**Note:** Muzzle attachment name must be >= 100 points for reliable detection.

### Reload Popups

Server emits events to client:
- `eventType = "reloadStart"` → Show "RELOADING" popup (0.3s)
- `eventType = "reloadComplete"` → Show "RELOADED" popup (0.25s)

### Ammo HUD

Live-updating display shows:
- Current magazine ammo: `AmmoInMag`
- Reserve ammo: from inventory snapshot
- Status hint: "Reloading...", "Press R to reload", "No reserve ammo", etc.

---

## Common Issues & Fixes

| Issue | Cause | Fix |
|-------|-------|-----|
| Gun doesn't fire | Client script not created or tool name mismatch | Verify tool name matches gun ID and client script exists |
| Bullets spawn wrong position | Muzzle attachment not found or poorly named | Add `MuzzleAttachment` to tool Handle; ensure score >= 100 |
| Reload doesn't work | Ammo item ID not in InventoryConfig | Add ammo entry and link via `ammoItemId` in profile |
| Magazine shows wrong ammo | AmmoInMag attribute not initialized | Check that server initializes magazine on tool equip |
| Fire rate too fast | cooldownSeconds too low | Increase cooldownSeconds (e.g., 0.15 instead of 0.05) |
| Spread too much | spreadAngle too high or accuracy too low | Reduce spreadAngle to 2–5; increase accuracy to 0.8+ |
| Ammo doesn't disappear when used up | Cleanup not running | Ensure CombatService reload consumes from inventory properly |

---

## Checklist for New Gun

- [ ] Add gun item to `InventoryConfig.Items`
- [ ] Add ammo item to `InventoryConfig.Items`
- [ ] Add gun profile to `WEAPON_PROFILES` in CombatService
- [ ] Create client combat script (e.g., `MyGunCombat.client.luau`)
- [ ] Create tool in Studio with correct name
- [ ] Add `MuzzleAttachment` to tool's Handle
- [ ] Test firing and reload
- [ ] Test ammo HUD display
- [ ] Verify magazine transitions to reserve ammo correctly
- [ ] Verify ammo disappears when consumed

---

## Testing Checklist

1. **Equip gun** → Check HUD shows correct mag capacity
2. **Fire shots** → Check mag ammo decrements in HUD
3. **Empty magazine** → Check "No ammo" feedback appears
4. **Press R to reload** → Check reload popup and wait time
5. **Reload complete** → Check mag refilled from reserve
6. **Empty reserve** → Check "No reserve ammo" message
7. **Bullet tracer** → Check tracer spawns from muzzle, not hand
8. **Ammo consumption** → Check ammo disappears from inventory when used up

---

## Performance Notes

- Raycast distance should match game map size
- High `bulletsPerShot` (shotgun) raycast multiple times; adjust range if needed
- Reload time should feel natural (0.8s–3s typical)
- Magazine capacity depends on ammo item maxStack; keep aligned

---

## References

- **CombatService.luau** – Gun profiles, shot firing, reload logic
- **InventoryConfig.luau** – Item definitions, ammo linking
- **WeaponAmmoHud.client.luau** – Live ammo display
- **CombatFeedback.client.luau** – Tracer, muzzle flash, reload popups
- **PistolCombat.client.luau / ARCombat.client.luau** – Example client scripts
