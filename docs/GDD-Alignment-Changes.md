# GDD Alignment Change Document

## Scope
This document lists all implementation changes needed to make tool costs and job payouts match the GDD exactly for:
- Burglary tools and payouts
- Hacking tools and payouts
- Fishing rod costs and fish payout behavior

## Executive Result
Current implementation does not match the GDD exactly.
Main gaps are:
- Tool prices are different from GDD values.
- Burglary payout ranges are different from GDD values.
- Burglary payout level bonus is not applied.
- Hacking payout ranges are different from GDD values.
- Fishing fish size multipliers are not applied to sell value.

---

## 1) Tool Cost Changes Required

### 1.1 Lockpick
- GDD target: 150
- Current value: 120
- Change needed: set lockpick price to 150.
- File to update: src/shared/InventoryConfig.luau
- Current key: lockpick.baseValue

### 1.2 Hacking tools
Set these exact values:
- hackchip: 250 (currently 2500)
- signalbooster: 500 (currently 5000)
- decryptor: 1000 (currently 9000)
- quantumspike: 1500 (currently 15000)
- ultimatedeck: 3000 (currently 25000)

File to update:
- src/shared/InventoryConfig.luau

### 1.3 Fishing rods
Set these exact values:
- fishingrod_basic: Free (0) (currently 350)
- fishingrod_2: 2500 (currently 900)
- fishingrod_3: 7500 (currently 1700)
- fishingrod_4: 15000 (currently 2900)
- fishingrod_ultimate: 40000 (currently 4600)

File to update:
- src/shared/InventoryConfig.luau

Note:
- The game already grants starter rod on join, but store/base pricing still does not match the GDD table.

---

## 2) Burglary Payout Changes Required

### 2.1 Pickpocket base payout ranges
GDD target ranges:
- Low: 50 to 100
- Middle: 100 to 180
- High: 180 to 300

Current implementation ranges:
- Low: 60 to 150
- Middle: 85 to 220
- High: 120 to 300

Change needed:
- Replace pickpocket reward tiers per area so min and max align to GDD exactly.

File to update:
- src/shared/BurglaryConfig.luau
- Table: BurglaryConfig.RewardTiersByAction.pickpocket

### 2.2 House burglary base payout ranges
GDD target ranges:
- Low: 200 to 400
- Middle: 400 to 1000
- High: 1000 to 2000

Current implementation ranges:
- Low: 180 to 430
- Middle: 260 to 680
- High: 360 to 950

Change needed:
- Replace house reward tiers per area so min and max align to GDD exactly.

File to update:
- src/shared/BurglaryConfig.luau
- Table: BurglaryConfig.RewardTiersByAction.house

### 2.3 Burglary level bonus application
GDD rule:
- Burglary gets +10% payout every 5 levels (max +80%).

Current behavior:
- Burglary reward is resolved from base reward (with zone multiplier), but no JobConfig payout bonus is applied in server payout logic.

Change needed:
- Apply JobConfig.getPayoutBonusPercent for burglary before final pending reward money is stored.

File to update:
- src/server/BurglaryService.luau
- Function area: resolveSuccess (where rewardMoney is calculated)

---

## 3) Hacking Payout Changes Required

### 3.1 Base payout ranges by ATM area
GDD target ranges:
- Low ATM: 400 to 800
- Middle ATM: 1200 to 1800
- High ATM: 2000 to 3500
- Bank ATM: 6000 to 11000

Current implementation ranges:
- Low ATM: 450 to 1050
- Middle ATM: 1150 to 2450
- High ATM: 1850 to 4350
- Bank ATM: 5600 to 12600

Change needed:
- Replace HackingConfig reward tiers so base min/max match GDD exactly.

File to update:
- src/shared/HackingConfig.luau
- Table: HackingConfig.RewardTiersByArea

### 3.2 Hacking level bonus
GDD rule:
- Hacking gets +10% payout every 5 levels (max +80%).

Current behavior:
- This is already applied correctly through JobConfig.getPayoutBonusPercent in HackingService.

No change required:
- src/server/HackingService.luau
- Function: applyHackingPayoutBonus

---

## 4) Fishing Prize/Payout Changes Required

### 4.1 Fish base values
GDD base fish values:
- Small 20, Medium 35, Big 75, Rare 150, Golden 450, Mythical 1000

Current behavior:
- Base fish values match these numbers.

No base value change required:
- src/shared/FishingConfig.luau
- src/shared/InventoryConfig.luau

### 4.2 Fish size multipliers and final sell value
GDD rule:
- Size multiplier affects final fish value:
  - Small x1
  - Medium x2
  - Big x3
  - Rare x4
  - Golden x5
- Max final fish value should reach 5000.

Current behavior:
- Size is rolled and sent to client (sizeId, sizeLabel), but fish sale payout uses only item base value.
- No size multiplier is applied in sell flow.

Change needed:
- Persist caught fish size metadata with the item instance.
- Update fish sell logic to apply multiplier based on stored size tier.
- Cap final fish value at 5000 per GDD.

Files to update:
- src/server/FishingService.luau (when creating reward/catching fish)
- src/server/InventoryService.luau (sellFishItem payout calculation)

---

## 5) Optional Consistency Check After Changes
After implementing all above, validate these exact outputs:
- Lockpick purchase cost = 150
- Hacking tool costs = 250/500/1000/1500/3000
- Rod costs = 0/2500/7500/15000/40000
- Burglary ranges match GDD by area and action
- Burglary and hacking level bonus both apply every 5 levels up to +80%
- Hacking level 40 bank final payout range = 10800 to 19800
- Fish selling uses base x size multiplier with max 5000

---

## Files Impacted Summary
- src/shared/InventoryConfig.luau
- src/shared/BurglaryConfig.luau
- src/server/BurglaryService.luau
- src/shared/HackingConfig.luau
- src/server/FishingService.luau
- src/server/InventoryService.luau
