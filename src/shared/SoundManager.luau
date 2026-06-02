local Debris = game:GetService("Debris")
local SoundService = game:GetService("SoundService")

local SoundManager = {}

SoundManager.SoundNames = {
	beachOcean = "Atlantic Ocean waves",
	oceanAmbient = "Atlantic Ocean waves",
	cityAmbient = "BackgroundCity",
	guiButton = "Button Press Cu Phone Buttons Push Dial 20 (SFX)",
	carLockUnlock = "Car Door Unlock/Lock",
	carAccelerate = "Car_Engine_Accelerate2",
	phoneButton = "Cell Phone Button Presses 8 (SFX)",
	fishingReel = "Fishing Reel 5 (SFX)",
	fishingCast = "Fishing Rod Sound Minecraft",
	gunshotFallback = "Gunshot fire fallback",
	harborAmbient = "Harbor Ambience 2 (SFX)",
	gearShift = "Hyundai, Kia Gear button Push Beep | 현대 기아 기어 버튼음",
	carIdleModern = "New Gen Car Idle Engine",
	phoneRingtone = "Nokia",
	uiPing = "Ping",
	uiSwipe = "RBLX UI Swipe (SFX)",
	sliderSwipe = "Slider Swipe",
	carStartup = "Start Sport Car",
	storeBell = "Store Door Bell",
	storeAmbient01 = "store01",
	storeAmbient02 = "store02",
	storeAmbient03 = "store03",
	storeAmbient04 = "store04",
	storeAmbient05 = "store05",
	storeAmbient06 = "store06",
	storeAmbient07 = "store07",
	storeAmbient08 = "store08",
	storeAmbient09 = "store09",
	storeAmbient10 = "store10",
	streamAmbient = "Stream Flow 2 (SFX)",
	cardSwipeSuccess = "Swipe_Card_successful_swipe_sound",
	carDoorClose = "door close",
	carDecelerate = "eng on mid",
	pushButton = "pushbutton",
	carIdleSport = "v10 idle revloop",
    error = "Error",
    success = "Success",
    pickup = "pickup",
    drop = "drop",
    hitMarker = "cleanhit",
    meleeSwing = "meleeswing",
    meleeHit = "meleehit",
    reloadStart = "reloadstart",
    reloadComplete = "reloadcomplete",
    emptyMagazine = "emptymag",
    carhorn = "carhorn",
    engineStop = "enginestop",
    catchfish = "catchfish",
    splash = "splash",
}

