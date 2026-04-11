# Burglary Mechanics Setup and Usage

This document explains how burglary is configured and how to use it in-game based on the current scripts.

## Files involved
- src/shared/BurglaryConfig.luau
- src/server/BurglaryService.luau
- src/server/InventoryService.luau
- src/server/JobService.luau
- src/shared/JobConfig.luau
- src/shared/InventoryConfig.luau

## 1. Core concept

Burglary supports:
- Picking house locks
- Stealing from player safes
- Robbing cash registers
- Pickpocketing other players

Lockpick use:
- Door, safe, and register actions consume 1 lockpick.
- Pickpocket does not consume lockpicks.

## 2. Required item setup

Lockpick item id:
- lockpick

Added in inventory config as:
- category burglary
- maxStack 20

If players need lockpicks for testing now, grant them through your existing debug flow.

Lockpick usage rules:
- The thief must carry at least 1 lockpick
- The lockpick must be equipped in hand for burglary actions
- If missing/not equipped, a UI notice is shown (for example: "You need a lockpick" or "Equip your lockpick first")

## 3. House and target setup in Studio

### Burglary doors
Mark doors using either:
- CollectionService tag BurglaryDoor
or
- Attribute IsBurglaryDoor = true

For ownerless testing doors, you can also use:
- CollectionService tag TestDoor

If your door uses a separate open/close script with a ProximityPrompt, tag that Script with:
- OpenDoorScript

If the property is claim-required, add a separate script and tag it:
- RentOrPurchaseScript

Optional attributes:
- BurglaryHouseId (string or number)
- BurglaryAreaType = low | middle | high
- owner or OwnerUserId = player owner user id
- OwnerName = player owner name

Owner behavior:
- If the triggering player matches the configured owner, the door grants house access immediately
- Owners do not need a lockpick for their own door
- Owners do not trigger burglary payout, XP, or burglary cooldown on their own door

OpenDoorScript behavior:
- On owner-configured doors, tagged OpenDoorScript handlers are ownership-gated
- Non-owners cannot use the open prompt unless they have active house access from a successful lockpick
- If no owner is configured, the door script behavior is left unchanged
- If RequirePurchaseForOwnership = true and no owner is set yet, non-owners are blocked until rented/purchased (unless lockpick house access is active)

Current rule:
- Non-test doors are treated as claim-required for opening. If not owned, they stay locked until claimed.

TestDoor ownership behavior:
- TestDoor is always treated as ownerless
- TestDoor ignores owner/OwnerUserId/OwnerName attributes for access gating
- TestDoor is excluded from rent/purchase ownership claiming
- TestDoor bypasses ownership gating for OpenDoorScript handling

RentOrPurchaseScript placeholder behavior:
- Marks the property and linked burglary objects as claim-required
- Adds/uses a RentOrPurchasePrompt so players can claim the property
- On claim, sets owner/OwnerUserId/OwnerName on the property and linked doors/safes/registers
- Current version is placeholder only (no payment transaction yet)

### Safes
Safes are detected via CollectionService tag Safe.

For local testing, you can also use tag TestSafe.

TestSafe ownership behavior:
- TestSafe uses fixed sentinel ownership for test registration:
  - OwnerName = testsafe
  - OwnerUserId / owner = 123456789
- TestSafe does not use normal Open Safe prompt
- Use the burglary safe flow (Rob Safe) to interact with TestSafe during tests
- TestSafe is excluded from rent/purchase ownership claiming

Optional attributes for burglary gating:
- BurglaryHouseId
- BurglaryAreaType

Important:
- Safe theft targets player-owned safe storage.
- Safe owner must be identified (owner or OwnerUserId attribute).
- If RequirePurchaseForOwnership = true and safe has no owner, opening is blocked until claimed via RentOrPurchaseScript flow.

Current rule:
- Non-test safes require ownership claim before opening. Unowned non-test safes cannot be opened via first-use auto-claim.

### Cash registers
Mark registers using either:
- CollectionService tag CashRegister
or
- Attribute IsCashRegister = true
or
- Part name cashregister or register

Optional attributes:
- BurglaryHouseId
- BurglaryAreaType

## 4. Level gating and area unlocks

Configured in BurglaryConfig:
- low unlock at level 1 (locks, registers, pickpocket appears but not usable)
- level 5 unlock pickpocket feature
- middle unlock at level 10 (high-value stores)
- high unlock at level 20 (premium areas)

Player level is read from JobService for job id burglary.

## 4.1 Burglary luck and fail chance

Lockpick actions now use a luck-based success roll:
- Door lockpick
- Safe crack
- Register crack

Configured in `src/shared/BurglaryConfig.luau`:
- `ActionSuccessChanceByArea`
- `LUCK_BONUS_PER_LEVEL`
- `MAX_LUCK_BONUS`
- `MIN_SUCCESS_CHANCE`
- `MAX_SUCCESS_CHANCE`

