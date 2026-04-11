# Admin Panel Setup Guide

## Overview
The Dev Admin Panel is a development-only testing UI that provides developers and admins with quick access to game systems for testing, debugging, and content creation. Activated with **F8** when in Studio or logged in as an admin user.

**Key Features:**
- Spawn items and weapons with configurable amounts
- Grant money to players instantly
- Force player states (Normal, Injured, Downed, Frozen, Kill)
- Inspect and modify weapon durability
- Test weapon vendoring and repair systems
- Edit job levels and XP
- Quick-reference item lists

## Core Files

| File | Purpose |
|------|---------|
| `src/client/DevAdminPanel.client.luau` | Main UI implementation with all tabs and controls |
| `src/shared/AdminConfig.luau` | Admin user ID list (whitelist) |
| `src/shared/InventoryConfig.luau` | Item definitions and properties |
| `src/shared/JobConfig.luau` | Job definitions and level structure |

## Access Control

### Admin Whitelist Setup

Edit [`src/shared/AdminConfig.luau`](../src/shared/AdminConfig.luau):

```lua
AdminConfig.AdminUserIds = {
	[9744361088] = true,  -- MattG
	[8571565737] = true,  -- Mohammed
	[ADD_YOUR_USERID] = true,  -- Your name
}
```

**How to find your User ID:**
1. Get your Roblox profile link (e.g., `roblox.com/users/12345/profile`)
2. The number is your User ID
3. Add it to `AdminConfig.AdminUserIds` table

### Automatic Studio Access
- In Studio play mode: **No whitelist needed** - panel is always accessible
- In live game: **Whitelist required** - only admins in AdminConfig can access

## UI Layout and Tabs

### General Tab (Default)
Accessed immediately on F8 open.

**Player Targeting:**
- `Target Player` field: Enter username or "me" for self
- Used by all General tab actions

**Item Spawning:**
1. Enter `item id` (e.g., "cash", "bandage", "knife")
2. Enter `amount` (1-99 for most items)
3. Click "Spawn" → item drops near target player
4. Check console if spawn fails (invalid itemId)

**Money Addition:**
1. Enter `money amount` (whole numbers, no decimals)
2. Click "Add Money" → amount added to wallet
3. Player HUD updates instantly

**Player States:**
- **Normal**: Restore standard walk/jump, clear any debuffs
- **Injured**: Trigger downed state (auto-revive in 20s or trigger kill)
- **Downed**: Force downed animation, start auto-revive timer
- **Frozen**: Lock player in place (useful for testing animations)
- **Kill**: Instant death, triggers hospital respawn

**Quick Items Reference:**
- Displays all valid item IDs for quick lookup
- Useful for Copy+Paste when spawning

### Weapons Tab
Isolates weapon testing from other systems.

**Weapon Spawning:**
1. Enter `Target Player` (username or "me")
2. Enter weapon type: `knife` | `sword` | `bat` | `pipe` | `pistol` | `ar` | `shotgun` | `sniper` | `grenade`
3. Click "Spawn" → weapon drops, pickup to equip
4. **Note:** Pistol consumes `pistolammo` when fired

**Durability Testing:**
1. Enter durability value (0 to weapon max, varies by type)
2. Click "Set Durability" → sets all held weapons to that durability
3. Click "Max" → restores all weapons to max durability
4. Check V-key HUD to see durability updates in real-time

**Inspection:**
- Click "Inspect" → console prints weapon meta (durability, value, condition)
- Useful for debugging persistence after saves

**Economy Actions:**
- **Repair**: Simulates repair station action (costs money, restores durability)
- **Sell Weapon**: Removes equipped weapon, adds sale value to wallet
- Actions log status messages in console

### Jobs Tab
Test job progression and payouts.

**Job Level Controls:**
1. Select `job` (e.g., "fishing", "burglary")
2. Enter `level` (1-40 for most jobs)
3. Click "Set Level" → forces player to that level instantly
4. Click "Add XP" (with XP amount) → grants XP toward next level

**Payout Testing:**
- Player passively earns XP during job activities
- Use "Add XP" to fast-forward progression
- Use "Set Level" to test unlock gating

## Common Workflows

### Testing New Item Spawning
```
1. Open admin panel (F8)
2. Verify item exists in InventoryConfig.Items
3. Enter item ID in "Spawn Item" field
4. Set amount and click "Spawn"
5. If spawn fails, check console output for error
```