SoundManager.Actions = {
	ui = {
		buttonPress = {
			soundName = SoundManager.SoundNames.guiButton,
			notes = "Generic GUI button press.",
		},
		buttonPressPhone = {
			soundName = SoundManager.SoundNames.phoneButton,
			notes = "Phone keypad and phone app button taps.",
		},
		buttonPressPhysical = {
			soundName = SoundManager.SoundNames.pushButton,
			notes = "Physical world buttons, elevator buttons, and push prompts.",
		},
		swipe = {
			soundName = SoundManager.SoundNames.uiSwipe,
			notes = "General menu/page swipe transitions.",
		},
		sliderSwipe = {
			soundName = SoundManager.SoundNames.sliderSwipe,
			notes = "ATM sliders and other draggable slider controls.",
		},
		ping = {
			soundName = SoundManager.SoundNames.uiPing,
			notes = "Short confirmation ping.",
		},
		error = {
			soundName = SoundManager.SoundNames.error,
			notes = "UI error or denied action.",
		},
		success = {
			soundName = SoundManager.SoundNames.success,
			notes = "UI success sound.",
		},
	},

	phone = {
		open = {
			soundName = SoundManager.SoundNames.phoneButton,
			notes = "Opening the phone.",
		},
		close = {
			soundName = SoundManager.SoundNames.phoneButton,
			notes = "Closing the phone.",
		},
		navigate = {
			soundName = SoundManager.SoundNames.uiSwipe,
			notes = "Phone back, home, and panel navigation.",
		},
		notification = {
			soundName = SoundManager.SoundNames.uiPing,
			notes = "New phone message or alert.",
		},
		ringtone = {
			soundName = SoundManager.SoundNames.phoneRingtone,
			notes = "Incoming call ringtone.",
		},
		acceptCall = {
			soundName = SoundManager.SoundNames.phoneButton,
			notes = "Answer call button.",
		},
		declineCall = {
			soundName = SoundManager.SoundNames.phoneButton,
			notes = "Decline or end call button.",
		},
	},

	inventory = {
		open = {
			soundName = SoundManager.SoundNames.guiButton,
			notes = "Opening the inventory UI.",
		},
		close = {
			soundName = SoundManager.SoundNames.guiButton,
			notes = "Closing the inventory UI.",
		},
		equip = {
			soundName = SoundManager.SoundNames.guiButton,
			notes = "Equipping an inventory item.",
		},
		unequip = {
			soundName = SoundManager.SoundNames.guiButton,
			notes = "Unequipping an inventory item.",
		},
		drop = {
			soundName = SoundManager.SoundNames.drop,
			notes = "Dropping an item on the ground.",
		},
		pickup = {
			soundName = SoundManager.SoundNames.pickup,
			notes = "Picking up a dropped item.",
		},
		deposit = {
			soundName = SoundManager.SoundNames.guiButton,
			notes = "Depositing item into a safe.",
		},
		withdraw = {
			soundName = SoundManager.SoundNames.guiButton,
			notes = "Withdrawing item from a safe.",
		},
	},

	combat = {
		weaponFireFallback = {
			soundName = SoundManager.SoundNames.gunshotFallback,
			notes = "Fallback if a gun tool does not already contain its own fire sound.",
		},
		emptyMagazine = {
			soundName = SoundManager.SoundNames.emptyMagazine,
			notes = "Dry fire / empty click sound.",
		},
		reloadStart = {
			soundName = SoundManager.SoundNames.reloadStart,
			notes = "Reload start sound.",
		},
		reloadComplete = {
			soundName = SoundManager.SoundNames.reloadComplete,
			notes = "Reload finish sound.",
		},
		meleeSwing = {
			soundName = SoundManager.SoundNames.meleeSwing,
			notes = "Melee swing sound.",
		},
		meleeHit = {
			soundName = SoundManager.SoundNames.meleeHit,
			notes = "Melee hit impact sound.",
		},
		hitMarker = {
			soundName = SoundManager.SoundNames.hitMarker,
			notes = "Client hit marker sound.",
		},
	},

	vehicles = {
		lockUnlock = {
			soundName = SoundManager.SoundNames.carLockUnlock,
			notes = "Vehicle lock and unlock.",
		},
		doorClose = {
			soundName = SoundManager.SoundNames.carDoorClose,
			notes = "Door close, trunk close, and similar close actions.",
		},
		engineStart = {
			soundName = SoundManager.SoundNames.carStartup,
			notes = "Vehicle startup.",
		},
		engineIdle = {
			soundName = SoundManager.SoundNames.carIdleSport,
			notes = "Primary idle loop. Use per-car overrides when needed.",
		},
		engineIdleAlternate = {
			soundName = SoundManager.SoundNames.carIdleModern,
			notes = "Alternate idle loop for modern cars.",
		},
		engineAccelerate = {
			soundName = SoundManager.SoundNames.carAccelerate,
			notes = "Acceleration loop or acceleration burst.",
		},
		engineDecelerate = {
			soundName = SoundManager.SoundNames.carDecelerate,
			notes = "Lift-off / deceleration transition back toward idle.",
		},
		gearShift = {
			soundName = SoundManager.SoundNames.gearShift,
			notes = "Gear changes or selector movement.",
		},
		horn = {
			soundName = SoundManager.SoundNames.carhorn,
			notes = "Vehicle horn.",
		},
		engineStop = {
			soundName = SoundManager.SoundNames.engineStop,
			notes = "Engine shutdown.",
		},
	},

	stores = {
		enter = {
			soundName = SoundManager.SoundNames.storeBell,
			notes = "Store entry bell / storefront door open.",
		},
		purchase = {
			soundName = SoundManager.SoundNames.uiPing,
			notes = "Successful purchase confirmation.",
		},
		sell = {
			soundName = SoundManager.SoundNames.uiPing,
			notes = "Selling item confirmation.",
		},
		ambient = {
			soundNames = {
				SoundManager.SoundNames.storeAmbient01,
				SoundManager.SoundNames.storeAmbient02,
				SoundManager.SoundNames.storeAmbient03,
				SoundManager.SoundNames.storeAmbient04,
				SoundManager.SoundNames.storeAmbient05,
				SoundManager.SoundNames.storeAmbient06,
				SoundManager.SoundNames.storeAmbient07,
				SoundManager.SoundNames.storeAmbient08,
				SoundManager.SoundNames.storeAmbient09,
				SoundManager.SoundNames.storeAmbient10,
			},
			notes = "Placeholder pool: set up to 10 indoor store ambient sound names. One is chosen at random when ambience starts.",
		},
	},

	atm = {
		open = {
			soundName = SoundManager.SoundNames.guiButton,
			notes = "Opening ATM UI.",
		},
		deposit = {
			soundName = SoundManager.SoundNames.cardSwipeSuccess,
			notes = "Successful ATM deposit.",
		},
		withdraw = {
			soundName = SoundManager.SoundNames.cardSwipeSuccess,
			notes = "Successful ATM withdrawal.",
		},
		cardSwipe = {
			soundName = SoundManager.SoundNames.cardSwipeSuccess,
			notes = "Card swipe success action.",
		},
	},

	fishing = {
		cast = {
			soundName = SoundManager.SoundNames.fishingCast,
			notes = "Cast rod.",
		},
		reel = {
			soundName = SoundManager.SoundNames.fishingReel,
			notes = "Reeling fish in.",
		},
		catch = {
			soundName = SoundManager.SoundNames.catchfish,
			notes = "Catch success sound.",
		},
		splash = {
			soundName = SoundManager.SoundNames.splash,
			notes = "Water splash sound.",
		},
	},

	burglary = {
		start = {
			soundName = SoundManager.SoundNames.guiButton,
			notes = "Start burglary minigame.",
		},
		success = {
			soundName = SoundManager.SoundNames.uiPing,
			notes = "Successful lockpick / burglary completion.",
		},
		fail = {
			soundName = SoundManager.SoundNames.uiError,
			notes = "Burglary failure sound.",
		},
		rewardClaim = {
			soundName = SoundManager.SoundNames.uiPing,
			notes = "Claiming burglary reward.",
		},
	},

	hacking = {
		start = {
			soundName = SoundManager.SoundNames.uiPing,
			notes = "Start hacking puzzle.",
		},
		success = {
			soundName = SoundManager.SoundNames.uiPing,
			notes = "Successful hack.",
		},
		fail = {
			soundName = SoundManager.SoundNames.uiError,
			notes = "Hack failure sound.",
		},
	},

	ambience = {
		city = {
			soundName = SoundManager.SoundNames.cityAmbient,
			notes = "General city ambience.",
		},
		harbor = {
			soundName = SoundManager.SoundNames.harborAmbient,
			notes = "Harbor / dock ambience.",
		},
		beach = {
			soundName = SoundManager.SoundNames.beachOcean,
			notes = "Beach and ocean-adjacent ambience.",
		},
		ocean = {
			soundName = SoundManager.SoundNames.oceanAmbient,
			notes = "Open ocean ambience for high-tier fishing areas.",
		},
		lake = {
			soundName = SoundManager.SoundNames.streamAmbient,
			notes = "Lake, river, and stream ambience until a dedicated lake loop exists.",
		},
		storefront = {
			soundNames = {
				SoundManager.SoundNames.storeAmbient01,
				SoundManager.SoundNames.storeAmbient02,
				SoundManager.SoundNames.storeAmbient03,
				SoundManager.SoundNames.storeAmbient04,
				SoundManager.SoundNames.storeAmbient05,
				SoundManager.SoundNames.storeAmbient06,
				SoundManager.SoundNames.storeAmbient07,
				SoundManager.SoundNames.storeAmbient08,
				SoundManager.SoundNames.storeAmbient09,
				SoundManager.SoundNames.storeAmbient10,
			},
			notes = "Placeholder pool: set up to 10 storefront ambient sound names. One is chosen at random when ambience starts.",
		},
	},
}

