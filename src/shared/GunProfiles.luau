local GunProfiles = {
	pistol = {
		weaponItemIds = { "pistol", "glock", "deserteagle", "revolver", "m1911", "silencedpistol" },
		ammoItemId = "pistolammo",
		defaultClipSize = 8,
		startsWithEmptyClip = true,
		durabilityWearPerShot = 1,
	},
	smg = {
		weaponItemIds = { "uzi", "mp5", "tec9" },
		ammoItemId = "smgammo",
		defaultClipSize = 20,
		startsWithEmptyClip = true,
		durabilityWearPerShot = 1,
	},
	rifle = {
		weaponItemIds = { "m4a1", "ak47", "scarl" },
		ammoItemId = "rifleammo",
		defaultClipSize = 30,
		startsWithEmptyClip = true,
		durabilityWearPerShot = 1,
	},
	ar = {
		weaponItemIds = { "ar" },
		ammoItemId = "arammo",
		defaultClipSize = 30,
		startsWithEmptyClip = true,
		durabilityWearPerShot = 1,
	},
	shotgun = {
		weaponItemIds = { "pump", "tactical", "doublebarrel" },
		ammoItemId = "shotgunammo",
		defaultClipSize = 8,
		startsWithEmptyClip = true,
		durabilityWearPerShot = 1,
	},
	sniper = {
		weaponItemIds = { "sniper" },
		ammoItemId = "sniperAmmo",
		defaultClipSize = 5,
		startsWithEmptyClip = true,
		durabilityWearPerShot = 1,
	},
}

local weaponItemToProfile = {}
for profileId, profile in pairs(GunProfiles) do
	for _, weaponItemId in ipairs(profile.weaponItemIds) do
		weaponItemToProfile[weaponItemId] = profileId
	end
end

function GunProfiles.getProfile(profileId)
	return GunProfiles[profileId]
end

function GunProfiles.getProfileIdForWeapon(weaponItemId)
	if typeof(weaponItemId) ~= "string" then
		return nil
	end
	return weaponItemToProfile[string.lower(weaponItemId)]
end

function GunProfiles.getProfileForWeapon(weaponItemId)
	local profileId = GunProfiles.getProfileIdForWeapon(weaponItemId)
	if not profileId then
		return nil
	end
	return GunProfiles[profileId], profileId
end

return GunProfiles
