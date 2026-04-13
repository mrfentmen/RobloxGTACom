# Map Builder Tag Checklist

Use this as a quick setup reference for world interaction points.

## Safe

Purpose:
- Player-owned protected storage.

Tag:
- Safe

Recommended attributes:
- OwnerUserId = number

Prompt behavior:
- Opens safe UI access window when valid owner interacts.

## ATM

Purpose:
- Wallet and bank deposit/withdraw access.

Detection:
- Name part ATM or set IsATM = true (depending on your ATM setup).

Prompt behavior:
- Opens ATM interaction window.

## Weapon Vendor

Purpose:
- Buy/open weapon cases.

Tag:
- WeaponVendor

Prompt behavior:
- Opens vendor UI (case purchase flow).

## Repair Table

Purpose:
- Repair weapon durability.

Tag:
- RepairTable

Recommended attributes:
- OwnerUserId = number (if ownership-restricted placement)

Prompt behavior:
- Opens repair UI.

## Pawn Shop

Purpose:
- Pawn carried weapons for cash.

Tag:
- PawnShop

Prompt behavior:
- Opens pawn UI.

## Store

Purpose:
- Buy fishing rods and sell fish.

Tag:
- Store

Prompt behavior:
- Opens store UI.
- Buy rods (action BuyStoreItem).
- Sell fish (action SellFish).

## Fishing Area

Purpose:
- Enables fishing cast zones.

Required:
- BasePart with IsFishingArea = true

Recommended:
- FishingAreaType = low | middle | high

Runtime behavior:
- Server tags valid parts as FishingArea and applies level gating from fishing config.

## Quick Placement Checklist

1. Add the correct CollectionService tag to each interaction object.
2. Set ownership attributes where required (for safes/repair tables).
3. Ensure each tagged object has at least one BasePart (or a Model with a valid part/PrimaryPart).
4. Test in play mode: approach object, verify prompt appears, and confirm the correct UI opens.
5. Verify action flow:
- WeaponVendor: case purchase
- RepairTable: repair only
- PawnShop: pawn weapons
- Store: buy rods and sell fish