### Simulating Item Progression
```
1. Start at level 1
2. Click "Set Level" → 10 (next unlock tier)
3. Check if new areas/features are accessible
4. Repeat for each unlock level
```

### Testing Weapon Durability Persistence
```
1. Spawn weapon with "Set Durability" to 25%
2. Equip weapon and perform actions that wear it (combat)
3. Force save game (admin panel won't auto-save during testing)
4. Log out completely and log back in
5. Check durability persisted via "Inspect" button or V-key HUD
```

### Quick Player State Checks
```
1. Click "Downed" → forces downed state with auto-revive timer
2. Watch timer in HUD count down 20 seconds
3. Auto-revive triggers or manually revive before timer
4. Player respawns at hospital after auto-death
```

## Troubleshooting

| Issue | Cause | Solution |
|-------|-------|----------|
| Panel doesn't appear on F8 | Not admin + not in Studio | Add your User ID to AdminConfig, or test in Studio |
| "Item spawned but can't find it" | Item landed in collision | Check spawn location, try different target player |
| Durability doesn't change after "Set Durability" | Weapon not in hand | Equip weapon first, then set durability |
| Set Level has no effect | Job doesn't exist | Use valid job IDs from JobConfig.Jobs table |
| Add Money doesn't increment HUD | MoneyService not running | Check console for RemoteEvent errors |
| Inspect shows "nil" durability | Weapon created without durability | Ensure weapon template includes durability attributes |
| Target player is "nil" or wrong | Typo in username | Use exact username or "me" for self |

## Tuning and Customization

### Adding New Quick Items
Edit `src/client/DevAdminPanel.client.luau` around line 250:

```lua
local quickItemNames = {}
for itemId, _ in pairs(InventoryConfig.Items) do
	table.insert(quickItemNames, itemId)
end
table.sort(quickItemNames)
-- Modify the above loop to filter items or hardcode favorites
```

### Adjusting UI Colors
Colors are defined in `local function themeColor(r, g, b)` at the top of the file. Edit RGB values:

```lua
local root = Instance.new("Frame")
root.BackgroundColor3 = themeColor(22, 27, 34)  -- Dark background
```

### Changing F8 Keybind
Look for `UserInputService.InputEnded` connection (around line 800+):

```lua
if input.KeyCode == Enum.KeyCode.F8 then
	screenGui.Enabled = not screenGui.Enabled
end
-- Change Enum.KeyCode.F8 to other key
```

### Expanding Tabs
Add new Frame in screenGui and wire up tab buttons:

```lua
local newPage = Instance.new("Frame")
newPage.Name = "NewTabPage"
newPage.BackgroundTransparency = 1
newPage.Position = UDim2.fromOffset(0, 64)
newPage.Size = UDim2.new(1, 0, 1, -88)
newPage.Visible = false
newPage.Parent = root

local newTabButton = createButton(root, "NewTab", 480, 10, 70, themeColor(52, 63, 81))
newTabButton.MouseButton1Click:Connect(function()
	setTab("newtab")
end)
```

## Integration Points

### Remote Events Used
- **InventoryRemotes.Action** - Spawn items, inspect weapons
- **MoneyRemotes.Action** - Add money to wallet
- **JobRemotes.Action** - Modify player job level and XP
- **DownedRemotes.Action** - Force player states (downed, kill, freeze)

### Data Validation
All admin actions are **server-validated**:
- Invalid items don't spawn
- Negative amounts are clamped to 0
- Non-existent players log errors but don't crash
- Job levels clamp to valid range (1-40 or game limit)

### Console Output
- Spawn confirmations logged to `Output` tab
- Failed actions log error reasons
- Weapon inspect prints detailed meta object

## Performance Notes

- Panel is **ReplicatedStorage.DevAdminPanel** (always available after first open)
- UI is **ResetOnSpawn = false** (persists across respawns within same session)
- Actions are **fire-and-forget** (no confirmation dialog)
- Multiple rapid spawns are queued by server (no rate limiting)

## Next Steps

- Use General tab to spawn starting items for new players
- Use Weapons tab to stress-test durability & repair systems
- Use Jobs tab to verify unlock timings and payout scaling
- Check console output for validation errors during testing
