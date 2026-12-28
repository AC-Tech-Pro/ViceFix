--!strict
-- Leonida Custom Map & Minimap Icon Registry (`scripts/lib/leonida_icons.luau`)
-- Loads bespoke 128x128 GTA VI art-direction PNG sprites and registers custom Pause Map filter rows.

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)

local Icons = {}

local SAFEHOUSE_PARENT = 0xFA79D23F
local sprites: { [string]: any } = {}
local styles: { [string]: any } = {}
local rows: { [string]: any } = {}
local rows_ready = false

local ICON_FILES: { [string]: { file: string, row: string } } = {
	luxury_car = { file = "leonida_icons/luxury_car.png", row = "dealers" },
	street_car = { file = "leonida_icons/street_car.png", row = "dealers" },
	moto       = { file = "leonida_icons/moto.png",       row = "dealers" },
	yacht      = { file = "leonida_icons/yacht.png",      row = "dealers" },
	boat       = { file = "leonida_icons/boat.png",       row = "dealers" },
	plane      = { file = "leonida_icons/plane.png",      row = "dealers" },
	airfield   = { file = "leonida_icons/airfield.png",   row = "dealers" },
	realty_lux = { file = "leonida_icons/realty_lux.png", row = "dealers" },
	realty     = { file = "leonida_icons/realty.png",     row = "dealers" },
	garage     = { file = "leonida_icons/garage.png",     row = "dealers" },
	hotel      = { file = "leonida_icons/hotel.png",      row = "hotels" },
	pet_shop   = { file = "leonida_icons/pet_shop.png",   row = "pets" },
	pet_exotic = { file = "leonida_icons/pet_exotic.png", row = "pets" },
	pet_active = { file = "leonida_icons/pet_active.png", row = "pets" },
}

local ROW_DEFS: { [string]: { label: string, img: string } } = {
	dealers = { label = "Leonida Dealerships", img = "leonida_icons/luxury_car.png" },
	hotels  = { label = "Hotels & Motels",     img = "leonida_icons/hotel.png" },
	pets    = { label = "Pets & Sanctuaries",  img = "leonida_icons/pet_shop.png" },
}

local function ensure_row(row_id: string)
	if rows[row_id] ~= nil then return end
	if not (ok_gui and type(GameUI) == "table" and GameUI.map and type(GameUI.map.row) == "function") then return end
	local d = ROW_DEFS[row_id]
	if d == nil then return end
	local ok, rh = pcall(GameUI.map.row, "leonida_row_" .. row_id, {
		label = d.label,
		image = d.img,
	})
	if ok and rh ~= nil then
		rows[row_id] = rh
	end
end

function Icons.style_for(icon_name: string): any
	if styles[icon_name] ~= nil then return styles[icon_name] end
	if not (ok_gui and type(GameUI) == "table" and GameUI.map) then return SAFEHOUSE_PARENT end
	local def = ICON_FILES[icon_name]
	if def == nil then return SAFEHOUSE_PARENT end
	ensure_row(def.row)

	if sprites[icon_name] == nil and type(GameUI.map.sprite) == "function" then
		local ok1, sp = pcall(GameUI.map.sprite, "leonida_ico_" .. icon_name, {
			image = def.file,
			frame = "none",
		})
		if ok1 and sp ~= nil then
			sprites[icon_name] = sp
		end
	end

	local sp = sprites[icon_name]
	if sp ~= nil and type(GameUI.map.style) == "function" then
		local opts: { [string]: any } = {
			parent = SAFEHOUSE_PARENT,
			sprite = sp,
			sprite_color = 0xFFFFFF,
			size = 1.0,
		}
		if rows[def.row] ~= nil then
			opts.category = rows[def.row]
		end
		local ok2, st = pcall(GameUI.map.style, "leonida_sty_" .. icon_name, opts)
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
