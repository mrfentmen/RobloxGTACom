--[[
	Store (client)
	Unified in-game storefront for the whole monetization catalog:
	  - Vice Premium subscription  (PromptSubscriptionPurchase)
	  - Game passes (Skip Crate)   (PromptGamePassPurchase)
	  - Currency / Weapons / Items / Boosts dev products (PromptProductPurchase)
	Reads catalog from the shared configs; reads owned/active from replicated
	attributes (GP_<Key>, VicePremium). Entries whose id/subscriptionId are not
	configured show "Coming soon".
]]
local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")
local shared = ReplicatedStorage:WaitForChild("Shared")
local GamePassConfig = require(shared:WaitForChild("GamePassConfig"))
local SubscriptionConfig = require(shared:WaitForChild("SubscriptionConfig"))
local ProductConfig = require(shared:WaitForChild("ProductConfig"))
local PREFIX = GamePassConfig.AttributePrefix or "GP_"

local C = {
	accent=Color3.fromRGB(34,160,94), accentDim=Color3.fromRGB(28,110,68),
	owned=Color3.fromRGB(70,80,92), gold=Color3.fromRGB(214,170,54),
	bgDark=Color3.fromRGB(22,24,28), bgPanel=Color3.fromRGB(30,33,39),
	bgRow=Color3.fromRGB(40,44,52), header=Color3.fromRGB(18,19,23),
	text=Color3.fromRGB(238,240,244), subtext=Color3.fromRGB(168,174,184),
}
local function corner(p,r) local c=Instance.new("UICorner") c.CornerRadius=UDim.new(0,r or 8) c.Parent=p return c end
local function pad(p,n) local u=Instance.new("UIPadding") u.PaddingTop=UDim.new(0,n) u.PaddingBottom=UDim.new(0,n) u.PaddingLeft=UDim.new(0,n) u.PaddingRight=UDim.new(0,n) u.Parent=p return u end

