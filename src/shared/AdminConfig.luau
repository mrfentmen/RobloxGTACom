local AdminConfig = {}

-- Add admin user IDs here
AdminConfig.AdminUserIds = {
	[9744361088] = true,  -- MattG
}

function AdminConfig.isAdmin(userId)
	return AdminConfig.AdminUserIds[userId] == true
end

return AdminConfig