Formula used by the server:
- `baseChance = ActionSuccessChanceByArea[actionType][areaType]`
- `bonus = min(MAX_LUCK_BONUS, max(0, level - 1) * LUCK_BONUS_PER_LEVEL)`
- `finalChance = clamp(baseChance + bonus, MIN_SUCCESS_CHANCE, MAX_SUCCESS_CHANCE)`

Result:
- Roll succeeds if random <= `finalChance`.
- On failure, the action fails and no loot/access is granted.
- Lockpick is still consumed on the attempt.

## 5. Runtime prompts and flow

### Door prompt
Prompt:
- Pick Lock

On success:
- Consumes 1 lockpick
- Grants temporary house access for configured duration
- Gives house cash payout (with burglary level bonus)
- Grants burglary XP

On failure:
- Consumes 1 lockpick
- No house access is granted
- Door cooldown still applies

If the player is the configured owner of that door:
- No lockpick is consumed
- No burglary cash or XP is awarded
- The door simply grants normal house access

### Safe prompt
Prompt:
- Rob Safe

On success:
- Consumes 1 lockpick
- Steals up to configured item types from safe owner storage
- Transfers stolen items into thief carried inventory
- Grants burglary XP when items are stolen
- Opens safe UI for the thief for a short post-break-in window

On failure:
- Consumes 1 lockpick
- No safe theft/open occurs
- Safe cooldown still applies

### Register prompt
Prompt:
- Rob Register

On success:
- Consumes 1 lockpick
- Withdraws money from that register's stored balance (with burglary level bonus)
- Grants burglary XP

On failure:
- Consumes 1 lockpick
- No register payout is granted
- Register cooldown still applies

Register money behavior:
- Registers now store cash in RegisterMoney attribute
- Max money is area-based and stored in RegisterMaxMoney
- If a register is empty, robbery returns nothing until it refills
- Registers refill automatically over time based on BurglaryAreaType

### Pickpocket prompt
Prompt:
- Pickpocket [PlayerName]

On success (65% success rate):
- **No lockpick consumed** (free action, just cooldown)
- Steals 1-3 random item types from victim's inventory (up to 2 item types max)
- Steals $50-$150 from victim's wallet
- Grants thief burglary XP
- Applies burglary level bonus to stolen cash

On failure (35% chance):
- Nothing stolen but cooldown still applies
- Victim receives no notification

Gating:
- Requires level 5+ in burglary (unlocks mid-game)

Victim targeting:
- Proximity-based (within 6 studs of victim)
- Requires line of sight
- Can only pickpocket other players (not self)
- The prompt is hidden on your own character
- Victim is identified by their character HumanoidRootPart
- Pickpocket is disabled while the target is downed, so revive/carry/stomp prompts take precedence

## 6. Payout and bonus rules

Burglary base ranges are in BurglaryConfig:
- Register:
  - low 50-100
  - middle 100-180
  - high 180-300
- House lockpick cash:
  - low 200-400
  - middle 400-1000
  - high 1000-2000

Final cash = base roll with JobConfig burglary payout bonus applied.

Register payout note:
- A payout roll is still area-based, but final amount cannot exceed the register's current stored money.

## 7. Cooldowns and anti-spam

Per-instance cooldowns are applied for:
- Doors
- Safes
- Registers

Per-player-pair cooldown for:
- Pickpocket (between pickpocketer and victim pair): 30 seconds
  - Same player pair can't attempt pickpocket again until cooldown expires
  - Cooldown applied on both success and failure

House access is time-limited and keyed by house id per player.

## 8. Burglary XP

XP values are configured in BurglaryConfig:
- LockpickHouse
- Loot Safe
- LootRegister
- Pickpocket

XP is granted through JobService.AddXp(player, burglary, amount).

## 9. Troubleshooting

If prompt does not appear (doors/safes/registers):
- Verify tag or attribute is set correctly
- Verify the instance has or resolves to a BasePart for prompt parent

If action fails silently (doors/safes/registers):
- Player may have no lockpick
- Player level may be below area requirement
- House access may be missing for linked interior targets
- Target may be on cooldown
- Register may be empty and waiting to refill

If pickpocket prompt doesn't appear on other players:
- Verify pickpocketer is level 5+ in burglary
- Verify victim player is in game and has character loaded
- Ensure line of sight between pickpocketer and victim (no walls blocking)
- Check distance is within 6 studs
- Check that the target is not downed; downed players use revive/carry/stomp prompts instead

If pickpocket always fails:
- Normal: 35% failure rate (keep trying or wait for next victim)
- Check if cooldown is active between same player pair (30 seconds)
- Verify victim has inventory items (can't steal from empty inventory)
- Safe owner may be missing or offline
- Inventory may be full for stolen items

## 10. Tuning checklist

Tune values in src/shared/BurglaryConfig.luau:
- Access duration
- Per-target cooldowns
- Safe max item types stolen
- XP per action
- Area payout ranges
- Register refill timing and refill fraction
- Register max-money multiplier and starting fill fraction

Tune job scaling in src/shared/JobConfig.luau if needed.
