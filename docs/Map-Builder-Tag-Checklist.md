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

## Ammo Shop

Purpose:
- Buy ammo bundles for weapons.

Tags (both required):
- `shop`
- `ammo`

Legacy fallback:
- Tag `Store` alone also opens the ammo shop (backwards-compatible).

Prompt behavior:
- Opens store UI (ammo panel only).
- Buy ammo (action BuyStoreItem).

## Fishing Shop

Purpose:
- Buy fishing rods and sell caught fish.

Tags (both required):
- `shop`
- `fishing`

Prompt behavior:
- Opens store UI (rods + sell fish panels).
- Buy rods (action BuyStoreItem).
- Sell fish (action SellFish).

## Hacking Shop

Purpose:
- Buy hacking tools (Hack Chip, Signal Booster, Decryptor, Quantum Spike, Ultimate Deck).

Tags (both required):
- `shop`
- `hacking`

Prompt behavior:
- Opens store UI (hacking gear buy panel + owned counts panel).
- Buy tools (action BuyStoreItem).

## Fishing Area

Purpose:
- Enables fishing cast zones.

Required:
- BasePart with IsFishingArea = true

Recommended:
- FishingAreaType = low | middle | high

Runtime behavior:
- Server tags valid parts as FishingArea and applies level gating from fishing config.

## Vehicle (CarService)

Purpose:
- Registers a drivable vehicle handled by server CarService.

Tag:
- car

Required model children:
- Configurations
- Chassis (BasePart)
- DriveSeat (VehicleSeat or Seat)

Optional children:
- Thruster parts (for suspension/wheel visual behavior)
- LocalCarScript (legacy client vehicle controller)

Runtime behavior:
- Tagged car models are auto-registered at runtime.
- If LocalCarScript is missing, fallback server drive is used.

## Quick Placement Checklist

1. Add the correct CollectionService tag to each interaction object.
2. Set ownership attributes where required (for safes/repair tables).
3. Ensure each tagged object has at least one BasePart (or a Model with a valid part/PrimaryPart).
4. Test in play mode: approach object, verify prompt appears, and confirm the correct UI opens.
5. Verify action flow:
- WeaponVendor: case purchase
- RepairTable: repair only
- PawnShop: pawn weapons + buy lockpicks
- Ammo shop (`shop` + `ammo`): buy ammo bundles
- Fishing shop (`shop` + `fishing`): buy rods, sell fish
- Hacking shop (`shop` + `hacking`): buy hacking tools
