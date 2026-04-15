# Burglary Mechanics Setup and Usage

This document explains the GDD-based burglary minigame system and how to set it up in-game.

## Files involved
- src/shared/BurglaryConfig.luau
- src/shared/BurglaryRemotes.luau
- src/server/BurglaryService.luau
- src/client/Burglary.client.luau
- src/server/InventoryService.luau
- src/server/JobService.luau
- src/shared/JobConfig.luau
- src/shared/InventoryConfig.luau

## 1. Core concept

The burglary system uses a unified **stop-bar minigame** for two burglary actions:
1. **House lockpicking** (using lockpicks on doors)
2. **NPC pickpocketing** (stealing from NPCs, no tools required)

Both actions use the same minigame mechanic:
- A line moves horizontally across a stop-bar
- Player clicks to stop the line
- If the line lands in the green zone: **success** (rewards money and XP)
- If the line lands in the yellow zone (nested inside green): **success with luck bonus** (better rewards)
- If the line lands outside green: **failure** (no rewards, lockpick still consumed for doors)

Lockpick use:
- House lockpicking consumes 1 lockpick per attempt
- NPC pickpocketing does not consume lockpicks

## 2. Required item setup

Lockpick item id:
- `lockpick`

Added in inventory config as:
- category: burglary
- maxStack: 20

For testing, grant lockpicks through your debug flow. Players need at least 1 lockpick in inventory to attempt house lockpicking.

Lockpick usage rules (house doors only):
- The player must carry at least 1 lockpick
- The lockpick is consumed on the attempt (success or failure)
- If missing, a validation error blocks the minigame start

## 3. House target setup in Studio

### Burglary doors
Mark doors using either:
- CollectionService tag `BurglaryDoor`
- or Attribute `IsBurglaryDoor = true`

Optional attributes:
- `BurglaryAreaType`: One of `low`, `middle`, or `high` (determines reward tier)
- `OwnerUserId`: Player user ID of the door owner (if set, owner skips minigame)

Owner behavior:
- If the triggering player matches the configured owner, the door grants instant success (no minigame)
- Owners receive no payout, no XP, and no cooldown on their own door

## 4. NPC pickpocket targets

### NPC setup
Mark NPCs using either:
- CollectionService tag `PickpocketNpc`
- or Attribute `IsPickpocketNpc = true`

Optional attributes:
- `BurglaryAreaType`: One of `low`, `middle`, or `high` (determines reward tier)

NPC behavior:
- Proximity check: Player must be within 10 studs of the NPC
- No tools required: Pickpocket attempt works with empty hands
- Prompts appear as: "Pickpocket [NpcName]"

## 5. Level gating and area unlocks

Configured in `BurglaryConfig`:
- Level 1: Unlock `low` area (doors, pickpockets)
- Level 5: Pickpocket feature becomes usable
- Level 10: Unlock `middle` area (higher-value targets)
- Level 20: Unlock `high` area (premium targets)

Player level is read from JobService for job id `burglary`.

## 6. Minigame mechanics

### Minigame duration and speed

Configured in `BurglaryConfig.Minigame`:
- `durationSeconds`: 3.2 seconds total (configurable)
- `updateRate`: 0.06 seconds between client updates
- `lineSpeedByAction`: Line speed varies by action type
  - `pickpocket`: 0.95 (slower, easier)
  - `house`: 1.05 (faster, harder)

### Zone generation

For each minigame attempt:
- A random **green zone** is generated (success zone)
  - Size: random between `greenMinSize` (0.2) and `greenMaxSize` (0.32)
  - Position: random anywhere on the stop-bar
- A random **yellow zone** is generated inside the green zone (luck bonus zone)
  - Size: `greenSize * yellowRatio` (0.32 ratio by default)
  - Position: randomly placed within green zone, but constrained to not overflow

### Stopping the line

The player clicks LMB (left mouse button) to stop the line mid-animation.

Success outcomes (by zone):
- **Green zone only**: Successful harvest. Money and XP awarded.
- **Yellow zone**: Successful harvest **with luck bonus**. Better rewards granted (higher tier rolls).
- **Outside green zone**: Failure. No rewards. Lockpick is still consumed (doors only).

### Luck impact on rewards

Luck bonus affects the **reward tier roll**, not the base success rate.

When stopping in yellow zone:
- Luck multiplier = 1.05x
- Rewards roll upward in tier distribution (more high-value tiers)

When stopping in green zone (not yellow):
- Luck multiplier = 0.35x
- Standard tier distribution

Example:
- Pickpocket in low area, yellow zone: Higher chance of jackpot tier vs scraps tier
- House in high area, green zone: Lower chance of haul tier vs drawers tier

## 7. Reward tiers by action type

### Pickpocket rewards
Tiers (in order of value): scraps → wallet → cleanlift → jackpot

Base money values (scaled by area luck):
- `low` area: scraps=60, wallet=85, cleanlift=115, jackpot=150
- `middle` area: scraps=85, wallet=120, cleanlift=165, jackpot=220
- `high` area: scraps=120, wallet=170, cleanlift=225, jackpot=300

