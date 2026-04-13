# Ammo System Integration Guide

## Finalized Hybrid Model

The weapon ammo flow uses a hybrid clip + reserve model:

- Clip ammo is local to the equipped gun (fire/reload feel).
- Reserve ammo is server-authoritative carried inventory.
- Reserve is consumed on reload, not on each shot.
- Reserve item remains in inventory until amount reaches `0`.

## Authoritative Flow

1. Pickup
- `AmmoPickup.luau` grants reserve via `InventoryService.GrantCarriedItem`.
- Pickup pushes `ChangeAmmoAndClip` so equipped HUD updates.
- Container-level claim tracking prevents duplicate multi-part pickup grants.

2. Equip
- Client calls `GetAmmoState` to fetch reserve.
- HUD shows `clip|reserve`.

3. Fire
- Client decrements clip only.
- Client asks server to consume weapon durability per shot.

4. Reload
- Client calls `ReloadAmmo(amountNeeded)`.
- Server clamps by carried reserve and consumes with `InventoryService.TryConsumeCarriedUnchecked`.
- Server emits `ChangeAmmoAndClip` with updated reserve.

## Durability

- Durability is server-authoritative.
- Each successful shot reduces durability.
- At `0`, firing is blocked until repaired.
- Existing repair/vendor flow in `InventoryService` is used.

## Reusable Setup Module

Use `src/shared/GunProfiles.luau` as the single setup table for new gun families.

Each profile defines:
- `weaponItemIds`
- `ammoItemId`
- `defaultClipSize`
- `startsWithEmptyClip`
- `durabilityWearPerShot`

## Migration Checklist For New Guns

1. Gun profile
- Add/update profile in `src/shared/GunProfiles.luau`.
- Confirm item IDs, ammo type, clip size, durability wear.

2. Inventory config
- Ensure ammo item exists in `src/shared/InventoryConfig.luau`.
- Ensure ammo item works with carried/safe transfer.

3. Remotes
- Reuse shared ammo remotes (`GetAmmoState`, `ReloadAmmo`, `ChangeAmmoAndClip`, `GetWeaponDurability`, `ConsumeWeaponDurability`).

4. Client gun script
- Track `ClipAmmo` and `InventoryAmmo`.
- Start clip from profile (`startsWithEmptyClip`/`defaultClipSize`).
- Fire consumes clip and requests durability consume.
- Reload requests server reserve consume.
- Subscribe to inventory update events for instant safe deposit/withdraw sync.

5. Server handlers
- `GetAmmoState` reads `InventoryService.GetCarriedCount`.
- `ReloadAmmo` consumes reserve from carried inventory.
- Durability handlers read/consume equipped weapon durability server-side.

6. Pickup
- Grant ammo through `InventoryService`.
- Keep anti-duplicate pickup guarding.

7. Cleanup
- Keep exactly one active client script and one active server remote path per weapon.
- Remove or permanently disable legacy scripts after validation.

## Pistol Example

With `AmmoPerClip=8`, reserve `30`, start empty clip:

- Equip: `0|30`
- Reload: `8|22`
- Fire 8 shots: `0|22`
- Reload: `8|14`
- Reserve item disappears only at `0`
