# Player Down & Revival System Setup Guide

## Overview
The Downed & Revival system manages player incapacitation states, auto-revive mechanics, carry/stomp combat, ragdoll physics, and hospital respawning. Players enter a "downed" state when health depletes, with options to revive themselves, be revived by allies, or be stomped/killed.

**Key Features:**
- Ragdoll physics with collision enforcement
- 20-second auto-revive countdown (optional)
- Player-to-player carry (hold incapacitated ally)
- Stomp execution mechanic (attack downed player)
- Custom animation support via player attributes
- Hospital respawn on official death
- Camera focus on downed player
- Bandage self-revive option

## Core Files

| File | Purpose |
|------|---------|
| `src/server/DownedService.luau` | Main downed state logic, ragdoll, carry/stomp |
| `src/client/DownedCamera.client.luau` | Camera override when downed |
| `src/client/DownedAnimations.client.luau` | Custom animation state machine |
| `src/client/DownedTimers.client.luau` | HUD timer display and auto-revive countdown |
| `src/shared/DownedRemotes.luau` | Remote event names |
| `src/client/DownedPromptFilter.client.luau` | Prompt availability based on state |

## State Diagram

```
NORMAL
  ↓ (health ≤ 0)
DOWNED (ragdoll, 20s auto-revive timer)
  ├→ REVIVED (revive prompt or bandage use)
  │    └→ NORMAL (health restored to 40)
  ├→ CARRIED (another player holds)
  │    └→ REVIVED or DROPPED
  ├→ STOMP (enemy executes with melee)
  │    └→ OFFICIAL_DEAD (animation, then hospital respawn)
  └→ AUTO_REVIVE (timer expires without revive)
       └→ OFFICIAL_DEAD → HOSPITAL_SPAWN

```

## Setup Instructions

### 1. Configure Down Constants

Edit [`src/server/DownedService.luau`](../src/server/DownedService.luau) at the top:

```lua
local NORMAL_WALK_SPEED = 16
local NORMAL_JUMP_POWER = 50
local REVIVE_HEALTH = 40              -- Health restored on revive (not full)
local AUTO_REVIVE_ENABLED = true      -- Allow auto-revive after timer
local AUTO_REVIVE_SECONDS = 20        -- Countdown to auto-revive
local OFFICIAL_DEATH_ANIMATION_SECONDS = 1.5  -- Death animation duration
local REVIVE_HOLD_SECONDS = 4         -- How long reviver must hold prompt
local CARRY_HOLD_SECONDS = 0.4        -- How long to pick up downed player
local STOMP_MAX_DISTANCE = 8          -- Range to stomp downed player
local STOMP_ALIGN_DISTANCE = 4        -- Auto-align distance for stomp
local STOMP_ANIMATION_SECONDS = 0.7   -- Stomp attack animation duration
local STOMP_REQUEST_COOLDOWN = 0.2    -- Spam prevention on stomp trigger
local DOWNED_GROUND_BUFFER = 2.8      -- How high above ground to float when downed
local DOWNED_HARD_FALLBACK_Y = -120   -- Absolute fallback Y (map underflow)
local LIMB_GROUND_MARGIN = 0.12       -- Margin between limbs and ground
```

### 2. Set Up Hospital Spawn Point

Tag a SpawnLocation (or any BasePart) with Hospital attribute:

**Option A: Use Attribute (Preferred)**
```
Part named "HospitalSpawn"
├─ Attribute: IsHospitalSpawn = true
└─ Position: Choose safe spawn location (not in combat)
```

**Option B: Use Name Convention (Fallback)**
```
Part name contains "Hospital" (case-insensitive)
├─ Will auto-detect as spawn point
└─ Fallback: First SpawnLocation in workspace
```

**Studio Setup Example:**
```
1. Create a Part at safe location (e.g., -50, 20, 100)
2. Select part in Explorer
3. In Properties, set Name = "HospitalSpawn"
4. Click Attribute → Add Attribute
5. Name: IsHospitalSpawn, Type: boolean, Value: true
6. Script will now teleport dead players here on auto-revive timeout
```

### 3. Animation ID Configuration

Players can define custom animations for downed states via **player attributes**:

**Attribute Format:**
```lua
Player:SetAttribute("DownedAnimId", 0)      -- Downed animation ID (0 = none)
Player:SetAttribute("CarriedAnimId", 0)     -- Carried animation ID
Player:SetAttribute("StompAnimId", 0)       -- Stomp/execution animation ID
Player:SetAttribute("OfficialDeathAnimId", 0)  -- Death animation ID
```

**How to Use:**
```lua
-- Server-side code or admin panel:
local player = Players:FindFirstChild("PlayerName")
player:SetAttribute("DownedAnimId", 12345678)  -- RBXASSETID format

-- client/DownedAnimations.client.luau auto-detects and plays
```

