# Ownership Mechanics Setup and Usage

This document describes the current placeholder ownership system for homes, doors, safes, and registers.

It is intentionally designed to be extended later with full economy logic (rent timers, purchase prices, evictions, taxes, etc.).

## Files involved
- src/server/PropertyOwnershipService.luau
- src/server/BurglaryService.luau
- src/server/InventoryService.luau
- src/shared/BurglaryConfig.luau
- src/server/init.server.luau

## 1. Current ownership model (placeholder)

Ownership currently uses instance attributes:
- owner (number userId or string)
- OwnerUserId (number userId)
- OwnerName (string)
- RequirePurchaseForOwnership (boolean)

Claim-required gating:
- If RequirePurchaseForOwnership = true and no owner is set:
  - Safe open auto-claim is blocked
  - OpenDoorScript owner-gated behavior blocks direct open for non-owners

## 2. Tags used

Configured in BurglaryConfig.Tags:
- RentOrPurchaseScript
- OpenDoorScript
- BurglaryDoor
- TestDoor
- Safe
- TestSafe
- CashRegister

## 3. Property claim flow

### Setup
1. Place a Script under a property root model/part.
2. Tag that Script: RentOrPurchaseScript.
3. (Optional) Add script attribute ClaimMode = rent or purchase.

### Runtime behavior
When a RentOrPurchasePrompt is triggered:
1. PropertyOwnershipService checks if property already has an owner.
2. If owned by another user, claim is denied.
3. If unowned or already yours, ownership is applied to:
   - property root
   - tagged/marked descendants (doors, safes, registers, burglary house parts)
4. Prompt text updates to Owned.

### Important
- Current version does not charge money.
- Current version does not enforce rent duration/expiration.
- Current version does not persist property ownership across server restarts unless attributes are saved by map/state tooling.

## 4. Door ownership behavior

### Burglary doors
- BurglaryDoor and TestDoor are recognized as burglary door targets.
- Owners can trigger their own door access without lockpick cost/payout.

### OpenDoorScript doors
Tag the actual open/close script with OpenDoorScript.

Behavior:
- If owner exists:
  - Owner can open/close
  - Non-owner can only open if they have active house access from burglary lockpick flow
- If owner does not exist and RequirePurchaseForOwnership = true:
  - Non-owner is blocked unless they have active house access
- If owner does not exist and RequirePurchaseForOwnership is false:
  - Original script behavior is left unchanged

## 5. Safe ownership behavior

Safe tags recognized:
- Safe
- TestSafe

Safe open behavior in InventoryService:
- If unowned and RequirePurchaseForOwnership = false:
  - First valid user can claim ownership by opening
- If unowned and RequirePurchaseForOwnership = true:
  - Open is blocked until property is rented/purchased
- If owned by another user:
  - Access denied

Burglary theft behavior:
- Burglars can target owned safes (based on burglary rules)
- Cannot steal from your own safe

## 6. Recommended Studio setup (current)

For a claimable property:
1. Create a property root model (example: House_01).
2. Add BurglaryHouseId to root (example: house_01).
3. Add a script under root and tag it RentOrPurchaseScript.
4. Add a ClaimPart (optional) to control where claim prompt appears.
5. Mark relevant descendants with burglary tags/attributes:
   - doors: BurglaryDoor and/or OpenDoorScript script tag
   - safes: Safe or TestSafe
   - registers: CashRegister or IsCashRegister = true

For a pure test door with no owner:
1. Tag door part/model with TestDoor.
2. If it uses custom open script, tag script OpenDoorScript.

## 7. Extension plan (next steps)

Suggested upgrades to implement later:
1. Payment logic for rent/purchase
- Add purchase price and rent price attributes
- Charge wallet/bank via MoneyService before claim succeeds

2. Lease duration and expiration
- Store leaseStart/leaseEnd attributes
- Revoke ownership on expiration
- Notify players before lease expires

3. Ownership persistence
- Save claimed properties in DataStore
- Restore owner attributes on server startup

4. Transfer/sell system
- Allow owners to sell property to another player
- Add admin reclaim/reset tools

5. Shared access roles
- Co-owner, roommate, gang access, police warrant overrides

6. UX improvements
- Clear in-world labels: For Sale, For Rent, Owned by X
- Owner management UI panel

## 8. Troubleshooting

If claim prompt does not appear:
- Verify script is tagged RentOrPurchaseScript
- Verify script parent has/contains a BasePart for prompt placement

If property never becomes owned:
- Check owner attributes after prompt trigger (owner/OwnerUserId/OwnerName)
- Ensure no other player already owns it

If safe says it must be purchased first:
- Confirm RequirePurchaseForOwnership = true on safe or ancestor
- Claim property through RentOrPurchasePrompt first

If non-owner cannot open door after lockpicking:
- Verify BurglaryHouseId is consistent across door and property
- Verify house access was granted from burglary door prompt

## 9. Notes for future edits

When extending this document, keep sections split into:
- Setup
- Runtime behavior
- Security rules
- Persistence
- Economy integration

This keeps implementation and design decisions easy to evolve over time.