local function getRandomSoundNameFromList(soundNames)
	if typeof(soundNames) ~= "table" then
		return nil
	end

	local candidates = {}
	for _, soundName in ipairs(soundNames) do
		if typeof(soundName) == "string" and soundName ~= "" then
			table.insert(candidates, soundName)
		end
	end

	if #candidates == 0 then
		return nil
	end

	return candidates[math.random(1, #candidates)]
end

local function getFilteredSoundNames(soundNames)
	if typeof(soundNames) ~= "table" then
		return nil
	end

	local candidates = {}
	for _, soundName in ipairs(soundNames) do
		if typeof(soundName) == "string" and soundName ~= "" then
			table.insert(candidates, soundName)
		end
	end

	if #candidates == 0 then
		return nil
	end

	return candidates
end

local function splitPath(actionPath)
	local parts = {}
	for part in string.gmatch(actionPath, "[^%.]+") do
		table.insert(parts, part)
	end
	return parts
end

local function getEntryByPath(actionPath)
	if typeof(actionPath) ~= "string" or actionPath == "" then
		return nil
	end

	local cursor = SoundManager.Actions
	for _, part in ipairs(splitPath(actionPath)) do
		if typeof(cursor) ~= "table" then
			return nil
		end
		cursor = cursor[part]
		if cursor == nil then
			return nil
		end
	end

	if typeof(cursor) ~= "table" then
		return nil
	end

	return cursor
end

local function collectMissingEntries(prefix, source, output)
	for key, value in pairs(source) do
		local path = prefix ~= "" and (prefix .. "." .. key) or key
		if typeof(value) == "table" and value.soundName ~= nil then
			if value.soundName == "" then
				table.insert(output, {
					action = path,
					notes = value.notes or "",
				})
			end
		elseif typeof(value) == "table" then
			collectMissingEntries(path, value, output)
		end
	end
end

function SoundManager.getActionConfig(actionPath)
	return getEntryByPath(actionPath)
end

function SoundManager.getSoundName(actionPath)
	local entry = getEntryByPath(actionPath)
	if not entry then
		return nil
	end
	if entry.soundNames ~= nil then
		return getRandomSoundNameFromList(entry.soundNames)
	end
	if typeof(entry.soundName) ~= "string" or entry.soundName == "" then
		return nil
	end
	return entry.soundName
end

function SoundManager.getSoundNames(actionPath)
	local entry = getEntryByPath(actionPath)
	if not entry then
		return nil
	end
	if entry.soundNames ~= nil then
		return getFilteredSoundNames(entry.soundNames)
	end
	if typeof(entry.soundName) == "string" and entry.soundName ~= "" then
		return { entry.soundName }
	end
	return nil
end

function SoundManager.findSound(actionPath)
	local soundName = SoundManager.getSoundName(actionPath)
	if not soundName then
		return nil
	end
	local instance = SoundService:FindFirstChild(soundName)
	if instance and instance:IsA("Sound") then
		return instance
	end
	return nil
end

function SoundManager.cloneSound(actionPath, parent, overrides)
	local template = SoundManager.findSound(actionPath)
	if not template then
		return nil
	end

	local sound = template:Clone()
	if typeof(overrides) == "table" then
		for propertyName, value in pairs(overrides) do
			pcall(function()
				sound[propertyName] = value
			end)
		end
	end
	sound.Parent = parent or SoundService
	return sound
end

function SoundManager.play(actionPath, parent, overrides)
	local sound = SoundManager.cloneSound(actionPath, parent, overrides)
	if not sound then
		return nil
	end
	sound:Play()
	if sound.Looped then
		return sound
	end
	local cleanupDelay = math.max(2, tonumber(sound.TimeLength) or 0, 6)
	Debris:AddItem(sound, cleanupDelay)
	return sound
end

function SoundManager.getMissingAssignments()
	local output = {}
	collectMissingEntries("", SoundManager.Actions, output)
	table.sort(output, function(left, right)
		return left.action < right.action
	end)
	return output
end

function SoundManager.printMissingAssignments(prefix)
	local missing = SoundManager.getMissingAssignments()
	local header = tostring(prefix or "[SoundManager]")
	if #missing == 0 then
		print(string.format("%s No missing sound assignments", header))
		return missing
	end

	print(string.format("%s Missing sound assignments (%d)", header, #missing))
	for _, entry in ipairs(missing) do
		print(string.format("%s %s -> %s", header, entry.action, entry.notes ~= "" and entry.notes or "No notes"))
	end
	return missing
end

return SoundManager