**Animation ID Sources:**
- Roblox Animation Editor: `rbxassetid://12345678`
- Asset store: Search "downed animation" or "death pose"
- Format: Number only or full `rbxassetid://` string

### 4. Configure Ragdoll Physics

Ragdoll constraints are auto-enabled when downed. Adjust constraints in [`src/server/DownedService.luau`](../src/server/DownedService.luau):

```lua
local function createRagdollConstraint(part1, part2, minorAxis, majorAxis)
	local attachment0 = Instance.new("Attachment")
	attachment0.Parent = part1

	local attachment1 = Instance.new("Attachment")
	attachment1.Parent = part2

	local constraint = Instance.new("BallSocketConstraint")
	constraint.Attachment0 = attachment0
	constraint.Attachment1 = attachment1
	-- Optional: constraint.UpperAngle = 90 -- Limit rotation
	constraint.Parent = part1
	return constraint
end
```

To make ragdoll **stiffer** (less floppy):
- Reduce `UpperAngle` values
- Increase character model mass (edit humanoid for more weight effect)

To make ragdoll **looser** (more ragdoll-like):
- Increase `UpperAngle` values or remove constraint limits

## Runtime Mechanics

### Entering Downed State
```
Player health → 0
  ↓
DownedService.forceDown(player) fires
  ↓
Set attributes:
  ├─ IsDowned = true
  ├─ DownedAnimationState = "downed"
  └─ Start auto-revive timer if enabled
  ↓
Enable ragdoll collisions
  ├─ Lock limbs to prevent clipping
  ├─ Disable GetUp behavior
  └─ PlatformStand = true
  ↓
Camera shifts to look down at player
  ↓
Prompts become unavailable (except revive/stomp)
```

### Staying Downed
Every 0.25 seconds while downed:
```
maintainDownedStability(player)
  ├─ Raycast down to find ground
  ├─ If character is sinking below ground buffer:
  │   └─ Lift character up (gravitational anti-clip)
  ├─ Check if limbs are below ground:
  │   └─ Lift relevant limbs to margin above ground
  └─ Broadcast snapshot (timer remaining) to client HUD
```

### Revival via Prompt
```
Ally player approaches downed player
  ↓
ProximityPrompt appears: "Revive [PlayerName]" (hold 4 sec)
  ↓
Player holds button for REVIVE_HOLD_SECONDS
  ↓
DownedService.revive(player) fires
  ├─ Set Humanoid health = REVIVE_HEALTH (40)
  ├─ Disable ragdoll (PlatformStand = false)
  ├─ Restore auto-rotate
  ├─ Animation state = "normal"
  ├─ IsDowned = false
  ├─ Drop any carry welds
  └─ Player stands up automatically
  ↓
Player rejoins combat at reduced health
```

### Revival via Bandage
```
Downed player uses "Bandage" item (E key)
  ↓
InventoryService.consumeCarried("bandage", 1) fires
  ↓
DownedService.revive(player) fires
  ├─ Same as prompt revive (restores 40 health)
  ├─ Bandage removed from inventory
  └─ All ragdoll constraints removed
  ↓
Player stands up
```

### Carry Mechanic
```
Ally player walks to downed target
  ↓
ProximityPrompt appears: "Carry [PlayerName]" (hold 0.4 sec)
  ↓
Ally holds prompts
  ↓
DownedService.tryCary(carrier, target) fires
  ├─ Check distance (STOMP_MAX_DISTANCE)
  ├─ Create WeldConstraint(carrier.RightHand → target.RootPart)
  ├─ Set target.DownedAnimationState = "carried"
  └─ Carrier can move with target held
  ↓
Carrier can drop target (prompt release) or revive
  ↓
Target can't do anything while carried (frozen)
```

### Stomp Mechanic
```
Enemy player approaches downed target (<8 studs)
  ↓
Enemy initiates stomp attack (E or admin force)
  ↓
DownedService.tryStomp(attacker, target) fires
  ├─ Validate distance & target state (must be downed)
  ├─ Lock attacker in place for 0.7s
  ├─ Play stomp animation on attacker & target
  ├─ After animation: Kill target (health = 0)
  └─ Force "official_dead" animation state on target
  ↓
Target enters death sequence:
  ├─ Play official death animation (1.5s)
  ├─ After animation: Teleport to hospital spawn
  └─ Full respawn (health restored, all debuffs cleared)
  ↓
Attacker can move again (0.2s cooldown before next stomp)
```

### Auto-Revive Timeout
```
Player downed with AUTO_REVIVE_ENABLED = true
  ↓
Start 20 second countdown HUD timer
  ↓
If revived before timer expires:
  └─ Cancel auto-revive, return to normal
  ↓
If timer reaches 0:
  ├─ Force official death animation
  ├─ After animation: Teleport to hospital
  ├─ Health = 100 (full restore on hospital spawn)
  ├─ All ragdoll constraints removed
  └─ Player respawns standing up
```

