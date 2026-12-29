--!strict
-- Leonida Stock-Aligned GTA VI Map & Minimap Icon Registry (`scripts/lib/leonida_icons.luau`)
--
-- Follows GTA VI's exact native map icon standard:
--   * ZERO redundant custom Pause Map filter categories — every blip inherits GTA VI's built-in
--     stock parent categories cleanly (`BLIP_STYLE_SAFEHOUSE`) so the map legend stays uncluttered.
--   * Reuses GTA VI's literal stock Safehouse icon personalized via color tints where a similar
--     in-game icon already exists (Real Estate, Luxury Realty, Resort).
--   * Reserves bespoke silhouettes strictly for genuinely new venue types with no stock equivalent
--     (dealerships, marinas, airfields, hotels, pets), baked into GTA VI's native circular rimmed
--     map plate (`shape = "circle", rim = 6, rim_color = 0xFFFFFF, size = 0.88`) so proportions,
--     contrast, and rim thickness match Rockstar's native map icons 1:1!

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)

local Icons = {}

local SAFEHOUSE_PARENT = 0xFA79D23F
local sprites: { [string]: any } = {}
local styles: { [string]: any } = {}

type IconSpec = {
	-- nil image = reuse GTA VI's native stock parent sprite directly (personalized via frame/sprite color!)
	file: string?,
	sprite_color: number?,
	frame_color: number?,
	rim_color: number?,
	scale: number?,
}

local ICON_SPECS: { [string]: IconSpec } = {
	-- Reuse GTA VI's literal stock Safehouse icon with subtle Rockstar-native personalization tints!
	realty     = { file = nil, sprite_color = 0xFFFFFF, frame_color = 0x2E8B57, scale = 0.92 },
	realty_lux = { file = nil, sprite_color = 0xFFD966, frame_color = 0x1E2433, scale = 0.96 },
	resort     = { file = nil, sprite_color = 0xFFFFFF, frame_color = 0x1E8C7A, scale = 0.95 },
	casino     = { file = nil, sprite_color = 0xFFD966, frame_color = 0x5A2478, scale = 0.98 },

	-- Minimal bespoke silhouettes baked into GTA VI's native rimmed circular map plate (1:1 proportions!)
	luxury_car = { file = "leonida_icons/luxury_car.png", rim_color = 0xFFFFFF, scale = 0.88 },
	street_car = { file = "leonida_icons/street_car.png", rim_color = 0xFFFFFF, scale = 0.88 },
	moto       = { file = "leonida_icons/moto.png",       rim_color = 0xFFFFFF, scale = 0.88 },
	yacht      = { file = "leonida_icons/yacht.png",      rim_color = 0xFFFFFF, scale = 0.88 },
	boat       = { file = "leonida_icons/boat.png",       rim_color = 0xFFFFFF, scale = 0.88 },
	plane      = { file = "leonida_icons/plane.png",      rim_color = 0xFFFFFF, scale = 0.88 },
	airfield   = { file = "leonida_icons/airfield.png",   rim_color = 0xFFFFFF, scale = 0.88 },
	garage     = { file = "leonida_icons/garage.png",     rim_color = 0xFFFFFF, scale = 0.88 },
	hotel      = { file = "leonida_icons/hotel.png",      rim_color = 0xFFFFFF, scale = 0.88 },
	pet_shop   = { file = "leonida_icons/pet_shop.png",   rim_color = 0xFFFFFF, scale = 0.88 },
	pet_exotic = { file = "leonida_icons/pet_exotic.png", rim_color = 0xFFFFFF, scale = 0.88 },
	pet_active = { file = "leonida_icons/pet_active.png", rim_color = 0x4CDA98, scale = 0.86 },
}

function Icons.style_for(icon_name: string): any
	if styles[icon_name] ~= nil then return styles[icon_name] end
	if not (ok_gui and type(GameUI) == "table" and GameUI.map) then return SAFEHOUSE_PARENT end
	local def = ICON_SPECS[icon_name]
	if def == nil then return SAFEHOUSE_PARENT end

	-- Stock-reused icon (no custom sprite image needed!)
	if def.file == nil then
		if type(GameUI.map.style) == "function" then
			local ok_s, st = pcall(GameUI.map.style, "vf_stk_" .. icon_name, {
				parent = SAFEHOUSE_PARENT,
				sprite_color = def.sprite_color,
				frame_color = def.frame_color,
				size = def.scale or 0.92,
			})
			if ok_s and st ~= nil then
				styles[icon_name] = st
				return st
			end
		end
		return SAFEHOUSE_PARENT
	end

	-- Bespoke white silhouette baked into GTA VI's native rimmed circular plate
	if sprites[icon_name] == nil and type(GameUI.map.sprite) == "function" then
		local ok1, sp = pcall(GameUI.map.sprite, "vf_ico_" .. icon_name, {
			image = def.file,
			shape = "circle",
			fit = "cover",
			rim = 6,
			rim_color = def.rim_color or 0xFFFFFF,
		})
		if ok1 and sp ~= nil then
			sprites[icon_name] = sp
		end
	end

	local sp = sprites[icon_name]
	if sp ~= nil and type(GameUI.map.style) == "function" then
		local ok2, st = pcall(GameUI.map.style, "vf_sty_" .. icon_name, {
			parent = SAFEHOUSE_PARENT,
			sprite = sp,
			size = def.scale or 0.88,
		})
		if ok2 and st ~= nil then
			styles[icon_name] = st
			return st
		end
	end
	return SAFEHOUSE_PARENT
end

function Icons.add_blip(icon_name: string, x: number, y: number, z: number, label: string): any
	if not (ok_gui and type(GameUI) == "table" and GameUI.map and type(GameUI.map.blip) == "function") then
		return nil
	end
	local st = Icons.style_for(icon_name)
	local ok, b = pcall(GameUI.map.blip, { x, y, z }, { style = st, text = label })
	return if ok then b else nil
end

function Icons.remove_blip(blip: any)
	if blip == nil then return end
	if ok_gui and type(GameUI) == "table" and GameUI.map and type(GameUI.map.remove_blip) == "function" then
		pcall(GameUI.map.remove_blip, blip)
	elseif ok_gui and type(GameUI) == "table" and type(GameUI.remove_blip) == "function" then
		pcall(GameUI.remove_blip, blip)
	end
end

return Icons