local function sorted(tbl, field)
	local arr={} for k,v in pairs(tbl) do arr[#arr+1]={key=k,entry=v} end
	table.sort(arr, function(a,b)
		local pa=tonumber(a.entry[field]) or math.huge
		local pb=tonumber(b.entry[field]) or math.huge
		if pa~=pb then return pa<pb end
		return tostring(a.entry.displayName) < tostring(b.entry.displayName)
	end)
	return arr
end

-- Build catalog sections
local sections = {
	{ title="Vice Premium", kind="subscription", rows={ {key="VicePremium", entry=SubscriptionConfig.VicePremium} } },
	{ title="Game Passes",  kind="gamepass",     rows=sorted(GamePassConfig.Passes, "priceHint") },
	{ title="Cash",         kind="product",      rows=sorted(ProductConfig.Currency, "amount") },
	{ title="Weapons",      kind="product",      rows=sorted(ProductConfig.Weapons, "displayName") },
	{ title="Items",        kind="product",      rows=sorted(ProductConfig.Items, "displayName") },
	{ title="Boosts",       kind="product",      rows=sorted(ProductConfig.Boosts, "displayName") },
}

-- ScreenGui + open button
local gui=Instance.new("ScreenGui") gui.Name="Store" gui.ResetOnSpawn=false
gui.ZIndexBehavior=Enum.ZIndexBehavior.Sibling gui.IgnoreGuiInset=true gui.DisplayOrder=50 gui.Parent=playerGui

local openBtn=Instance.new("ImageButton") openBtn.Name="OpenStore"
openBtn.Size=UDim2.fromOffset(176,55) openBtn.Position=UDim2.new(0.965,0,0.66,0) openBtn.AnchorPoint=Vector2.new(1,0)
openBtn.BackgroundTransparency=1 openBtn.Image="rbxassetid://104191766720888" openBtn.ScaleType=Enum.ScaleType.Fit openBtn.Parent=gui
local openAR=Instance.new("UIAspectRatioConstraint") openAR.AspectRatio=3.2 openAR.Parent=openBtn

local dim=Instance.new("TextButton") dim.Name="Dim" dim.Size=UDim2.fromScale(1,1)
dim.BackgroundColor3=Color3.new(0,0,0) dim.BackgroundTransparency=0.45 dim.Text="" dim.AutoButtonColor=false dim.Visible=false dim.Parent=gui

local panel=Instance.new("Frame") panel.Name="Panel" panel.Size=UDim2.fromOffset(440,520)
panel.Position=UDim2.fromScale(0.5,0.5) panel.AnchorPoint=Vector2.new(0.5,0.5)
panel.BackgroundColor3=C.bgPanel panel.Visible=false panel.Parent=gui corner(panel,14)

local titleBar=Instance.new("Frame") titleBar.Size=UDim2.new(1,0,0,52) titleBar.BackgroundColor3=C.bgDark titleBar.Parent=panel corner(titleBar,14)
local tFix=Instance.new("Frame") tFix.Size=UDim2.new(1,0,0,14) tFix.Position=UDim2.new(0,0,1,-14) tFix.BackgroundColor3=C.bgDark tFix.BorderSizePixel=0 tFix.Parent=titleBar
local title=Instance.new("TextLabel") title.BackgroundTransparency=1 title.Size=UDim2.new(1,-60,1,0) title.Position=UDim2.fromOffset(18,0)
title.Text="Store" title.TextColor3=C.text title.TextXAlignment=Enum.TextXAlignment.Left title.Font=Enum.Font.GothamBold title.TextSize=20 title.ZIndex=2 title.Parent=titleBar
local closeBtn=Instance.new("TextButton") closeBtn.Size=UDim2.fromOffset(34,34) closeBtn.Position=UDim2.new(1,-43,0.5,0) closeBtn.AnchorPoint=Vector2.new(0,0.5)
closeBtn.BackgroundColor3=C.bgRow closeBtn.Text="X" closeBtn.TextColor3=C.text closeBtn.Font=Enum.Font.GothamBold closeBtn.TextSize=16 closeBtn.ZIndex=2 closeBtn.Parent=titleBar corner(closeBtn,8)

local list=Instance.new("ScrollingFrame") list.Size=UDim2.new(1,0,1,-52) list.Position=UDim2.fromOffset(0,52)
list.BackgroundTransparency=1 list.BorderSizePixel=0 list.ScrollBarThickness=5 list.CanvasSize=UDim2.new() list.AutomaticCanvasSize=Enum.AutomaticSize.Y list.Parent=panel pad(list,14)
local layout=Instance.new("UIListLayout") layout.Padding=UDim.new(0,8) layout.SortOrder=Enum.SortOrder.LayoutOrder layout.Parent=list

local order=0
local function nextOrder() order=order+1 return order end

local function makeHeader(text)
	local h=Instance.new("TextLabel") h.Size=UDim2.new(1,0,0,26) h.BackgroundTransparency=1
	h.Text=string.upper(text) h.TextColor3=C.gold h.TextXAlignment=Enum.TextXAlignment.Left
	h.Font=Enum.Font.GothamBold h.TextSize=13 h.LayoutOrder=nextOrder() h.Parent=list
end

local function commaNumber(n)
	local s=tostring(n) local out=s:reverse():gsub("(%d%d%d)","%1,"):reverse() return (out:gsub("^,",""))
end

local function resolveState(kind, key, entry)
	-- returns text, color, enabled
	if kind=="subscription" then
		if localPlayer:GetAttribute(entry.attribute or "VicePremium")==true then return "Active", C.owned, false end
		if not entry.subscriptionId or entry.subscriptionId=="" then return "Coming soon", C.accentDim, false end
		return "Subscribe", C.gold, true
	elseif kind=="gamepass" then
		if localPlayer:GetAttribute(PREFIX..key)==true then return "Owned", C.owned, false end
		if not entry.id or entry.id<=0 then return "Coming soon", C.accentDim, false end
		return (entry.priceHint and ("R$ "..entry.priceHint)) or "Buy", C.accent, true
	else -- product
		if not entry.id or entry.id<=0 then return "Coming soon", C.accentDim, false end
		return "Buy", C.accent, true
	end
end

local function prompt(kind, key, entry)
	if kind=="subscription" then
		MarketplaceService:PromptSubscriptionPurchase(localPlayer, entry.subscriptionId)
	elseif kind=="gamepass" then
		MarketplaceService:PromptGamePassPurchase(localPlayer, entry.id)
	else
		MarketplaceService:PromptProductPurchase(localPlayer, entry.id)
	end
end

local function makeRow(kind, key, entry)
	local row=Instance.new("Frame") row.Size=UDim2.new(1,0,0,64) row.BackgroundColor3=C.bgRow row.LayoutOrder=nextOrder() row.Parent=list corner(row,10) pad(row,10)
	local name=Instance.new("TextLabel") name.BackgroundTransparency=1 name.Size=UDim2.new(1,-130,0,22) name.Position=UDim2.fromOffset(0,2)
	name.Text=entry.displayName or key name.TextColor3=C.text name.TextXAlignment=Enum.TextXAlignment.Left name.Font=Enum.Font.GothamBold name.TextSize=16 name.Parent=row
	local sub=Instance.new("TextLabel") sub.BackgroundTransparency=1 sub.Size=UDim2.new(1,-130,0,18) sub.Position=UDim2.fromOffset(0,26)
	sub.TextColor3=C.subtext sub.TextXAlignment=Enum.TextXAlignment.Left sub.Font=Enum.Font.Gotham sub.TextSize=12 sub.TextTruncate=Enum.TextTruncate.AtEnd sub.Parent=row
	if kind=="subscription" then sub.Text=("%dx income / 10%% off / verified"):format(1) sub.Text="1.5x income, 10% off, verified"
	elseif kind=="gamepass" then sub.Text="Permanent"
	elseif entry.amount then sub.Text="$"..commaNumber(entry.amount).." in-game cash"
	elseif entry.durationSeconds then sub.Text=math.floor(entry.durationSeconds/60).." minutes"
	else sub.Text="" end

	local btn=Instance.new("TextButton") btn.Name="Action" btn.Size=UDim2.fromOffset(110,36) btn.Position=UDim2.new(1,0,0.5,0) btn.AnchorPoint=Vector2.new(1,0.5)
	btn.TextColor3=C.text btn.Font=Enum.Font.GothamBold btn.TextSize=14 btn.Parent=row corner(btn,8)

	local function refresh()
		local text,color,enabled=resolveState(kind,key,entry)
		btn.Text=text btn.BackgroundColor3=color btn.AutoButtonColor=enabled btn.Active=enabled
	end
	btn.Activated:Connect(function()
		local _,_,enabled=resolveState(kind,key,entry)
		if enabled then prompt(kind,key,entry) end
	end)
	-- live updates for ownership/subscription
	if kind=="subscription" then
		localPlayer:GetAttributeChangedSignal(entry.attribute or "VicePremium"):Connect(refresh)
	elseif kind=="gamepass" then
		localPlayer:GetAttributeChangedSignal(PREFIX..key):Connect(refresh)
	end
	refresh()
end

for _, section in ipairs(sections) do
	if #section.rows > 0 then
		makeHeader(section.title)
		for _, item in ipairs(section.rows) do
			makeRow(section.kind, item.key, item.entry)
		end
	end
end

local function setOpen(o) dim.Visible=o panel.Visible=o end
openBtn.Activated:Connect(function() setOpen(true) end)
closeBtn.Activated:Connect(function() setOpen(false) end)
dim.Activated:Connect(function() setOpen(false) end)

-- Keep the Store button anchored just BELOW the phone trigger (right-aligned to
-- the phone's right edge so it never runs off-screen on narrow displays).
local function positionBelowPhone()
	local hud = playerGui:FindFirstChild("GUIHUD")
	local right = hud and hud:FindFirstChild("Right")
	local phone = right and right:FindFirstChild("PhoneTrigger")
	if not (phone and phone:IsA("GuiObject")) then return end
	local pos, size = phone.AbsolutePosition, phone.AbsoluteSize
	if size.X <= 0 then return end
	-- Size proportional to the phone so it scales on every device.
	local w = size.X * 1.6
	openBtn.Size = UDim2.fromOffset(w, w / 3.2)
	openBtn.AnchorPoint = Vector2.new(1, 0)
	openBtn.Position = UDim2.fromOffset(pos.X + size.X, pos.Y + size.Y + size.Y * 0.12)
end

-- Also open the store from the "+" button next to the money in the HUD.
local function wireHudPlus()
	local hud = playerGui:FindFirstChild("GUIHUD")
	local top = hud and hud:FindFirstChild("Top")
	local plus = top and top:FindFirstChild("GamePassStore")
	if plus and plus:IsA("GuiButton") and not plus:GetAttribute("StoreWired") then
		plus:SetAttribute("StoreWired", true)
		plus.Activated:Connect(function() setOpen(true) end)
	end
	local right = hud and hud:FindFirstChild("Right")
	local phone = right and right:FindFirstChild("PhoneTrigger")
	if phone and not phone:GetAttribute("StorePosHooked") then
		phone:SetAttribute("StorePosHooked", true)
		phone:GetPropertyChangedSignal("AbsolutePosition"):Connect(positionBelowPhone)
		phone:GetPropertyChangedSignal("AbsoluteSize"):Connect(positionBelowPhone)
	end
	positionBelowPhone()
end
wireHudPlus()
playerGui.ChildAdded:Connect(function(child)
	if child.Name == "GUIHUD" then
		task.wait(0.15)
		wireHudPlus()
	end
end)
local cam = workspace.CurrentCamera
if cam then cam:GetPropertyChangedSignal("ViewportSize"):Connect(positionBelowPhone) end