## Common Workflows

### Adding Custom Downed Animation
```lua
-- 1. Get animation ID from Roblox (asset store or editor)
-- 2. Set on player via admin panel or code:
local player = Players:FindFirstChild("PlayerName")
player:SetAttribute("DownedAnimId", 12345678)

-- 3. Next time player is downed, animation auto-plays
-- 4. To disable: Set to 0 or remove attribute
```

### Testing Hospital Respawn
```
1. Make sure HospitalSpawn part exists with IsHospitalSpawn = true
2. Use admin panel: Click "Downed" on a player
3. Wait 20 seconds (or let timer expire in HUD)
4. Player should teleport to hospital spawn
5. If doesn't teleport: Check console for pathfinding errors
```

### Customizing Revive Behavior
```lua
-- In DownedService.revive():
local oldHealth = humanoid.Health
humanoid.Health = REVIVE_HEALTH  -- Currently 40 (hardcoded)

-- To change: Edit REVIVE_HEALTH constant at top
local REVIVE_HEALTH = 60  -- More health on revive
```

### Testing Carry Mechanic
```
1. Down player A
2. Approach with player B
3. Hold "Carry" prompt for 0.4 seconds
4. Player A should attach to player B's right hand
5. Try moving around while carrying
6. Release: Drop player A (creates small weld break)
```

### Testing Stomp Execution
```
1. Down player A
2. Approach with player B
3. Use admin panel: Force "downed" state on C (attacker)
4. Fire stomp remote:
   remote:FireServer("performStomp", targetOfTypePlayer)
5. Player A should play death animation and respawn at hospital
```

## Troubleshooting

| Issue | Cause | Solution |
|-------|-------|----------|
| Camera doesn't follow downed player | DownedCamera.client.luau not required or erroring | Check client errors in Output; verify file exists |
| Character falls through map when downed | DOWNED_GROUND_BUFFER too low | Increase to 3-4 studs |
| Ragdoll looks stiff/unnatural | Constraint UpperAngle too restrictive | Reduce constraint limits or remove constraints entirely |
| Hospital respawn doesn't work | HospitalSpawn part not tagged correctly | Ensure part has IsHospitalSpawn attribute set to true |
| Auto-revive doesn't trigger | AUTO_REVIVE_ENABLED = false | Check constant at top; set to true |
| Revive prompt doesn't appear | Player outside REVIVE_HOLD_SECONDS range or target not downed | Walk closer, ensure target has IsDowned = true |
| Carry animation looks broken | CarriedAnimId attribute missing | Set CarriedAnimId to valid animation ID or 0 (none) |
| Stomp cooldown feels too slow | STOMP_REQUEST_COOLDOWN too high | Lower to 0.1s for faster spam (may feel abusive) |
| Character stuck in downed state after repair | IsDowned attribute not cleared | Manually set IsDowned = false via admin or force revive |
| Timer keeps counting down in HUD | Auto-revive snapshot not updating | Check maintainDownedStability loop is running (0.25s interval) |

## Integration with Other Systems

### InventoryService
- Bandage usage triggers revive via `useRule = "heal_or_self_revive"`
- Death triggers MoneyService.handleDeath (wallet loss + cash drop)

### MoneyService
- Death loss applied when downed (via DEATH_WALLET_LOSS_FRACTION)
- Lost cash spawned near death location

### CombatService
- All damage paths must call DownedService.forceDown if health ≤ 0
- Melee attacks can trigger stomp if target is already downed

### JobService
- Stomp execution may grant combat XP
- Reviving allies may grant cooperative XP (future feature)

## Performance Considerations

- **Ragdoll constraints**: Created once per downed event, destroyed on revive (no per-frame overhead)
- **Stability checks**: Every 0.25s per downed player only (minimal impact)
- **Snapshots**: Broadcast every 0.25s to client HUD (light data)
- **Camera override**: Only active when IsDowned = true (no permanent cost)

## Customization Ideas

### Soft Revival (Increase Recovery Health)
```lua
-- Edit REVIVE_HEALTH = 80
-- Players recover closer to full on revive (less time to get health back)
```

### Faster Auto-Revive
```lua
-- Edit AUTO_REVIVE_SECONDS = 10
-- Players auto-revive after 10 seconds instead of 20
```

### No Carry Mechanic
```lua
-- Comment out carry logic in DownedService
-- Players can only be revived or stomped (tactical change)
```

### Bandage as Last Resort Only
```lua
-- Add check: Only allow bandage revive if no allies nearby
-- Require proximity to allies for revive prompts (cooperative gameplay)
```

## Next Steps

- Tag hospital spawn location with IsHospitalSpawn = true
- Test full downed → stomp → hospital respawn flow
- Configure animations via player attributes (optional but recommended)
- Integrate with your melee combat system to call forceDown on lethal hits
- Test carry mechanic with allies (2+ player scenario)
