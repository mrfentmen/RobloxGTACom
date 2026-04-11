# Home Ownership Setup Guide

This guide explains how to set up homes that players can claim.

## What the system does

- A player can claim an unowned home (costs money first time).
- When the player leaves, the home is released and becomes claimable again.
- Returning players can reclaim a home for free, but only in their saved tier.
- The home safe contents are saved on leave and restored when they reclaim.
- One home per player at a time.

## Required server modules

These must be enabled in `init.server.luau`. PropertyOwnershipService must run before BurglaryService.

- PropertyOwnershipService
- BurglaryService
- InventoryService
- MoneyService

## Per-home setup in Studio

1. Select the home root Model.
2. Add the CollectionService tag: `MarketHome`.
3. Add a bool attribute: `OnMarketHome = true`.
4. Add a string attribute: `PropertyTier` — value: `low`, `middle`, or `high`.
5. (Optional) Add a string attribute: `PropertyId` for a stable DataStore key. Defaults to the model Name if omitted.
6. (Optional) Add a number attribute: `PropertyPrice = 5000` for first-time claim cost.
7. Tag the door with `BurglaryDoor`.
8. Tag the safe with `Safe`.

## Claim prompt

PropertyOwnershipService automatically creates a `MarketHomePrompt` ProximityPrompt on the home.

It looks for a prompt part in this order:
1. A `BasePart` named `ClaimPart` inside the model.
2. The first `BasePart` found anywhere in the model.

No script or extra object needed.

Prompt text:
- Unowned + price set: `Claim Home ($X)`
- Unowned + no price: `Claim/Reclaim Home`
- Owned: `Owned (PlayerName)`

## Pricing rules

- First-time claim: costs `PropertyPrice` if set. Player must have enough money.
- Reclaim (returning player, same tier): always free.

## Reclaim and tier rules

When a player leaves:
- Home is released (`OnMarketHome` resets to `true`).
- Safe contents are snapshotted and saved to DataStore.
- Home tier is saved to DataStore.

When a player returns:
- They can only claim a home matching their saved tier.
- Safe contents are restored on successful reclaim.

## Quick checklist

- Home Model tagged `MarketHome`.
- `OnMarketHome` bool attribute set to `true`.
- `PropertyTier` string attribute set (`low`, `middle`, or `high`).
- `PropertyPrice` number attribute set if the home costs money.
- Door tagged `BurglaryDoor`.
- Safe tagged `Safe`.

