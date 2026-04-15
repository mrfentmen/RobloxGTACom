# Luck System Overview

This document explains how luck works across Fishing, Burglary, and Hacking.

## Core rule

Luck changes reward quality odds.

Luck does not:
- Guarantee success
- Directly add flat money
- Replace level or item requirements

Luck does:
- Shift weighted rolls toward better tiers
- Improve probability of higher quality outcomes

## 1. Fishing luck

Where fishing luck comes from:
- Area luck
- Rod luck
- Bite zone bonus (green or yellow)

High-level behavior:
- Green hit: normal luck bonus
- Yellow hit: higher luck bonus
- Higher luck makes better fish tiers and larger size tiers more likely

What fishing luck affects:
- Fish type roll quality
- Fish size roll quality

What fishing luck does not affect:
- Whether cast starts
- Basic minigame timing window itself
- Direct money multiplier (fish value still comes from item economy)

Main references:
- src/shared/FishingConfig.luau
- src/server/FishingService.luau

## 2. Burglary luck

Where burglary luck comes from:
- Minigame stop zone result

High-level behavior:
- Green stop: standard luck bonus
- Yellow stop: higher luck bonus

What burglary luck affects:
- Weighted reward tier roll (for pickpocket and house actions)

What burglary luck does not affect:
- Minigame start validation
- Lockpick requirement for house actions
- Direct payout multiplication separate from tier roll

Main references:
- src/shared/BurglaryConfig.luau
- src/server/BurglaryService.luau

## 3. Hacking luck

Where hacking luck comes from:
- Performance quality in the memory sequence minigame
- Faster clean completion yields higher luck bonus

High-level behavior:
- All successful hacks roll from area reward tiers
- Higher performance luck shifts tier weights upward

What hacking luck affects:
- Reward tier probability on successful hack

What hacking luck does not affect:
- Tool consumption (tool is consumed at attempt start)
- Success from wrong input or timeout
- Direct payout multiplication outside tier + job payout bonus

Main references:
- src/shared/HackingConfig.luau
- src/server/HackingService.luau

## 4. Job payout bonus vs luck

Luck and payout bonus are different layers:
- Luck: influences which reward tier is rolled
- Job payout bonus: applies after base reward is rolled

Simplified order:
1. Validate action and requirements
2. Resolve success or failure
3. On success, roll reward tier using luck-influenced weights
4. Apply job payout bonus if configured
5. Grant final payout and XP

## 5. Balancing tips

If rewards feel too random:
- Tighten tier weights so middle tiers dominate more

If yellow zones feel weak:
- Increase yellow luck bonus
- Reduce green luck bonus gap

If progression feels flat:
- Increase higher-tier value spacing
- Increase area-based base tier value differences

If rewards spike too hard at top end:
- Reduce top-tier weights
- Keep jackpot tiers rare even with strong luck

## 6. Debug checklist

When testing luck behavior:
- Record at least 50 to 100 outcomes per action and zone
- Compare green vs yellow outcome distribution
- Verify higher-tier frequency increases with better luck source
- Confirm direct payout is not multiplied solely by luck
- Confirm failures still fail regardless of luck
