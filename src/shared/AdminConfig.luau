local AdminConfig = {}

-- Add admin user IDs here
AdminConfig.AdminUserIds = {
	[9744361088] = true,  -- MattG
	[8571565737] = true,  -- Mohammed
}

function AdminConfig.isAdmin(userId)
	return AdminConfig.AdminUserIds[userId] == true
end

return AdminConfig