### House lockpicking rewards
Tiers (in order of value): drawers → nightstand → stash → haul

Base money values (scaled by area luck):
- `low` area: drawers=180, nightstand=260, stash=330, haul=430
- `middle` area: drawers=260, nightstand=360, stash=500, haul=680
- `high` area: drawers=360, nightstand=500, stash=720, haul=950

XP is awarded per action (configurable by action type and area type).

## 8. Cooldowns

Each action type has a cooldown to prevent rapid spam:
- House lockpicking cooldown: Cooldown per door (configurable, default ~5 seconds)
- NPC pickpocketcooldown: Cooldown per NPC (configurable, default ~5 seconds)

After a cooldown expires, the next attempt on that target is allowed.

## 9. Client HUD (Burglary.client.luau)

The client displays a minigame UI when a burglary attempt starts:

**HUD Components:**
- **Stop-bar frame** (centered near bottom of screen, 360×146 px)
- **Green zone** (green-colored region showing success zone)
- **Yellow zone** (gold-colored region nested inside green, showing luck bonus zone)
- **Moving line** (white vertical line that sweeps left-right)
- **Progress bar** (grey fill showing time elapsed)
- **Instruction text** ("Click to stop the line")

**Behavior:**
- HUD appears when minigame starts
- Line animates smoothly left-right based on server state
- Player clicks LMB to stop
- HUD hides when result is resolved

## 10. Server flow (BurglaryService.luau)

### Action initiation
Player presses prompt (door or NPC):
1. Server validates: level gate, item requirements, cooldown, proximity
2. If valid: starts minigame session
3. If invalid: sends "StartDenied" event to client with reason

### Minigame session
While minigame is active:
1. Server updates line position every frame (Heartbeat loop)
2. Server sends MinigameUpdate every 0.06 seconds to client
3. Client displays animated line based on updates
4. Player can click LMB anytime during the window

### Stopping
When player clicks LMB:
1. Client sends "Stop" action to server
2. Server checks: is linePosition in green zone?
   - If **yes, in green**: Check if also in yellow for luck bonus
     - If in yellow: Resolve success with luck bonus (1.05x multiplier)
     - If not in yellow: Resolve success with standard multiplier (0.35x)
   - If **no**: Resolve failure (no rewards)
3. Minigame session ends

### Resolution
On success:
- Roll reward tier using weighted distribution (boosted by luck)
- Add money to player wallet
- Grant burglary XP (scaled by area type)
- Set action cooldown
- Send "Resolved" event to client

On failure:
- No rewards granted
- Lockpick consumed (doors only)
- Set action cooldown
- Send "Failed" event to client with reason

## 11. Configuration tuning (BurglaryConfig.luau)

To adjust burglary difficulty and rewards, edit these values in `src/shared/BurglaryConfig.luau`:

### Minigame timing
- `Minigame.durationSeconds`: How long the stop-bar runs (default 3.2)
  - Increase for easier play, decrease for harder
- `Minigame.lineSpeedByAction`: Speed multiplier for line animation per action
  - `pickpocket: 0.95` (slower line, easier to stop in green)
  - `house: 1.05` (faster line, harder to stop in green)

### Zone geometry
- `Minigame.greenMinSize` / `greenMaxSize`: Green zone size range (default 0.2-0.32)
  - Larger = easier to hit
- `Minigame.yellowRatio`: Yellow zone size as fraction of green (default 0.32, ~1/3 of green)
  - Increase for bigger luck bonus zone

### Luck multipliers
- `Minigame.yellowLuckBonus`: Multiplier when stopping in yellow zone (default 1.05)
- `Minigame.greenLuckBonus`: Multiplier when stopping in green (not yellow) zone (default 0.35)

### Reward tiers
Edit `RewardTiersByAction` to adjust reward amounts by area type and tier:
- Increase values to make burglary more lucrative
- Decrease values to make it less rewarding

### XP rewards
Edit values in `Minigame.XpByActionAndArea` to adjust how much burglary XP each action/area grants.

## 12. Quick troubleshooting

**Minigame doesn't start:**
- Verify player meets level requirement (level 1+ for low areas, level 20+ for high areas)
- Verify player has lockpick in inventory (for house doors)
- Check console for "StartDenied" rejection reason

**Line animation looks broken:**
- Verify `Minigame.updateRate` and `durationSeconds` are reasonable (0.06 and 3.2 default)
- Verify client is receiving MinigameUpdate events every 0.06 seconds

**Pickpocket prompts don't appear:**
- Verify NPCs have tag `PickpocketNpc` or attribute `IsPickpocketNpc = true`
- Verify player is within 10 studs of NPC
- Verify player meets level requirement (level 5+ for low areas)

**Door prompts don't appear:**
- Verify doors have tag `BurglaryDoor` or attribute `IsBurglaryDoor = true`
- Verify player is within 14 studs of door
- Verify player meets level requirement for area type

**Rewards seem off:**
- Check `RewardTiersByAction` values in BurglaryConfig
- Verify area type is set correctly on doors/NPCs (determines tier levels)
- Check if luck multiplier is boosting as expected
