local ui_get, ui_set, ui_is_menu_open, ui_is_active = ui.get, ui.set, ui.is_menu_open, ui.is_active
local entity_get_local_player, entity_get_prop, entity_is_alive, entity_is_dormant = entity.get_local_player, entity.get_prop, entity.is_alive, entity.is_dormant
local entity_get_players, entity_get_player_resource, entity_get_player_weapon, entity_get_player_name = entity.get_players, entity.get_player_resource, entity.get_player_weapon, entity.get_player_name
local entity_get_origin, entity_get_classname, entity_get_esp_data, entity_get_all, entity_set_prop = entity.get_origin, entity.get_classname, entity.get_esp_data, entity.get_all, entity.set_prop
local globals_curtime, globals_tickinterval, globals_tickcount, globals_maxplayers = globals.curtime, globals.tickinterval, globals.tickcount, globals.maxplayers
local client_random_int, client_log, client_trace_line = client.random_int, client.log, client.trace_line
local client_eye_position, client_current_threat, client_trace_bullet, client_camera_angles = client.eye_position, client.current_threat, client.trace_bullet, client.camera_angles
local client_set_event_callback = client.set_event_callback
local math_floor, math_sqrt, math_abs, math_deg, math_atan2 = math.floor, math.sqrt, math.abs, math.deg, math.atan2
local math_min, math_max, math_huge = math.min, math.max, math.huge
local math_sin, math_cos, math_rad = math.sin, math.cos, math.rad
local bit_band, bit_lshift = bit.band, bit.lshift
local pui = require("gamesense/pui")
local vector = require("vector")
local c_entity = require("gamesense/entity")
local csgo_weapons = require("gamesense/csgo_weapons")
local base64 = require("gamesense/base64")
local clipboard = require("gamesense/clipboard")
local inspect = require("gamesense/inspect")
local msgpack = require("gamesense/msgpack")
local ffi = require("ffi")
local ffi_vp, ffi_va, ffi_vp_addr, ffi_va_addr
	do
	local jmp_ecx = client.find_signature('engine.dll', '\xFF\xE1')
	local get_proc = client.find_signature('engine.dll', '\xFF\x15\xCC\xCC\xCC\xCC\xA3\xCC\xCC\xCC\xCC\xEB\x05')
	local get_mod = client.find_signature('engine.dll', '\xFF\x15\xCC\xCC\xCC\xCC\x85\xC0\x74\x0B')
	if jmp_ecx and get_proc and get_mod then
		local gp = ffi.cast('uint32_t**', ffi.cast('uint32_t', get_proc) + 2)[0][0]
		local gm = ffi.cast('uint32_t**', ffi.cast('uint32_t', get_mod) + 2)[0][0]
		local call_get_module = ffi.cast('uint32_t(__fastcall*)(unsigned int, unsigned int, const char*)', jmp_ecx)
		local call_get_proc = ffi.cast('uint32_t(__fastcall*)(unsigned int, unsigned int, uint32_t, const char*)', jmp_ecx)
		local k32 = call_get_module(gm, 0, 'kernel32.dll')
		local vp = call_get_proc(gp, 0, k32, 'VirtualProtect')
		local va = call_get_proc(gp, 0, k32, 'VirtualAlloc')
		if vp and vp ~= 0 and va and va ~= 0 then
			ffi_vp = ffi.cast('int(__fastcall*)(unsigned int, unsigned int, void*, unsigned long, unsigned long, unsigned long*)', jmp_ecx)
			ffi_va = ffi.cast('void*(__fastcall*)(unsigned int, unsigned int, void*, unsigned long, unsigned long, unsigned long)', jmp_ecx)
			ffi_vp_addr = vp
			ffi_va_addr = va
		end
	end
end

panorama.loadstring([[
    NewsAPI.IsNewClientAvailable = () => false;
]])()

local memory_tracking = {
	current_memory = 0,
	last_gc_time = 0,
	gc_interval = 60
}

client_set_event_callback("paint", function()
	memory_tracking.current_memory = collectgarbage("count")
	
	if globals_curtime() - memory_tracking.last_gc_time >= memory_tracking.gc_interval then
		collectgarbage("collect")
		memory_tracking.last_gc_time = globals_curtime()
	end
end)

local function safe_ref(...)
	local ok, a, b = pcall(pui.reference, ...)
	if not ok then return nil end
	return a, b
end

local function safe_override(ref, value)
	if not ref then return end
	pcall(function() ref:override(value) end)
end

local function table_contains(table, value)
	for _, v in pairs(table) do
		if v == value then return true end
	end
	return false
end

-- flags
local ENTITY_FLAGS = {
	[1] = 'Helmet', [2] = 'Kevlar', [4] = 'Helmet + Kevlar', [8] = 'Zoom',
	[16] = 'Blind', [32] = 'Reload', [64] = 'Bomb', [128] = 'Vip',
	[256] = 'Defuse', [512] = 'Fakeduck', [1024] = 'Pin pulled', [2048] = 'Hit', [4096] = 'Occluded'
}

local function entity_get_flag(player, flag)
	if not player or not entity_is_alive(player) then return false end
	local esp_data = entity_get_esp_data(player)
	if not esp_data or not esp_data.flags then return false end
	local f = esp_data.flags
	for bit_val, name in pairs(ENTITY_FLAGS) do
		if name == flag and bit_band(f, bit_val) == bit_val then return true end
	end
	return false
end

-- Refs
local interface = {
    group_aa = pui.group('AA', 'Anti-Aimbot angles'),
    group_fl = pui.group('AA', 'Fake lag'),
    group_ot = pui.group('AA', 'Other'),
    refs = {}
}

interface.refs.angles = {
	enabled = safe_ref('AA', 'Anti-Aimbot angles', 'Enabled'),
    pitch = { safe_ref('AA', 'Anti-Aimbot angles', 'Pitch') },
    yaw_base = safe_ref('AA', 'Anti-Aimbot angles', 'Yaw base'),
    yaw = { safe_ref('AA', 'Anti-Aimbot angles', 'Yaw') },
    yaw_jitter = { safe_ref('AA', 'Anti-Aimbot angles', 'Yaw jitter') },
    body_yaw = { safe_ref('AA', 'Anti-Aimbot angles', 'Body yaw') },
    fs_body = safe_ref('AA', 'Anti-Aimbot angles', 'Freestanding body yaw'),
    fs = safe_ref('AA', 'Anti-Aimbot angles', 'Freestanding'),
    edge_yaw = safe_ref('AA', 'Anti-Aimbot angles', 'Edge yaw'),
    roll = safe_ref('AA', 'Anti-Aimbot angles', 'Roll'),
}

interface.refs.fakelag = {
    fl_limit = safe_ref('AA', 'Fake lag', 'Limit'),
    fl_enabled = { safe_ref('AA', 'Fake lag', 'Enabled') },
    fl_amount = safe_ref('AA', 'Fake lag', 'Amount'),
    fl_variance = safe_ref('AA', 'Fake lag', 'Variance'),
}

interface.refs.other = {
    slow = { safe_ref('AA', 'Other', 'Slow motion') },
    leg_move = { safe_ref('AA', 'Other', 'Leg movement') },
    onshot = { safe_ref('AA', 'Other', 'On shot anti-aim') },
    fake_peek = { safe_ref('AA', 'Other', 'Fake peek') },
}

interface.reference = {
    visuals = {
        scope = pui.reference('Visuals', 'Effects', 'Remove scope overlay'),
    }
}

interface.refs.dt = { safe_ref('Rage', 'Aimbot', 'Double tap') }
interface.refs.dt_limit = safe_ref('Rage', 'Aimbot', 'Double tap fake lag limit')
interface.refs.fd = { safe_ref('Rage', 'Other', 'Duck peek assist') }
interface.refs.qp = { safe_ref('Rage', 'Other', 'Quick peek assist') }
interface.refs.min_dmg = { safe_ref('Rage', 'Aimbot', 'Minimum damage override') }
interface.refs.damage = safe_ref('Rage', 'Aimbot', 'Minimum damage')
interface.refs.baim = safe_ref('Rage', 'Aimbot', 'Force body aim')
interface.refs.safepoint = safe_ref('Rage', 'Aimbot', 'Force safe point')
interface.refs.ping = { safe_ref('Misc', 'Miscellaneous', 'Ping spike') }
interface.refs.quickstop = { safe_ref('Rage', 'Aimbot', 'Quick stop') }

-- helpers for refs
local function is_fake_duck() local r = interface.refs.fd[1]; return r and r:get() end
local function is_slow_motion() local s = interface.refs.other.slow[1]; return s and s:get() and s.hotkey:get() end
local function is_double_tap() local d = interface.refs.dt[1]; return d and d.hotkey:get() and d:get() and not is_fake_duck() end
local function is_on_shot_aa() local o = interface.refs.other.onshot[1]; return o and o.hotkey:get() and o:get() and not is_double_tap() and not is_fake_duck() end
local function get_shifting_enough()
	local me = entity_get_local_player()
	if not me or not entity_is_alive(me) then return true end
	local tickbase = entity_get_prop(me, 'm_nTickBase')
	if not tickbase then return true end
	local tickcount = globals_tickcount()
	local latency = 0
	if client.latency then local ok, v = pcall(client.latency); if ok and type(v)=='number' then latency = v end end
	local tickinterval = globals_tickinterval()
	if not tickinterval or tickinterval==0 then tickinterval = 0.015625 end
	local function toticks(t) return math_floor(t / tickinterval + 0.5) end
	local a = math_floor(((tickbase - tickcount) - 3) - (toticks(latency) * 0.5) + (0.5 * latency * 10))
	local limit = 14
	if interface.refs.dt_limit then local ok, v = pcall(function() return interface.refs.dt_limit:get() end); if ok and type(v)=='number' then limit = v end end
	local m = -14.0 + (limit - 1) + 3
	return a <= m
end

--- builder main
local menu = { shared = {}, antiaim = {}, visuals = {}, misc = {} }
local hotkeys = {
    min_damage = function()
        local ref = interface.refs.min_dmg[1]
        return ref and ref.hotkey:get()
    end
}
local anti_aim_states = { 'Standing', 'Running', 'Slow-Walk', 'Air', 'Air-C', 'Duck', 'Duck-M', 'Freestanding' }
local FL_ONGROUND = bit_lshift(1, 0)
local ACT_CSGO_RELOAD = 967

function has_multiselect_option(multiselect_ref, option_name)
	local opts = multiselect_ref:get()
	if not opts then return false end
	for _, v in ipairs(opts) do
		if v == option_name then return true end
	end
	return false
end

-- builder menu
menu.shared.tab = interface.group_aa:combobox('\n', { '• User Section ', '• Anti-Aimbot ' })
menu.sectionTabs = interface.group_fl:combobox('\n', { 'Configs ', 'Visuals ☻', 'Misc', 'Rage' }):depend({ menu.shared.tab, '• User Section ' })
menu.antiaim.mode = interface.group_aa:combobox('\n	', 'Builder', 'Defensive'):depend({ menu.shared.tab, '• Anti-Aimbot ' })
local cheat_types_ui = { '\aC1C1C1FFgame\a9FCA2BFFsense', '\aC1C1C1FFnever\a0095B9FFlose', '\aC8C8C8FFdefault' }
menu.antiaim.cheat_type = interface.group_aa:combobox('\nCheat', (unpack or table.unpack)(cheat_types_ui)):depend({ menu.shared.tab, '• Anti-Aimbot ' }, { menu.antiaim.mode, 'Builder' })
menu.antiaim.conditions = interface.group_aa:combobox('State', (unpack or table.unpack)(anti_aim_states)):depend({ menu.shared.tab, '• Anti-Aimbot ' }, { menu.antiaim.mode, 'Builder' })

menu.antiaim.avoid_backstab = interface.group_fl:checkbox('Avoid backstab'):depend({ menu.shared.tab, '• Anti-Aimbot ' })
menu.antiaim.safe_head = interface.group_fl:checkbox('Safe Head'):depend({ menu.shared.tab, '• Anti-Aimbot ' })
menu.antiaim.safe_head_states = interface.group_fl:multiselect('Safe Head', { 'Knife', 'Zeus' }):depend({ menu.shared.tab, '• Anti-Aimbot ' }, { menu.antiaim.safe_head, true })
menu.antiaim.vanish = interface.group_fl:checkbox('Vanish'):depend({ menu.shared.tab, '• Anti-Aimbot ' })

menu.antiaim.fast_ladder = interface.group_fl:checkbox('Fast Ladder'):depend({ menu.shared.tab, '• Anti-Aimbot ' })
menu.antiaim.warmup_dead_enemy = interface.group_fl:checkbox('Warmup/Dead enemy'):depend({ menu.shared.tab, '• Anti-Aimbot ' })
menu.antiaim.break_legs = interface.group_fl:checkbox('Break legs'):depend({ menu.shared.tab, '• Anti-Aimbot ' })

menu.antiaim.manual_forward = interface.group_ot:hotkey('Manual \v⮝'):depend({ menu.shared.tab, '• Anti-Aimbot ' })
menu.antiaim.manual_left = interface.group_ot:hotkey('Manual \v⮜'):depend({ menu.shared.tab, '• Anti-Aimbot ' })
menu.antiaim.manual_right = interface.group_ot:hotkey('Manual \v⮞'):depend({ menu.shared.tab, '• Anti-Aimbot ' })

menu.antiaim.freestanding = interface.group_ot:checkbox('Freestanding \vKey', 0x00):depend({ menu.shared.tab, '• Anti-Aimbot ' })

menu.antiaim.fs_disablers = interface.group_ot:multiselect('\aFF2B2BFFDisablers', { 'Standing', 'Running', 'Slow-walk', 'Air', 'Air-crouch', 'Crouch', 'Crouch-move' })
	:depend({ menu.shared.tab, '• Anti-Aimbot ' }, { menu.antiaim.freestanding, true })

menu.antiaim.builder = {}

local function send_settings(src, dst)
	for k, v in pairs(src) do
		local d = dst[k]
		if d == nil then goto continue end
		local is_gettable = pcall(function() return v.get ~= nil end)
		if is_gettable and type(v.get) == "function" then
			local ok, value = pcall(function() return v:get() end)
			if ok and d.set then pcall(function() d:set(value) end) end
		elseif type(v) == "table" and type(d) == "table" then send_settings(v, d)
		end
		::continue::
	end
end

-- builder settings
local function create_builder_state(state_name, cheat_name)
	local tstate = {}
	local is_default = cheat_name == 'default' or cheat_name == '\aC8C8C8FFdefault'
	local label_prefix = (cheat_name and not is_default) and (cheat_name .. ' - ') or (is_default and 'default - ' or '')
	
	local base_deps = { { menu.shared.tab, '• Anti-Aimbot ' }, { menu.antiaim.conditions, state_name }, { menu.antiaim.mode, 'Builder' } }
	if cheat_name then
		table.insert(base_deps, { menu.antiaim.cheat_type, cheat_name })
	end
		
	local function build_deps(...)
		local deps = {}
		for _, dep in ipairs(base_deps) do deps[#deps+1] = dep end
		for i = 1, select('#', ...) do deps[#deps+1] = select(i, ...) end
		return (unpack or table.unpack)(deps)
	end

	tstate.enabled = interface.group_aa:checkbox('\r' .. label_prefix .. 'Enable ~ \r' .. state_name)
		:depend(build_deps())

	tstate.body_yaw = {}
	tstate.body_yaw.type = interface.group_aa:combobox('\rBody Yaw\n' .. label_prefix .. state_name, 'Without', 'Jitter')
		:depend(build_deps({ tstate.enabled, true }))
	tstate.body_yaw.jitter = interface.group_aa:slider('\n' .. label_prefix .. state_name, -60, 60, 0, true, '°', 1, { [0] = ' ' })
		:depend(build_deps({ tstate.enabled, true }, { tstate.body_yaw.type, 'Jitter' }))	
		
	tstate.yaw = {}
	tstate.yaw.options = interface.group_aa:multiselect('Yaw options\n' .. label_prefix .. state_name, { 'Yaw', 'Left/Right' })
		:depend(build_deps({ tstate.enabled, true }))
	tstate.yaw.offset = interface.group_aa:slider('Yaw offset ' .. label_prefix .. state_name, -180, 180, 0, true, '°')
		:depend(build_deps({ tstate.enabled, true }, { tstate.yaw.options, 'Yaw' }))
	tstate.yaw.left = interface.group_aa:slider('\nLeft' .. label_prefix .. state_name, -90, 90, 0, true, 'l°')
		:depend(build_deps({ tstate.enabled, true }, { tstate.yaw.options, 'Left/Right' }))
	tstate.yaw.randomize_left_amount = interface.group_aa:slider('\nRandomize', 0, 100, 0, true, '%', 1, { [0] = 'X' })
		:depend(build_deps({ tstate.enabled, true }, { tstate.yaw.options, 'Left/Right' }))
	tstate.yaw.right = interface.group_aa:slider('\nRight' .. label_prefix .. state_name, -90, 90, 0, true, 'r°')
		:depend(build_deps({ tstate.enabled, true }, { tstate.yaw.options, 'Left/Right' }))
	tstate.yaw.randomize_right_amount = interface.group_aa:slider('\nRandomize ', 0, 100, 0, true, '%', 1, { [0] = 'X' })
		:depend(build_deps({ tstate.enabled, true }, { tstate.yaw.options, 'Left/Right' }))

	local _modes = {'adaptive','static','faster','outsider','aesthetic','mini'}
	tstate.delay = {}
	tstate.delay.left_enabled = interface.group_aa:checkbox('\rDelay Left\n' .. label_prefix .. state_name)
		:depend(build_deps({ tstate.enabled, true }))
	tstate.delay.left_mode = interface.group_aa:combobox('\n' .. label_prefix .. state_name, (unpack or table.unpack)(_modes))
		:depend(build_deps({ tstate.enabled, true }, { tstate.delay.left_enabled, true }))
	tstate.delay._vals = {}
	for _, m in ipairs(_modes) do tstate.delay._vals['left_'..m] = {4,4,4} tstate.delay._vals['right_'..m] = {4,4,4} end
	for i=1,3 do
		tstate.delay['left_'..i] = interface.group_aa:slider('\n' .. string.rep(' ', i) .. '\n' .. label_prefix .. state_name, 1, 16, 4, true, 't')
			:depend(build_deps({ tstate.enabled, true }, { tstate.delay.left_enabled, true }))
	end
	tstate.delay.right_enabled = interface.group_aa:checkbox('\rDelay Right\n' .. label_prefix .. state_name)
		:depend(build_deps({ tstate.enabled, true }))
	tstate.delay.right_mode = interface.group_aa:combobox('\n ' .. label_prefix .. state_name, (unpack or table.unpack)(_modes))
		:depend(build_deps({ tstate.enabled, true }, { tstate.delay.right_enabled, true }))
	for i=1,3 do
		tstate.delay['right_'..i] = interface.group_aa:slider('\n' .. string.rep(' ', 10+i) .. '\n' .. label_prefix .. state_name, 1, 16, 4, true, 't')
			:depend(build_deps({ tstate.enabled, true }, { tstate.delay.right_enabled, true }))
	end
	do local pl, pr = 'adaptive','adaptive'
		for i=1,3 do tstate.delay['left_'..i]:set_callback(function(s) tstate.delay._vals['left_'..pl][i]=s:get() end) end
		for i=1,3 do tstate.delay['right_'..i]:set_callback(function(s) tstate.delay._vals['right_'..pr][i]=s:get() end) end
		tstate.delay.left_mode:set_callback(function(s) local nm=s:get() for i=1,3 do tstate.delay['left_'..i]:set(tstate.delay._vals['left_'..nm][i]) end pl=nm end)
		tstate.delay.right_mode:set_callback(function(s) local nm=s:get() for i=1,3 do tstate.delay['right_'..i]:set(tstate.delay._vals['right_'..nm][i]) end pr=nm end)
	end

	tstate.freeze = {}
	tstate.freeze.enabled = interface.group_aa:checkbox('\rFreeze\n' .. label_prefix .. state_name)
		:depend(build_deps({ tstate.enabled, true }))
	tstate.freeze.chance = interface.group_aa:slider('\vChance', 0, 100, 0, true, '%', 1)
		:depend(build_deps({ tstate.enabled, true }, { tstate.freeze.enabled, true }))
	tstate.freeze.time = interface.group_aa:slider('\vTime', 0, 24, 0, true, 't')
		:depend(build_deps({ tstate.enabled, true }, { tstate.freeze.enabled, true }))
	tstate.freeze.cooldown = interface.group_aa:slider('\vCooldown', 1, 12, 1, true, 't')
		:depend(build_deps({ tstate.enabled, true }, { tstate.freeze.enabled, true }))

	tstate.yaw_modifier = {}
	tstate.yaw_modifier.type = interface.group_aa:combobox('\rYaw Modifier\n' .. label_prefix .. state_name, { 'Off', 'Offset', 'Center', 'Random', 'Spin', 'Square' })
		:depend(build_deps({ tstate.enabled, true }))
	tstate.yaw_modifier.offset = interface.group_aa:slider('Modifier Offset\n' .. label_prefix .. state_name, -180, 180, 0, true, '°')
		:depend(build_deps({ tstate.enabled, true }, { tstate.yaw_modifier.type, 'Off', true }))
	tstate.yaw_modifier.speed = interface.group_aa:slider('Modifier Speed\n' .. label_prefix .. state_name, 1, 100, 50, true, '%')
		:depend(build_deps({ tstate.enabled, true }, { tstate.yaw_modifier.type, function() return
		tstate.yaw_modifier.type.value ~= 'Off' and tstate.yaw_modifier.type.value ~= 'Offset' and tstate.yaw_modifier.type.value ~= 'Center' end }))

	tstate.body_yaw.jitter:set_callback(function(self)
		local v = self:get()
		if type(v) == 'string' then v = tonumber(v) or 0 end
		if v ~= -60 and v ~= 0 and v ~= 60 then
			if v < -30 then self:set(-60)
			elseif v > 30 then self:set(60)
			else self:set(0) end
		end
	end)

	return tstate
end

menu.antiaim.cheat_builder = {}
for _, st in ipairs(anti_aim_states) do
	menu.antiaim.cheat_builder[st] = {}
	for _, cn in ipairs(cheat_types_ui) do
		menu.antiaim.cheat_builder[st][cn] = create_builder_state(st, cn)
	end
end

menu.antiaim.preset_override = interface.group_fl:checkbox('Preset override'):depend({ menu.shared.tab, '• Anti-Aimbot ' })
menu.antiaim.preset_gs = interface.group_fl:multiselect('\aC1C1C1FFgame\a9FCA2BFFsense', anti_aim_states):depend({ menu.shared.tab, '• Anti-Aimbot ' }, { menu.antiaim.preset_override, true })
menu.antiaim.preset_nl = interface.group_fl:multiselect('\aC1C1C1FFnever\a0095B9FFlose', anti_aim_states):depend({ menu.shared.tab, '• Anti-Aimbot ' }, { menu.antiaim.preset_override, true })
menu.antiaim.test = interface.group_fl:checkbox('Test'):depend({ menu.shared.tab, '• Anti-Aimbot ' })
menu.antiaim.test_preset = interface.group_fl:combobox('Test preset', '\aC1C1C1FFgame\a9FCA2BFFsense', '\aC1C1C1FFnever\a0095B9FFlose', '\aC8C8C8FFdefault'):depend({ menu.shared.tab, '• Anti-Aimbot ' }, { menu.antiaim.test, true })

-- visuals
menu.visuals.aspect_ratio = interface.group_aa:checkbox('Aspect ratio')
	:depend({ menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Visuals ☻' })
menu.visuals.aspect_ratio_dist = interface.group_aa:slider('\nAP_DIST', 0, 200, 133, true, "", 0.01)
	:depend({ menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Visuals ☻' }, { menu.visuals.aspect_ratio, true })
	
menu.visuals.eventlogger = interface.group_aa:checkbox('Event Logger')
	:depend({ menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Visuals ☻' })
	
menu.visuals.viewmodel = interface.group_aa:checkbox('Viewmodel')
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Visuals ☻' } )
menu.visuals.fov = interface.group_aa:slider('fv', -150, 150, 0, true, '°', 1)
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Visuals ☻' }, { menu.visuals.viewmodel, true } )
menu.visuals.offset_x = interface.group_aa:slider('x', -150, 150, 0, true, '°', 1)
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Visuals ☻' }, { menu.visuals.viewmodel, true } )
menu.visuals.offset_y = interface.group_aa:slider('y', -150, 150, 0, true, '°', 1)
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Visuals ☻' }, { menu.visuals.viewmodel, true } )
menu.visuals.offset_z = interface.group_aa:slider('z', -150, 150, 0, true, '°', 1)
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Visuals ☻' }, { menu.visuals.viewmodel, true } )	
menu.visuals.viewmodel_options = interface.group_aa:multiselect('\nViewmodel Options', {'Scope down sight', 'Viewmodel in scope', 'Knife opposite hand'})
	:depend({menu.shared.tab, '• User Section '}, {menu.sectionTabs, 'Visuals ☻'}, {menu.visuals.viewmodel, true})

menu.visuals.fpsoptimization = interface.group_aa:multiselect('Optimization', {'3d sky', 'map', 'weapon', 'etc'})
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Visuals ☻' })
	
menu.visuals.crosshair = interface.group_fl:checkbox('Crosshair', true)
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Visuals ☻' })
menu.visuals.crosshair_state_col1 = interface.group_fl:color_picker('State col1', 255, 255, 255, 255)
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Visuals ☻' }, { menu.visuals.crosshair, true })
menu.visuals.crosshair_state_col2 = interface.group_fl:color_picker('State col2', 149, 184, 6, 255)
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Visuals ☻' }, { menu.visuals.crosshair, true })
menu.visuals.debug = interface.group_fl:checkbox('Debug')
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Visuals ☻' })
menu.visuals.damage = interface.group_fl:checkbox('Damage indicator')
	:depend({ menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Visuals ☻' })
menu.visuals.damage_always = interface.group_fl:checkbox('  ↪  Always on')
	:depend({ menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Visuals ☻' }, { menu.visuals.damage, true })
menu.visuals.slowdown_indicator = interface.group_fl:checkbox('Slowdown Indicator')
	:depend({ menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Visuals ☻' })

menu.visuals.custom_scope = interface.group_fl:checkbox('Custom Scope')
    :depend({ menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Visuals ☻' })
menu.visuals.cs_color1 = interface.group_fl:color_picker('\rFirst', 255, 255, 255, 255)
    :depend({ menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Visuals ☻' }, { menu.visuals.custom_scope, true })
menu.visuals.cs_color2 = interface.group_fl:color_picker('\rSecond', 255, 255, 255, 255)
    :depend({ menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Visuals ☻' }, { menu.visuals.custom_scope, true })
menu.visuals.cs_gap = interface.group_fl:slider('\rGap', 0, 100, 15)
    :depend({ menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Visuals ☻' }, { menu.visuals.custom_scope, true })
menu.visuals.cs_lines = interface.group_fl:slider('\rLines', 0, 200, 55)
    :depend({ menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Visuals ☻' }, { menu.visuals.custom_scope, true })
menu.visuals.cs_anim = interface.group_fl:slider('\rAnimation', 0, 10, 5, true, 'sf', 1, { [0] = 'Off' })
    :depend({ menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Visuals ☻' }, { menu.visuals.custom_scope, true })	

menu.misc.defensive_in_peek = interface.group_aa:checkbox('Fix defensive in peek')
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Rage' })
menu.misc.recharge_ot_viera = interface.group_aa:checkbox('Recharge ot viera')
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Rage' })
menu.misc.manual_shot = interface.group_aa:hotkey('Manual Shot')
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Rage' })
menu.misc.resolver = interface.group_aa:checkbox('Resolver')
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Rage' })
menu.misc.cvar_manipulation = interface.group_fl:checkbox('Cvar Manipulation')
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Misc' })
menu.misc.animations = interface.group_ot:checkbox('Anim Breaker')	
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Misc' })
menu.misc.air_preset = interface.group_ot:combobox('Air', {'Off', 'Static'})
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Misc' }, { menu.misc.animations, true})
menu.misc.ground_preset = interface.group_ot:combobox('Ground', {'Off', 'Static', 'Jitter', 'Moonwalk'})
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Misc' }, { menu.misc.animations, true})
menu.misc.legs_offset_1 = interface.group_ot:slider('Offset 1', 0, 100, 100)
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Misc' }, { menu.misc.animations, true}, { menu.misc.ground_preset, 'Jitter' })
menu.misc.legs_offset_2 = interface.group_ot:slider('Offset 2', 0, 100, 100)
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Misc' }, { menu.misc.animations, true}, { menu.misc.ground_preset, 'Jitter' })
menu.misc.legs_jitter_time = interface.group_ot:slider('Jitter time', 1, 8, 2, true, 't')
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Misc' }, { menu.misc.animations, true}, { menu.misc.ground_preset, 'Jitter' })
menu.misc.m_elements = interface.group_ot:multiselect('misc', {'Move lean', 'HappyMeal', 'Smooth animation', 'Smooth yaw'})
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Misc' }, { menu.misc.animations, true})
menu.misc.move_lean_amount = interface.group_ot:slider('Move lean value', 0, 100, 0, true, '', 1)
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Misc' }, { menu.misc.animations, true}, { menu.misc.m_elements, 'Move lean' })
menu.misc.console_filter = interface.group_aa:checkbox('\rConsole filter')
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Misc' })
menu.misc.drop_nades = interface.group_aa:checkbox('\rDrop Nades', 0x00)
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Misc' })
menu.misc.dp_nades = interface.group_aa:multiselect('\nSelect', 'HE', 'Smoke', 'Molotov')
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Misc' }, { menu.misc.drop_nades, true })
menu.misc.buybot = interface.group_fl:checkbox('\rBuybot')
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Misc' })
menu.misc.buybot_main_weapon = interface.group_fl:combobox('\r~ Main weapon', {'-', 'SSG08', 'AWP', 'AUTO'})
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Misc' }, { menu.misc.buybot, true } )
menu.misc.buybot_secondary_weapon = interface.group_fl:combobox('\r~ Secondary weapon', {'-', 'Berettas', 'P250', 'Five-seven/Tec-9', 'R8/Deagle'})
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Misc' }, { menu.misc.buybot, true } )
menu.misc.buybot_gear = interface.group_fl:multiselect('\r~ Gear', {'Zeus', 'Defuse kit', 'Kevlar', 'Helmet', 'Molotov', 'HE', 'Smoke'})
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Misc' }, { menu.misc.buybot, true } )
menu.misc.ffi_patch = interface.group_aa:multiselect('ffi patches', {'Weapon', 'Distance'})
	:depend( { menu.shared.tab, '• User Section ' }, { menu.sectionTabs, 'Misc' })

local sv_gravity, sv_jump_impulse
local function init_cvars()
	sv_gravity = cvar.sv_gravity:get_float() * globals_tickinterval()
	sv_jump_impulse = cvar.sv_jump_impulse:get_float() * globals_tickinterval()
end
local fs_checkbox = false
menu.antiaim.freestanding:set_callback(function(self) fs_checkbox = self:get() end, true)

local aa = {} do
	ctx = {
		me = nil, state = "Standing", movement_state = "Standing",
		manual_side = nil, velocity = vector(0,0,0), speed = 0, flags = 0, duck_amount = 0,
		weapon_id = 0, weapon_name = "none", last_weapon = "none",
		tick_count = 0, health = 100, armor = 0, body_yaw = 0,
		enemy_distance = math_huge,
		on_ground = true, air = false, crouch = false, moving = false, peeking = false,
		weapon_ready = false, on_land = false, movetype = 0, packets = 0, fakelag = 0,
		breaking_lagcomp = false, defensive = { current = 0, max = 0, inverse_current = 0 },
		jitter_side = 1, desync_side = 1, last_send_packet = 0,
		defensive_active = false, e_peek_active = false,
		aa_tickcount = 0, aa_counter = 0, nl_cycle_counter = 0, nl_current_tick_index = 1,
		freeze_active = false, freeze_timer = 0, freeze_cooldown_timer = 0,
		peek_side_switched = false, danger_tick_counter = 0, random_side = nil,
		manual_active = false, current_manual = nil,
		ground_timer = 0,
		display_state = "Standing", state_timer = 0
	}

	local math_logic = {
		normalize_pitch = function(p) while p > 89 do p = p - 178 end while p < -89 do p = p + 178 end return p end,
		normalize_yaw = function(y) while y > 180 do y = y - 360 end while y < -180 do y = y + 360 end return y end,
		clamp = function(v, min, max) return v < min and min or (v > max and max or v) end,
		randomize = function(value, percent)
			if percent == 0 then return value end
			local range = math_abs(value) * (percent * 0.01)
			return client_random_int(value - range, value + range)
		end
	}

	local pre_flags, post_flags = 0, 0
	local max_tickbase = 0
	local last_send_choke = 0

	local function extrapolate_pos(position, tick, player)
		local p_origin = position
		local v = vector(entity_get_prop(player, 'm_vecVelocity'))
		local g = v.z > 0 and -sv_gravity or sv_jump_impulse
		local ti = globals_tickinterval()
		for i = 1, tick do
			local prev = p_origin
			p_origin = vector(p_origin.x + v.x * ti, p_origin.y + v.y * ti, p_origin.z + (v.z + g) * ti)
			if client_trace_line(-1, prev.x, prev.y, prev.z, p_origin.x, p_origin.y, p_origin.z) <= 0.99 then return prev end
		end
		return p_origin
	end

	local function update_peeking()
		ctx.peeking = false
		if not ctx.me or not ctx.moving then return end
		local threat = client_current_threat()
		if not threat then return end
		if not entity_is_alive(threat) then return end
		if entity_get_flag(threat, 'Hit') then ctx.peeking = true return end
		if entity_get_flag(threat, 'Occluded') then return end
		local threat_origin = entity_get_origin(threat)
		if not threat_origin then return end
		local my = extrapolate_pos(vector(client_eye_position()), 5, ctx.me)
		local to = vector(threat_origin)
		local ent, dmg = client_trace_bullet(ctx.me, my.x, my.y, my.z, to.x, to.y, to.z)
		if ent and dmg > 0 then ctx.peeking = true end
	end

	local function update_defensive()
		if not ctx.me then return end
		local tickbase = entity_get_prop(ctx.me, 'm_nTickbase') or 0
		if math_abs(tickbase - max_tickbase) > 64 then max_tickbase = 0 end
		local left = 0
		if tickbase > max_tickbase then max_tickbase = tickbase
		elseif max_tickbase > tickbase then left = math_min(14, math_max(0, max_tickbase - tickbase - 1)) end
		ctx.breaking_lagcomp = left > 0
		if left > 0 then
			ctx.defensive.current = left
			if ctx.defensive.max == 0 then ctx.defensive.max = left end
			ctx.defensive.inverse_current = math_abs(ctx.defensive.max - left)
		else
			ctx.defensive.current, ctx.defensive.max, ctx.defensive.inverse_current = 0, 0, 0
		end
	end

	local function update_weapon()
		local w = entity_get_player_weapon(ctx.me)
		if not w then return end
		local info = csgo_weapons[entity_get_prop(w, 'm_iItemDefinitionIndex')]
		if not info then return end
		local types = { [0] = 'melee', [1] = 'pistols', [2] = 'smg', [3] = 'rifles', [4] = 'shotgun', [5] = 'sniper', [6] = 'machinegun', [7] = 'c4', [9] = 'grenade' }
		local name = info.console_name:gsub('weapon_', ''):gsub("_.*", ""):gsub('bayonet', 'knife'):gsub('g3sg1', 'autosnipers'):gsub('scar20', 'autosnipers')
		ctx.last_weapon = ctx.weapon_name
		ctx.weapon_name = types[info.weapon_type_int] or name
		local na = entity_get_prop(ctx.me, 'm_flNextAttack') or 0
		local np = entity_get_prop(w, 'm_flNextPrimaryAttack') or 0
		local ns = entity_get_prop(w, 'm_flNextSecondaryAttack') or 0
		local now = globals_curtime()
		ctx.weapon_ready = na < now and np < now and ns < now
	end

	local function fs_disabled()
		local check = ctx.movement_state or ctx.state
		if not check then return true end
		if check == 'Standing' and menu.antiaim.fs_disablers:get('Standing') then return true
		elseif check == 'Running' and menu.antiaim.fs_disablers:get('Running') then return true
		elseif check == 'Slow-Walk' and menu.antiaim.fs_disablers:get('Slow-walk') then return true
		elseif check == 'Air' and menu.antiaim.fs_disablers:get('Air') then return true
		elseif check == 'Air-C' and menu.antiaim.fs_disablers:get('Air-crouch') then return true
		elseif check == 'Duck' and menu.antiaim.fs_disablers:get('Crouch') then return true
		elseif check == 'Duck-M' and menu.antiaim.fs_disablers:get('Crouch-move') then return true end
		return false
	end

	-- MANUALS
	local manual_data = {}

	local function get_value(ref)
		local prev_active = manual_data[ref]
		local active, mode, key = ref:get()
		if prev_active == nil then manual_data[ref] = active return end
		if mode == 0 or mode == 3 or key == nil then return end
		if prev_active ~= active then manual_data[ref] = active return active, mode, key end
	end

	local function update_hotkey(ref, value)
		local active, mode = get_value(ref)
		if active == nil then return end
		if mode == 1 then
			if active then
				if ctx.current_manual == value then
					ctx.current_manual = nil
				else
					ctx.current_manual = value
				end
			end
			return
		end
		if mode == 2 then
			if ctx.current_manual == value then
				ctx.current_manual = nil
				return
			end
			ctx.current_manual = value
			return
		end
	end

	local function update_manual_hotkey()
		update_hotkey(menu.antiaim.manual_left, 'Left')
		update_hotkey(menu.antiaim.manual_right, 'Right')
		update_hotkey(menu.antiaim.manual_forward, 'Forward')
	end

	local function update_ctx(cmd)
		ctx.me = entity_get_local_player()
		if not ctx.me or not entity_is_alive(ctx.me) then return end

		ctx.tick_count = globals_tickcount()
		ctx.flags = entity_get_prop(ctx.me, "m_fFlags") or 0
		ctx.duck_amount = entity_get_prop(ctx.me, "m_flDuckAmount") or 0
		ctx.health = entity_get_prop(ctx.me, 'm_iHealth') or 100
		ctx.armor = entity_get_prop(ctx.me, 'm_ArmorValue') or 0
		ctx.movetype = entity_get_prop(ctx.me, 'm_MoveType') or 0

		local vx, vy, vz = entity_get_prop(ctx.me, "m_vecVelocity")
		ctx.velocity = vector(vx or 0, vy or 0, vz or 0)
		ctx.speed = ctx.velocity:length2d()

		update_weapon()
		update_defensive()

		ctx.on_ground = bit_band(ctx.flags, FL_ONGROUND) ~= 0
		ctx.air = not ctx.on_ground
		ctx.crouch = ctx.duck_amount > 0.5
		ctx.moving = ctx.speed >= 4

		if not ctx.on_ground then
			ctx.ground_timer = 0
		elseif ctx.ground_timer < 6 then
			ctx.ground_timer = ctx.ground_timer + 1
		end

		if cmd.chokedcommands == 0 then
			ctx.packets = ctx.packets + 1
			local p = c_entity(ctx.me)
			local an = p and p:get_anim_state()
			if an then ctx.body_yaw = math_logic.normalize_yaw(an.eye_angles_y - an.goal_feet_yaw) end
		end
		if last_send_choke > cmd.chokedcommands then ctx.fakelag = last_send_choke end
		last_send_choke = cmd.chokedcommands

		local closest = math_huge
		local me_origin = vector(entity_get_origin(ctx.me))
		for _, enemy in ipairs(entity_get_players(true)) do
			local d = vector(entity_get_origin(enemy)):dist(me_origin)
			if d < closest then closest = d end
		end
		ctx.enemy_distance = closest
		update_peeking()

		if ctx.air then ctx.state = ctx.crouch and 'Air-C' or 'Air'
		elseif ctx.moving and ctx.ground_timer >= 4 then
			local is_slow = is_slow_motion()
			if ctx.crouch then ctx.state = 'Duck-M'
			elseif is_slow then ctx.state = 'Slow-Walk'
			else ctx.state = 'Running'
			end
		elseif ctx.moving and ctx.ground_timer < 4 then
			ctx.state = ctx.crouch and 'Duck' or 'Standing'
		else ctx.state = ctx.crouch and 'Duck' or 'Standing'
		end
		ctx.movement_state = ctx.state

		if menu.antiaim.freestanding:get() and menu.antiaim.freestanding.hotkey:get() and not fs_disabled() then
			ctx.state = 'Freestanding'
		end

		update_manual_hotkey()
		ctx.manual_side = ctx.current_manual
		ctx.manual_active = ctx.manual_side ~= nil

		if ctx.state ~= ctx.display_state then
			ctx.state_timer = ctx.state_timer + 1
			if ctx.state_timer >= 6 then
				ctx.display_state = ctx.state
				ctx.state_timer = 0
			end
		else
			ctx.state_timer = 0
		end
	end

	local function get_closest_enemy()
		local closest_d, closest = math_huge, nil
		if not ctx.me then return closest_d, closest end
		local me_o = vector(entity_get_origin(ctx.me))
		for _, e in ipairs(entity_get_players(true)) do
			local d = vector(entity_get_origin(e)):dist(me_o)
			if d < closest_d then closest_d, closest = d, e end
		end
		return closest_d, closest
	end

	local function any_enemy_alive()
		if not ctx.me then return false end
		local my_team = entity_get_prop(ctx.me, 'm_iTeamNum')
		local pr = entity_get_player_resource()
		for i = 1, globals_maxplayers() do
			if entity_get_prop(pr, 'm_bConnected', i) == 1 then
				local pt = entity_get_prop(pr, 'm_iTeam', i)
				if ctx.me ~= i and pt ~= my_team and entity_get_prop(pr, 'm_bAlive', i) == 1 then return true end
			end
		end
		return false
	end

	local function avoid_backstab()
		if not menu.antiaim.avoid_backstab:get() or ctx.manual_active then return false end
		local d, e = get_closest_enemy()
		if not e or d > 240 then return false end
		local w = entity_get_player_weapon(e)
		if not w or entity_get_classname(w) ~= 'CKnife' then return false end
		return entity_get_flag(e, 'Hit')
	end

	-- Yaw modifier
	local function yaw_modifier(settings, inverter)
		if not settings.yaw_modifier or settings.yaw_modifier.type:get() == 'Off' then return 0 end
		local mtype = settings.yaw_modifier.type:get()
		local value = settings.yaw_modifier.offset:get() or 0
		local speed = settings.yaw_modifier.speed:get() or 50
		local time = globals_curtime() * (speed / 10)
		if mtype == 'Offset' then return inverter and value or 0
		elseif mtype == 'Center' then 
			value = value * 0.5 
			return inverter and -value or value
		elseif mtype == 'Random' then return client_random_int(-value, value)
		elseif mtype == 'Spin' then return (inverter and -1 or 1) * (value * (time % 2 - 1))
		elseif mtype == 'Square' then return (math_floor(time) % 2 == 0) and value or -value
		end
		return 0
	end

	local function yaw_update(settings, inverter, manual_yaw)
		local yaw = 0
		
		if settings.yaw and settings.yaw.options and has_multiselect_option(settings.yaw.options, 'Yaw') then
			yaw = yaw + (settings.yaw.offset:get() or 0)
		end
		
		if settings.yaw and settings.yaw.options and has_multiselect_option(settings.yaw.options, 'Left/Right') then
			local lr_yaw = inverter and (settings.yaw.left:get() or -90) or (settings.yaw.right:get() or 90)
			local rand_pct = inverter and (settings.yaw.randomize_left_amount and settings.yaw.randomize_left_amount:get() or 0)
			if not inverter then rand_pct = settings.yaw.randomize_right_amount and settings.yaw.randomize_right_amount:get() or 0 end
			if rand_pct > 0 then
				lr_yaw = math_logic.randomize(lr_yaw, rand_pct)
			end
			yaw = yaw + lr_yaw
		end
		
		yaw = yaw + yaw_modifier(settings, inverter)
		if manual_yaw ~= 0 then yaw = yaw + manual_yaw end
		return math_logic.normalize_yaw(yaw)
	end

	-- Body yaw
	local function body_yaw(settings, inverter)
		if not settings.body_yaw or not settings.body_yaw.type then return 0, 'Off' end
		local body_yaw_type = settings.body_yaw.type:get()
		if body_yaw_type == 'Without' then
			return 0, 'Off'
		elseif body_yaw_type == 'Jitter' then
			local v = 0
			if settings.body_yaw.jitter then
				local ok, val = pcall(function() return settings.body_yaw.jitter:get() end)
				if ok and val ~= nil then
					if type(val) == 'string' then v = tonumber(val) or 0 else v = val end
				end
			end
			if v < -30 then v = -60 elseif v > 30 then v = 60 else v = 0 end
			local jitter_val
			if v == -60 then
				jitter_val = inverter and -60 or 0
			elseif v == 60 then
				jitter_val = inverter and 0 or 60
			else
				jitter_val = inverter and -60 or 60
			end
			return jitter_val, 'Static'
		end
		return 0, 'Off'
	end

	local function is_freestanding_rotated()
		local me, threat = ctx.me, client_current_threat()
		if not me or not threat or not entity_is_alive(threat) or entity_is_dormant(threat) then return false end
		local mx, my = entity_get_origin(me)
		local tx, ty = entity_get_origin(threat)
		local yaw_to = math_deg(math_atan2(ty - my, tx - mx))
		local my_yaw = entity_get_prop(me, "m_angEyeAngles[1]") or 0
		local diff = math_abs(math_logic.normalize_yaw(yaw_to - my_yaw))
		return diff > 50 and diff < 130
	end

	-- Delay
	local function compose_side_tempo(side, settings)
		local mode_ref = side == 'left' and settings.delay.left_mode or settings.delay.right_mode
		local mode = mode_ref and mode_ref:get() or 'static'
		local vals = settings.delay._vals and settings.delay._vals[side..'_'..mode] or {4,4,4}
		local a,b,c = vals[1] or 4, vals[2] or 4, vals[3] or 4
		local s1 = side == 'left' and settings.delay['left_1'] or settings.delay['right_1']
		local s2 = side == 'left' and settings.delay['left_2'] or settings.delay['right_2']
		local s3 = side == 'left' and settings.delay['left_3'] or settings.delay['right_3']
		if s1 then a = s1:get() end
		if s2 then b = s2:get() end
		if s3 then c = s3:get() end
		vals[1], vals[2], vals[3] = a,b,c
		if mode == 'static' then
			return math_floor((a + b + c) / 3)
		elseif mode == 'adaptive' then
			local vel = ctx.velocity
			if type(vel) ~= 'number' then vel = 0; local ok,len=pcall(function() return ctx.velocity and ctx.velocity.Length and ctx.velocity:Length() or nil end); if ok and type(len)=='number' then vel=len elseif type(ctx.velocity)=='table' then local v=ctx.velocity; vel = v.x and math.sqrt(v.x*v.x+v.y*v.y+(v.z or 0)*(v.z or 0)) or v[1] or 0 end end
			if vel < 5 then return a
			elseif vel < 135 then return b
			else return c end
		elseif mode == 'faster' then
			return math_max(1, a - (ctx.aa_counter % ((b or 2) + 1)) - (c or 1) % 2)
		elseif mode == 'outsider' then
			local range = (a + b + c) * 22
			return (ctx.enemy_distance and ctx.enemy_distance < range) and (c or 6) or 1
		elseif mode == 'aesthetic' then
			local wave = (math_sin(globals_curtime() * ((a or 5)/12 + (c or 3)/30)) + 1) * 0.5
			return math_floor(1 + wave * (b or 7) + (c or 3) % 3)
		elseif mode == 'mini' then
			local pool = { a or 2, b or 3, c or 4 }
			return pool[((ctx.aa_counter * 2) % #pool) + 1]
		end
		return 2
	end

	local function update_delay(cmd)
		if cmd.chokedcommands ~= 0 then return false end
		ctx.aa_counter = ctx.aa_counter or 0
		local state = ctx.movement_state or ctx.state or 'Standing'
		local cheat = get_target_cheat and get_target_cheat() or 'default'
		local settings = get_settings and get_settings(state, cheat) or nil
		if not settings or not settings.delay then ctx.aa_tickcount = (ctx.aa_tickcount or 0) + 1 return true end
		local left_on = settings.delay.left_enabled and settings.delay.left_enabled:get()
		local right_on = settings.delay.right_enabled and settings.delay.right_enabled:get()

		if not left_on and not right_on then ctx.aa_tickcount = ctx.aa_tickcount + 1 return true end
		local base_delay = (ctx.aa_tickcount % 2 == 0) and (left_on and compose_side_tempo('left', settings) or 1) or (right_on and compose_side_tempo('right', settings) or 1)
		cmd.force_defensive = true
		ctx.aa_counter = ctx.aa_counter + 1
		if (ctx.aa_counter % (base_delay + 1)) ~= 0 then return false end
		if ctx.aa_counter > 1000 then ctx.aa_counter = ctx.aa_counter % (base_delay + 1) end
		ctx.aa_tickcount = ctx.aa_tickcount + 1
		return true
	end

	-- Freeze
	local function update_freeze(cmd, settings)
		if cmd.chokedcommands ~= 0 then return end
		if not settings.freeze or not settings.freeze.enabled then return end
		local freeze_enabled = settings.freeze.enabled:get()
		if not freeze_enabled then
			ctx.freeze_active = false
			ctx.freeze_timer = 0
			return
		end
		if ctx.freeze_cooldown_timer > 0 then
			ctx.freeze_cooldown_timer = ctx.freeze_cooldown_timer - 1
			return
		end
		if ctx.freeze_active then
			ctx.freeze_timer = ctx.freeze_timer - 1
			if ctx.freeze_timer <= 0 then
				ctx.freeze_active = false
				local cooldown = settings.freeze.cooldown:get() or 1
				ctx.freeze_cooldown_timer = cooldown
			end
			return
		end
		local chance = settings.freeze.chance:get() or 0
		if chance > 0 and client_random_int(0, 100) <= chance then
			local freeze_time = settings.freeze.time:get() or 0
			if freeze_time > 0 then
				ctx.freeze_active = true
				ctx.freeze_timer = freeze_time
			end
		end
	end

	-- Safe Head
	local function safe_head(cmd)
		if not menu.antiaim.safe_head:get() then return false end
		if not ctx.me or not entity_is_alive(ctx.me) then return false end
		local weapon = entity_get_player_weapon(ctx.me)
		if not weapon then return false end
		if ctx.state ~= 'Air-C' then return false end
		local weapon_class = entity_get_classname(weapon)
		local knife_enabled = menu.antiaim.safe_head_states:get('Knife')
		local zeus_enabled = menu.antiaim.safe_head_states:get('Zeus')
		local is_knife = (weapon_class == 'CKnife')
		local is_zeus = (weapon_class == 'CWeaponTaser')
		if (knife_enabled and is_knife) or (zeus_enabled and is_zeus) then
			if not ctx.manual_active then
				safe_override(interface.refs.angles.yaw[1], '180')
				safe_override(interface.refs.angles.yaw[2], 0)
				safe_override(interface.refs.angles.fs_body, false)
				safe_override(interface.refs.angles.fs, false)
				safe_override(interface.refs.angles.edge_yaw, false)
				safe_override(interface.refs.angles.body_yaw[1], 'Static')
				safe_override(interface.refs.angles.body_yaw[2], 30)
				return true
			end
		end
		return false
	end

	-- Vanish
	local function vanish(cmd)
		if not menu.antiaim.vanish:get() then ctx.vanish_tick = 0; ctx.vanish_keep = 0 return false end
		if ctx.vanish_keep and ctx.vanish_keep > 0 then
			ctx.vanish_keep = ctx.vanish_keep - 1
			safe_override(interface.refs.angles.pitch[1], 'Custom')
			safe_override(interface.refs.angles.pitch[2], 89)
			safe_override(interface.refs.angles.yaw[1], '180')
			safe_override(interface.refs.angles.yaw[2], 0)
			safe_override(interface.refs.angles.yaw_jitter[1], 'Off')
			safe_override(interface.refs.angles.yaw_jitter[2], 0)
			safe_override(interface.refs.angles.fs_body, false)
			safe_override(interface.refs.angles.fs, false)
			safe_override(interface.refs.angles.edge_yaw, false)
			safe_override(interface.refs.angles.body_yaw[1], 'Static')
			safe_override(interface.refs.angles.body_yaw[2], 0)
			safe_override(interface.refs.angles.roll, 0)
			if ctx.vanish_keep == 0 then ctx.vanish_tick = 0 end
			return true
		end
		if not ctx.me or not entity_is_alive(ctx.me) then ctx.vanish_tick = 0 return false end
		local threat = client_current_threat()
		if not threat or not entity_is_alive(threat) or (entity_is_dormant and entity_is_dormant(threat)) then
			local closest_dist = math_huge
			local me_origin = vector(entity_get_origin(ctx.me))
			for _, p in ipairs(entity_get_players(true)) do
				if entity_is_alive(p) and (not entity_is_dormant or not entity_is_dormant(p)) then
					local dist = vector(entity_get_origin(p)):dist(me_origin)
					if dist < closest_dist then
						closest_dist = dist
						threat = p
					end
				end
			end
		end
		if not threat then ctx.vanish_tick = 0 return false end
		local mo = vector(entity_get_origin(ctx.me))
		local to = vector(entity_get_origin(threat))
		local delta = to - mo
		local height = -delta.z
		local dist_sqr = delta:length2dsqr()
		if height < 24 then ctx.vanish_tick = 0 return false end
		if height > 120 then ctx.vanish_tick = 0 return false end
		if dist_sqr < 40000 or dist_sqr > 360000 then ctx.vanish_tick = 0 return false end
		if ctx.on_ground and ctx.moving and ctx.speed > 110 then ctx.vanish_tick = 0 return false end
		ctx.vanish_tick = (ctx.vanish_tick or 0) + 1
		if ctx.vanish_tick < 3 then return false end
		ctx.vanish_keep = 96
		safe_override(interface.refs.angles.pitch[1], 'Custom')
		safe_override(interface.refs.angles.pitch[2], 89)
		safe_override(interface.refs.angles.yaw[1], '180')
		safe_override(interface.refs.angles.yaw[2], 0)
		safe_override(interface.refs.angles.yaw_jitter[1], 'Off')
		safe_override(interface.refs.angles.yaw_jitter[2], 0)
		safe_override(interface.refs.angles.fs_body, false)
		safe_override(interface.refs.angles.fs, false)
		safe_override(interface.refs.angles.edge_yaw, false)
		safe_override(interface.refs.angles.body_yaw[1], 'Static')
		safe_override(interface.refs.angles.body_yaw[2], 0)
		safe_override(interface.refs.angles.roll, 0)
		return true
	end

	-- Avoid Backstab
	local function avoid_backstab()
		ctx.avoid_backstab_yaw = nil
		if not menu.antiaim.avoid_backstab:get() then return false end

		local me = entity_get_local_player()
		if not me or not entity_is_alive(me) then return false end

		local player_resource = entity_get_player_resource()
		if not player_resource then return false end

		local my_team = entity_get_prop(me, 'm_iTeamNum')
		local my_origin = vector(entity_get_origin(me))
		local closest_delta, closest_dist_sqr = nil, math_huge

		for i = 1, globals_maxplayers() do
			if entity_get_prop(player_resource, 'm_bConnected', i) ~= 1 then goto continue end
			if me == i or my_team == entity_get_prop(player_resource, 'm_iTeam', i) then goto continue end
			if entity_get_prop(player_resource, 'm_bAlive', i) ~= 1 then goto continue end

			local weapon = entity_get_player_weapon(i)
			local weapon_info = weapon and csgo_weapons(weapon)
			if not weapon_info or weapon_info.idx == 31 or weapon_info.type ~= 'knife' then goto continue end

			local delta = vector(entity_get_origin(i)) - my_origin
			local dist_sqr = delta:lengthsqr()
			if dist_sqr < closest_dist_sqr then
				closest_dist_sqr = dist_sqr
				closest_delta = delta
			end
			::continue::
		end

		if not closest_delta or closest_dist_sqr > 22500 then return false end

		ctx.avoid_backstab_yaw = vector(closest_delta:angles()).y
		return true
	end

	-- Fast Ladder
	local function fast_ladder(cmd)
		if not menu.antiaim.fast_ladder:get() then return end
		if not ctx.me or ctx.movetype ~= 9 then return end
		local nx, ny, nz = entity_get_prop(ctx.me, "m_vecLadderNormal")
		if not nx then return end
		local want_up, want_down = cmd.in_forward == 1, cmd.in_back == 1
		local ladder_yaw = math_deg(math_atan2(ny, nx))
		cmd.pitch = 89
		cmd.yaw = ladder_yaw + 90
		cmd.roll = 0
		cmd.in_forward, cmd.in_back, cmd.in_moveleft, cmd.in_moveright = 0, 0, 0, 0
		if want_up then cmd.in_back, cmd.in_moveleft = 1, 1
		elseif want_down then cmd.in_forward, cmd.in_moveright = 1, 1 end
	end

	-- Warmup AA
	local function warmup_aa()
		local rules = entity_get_all('CCSGameRulesProxy')[1]
		local is_warmup = rules and entity_get_prop(rules, 'm_bWarmupPeriod') == 1
		local are_enemies_dead = not any_enemy_alive()
		
		if not menu.antiaim.warmup_dead_enemy:get() or (not is_warmup and not are_enemies_dead) then
			safe_override(interface.refs.fakelag.fl_limit, nil)
			return false
		end
		
		safe_override(interface.refs.angles.pitch[1], 'Custom')
		safe_override(interface.refs.angles.pitch[2], 0)
		safe_override(interface.refs.angles.yaw[1], 'Spin')
		safe_override(interface.refs.angles.yaw[2], 45)
		safe_override(interface.refs.angles.yaw_jitter[1], 'Off')
		safe_override(interface.refs.angles.yaw_jitter[2], 0)
		safe_override(interface.refs.angles.body_yaw[1], 'Static')
		safe_override(interface.refs.angles.body_yaw[2], 1)
		safe_override(interface.refs.fakelag.fl_limit, 1)
		return true
	end

	local edge_checkbox = false
	local function hotkeys_active()
		safe_override(interface.refs.angles.fs, false)
		safe_override(interface.refs.angles.edge_yaw, false)
		if fs_checkbox and menu.antiaim.freestanding.hotkey:get() and not fs_disabled() then
			safe_override(interface.refs.angles.fs, true)
		end
		hotkeys.min_damage = function()
			local m = interface.refs.min_dmg[1]
			return m and m.hotkey and m.hotkey:get() and m:get()
		end
	end

-- cheat detect
-- мечу в шейный позвонок думать уже поздно
-- стреляю в упор малыш видишь звезды
-- это play RL с монитором
-- гасится под дом скоро полночь

CheatDetector = {
	cache = {},
	users = {},
	storage = {
		nl = { sig_count = {}, found = {}, data = {} },
		gs = {}
	},
	current_nl_signature = nil
}

	local voice_data_t = ffi.typeof([[
		struct {
			char		 pad_0000[8];
			int32_t	client;
			int32_t	audible_mask;
			uint32_t xuid_low;
			uint32_t xuid_high;
			void*		voice_data;
			bool		 proximity;
			bool		 caster;
			char		 pad_001E[2];
			int32_t	format;
			int32_t	sequence_bytes;
			uint32_t section_number;
			uint32_t uncompressed_sample_offset;
			char		 pad_0030[4];
			uint32_t has_bits;
		} *
	]])

	local function find_duplicate_element(array, divisor)
		local visited = {}
		for i = 1, #array do
			local elem = array[i]
			if not visited[elem] then
				visited[elem] = true
				for j = i + 4, #array do
					if i % divisor == 0 then
						if array[j] == elem then return true end
					elseif array[j] == elem then
						return false
					end
				end
			end
		end
		return false
	end

	local function detect_nl(packet, target)
		if packet.xuid_high == 0 then return false end
		local sig = ("%.02X"):format(ffi.cast("uint16_t*", ffi.cast("uintptr_t", packet) + 22)[0])
		if sig == CheatDetector.current_nl_signature then
			CheatDetector.storage.nl.sig_count[target] = (CheatDetector.storage.nl.sig_count[target] or 0) + 1
			if CheatDetector.storage.nl.sig_count[target] > 24 then
				CheatDetector.storage.nl.found[target] = 1
				return true
			end
		else
			CheatDetector.storage.nl.sig_count[target] = nil
		end
		if #CheatDetector.storage.nl.found > 3 then return false end
		if not CheatDetector.storage.nl.data[target] then CheatDetector.storage.nl.data[target] = {} end
		table.insert(CheatDetector.storage.nl.data[target], packet.xuid_high)
		if #CheatDetector.storage.nl.data[target] > 24 then
			if find_duplicate_element(CheatDetector.storage.nl.data[target], 4) and packet.xuid_high ~= 0 then
				CheatDetector.current_nl_signature = sig
				CheatDetector.storage.nl.data[target] = {}
				return true
			end
			table.remove(CheatDetector.storage.nl.data[target], 1)
		end
		return false
	end

	local function detect_gs(packet, target)
		local sig = ("%.02X"):format(ffi.cast("uint16_t*", ffi.cast("uintptr_t", packet) + 22)[0])
		local seq_bytes = string.sub(tostring(packet.sequence_bytes), 1, 4)
		if not CheatDetector.storage.gs[target] then
			CheatDetector.storage.gs[target] = { repeated = 0, packet = sig, bytes = seq_bytes }
		end
		if seq_bytes ~= CheatDetector.storage.gs[target].bytes and sig ~= CheatDetector.storage.gs[target].packet then
			CheatDetector.storage.gs[target].packet = sig
			CheatDetector.storage.gs[target].bytes = seq_bytes
			CheatDetector.storage.gs[target].repeated = CheatDetector.storage.gs[target].repeated + 1
		else
			CheatDetector.storage.gs[target].repeated = 0
		end
		if CheatDetector.storage.gs[target].repeated >= 36 then
			CheatDetector.storage.gs[target] = { repeated = 0, packet = sig, bytes = seq_bytes }
			return true
		end
		return false
	end

	local detector_table = {
		nl = detect_nl,
		gs = detect_gs
	}

	client_set_event_callback('voice', function(event)
		local packet = ffi.cast(voice_data_t, event.data)
		local target = (ffi.cast("char*", packet) + 8)[0] + 1
		if not CheatDetector.users[target] then CheatDetector.users[target] = {} end
		local user = CheatDetector.users[target]
		for cheat_id, detector in pairs(detector_table) do
			if detector(packet, target) then
				user.cheat = cheat_id
				CheatDetector.cache[target] = cheat_id
				break
			end
		end
	end)

	client_set_event_callback('player_connect_full', function(event)
		local target = client.userid_to_entindex(event.userid)
		if target == entity_get_local_player() then
			CheatDetector.users = {}
			CheatDetector.cache = {}
			CheatDetector.storage = {
				nl = { sig_count = {}, found = {}, data = {} },
				gs = {}
			}
			CheatDetector.current_nl_signature = nil
		end
	end)

	function CheatDetector.get_cheat(target)
		if not target then return nil end
		local user = CheatDetector.users[target]
		return user and user.cheat
	end

	function get_target_cheat()
		if menu.antiaim.test and menu.antiaim.test:get() then
			local tp = menu.antiaim.test_preset and menu.antiaim.test_preset:get() or 'default'
			if tp == 'default' or tp == '\aC8C8C8FFdefault' then return '\aC8C8C8FFdefault' end
			return tp
		end
		local target = client_current_threat()
		if target and entity_is_alive(target) then
			local d = CheatDetector.get_cheat(target)
			if d == 'nl' then return '\aC1C1C1FFnever\a0095B9FFlose' end
			if d == 'gs' then return '\aC1C1C1FFgame\a9FCA2BFFsense' end
			ctx.cheat_cache = ctx.cheat_cache or {}
			ctx.cheat_cache[target] = ctx.cheat_cache[target] or (client_random_int(1,2)==1 and '\aC1C1C1FFgame\a9FCA2BFFsense' or '\aC1C1C1FFnever\a0095B9FFlose')
			ctx.last_random_preset = ctx.cheat_cache[target]
			ctx.last_random_target = target
			return ctx.cheat_cache[target]
		end
		ctx.no_target_cheat = ctx.no_target_cheat or (client_random_int(1,2)==1 and '\aC1C1C1FFgame\a9FCA2BFFsense' or '\aC1C1C1FFnever\a0095B9FFlose')
		ctx.last_random_preset = ctx.no_target_cheat
		return ctx.no_target_cheat
	end

	function get_settings(state, cheat)
		local function is_def(c) return c == 'default' or c == '\aC8C8C8FFdefault' end
		local function get_def(s) 
			local b = menu.antiaim.cheat_builder[s]
			if not b then return nil end
			return b['\aC8C8C8FFdefault'] or b['default']
		end
		if menu.antiaim.preset_override and menu.antiaim.preset_override:get() then
			local is_gs = cheat == '\aC1C1C1FFgame\a9FCA2BFFsense'
			local is_nl = cheat == '\aC1C1C1FFnever\a0095B9FFlose'
			if is_gs then
				local sel = menu.antiaim.preset_gs:get()
				local has = false
				if sel then for _, v in ipairs(sel) do if v == state then has = true break end end end
				if not has then
					local def = get_def(state)
					if def then return def end
				end
				return menu.antiaim.cheat_builder[state] and menu.antiaim.cheat_builder[state][cheat]
			elseif is_nl then
				local sel = menu.antiaim.preset_nl:get()
				local has = false
				if sel then for _, v in ipairs(sel) do if v == state then has = true break end end end
				if not has then
					local def = get_def(state)
					if def then return def end
				end
				return menu.antiaim.cheat_builder[state] and menu.antiaim.cheat_builder[state][cheat]
			elseif is_def(cheat) then
				return get_def(state)
			end
		end
		if is_def(cheat) then
			return get_def(state)
		end
		local s = menu.antiaim.cheat_builder[state] and menu.antiaim.cheat_builder[state][cheat]
		if s then return s end
		return get_def(state)
	end
	_G.get_target_cheat = get_target_cheat
	_G.get_settings = get_settings

	local function anti_aim_setup_command(cmd)
		if menu.antiaim.mode:get() == 'Defensive' then return end

		local state = ctx.movement_state or ctx.state
		if not state then return end

		local cheat = get_target_cheat()
		local settings = get_settings(state, cheat)
		if not settings then return end

		if settings.enabled and not settings.enabled:get() then
			safe_override(interface.refs.angles.pitch[1], 'Down')
			safe_override(interface.refs.angles.pitch[2], 0)
			safe_override(interface.refs.angles.yaw_base, 'At targets')
			safe_override(interface.refs.angles.yaw[1], '180')
			safe_override(interface.refs.angles.yaw[2], 0)
			safe_override(interface.refs.angles.yaw_jitter[1], 'Off')
			safe_override(interface.refs.angles.yaw_jitter[2], 0)
			safe_override(interface.refs.angles.body_yaw[1], 'Off')
			safe_override(interface.refs.angles.body_yaw[2], 0)
			safe_override(interface.refs.angles.fs, false)
			safe_override(interface.refs.angles.edge_yaw, false)
			safe_override(interface.refs.angles.fs_body, false)
			return
		end

		local avoid_bs = avoid_backstab()
		local manuals = { Left = -90, Right = 90, Forward = 180 }
		local manual_yaw = avoid_bs and 0 or (manuals[ctx.manual_side] or 0)
		ctx.manual_active = manual_yaw ~= 0

		update_delay(cmd)
		update_freeze(cmd, settings)
		if ctx.freeze_active then return end

		if avoid_bs then
			safe_override(interface.refs.angles.body_yaw[1], 'Opposite')
			safe_override(interface.refs.angles.body_yaw[2], 60)
			safe_override(interface.refs.angles.yaw_base, 'At targets')
			safe_override(interface.refs.angles.yaw[1], 'Static')
			safe_override(interface.refs.angles.yaw[2], ctx.avoid_backstab_yaw)
			safe_override(interface.refs.angles.fs, false)
			safe_override(interface.refs.angles.edge_yaw, false)
			safe_override(interface.refs.angles.fs_body, false)
			safe_override(interface.refs.angles.roll, 0)
			return
		end

		local inverter = ctx.aa_tickcount % 2 == 0
		safe_override(interface.refs.angles.pitch[1], 'Down')
		safe_override(interface.refs.angles.yaw_base, manual_yaw ~= 0 and 'Local view' or 'At targets')
		safe_override(interface.refs.angles.yaw[1], '180')
		safe_override(interface.refs.angles.yaw[2], yaw_update(settings, inverter, manual_yaw))

		local by_val, by_type
		by_val, by_type = body_yaw(settings, inverter)
		if fs_checkbox and menu.antiaim.freestanding.hotkey:get() and not fs_disabled() and is_freestanding_rotated() then
			local fs = get_settings('Freestanding', cheat)
			if fs and fs.enabled and fs.enabled:get() then
					safe_override(interface.refs.angles.yaw[2], yaw_update(fs, inverter, manual_yaw))
					by_val, by_type = body_yaw(fs, inverter)
				else
					by_val, by_type = 60, 'Static'
				end
			end

		safe_override(interface.refs.angles.body_yaw[1], by_type ~= 'Off' and by_type or 'Off')
		if by_type ~= 'Off' then
			safe_override(interface.refs.angles.body_yaw[2], by_type == 'Static' and by_val or 60)
		end

		if ctx.manual_active then
			safe_override(interface.refs.angles.yaw[1], '180')
			safe_override(interface.refs.angles.yaw[2], manual_yaw)
			safe_override(interface.refs.angles.yaw_jitter[1], 'Off')
			safe_override(interface.refs.angles.yaw_jitter[2], 0)
			safe_override(interface.refs.angles.body_yaw[1], 'Static')
			safe_override(interface.refs.angles.body_yaw[2], 60)
			safe_override(interface.refs.angles.fs, false)
			safe_override(interface.refs.angles.edge_yaw, false)
		end

		hotkeys_active()
	end
	client_set_event_callback('pre_predict_command', function()
		local me = entity_get_local_player()
		if me then pre_flags = entity_get_prop(me, 'm_fFlags') or 0 end
	end)

	client_set_event_callback('predict_command', function()
		local me = entity_get_local_player()
		if me then post_flags = entity_get_prop(me, 'm_fFlags') or 0 end
	end)

	client_set_event_callback('setup_command', function(cmd)
		update_ctx(cmd)
		if not ctx.me or not entity_is_alive(ctx.me) then return end

		hotkeys_active()
		local safe_head_active = safe_head(cmd)
		ctx.safe_head_active = safe_head_active
		local vanish_active = vanish(cmd)
		ctx.vanish_active = vanish_active
		local warmup_active = warmup_aa()
		ctx.warmup_active = warmup_active
		fast_ladder(cmd)
		if cmd.in_attack == 1 and (is_double_tap() or is_on_shot_aa()) then ctx.exploit_tick = 0 end

		if not safe_head_active and not vanish_active and not warmup_active then anti_aim_setup_command(cmd) end
	end)

	client_set_event_callback("setup_command", function(cmd)
		if ctx.vanish_active then vanish(cmd) end
	end)

	client_set_event_callback('level_init', function()
		max_tickbase = 0
		ctx.aa_tickcount = 0
		ctx.aa_counter = 0
		ctx.nl_cycle_counter = 0
		ctx.nl_current_tick_index = 1
		CheatDetector.cache = {}
		ctx.cheat_cache = {}
		ctx.no_target_cheat = nil
	end)

	client_set_event_callback('round_start', function()
		CheatDetector.cache = {}
		ctx.cheat_cache = {}
		ctx.no_target_cheat = nil
	end)

	client_set_event_callback("shutdown", function()
		pui.traverse(interface.refs, function(e)
			if e and e.override then pcall(function() e:override(nil) end) end
		end)
		local me = entity_get_local_player()
		if me then for i = 0, 11 do entity_set_prop(me, "m_flPoseParameter", 0, i) end end
	end)

end

client.set_event_callback('paint_ui', function()
    if not ui.is_menu_open() then return end
    pui.traverse(interface.refs.angles, function(e, p) 
        if e and e.set_visible then pcall(function() e:set_visible(false) end) end
    end)
    pui.traverse(interface.refs.fakelag, function(e, p) 
        if e and e.set_visible then pcall(function() e:set_visible(false) end) end
    end)
    pui.traverse(interface.refs.other, function(e, p) 
        if e and e.set_visible then pcall(function() e:set_visible(false) end) end
    end)
end)

-- cfg system

local config_system = {} do
    local DB_KEY = 'umbrella_renewed'
    local DB = database.read(DB_KEY) or {}
    local cfg_info = { id = 0 }
    local ui_cache = nil

    local function get_ui_elements()
        if ui_cache then return ui_cache end
        
        local elements = {}
        local function collect(tbl, prefix)
            if type(tbl) ~= 'table' then return end
            for k, v in pairs(tbl) do
                if type(v) == 'table' then
                    if v.get and v.set then
                        local ok, val = pcall(v.get, v)
                        if ok and val ~= nil and type(val) ~= "function" then
                            elements[prefix and (prefix .. '.' .. k) or k] = v
                        end
                    else
                        collect(v, prefix and (prefix .. '.' .. k) or k)
                    end
                end
            end
        end
        
        collect(menu)
        ui_cache = elements
        return elements
    end

    local function get_config_names()
        local names = {}
        for i, config in ipairs(DB) do
            names[i] = config.name or ('Config ' .. i)
        end
        return names
    end

    local function upd_list(listbox)
        local names = get_config_names()
        listbox:update(#names > 0 and names or {'No configs'})
        return names
    end

    local function update_selection(listbox, selected_label, name_input)
        local idx = listbox.value
        if idx and idx >= 0 and DB[idx + 1] then
            local cfg = DB[idx + 1]
            cfg_info.id = idx + 1
            selected_label:set('Selected: \v' .. cfg.name)
            name_input:set(cfg.name)
        else
            cfg_info.id = 0
            selected_label:set('Selected: \vNothing')
            name_input:set('')
        end
    end

    local function save_config(name, settings)
        if name == '' then name = 'Untitled' end
        
        local existing_id = nil
        for i, cfg in ipairs(DB) do
            if cfg.name == name then
                existing_id = i
                break
            end
        end
        
        if existing_id then
            DB[existing_id].settings = settings
        else
            table.insert(DB, {name = name, settings = settings})
        end
        
        database.write(DB_KEY, DB)
        database.flush()
        return name
    end

    local depend_cond = {
        {menu.shared.tab, '• User Section '},
        {menu.sectionTabs, 'Configs '}
    }

    local config_list = interface.group_aa:listbox('Configs', 
        #DB > 0 and get_config_names() or {'No configs'})
        :depend(depend_cond[1], depend_cond[2])

    local selected = interface.group_aa:label('Selected: \vNothing')
        :depend(depend_cond[1], depend_cond[2])

    local cfg_name = interface.group_aa:textbox('Name config')
        :depend(depend_cond[1], depend_cond[2])

    -- Load
    interface.group_aa:button('\v \rLoad', function()
        if cfg_info.id < 1 or cfg_info.id > #DB then
            print('No config selected')
            return
        end

        local config = DB[cfg_info.id]
        local ui_elements = get_ui_elements()

        for name, value in pairs(config.settings or {}) do
            local element = ui_elements[name]
            if not element or not element.set then goto continue end
            element:set(value)
            ::continue::
        end

        print('Config loaded: ' .. config.name)
    end):depend(depend_cond[1], depend_cond[2])

    -- Save
    interface.group_aa:button('\v \rSave', function()
        local name = cfg_name:get():match('^%s*(.-)%s*$') or 'Untitled'
        local settings = {}
        local ui_elements = get_ui_elements()

        for element_name, element in pairs(ui_elements) do
            if element and element.get then
                local v = {element:get()}
                if #v > 0 then
                    if #v == 2 and type(v[2]) == 'number' then
                        settings[element_name] = v[2]
                    else
                        settings[element_name] = #v > 1 and v or v[1]
                    end
                end
            end
        end
        
        local saved_name = save_config(name, settings)
        local names = upd_list(config_list)
        
        for i, cfg in ipairs(DB) do
            if cfg.name == saved_name then
                config_list.value = i - 1
                update_selection(config_list, selected, cfg_name)
                break
            end
        end
        
        print('Config saved: ' .. saved_name)
    end):depend(depend_cond[1], depend_cond[2])

    -- Delete button
    interface.group_aa:button('\v \rDelete', function()
        if cfg_info.id < 1 or cfg_info.id > #DB then 
            print('No config to delete') 
            return 
        end
        
        local name = DB[cfg_info.id].name
        table.remove(DB, cfg_info.id)
        database.write(DB_KEY, DB)
        database.flush()
        
        upd_list(config_list)
        cfg_info.id = 0
        selected:set('Selected: \vNothing')
        cfg_name:set('')
        
        print('Config deleted: ' .. name)
    end):depend(depend_cond[1], depend_cond[2])

    -- Export button
    interface.group_aa:button('\v \rExport', function()
        if cfg_info.id < 1 or cfg_info.id > #DB then 
            print('No config to export') 
            return 
        end
        
        if not (clipboard and base64 and msgpack) then
            print('Export not available')
            return
        end
        
        local config = DB[cfg_info.id]
        clipboard.set(base64.encode(msgpack.pack(config)))
        print('Config exported: ' .. config.name)
    end):depend(depend_cond[1], depend_cond[2])

    -- Import button
    interface.group_aa:button('\v \rImport', function()
        if not (clipboard and base64 and msgpack) then
            print('Import not available')
            return
        end
        
        local encoded = clipboard.get()
        if not encoded or encoded == '' then 
            print('Clipboard empty') 
            return 
        end
        
        local ok, config = pcall(function()
            return msgpack.unpack(base64.decode(encoded))
        end)
        
        if not ok or type(config) ~= 'table' or not config.settings then
            local ok2, decoded = pcall(function()
                return msgpack.unpack(base64.decode(encoded))
            end)
            
            if ok2 and decoded then 
                config = {name = 'Imported', settings = decoded}
            else
                print('Invalid config')
                return
            end
        end
        
        local base_name = config.name or 'Imported'
        local name = base_name
        local counter = 1
        
        while true do
            local exists = false
            for _, existing in ipairs(DB) do
                if existing.name == name then 
                    exists = true 
                    break 
                end
            end
            
            if not exists then break end
            name = base_name .. ' (' .. counter .. ')'
            counter = counter + 1
        end
        
        config.name = name
        table.insert(DB, config)
        database.write(DB_KEY, DB)
        database.flush()
        
        upd_list(config_list)
        print('Config imported: ' .. name)
    end):depend(depend_cond[1], depend_cond[2])

    config_list:set_callback(function(item)
        update_selection(item, selected, cfg_name)
    end)

    local last_db = #DB
    client.set_event_callback('paint_ui', function()
        if not ui.is_menu_open() then return end
        
        local current = #DB
        if current ~= last_db then
            upd_list(config_list)
            last_db = current
            ui_cache = nil
        end
    end)
end

client.set_event_callback('setup_command', function(e)
    if ui.is_menu_open() and bit.band(e.buttons, 1) == 1 then
        e.buttons = bit.band(e.buttons, bit.bnot(1))
    end
end)

local visuals = {} do
	-- aimbot_logs
	local hitgroups = { 'generic', 'head', 'chest', 'stomach', 'left arm', 'right arm', 'left leg', 'right leg', 'neck', '?', 'gear' }
	local weapon_verbs = { knife = 'Knifed', hegrenade = 'Exploded', inferno = 'Burned' }
	local aimbot_logger = {} do
		local aim_data = {}
		local max_entries = 32

		local function trim()
			local c = 0
			for _ in pairs(aim_data) do c = c + 1 end
			if c > max_entries then aim_data = {} end
		end

		function aimbot_logger.fired(e)
			if not menu.visuals.eventlogger:get() then return end
			trim()
			aim_data[e.id] = {
				weapon = e.weapon, hitgroup = e.hitgroup, damage = e.damage,
				hc = e.hit_chance, bt = globals.tickcount() - (e.tick or globals.tickcount())
			}
		end
		function aimbot_logger.hit(e)
			local pre = aim_data[e.id]
			if not pre then return end

			local name = string.lower(entity.get_player_name(e.target) or 'unknown')
			local hit = hitgroups[e.hitgroup + 1] or '?'
			local aimed = hitgroups[pre.hitgroup + 1] or '?'
			local dmg, wanted = e.damage or 0, pre.damage or 0
			local suffix = wanted ~= dmg and string.format('(%d)', wanted) or ''
			local hc = math.floor(pre.hc + 0.5)
			local bt = pre.bt
			local ms = math.floor(bt * globals.tickinterval() * 1000 + 0.5)

			client.log(string.format('Hit %s`s in the %s for %d%s damage bt: %dt (%dms) hc: %d%%', name, hit, dmg, suffix, bt, ms, hc))
			aim_data[e.id] = nil
		end
		function aimbot_logger.miss(e)
			local pre = aim_data[e.id]
			if not pre then return end

			local name = string.lower(entity.get_player_name(e.target) or 'unknown')
			local aimed = hitgroups[pre.hitgroup + 1] or '?'
			local wanted = pre.damage or 0
			local hc = math.floor(pre.hc + 0.5)
			local bt = pre.bt
			local ms = math.floor(bt * globals.tickinterval() * 1000 + 0.5)

			client.log(string.format('Missed %s`s in the %s to the %s for %d%s damage bt: %dt (%dms) hc: %d%%', name, aimed, e.reason or 'unknown', wanted, (e.damage or 0) > 0 and string.format('(%d)', e.damage) or '', bt, ms, hc))
			aim_data[e.id] = nil
		end
		function aimbot_logger.player_hurt(e)
			if not menu.visuals.eventlogger:get() then return end
			if client.userid_to_entindex(e.attacker) ~= entity.get_local_player() then return end
			local verb = weapon_verbs[e.weapon]
			if not verb then return end

			local name = string.lower(entity.get_player_name(client.userid_to_entindex(e.userid)) or 'unknown')
			local group = hitgroups[e.hitgroup + 1] or '?'
			local dmg = e.dmg_health or 0

			if e.weapon == 'hegrenade' then
				client.log(string.format('Bombed %s in the %s for %d dmg', name, group, dmg))
			elseif e.weapon == 'inferno' then
				client.log(string.format('Burned %s for %d damage', name, dmg))
			end
		end
	end
	client.set_event_callback('aim_fire', aimbot_logger.fired)
	client.set_event_callback('aim_hit', aimbot_logger.hit)
	client.set_event_callback('aim_miss', aimbot_logger.miss)
	client.set_event_callback('player_hurt', aimbot_logger.player_hurt)

	-- damage indicator
	local damage_indicator = {} do
		function damage_indicator.render()
			local me = entity.get_local_player()
			if not (me and entity.is_alive(me)) then return end

			local override = hotkeys.min_damage()
			if not override and not menu.visuals.damage_always:get() then return end

			local dmg
			if override then
				dmg = interface.refs.min_dmg[2]:get()
			else
				dmg = interface.refs.damage:get()
			end

			if not dmg or dmg == 0 then return end

			local screen = vector(client.screen_size())
			local w, h = renderer.measure_text('', tostring(dmg))
			local x, y = screen.x * 0.5 - w * 0.5 + 10, screen.y / 2 - 20

			renderer.text(x, y, 255, 255, 255, 255, '-', 0, tostring(dmg))
		end

		menu.visuals.damage:set_event('paint', damage_indicator.render)
	end

	-- aspectratio
	local aspect_ratio = {} do
		local r_aspectratio = cvar.r_aspectratio
		local default = tonumber(r_aspectratio:get_string())
		local last_val = nil
		local function set(ratio)
			if ratio == last_val then return end
			last_val = ratio
			local sw, sh = client.screen_size()
			local val = ratio == 100 and 0 or (sw * (2 - ratio / 100)) / sh
			r_aspectratio:set_float(val)
		end
		menu.visuals.aspect_ratio_dist:set_callback(function(s) set(menu.visuals.aspect_ratio:get() and s:get() or 100) end)
		menu.visuals.aspect_ratio:set_callback(function(c) set(c:get() and menu.visuals.aspect_ratio_dist:get() or 100) end)
		defer(function() r_aspectratio:set_float(default) end)
	end


	-- watermarks
	local crosshair_anim = { x = 0, alpha = 0, scope_offset = 0, exploit_alpha = 0, state_offset = 0, last_state = '', grad_offset = 0, state_anim = 0 }

	local function lerp_anim(name, target, speed)
		if not crosshair_anim[name] then crosshair_anim[name] = target end
		local current = crosshair_anim[name]
		local diff = target - current
		crosshair_anim[name] = current + diff * speed
		return crosshair_anim[name]
	end

	local function render_crosshair()
		if not menu.visuals.crosshair:get() then return end
		local me = entity_get_local_player()
		if not me or not entity_is_alive(me) then return end
		local screen_w, screen_h = client.screen_size()
		local cx, cy = screen_w/2, screen_h/2
		local is_scoped = entity_get_prop(me, 'm_bIsScoped') == 1
		local state_map = { ['Air']='in aerobic', ['Air-C']='in aerocrouch', ['Duck']='in duck', ['Duck-M']='in duckmove', ['Standing']='standing', ['Running']='running', ['Slow-Walk']='slow-walk', ['Freestanding']='freestanding' }
		local raw_state = ctx.display_state or ctx.state or 'Standing'
		local state_text
		if ctx.warmup_active then state_text = 'troll'
		elseif ctx.vanish_active then state_text = 'vanish'
		elseif ctx.safe_head_active then state_text = 'safe head'
		else state_text = state_map[raw_state] or string.lower(raw_state) end
		local scope_target = is_scoped and 1 or 0
		crosshair_anim.scope = lerp_anim('scope', scope_target, 0.18)
		local scope_t = crosshair_anim.scope
		if crosshair_anim.last_state ~= state_text then
			local no_anim = state_text == 'safe head' or state_text == 'vanish' or state_text == 'troll' or crosshair_anim.last_state == 'safe head' or crosshair_anim.last_state == 'vanish' or crosshair_anim.last_state == 'troll'
			crosshair_anim.last_state = state_text
			if not no_anim then crosshair_anim.state_anim = 12 end
		end
		if crosshair_anim.state_anim > 0 then
			crosshair_anim.state_anim = math_max(0, crosshair_anim.state_anim - 0.8)
		end
		local swing = crosshair_anim.state_anim
		local is_dt = is_double_tap()
		local is_os = is_on_shot_aa()
		local show_exploit = is_dt or is_os
		if show_exploit then
			ctx.exploit_tick = (ctx.exploit_tick or 0) + 1
			local lim = 32
			if interface.refs.dt_limit then local ok,v=pcall(function() return interface.refs.dt_limit:get() end); if ok and type(v)=='number' then lim=v*2 end end
			if ctx.exploit_tick <= lim then
				if not crosshair_anim._charging then crosshair_anim.state_anim = 12 end
				crosshair_anim._charging = true
			else
				crosshair_anim._charging = false
			end
		else
			ctx.exploit_tick = 0
			crosshair_anim._charging = false
		end
		local charging_target = crosshair_anim._charging and 1 or 0
		crosshair_anim.charging_alpha = lerp_anim('charging_alpha', charging_target, 0.15)
		crosshair_anim.charging_offset = lerp_anim('charging_offset', crosshair_anim._charging and 0 or -8, 0.15)
		local exploit_color = is_os and {160, 255, 160} or {255,255,255}
		-- dmg
		local dmg_text = nil
		local dmg_alpha_norm = 1
		local override = hotkeys.min_damage()
		local should_show_dmg = override or menu.visuals.damage_always:get()
		if should_show_dmg then
			local dmg_val = override and interface.refs.min_dmg[2]:get() or interface.refs.damage:get()
			if dmg_val and dmg_val ~= 0 then dmg_text = tostring(dmg_val); dmg_alpha_norm = 0.7; end
		end
		local grenade_mul = 1
		if ctx.weapon_name == 'grenade' then grenade_mul = 0.55 end
		crosshair_anim.grad_offset = (crosshair_anim.grad_offset + 0.0035) % 1
		local r1,g1,b1,a1 = menu.visuals.crosshair_state_col1:get()
		local r2,g2,b2,a2 = menu.visuals.crosshair_state_col2:get()
		local base_a = 255 * grenade_mul
		local base_y_unscoped = cy + 30
		local base_y_scoped = cy + 14
		local start_y = base_y_unscoped + (base_y_scoped - base_y_unscoped) * scope_t
		local line_h = 11
		local lines = {}
		table.insert(lines, {text=state_text, is_state=true})
		local exploit_line_y = start_y + line_h
		local exploit_placeholder = false
		if show_exploit then exploit_placeholder = true; table.insert(lines, {text='__placeholder', alpha=0}) end
		if dmg_text then table.insert(lines, {text=dmg_text, alpha=dmg_alpha_norm}) end
		for i, line in ipairs(lines) do
			if line.text == '__placeholder' then goto continue end
			local y = start_y + (i-1)*line_h + (line.offset_y or 0)
			local text = line.text
			if line.is_state then
				local total_w = renderer.measure_text('b', text)
				local x_unscoped = cx - total_w/2 + swing
				local x_scoped = cx + 18 + swing
				local x_start = x_unscoped + (x_scoped - x_unscoped) * scope_t
				local x = x_start
				local line_a = (line.alpha or 1) * base_a
				for ch_idx=1, #text do
					local ch = text:sub(ch_idx,ch_idx)
					local ch_w = renderer.measure_text('b', ch)
					local spread = (ch_idx - 1) / math_max(1, #text - 1)
					local t = (spread * 0.85 + crosshair_anim.grad_offset) % 1
					local wave = (math_sin(t * 6.283185) + 1) * 0.5
					wave = wave * wave * (3 - 2 * wave)
					local kit = math.pow(math_max(0, math_sin(t * 6.283185)), 2.2) * 0.22
					local r = r1 * (1 - wave) + r2 * wave + kit * 45
					local g = g1 * (1 - wave) + g2 * wave + kit * 45
					local b = b1 * (1 - wave) + b2 * wave + kit * 45
					r = math_min(255, math_max(0, r))
					g = math_min(255, math_max(0, g))
					b = math_min(255, math_max(0, b))
					renderer.text(x, y, r, g, b, line_a, 'b', 0, ch)
					x = x + ch_w
				end
			else
				local r,g,b = 255,255,255
				if line.color then r,g,b = line.color[1], line.color[2], line.color[3] end
				local a = (line.alpha or 1) * base_a
				local w = renderer.measure_text('b', text)
				local x_unscoped = cx - w/2
				local x_scoped = cx + 18
				local x = x_unscoped + (x_scoped - x_unscoped) * scope_t
				renderer.text(x, y, r,g,b,a, 'b', 0, text)
			end
		::continue::
		end
		if show_exploit then
			local exploit_text = 'exploit'
			local charging_text = ' charging'
			local exploit_w = renderer.measure_text('b', exploit_text)
			local charging_w = renderer.measure_text('b', charging_text)
			local ca = crosshair_anim.charging_alpha or 0
			local total_w = exploit_w + charging_w * ca
			local exploit_x_unscoped = cx - total_w/2
			local exploit_x_scoped = cx + 18
			local exploit_x = exploit_x_unscoped + (exploit_x_scoped - exploit_x_unscoped) * scope_t
			local exploit_y = exploit_line_y
			local er,eg,eb = exploit_color[1], exploit_color[2], exploit_color[3]
			renderer.text(exploit_x, exploit_y, er,eg,eb, base_a, 'b', 0, exploit_text)
			if ca > 0.01 then
				local charg_x_unscoped = cx - total_w/2 + exploit_w
				local charg_x_scoped = cx + 18 + exploit_w
				local charg_x = charg_x_unscoped + (charg_x_scoped - charg_x_unscoped) * scope_t + swing
				local charg_y = exploit_y + (crosshair_anim.charging_offset or 0)
				local line_a = ca * base_a
				local x = charg_x
				for ch_idx=1, #charging_text do
					local ch = charging_text:sub(ch_idx,ch_idx)
					local ch_w = renderer.measure_text('b', ch)
					local spread = (ch_idx - 1) / math_max(1, #charging_text - 1)
					local t = (spread * 0.85 + crosshair_anim.grad_offset) % 1
					local wave = (math_sin(t * 6.283185) + 1) * 0.5
					wave = wave * wave * (3 - 2 * wave)
					local kit = math.pow(math_max(0, math_sin(t * 6.283185)), 2.2) * 0.22
					local r = r1 * (1 - wave) + r2 * wave + kit * 45
					local g = g1 * (1 - wave) + g2 * wave + kit * 45
					local b = b1 * (1 - wave) + b2 * wave + kit * 45
					r = math_min(255, math_max(0, r))
					g = math_min(255, math_max(0, g))
					b = math_min(255, math_max(0, b))
					renderer.text(x, charg_y, r, g, b, line_a, 'b', 0, ch)
					x = x + ch_w
				end
			end
		end
		if menu.misc.manual_shot and menu.misc.manual_shot:get() then
			local active = select(1, menu.misc.manual_shot:get())
			if active then renderer.indicator(255,255,255,255, 'manual') end
		end
	end

	local function render_debug()
		if not menu.visuals.debug:get() then return end
		local me = entity_get_local_player()
		if not me or not entity_is_alive(me) then return end
		local screen_w, screen_h = client.screen_size()
		local dx, dy = screen_w - 600, 10
		local target = client_current_threat()
		if target and entity_is_alive(target) then
			local target_name = entity_get_player_name(target) or 'unknown'
			local target_cheat = CheatDetector.get_cheat(target)
			local cheat_display = 'UNKNOWN'
			if target_cheat == 'gs' then cheat_display = 'GAMESENSE'
			elseif target_cheat == 'nl' then cheat_display = 'NEVERLOSE' end
			if cheat_display == 'UNKNOWN' and ctx.last_random_preset then
				local rp = ctx.last_random_preset
				local rp_text = 'UNKNOWN'
				if rp:find('game') then rp_text = 'GAMESENSE (RANDOM)' elseif rp:find('NEVER') then rp_text = 'NEVERLOSE (RANDOM)' else rp_text = rp end
				cheat_display = cheat_display .. ' -> ' .. rp_text
			end
			renderer.text(dx, dy, 255, 255, 255, 255, '-', 0, 'TARGET: ' .. string.upper(target_name) .. ' - ' .. cheat_display)
			dy = dy + 15
		else
			if ctx.last_random_preset then
				renderer.text(dx, dy, 255, 255, 255, 255, '-', 0, 'RANDOM PRESET: ' .. string.upper(tostring(ctx.last_random_preset)))
				dy = dy + 15
			end
		end
		if menu.antiaim.test and menu.antiaim.test:get() then
			local tp = menu.antiaim.test_preset and menu.antiaim.test_preset:get() or 'default'
			local tp_s = 'UNKNOWN'
			if tp:find('game') then tp_s = 'GAMESENSE' elseif tp:find('NEVER') then tp_s = 'NEVERLOSE' elseif tp:find('default') then tp_s = 'DEFAULT' else tp_s = string.upper(tostring(tp)) end
			renderer.text(dx, dy, 255, 80, 80, 255, '-', 0, 'TEST: ' .. tp_s)
			dy = dy + 15
		end
		local state_text = string.upper(ctx.display_state or 'standing')
		renderer.text(dx, dy, 255, 255, 255, 255, '-', 0, 'STATE: ' .. state_text)
		dy = dy + 15
		local cur_state = ctx.movement_state or ctx.state or 'Standing'
		local cur_cheat = get_target_cheat()
		local cur_settings = get_settings(cur_state, cur_cheat)
		if cur_settings and cur_settings.body_yaw and cur_settings.body_yaw.jitter then
			local ok, v = pcall(function() return cur_settings.body_yaw.jitter:get() end)
			if ok and v ~= nil then
				if type(v) == 'string' then v = tonumber(v) or 0 end
				if v < -30 then v = -60 elseif v > 30 then v = 60 else v = 0 end
				local bdy_text
				if v == -60 then bdy_text = string.format('BDY: JITTER %d (-60/0)', v)
				elseif v == 60 then bdy_text = string.format('BDY: JITTER %d (0/60)', v)
				else bdy_text = string.format('BDY: JITTER %d (-60/60)', v) end
				renderer.text(dx, dy, 255,255,255,255,'-',0, bdy_text)
				dy = dy + 15
			end
		end
		if cur_settings and cur_settings.delay then
			local left_on = cur_settings.delay.left_enabled and cur_settings.delay.left_enabled:get()
			local right_on = cur_settings.delay.right_enabled and cur_settings.delay.right_enabled:get()
			if not left_on and not right_on then
				renderer.text(dx, dy, 255,255,255,255,'-',0, 'DELAY: OFF')
				dy = dy + 15
			else
				local function describe_side(side)
					local on = side == 'left' and left_on or right_on
					if not on then return string.upper(side) .. ':OFF' end
					local mode_ref = side == 'left' and cur_settings.delay.left_mode or cur_settings.delay.right_mode
					local mode = mode_ref and mode_ref:get() or 'static'
					mode = string.lower(mode)
					local base = string.upper(side) .. ':' .. string.upper(mode)
					local vals = cur_settings.delay._vals and cur_settings.delay._vals[side..'_'..mode] or {4,4,4}
					local s1 = cur_settings.delay[side..'_1']
					local s2 = cur_settings.delay[side..'_2']
					local s3 = cur_settings.delay[side..'_3']
					local a = vals[1] or 4
					local b = vals[2] or 4
					local c = vals[3] or 4
					if s1 then a = s1:get() end
					if s2 then b = s2:get() end
					if s3 then c = s3:get() end
					return base .. string.format('[%d;%d;%d]', a, b, c)
				end
				local delay_text = 'DELAY: ' .. describe_side('left') .. ' | ' .. describe_side('right')
				renderer.text(dx, dy, 255,255,255,255,'-',0, delay_text)
				dy = dy + 15
			end
		end
		if ctx.resolver_yaw then
			renderer.text(dx, dy, 255,255,255,255,'-',0, string.format('RESOLVER: %d', ctx.resolver_yaw))
			dy = dy + 15
		end
	end

	client.set_event_callback('paint', render_crosshair)
	client.set_event_callback('paint', render_debug)

	-- fps optimization
	local fps_optimize do
		ref = {
			list = menu.visuals.fpsoptimization
		}

		local values = {
			['3d sky'] = {
				{ cvar = cvar.r_3dsky, on = 0, off = 1 }
			},
			['map'] = {
				{ cvar = cvar.r_drawropes, on = 0, off = 1 },
				{ cvar = cvar.cl_foot_contact_shadows, on = 0, off = 1 },
				{ cvar = cvar.r_drawsprites, on = 0, off = 1 },
				{ cvar = cvar.r_drawdecals, on = 0, off = 1 },
				{ cvar = cvar.mat_disable_bloom, on = 1, off = 0 },
				{ cvar = cvar.r_dynamiclighting, on = 0, off = 1 }
			},
			['weapon'] = {
				{ cvar = cvar.r_drawtracers_firstperson, on = 0, off = 1 },
				{ cvar = cvar.muzzleflash_light, on = 0, off = 1 }
			},
			['etc'] = {
				{ cvar = cvar.cl_playerspraydisable, on = 1, off = 0 },
				{ cvar = cvar.func_break_max_pieces, on = 0, off = 15 },
				{ cvar = cvar.cl_ragdoll_collide, on = 0, off = 1 },
				{ cvar = cvar.violence_hblood, on = 0, off = 1 },
				{ cvar = cvar.dsp_slow_cpu, on = 1, off = 0 }
			},
		}
		
		local active_groups = {}
		local is_enabled = false

		local function exec_group(name, enable)
			local group = values[name]
			if not group then return end

			for _, item in ipairs(group) do
				if item.cvar then
					local val = enable and item.on or item.off
					item.cvar:set_raw_int(val)
				end
			end

			active_groups[name] = enable
		end

		local function restore_all()
			for name, _ in pairs(values) do
				exec_group(name, false)
			end
			active_groups = {}
		end

		local function check_enabled()
			local selected = ref.list:get()
			return #selected > 0
		end

		local function update()
			if not is_enabled then
				restore_all()
				return
			end

			local selected = ref.list:get()
			local map = {}
			for _, v in ipairs(selected) do map[v] = true end

			for name, active in pairs(active_groups) do
				if active and not map[name] then
					exec_group(name, false)
				end
			end

			for name, _ in pairs(values) do
				if map[name] and not active_groups[name] then
					exec_group(name, true)
				end
			end
		end

		local function on_paint() update() end
		local function on_shutdown() restore_all() end

		local function enable_optimization()
			if not is_enabled then
				is_enabled = true
				client.set_event_callback('paint', on_paint)
				client.set_event_callback('shutdown', on_shutdown)
				update()
			end
		end

		local function disable_optimization()
			if is_enabled then
				is_enabled = false
				client.unset_event_callback('paint', on_paint)
				client.unset_event_callback('shutdown', on_shutdown)
				restore_all()
			end
		end

		ref.list:set_callback(function()
			if check_enabled() then
				enable_optimization()
			else
				disable_optimization()
			end
		end)

		if check_enabled() then
			is_enabled = true
			client.set_event_callback('paint', on_paint)
			client.set_event_callback('shutdown', on_shutdown)
			update()
		end
	end
end

local drop_nades = {} do 
	-- dropnades
	local drop_nades = {} do
		local queue, throwing, old_state = {}, false, nil
		local function is_allowed_class(cls)
			if cls == 'weapon_hegrenade' then return menu.misc.dp_nades:get('HE') end
			if cls == 'weapon_smokegrenade' then return menu.misc.dp_nades:get('Smoke') end
			if cls == 'weapon_incgrenade' or cls == 'weapon_molotov' then return menu.misc.dp_nades:get('Molotov') end
			return false
		end
		local function is_weapon_allowed(w)
			local info = csgo_weapons[entity.get_prop(w, 'm_iItemDefinitionIndex')]
			if not info or info.weapon_type_int ~= 9 then return false end
			return is_allowed_class(info.item_class)
		end
		local function clear_queue() for i = #queue, 1, -1 do queue[i] = nil end end
		local function update_queue(ent)
			clear_queue()
			for i = 0, 63 do
				local w = entity.get_prop(ent, 'm_hMyWeapons', i)
				if w and is_weapon_allowed(w) then table.insert(queue, w) end
			end
		end
		local function on_setup(cmd)
			if not menu.misc.drop_nades:get() then return end
			local me = entity.get_local_player()
			if not me then return end
			local tstate = menu.misc.drop_nades.hotkey:get()
			if old_state ~= tstate then
				old_state = tstate
				if tstate and not throwing then
					clear_queue()
					update_queue(me)
					throwing = next(queue) ~= nil
				end
			end
			local latency = client.latency() + globals.tickinterval()
			for i = 1, #queue do
				local nade = queue[i]
				if not nade then goto continue end
				local info = csgo_weapons[entity.get_prop(nade, 'm_iItemDefinitionIndex')]
				if not info then goto continue end
				local last = i == #queue
				client.delay_call(latency * i, function()
					client.exec(string.format('use %s; drop', info.item_class))
					if last then client.delay_call(0.1, function() throwing = false end) end
				end)
				::continue::
			end
			clear_queue()
			if throwing then
				local pitch, yaw = client.camera_angles()
				cmd.yaw = yaw
				cmd.pitch = pitch + (pitch > 0 and -0.0001 or 0.0001)
				cmd.no_choke = true
				cmd.allow_send_packet = true
			end
		end
		menu.misc.drop_nades:set_callback(function(self)
			client.set_event_callback('setup_command', on_setup, self:get())
			if not self:get() then clear_queue(); throwing = false; old_state = nil end
		end, true)
	end

	-- console_filter
	local console_filter = {} do
		local enable = menu.misc.console_filter
		function console_filter.init()
			if enable:get() then
				cvar.developer:set_int(0)
				cvar.con_filter_enable:set_int(1)
				cvar.con_filter_text:set_string("IrWL5106TZZKNFPz4P4Gl3pSN?J370f5hi373ZjPg%VOVh6lN")
				client.exec("con_filter_enable 1")
			else
				cvar.con_filter_enable:set_int(0)
				cvar.con_filter_text:set_string("")
				client.exec("con_filter_enable 0")
			end
		end
		enable:set_callback(console_filter.init)
		client.set_event_callback('shutdown', function()
			cvar.con_filter_enable:set_int(0)
			cvar.con_filter_text:set_string("")
			client.exec("con_filter_enable 0")
		end)
	end

	-- slowdown indicator
	local slowdown_indicator = {} do
		function slowdown_indicator.render()
			if not menu.visuals.slowdown_indicator:get() then return end
			
			local local_player = entity.get_local_player()
			if local_player and entity.is_alive(local_player) then
				local velocity_modifier = entity.get_prop(local_player, "m_flVelocityModifier")
				if velocity_modifier and velocity_modifier < 1 then
					local screen_w, screen_h = client.screen_size()
					local bar_x = screen_w / 2
					local bar_y = screen_h - 860
					local fade_alpha = 1.0
					local final_a = math.floor(255 * fade_alpha)
					if velocity_modifier > 0.9 then
						fade_alpha = (1.0 - velocity_modifier) / 0.1
						fade_alpha = math.max(0, math.min(1, fade_alpha))
					end

					renderer.text(bar_x, bar_y, 255, 255, 255, final_a, "c", 0, string.format("velocity %.0f%%", (1 - velocity_modifier) * 100))
				end
			end
		end
		
		client.set_event_callback('paint', slowdown_indicator.render)
	end

	-- viewmodel
	local viewmodel = {} do
		local viewmodel_fov = cvar.viewmodel_fov
		local viewmodel_offset_x = cvar.viewmodel_offset_x
		local viewmodel_offset_y = cvar.viewmodel_offset_y
		local viewmodel_offset_z = cvar.viewmodel_offset_z
		local scope_value = 0
		local scope_cache = {}

		local function restore_scope()
			for i = 1, #scope_cache do
				local info = csgo_weapons[scope_cache[i]]
				if info and info.raw then info.raw.hide_view_model_zoomed = true end
			end
			scope_cache = {}
		end

		local function update_scope(info)
			if not info.raw or not info.raw.hide_view_model_zoomed then return end
			info.raw.hide_view_model_zoomed = false
			table.insert(scope_cache, info.idx)
		end

		local function get_weapon_info()
			local me = entity.get_local_player()
			if not me then return nil end
			local weapon = entity.get_player_weapon(me)
			if not weapon then return nil end
			return csgo_weapons(weapon)
		end

		local function update_viewmodel()
			if not menu.visuals.viewmodel:get() then
				viewmodel_fov:set_raw_float(68.0)
				viewmodel_offset_x:set_raw_float(0.0)
				viewmodel_offset_y:set_raw_float(0.0)
				viewmodel_offset_z:set_raw_float(0.0)
				restore_scope()
				return
			end

			local me = entity.get_local_player()
			if not me or not entity.is_alive(me) then
				restore_scope()
				return
			end
			
			local x = menu.visuals.offset_x:get() * 0.1
			local y = menu.visuals.offset_y:get() * 0.1
			local z = menu.visuals.offset_z:get() * 0.1
			
			local scope_down = menu.visuals.viewmodel_options:get('Scope down sight')
			local viewmodel_scope = menu.visuals.viewmodel_options:get('Viewmodel in scope')
			local knife_opposite = menu.visuals.viewmodel_options:get('Knife opposite hand')
			
			if scope_down then
				local is_scoped = entity.get_prop(me, 'm_bIsScoped') == 1 and 1.0 or 0.0
				scope_value = scope_value + (is_scoped - scope_value) * 0.04
				x = x + (-4.75 - x) * scope_value
				y = y + (-5 - y) * scope_value
				z = z + (-2 - z) * scope_value
			else
				scope_value = 0
			end
			
			local info = get_weapon_info()
			if (scope_down or viewmodel_scope) and info then
				update_scope(info)
			else
				restore_scope()
			end
			if knife_opposite then
				local weapon = entity_get_player_weapon(me)
				local winfo = weapon and csgo_weapons[entity_get_prop(weapon, 'm_iItemDefinitionIndex')]
				local is_knife = winfo and winfo.weapon_type_int == 0
				if is_knife then
					if cvar.cl_righthand then cvar.cl_righthand:set_int(0) end
				else
					if cvar.cl_righthand then cvar.cl_righthand:set_int(1) end
				end
			else
				if cvar.cl_righthand then cvar.cl_righthand:set_int(1) end
			end
			
			viewmodel_fov:set_raw_float(68.0 + menu.visuals.fov:get() * 0.25)
			viewmodel_offset_x:set_raw_float(x)
			viewmodel_offset_y:set_raw_float(y)
			viewmodel_offset_z:set_raw_float(z)
		end

		client.set_event_callback('pre_render', update_viewmodel)
		client.set_event_callback('shutdown', function()
			viewmodel_fov:set_float(68.0)
			viewmodel_offset_x:set_float(0.0)
			viewmodel_offset_y:set_float(0.0)
			viewmodel_offset_z:set_float(0.0)
			restore_scope()
		end)
		menu.visuals.viewmodel:set_callback(update_viewmodel)
		menu.visuals.fov:set_callback(update_viewmodel)
		menu.visuals.offset_x:set_callback(update_viewmodel)
		menu.visuals.offset_y:set_callback(update_viewmodel)
		menu.visuals.offset_z:set_callback(update_viewmodel)
		menu.visuals.viewmodel_options:set_callback(update_viewmodel)
	end

	-- anim_breaker
	local local_animation = {} do
		local me
		local leg_movement_ref = pui.reference('AA', 'Other', 'Leg movement')
		local ANIMATION_LAYER_MOVEMENT_MOVE = 6
		local ANIMATION_LAYER_LEAN = 12
		local anim_data = {
			layers = {},
			server_anim_states = {},
			last_velocity = 0,
			last_duck_amount = 0,
			last_weapon = nil
		}

		for i = 0, 12 do
			anim_data.layers[i] = {
				cycle = 0,
				weight = 0
			}
		end

		local function lerp(a, b, t)
			return a + (b - a) * t
		end

		local function update_animfix_data(cmd)
			if not has_multiselect_option(menu.misc.m_elements, 'Smooth animation') then
				return
			end

			local me = entity_get_local_player()

			if me == nil then
				return
			end

			local entity_info = c_entity(me)

			if entity_info == nil then
				return
			end

			local anim_state = entity_info:get_anim_state()

			if anim_state == nil then
				return
			end

			local sim_time = globals_tickcount()
			local vel_x, vel_y = entity_get_prop(me, 'm_vecVelocity')
			local velocity = math_sqrt(vel_x * vel_x + vel_y * vel_y)
			local duck_amount = entity_get_prop(me, 'm_flDuckAmount')
			local ducking = entity_get_prop(me, 'm_bDucking') == 1
			local on_ground = bit_band(entity_get_prop(me, 'm_fFlags'), 1) == 1
			local current_weapon = entity_get_player_weapon(me)

			if velocity < 0.1 then
				velocity = 0
			end

			local server_state = {
				layers = {},
				time = sim_time,
				ducking = ducking,
				on_ground = on_ground,
				velocity = velocity,
				duck_amount = duck_amount,
				weapon = current_weapon
			}

			for layer_idx, _ in pairs(anim_data.layers) do
				local layer = entity_info:get_anim_overlay(layer_idx)

				if layer ~= nil then
					server_state.layers[layer_idx] = {
						cycle = layer.cycle,
						weight = layer.weight
					}
				end
			end

			table.insert(anim_data.server_anim_states, server_state)

			if #anim_data.server_anim_states > 60 then
				table.remove(anim_data.server_anim_states, 1)
			end
		end

		local function update_animfix_render()
			if not has_multiselect_option(menu.misc.m_elements, 'Smooth animation') then
				return
			end

			local me = entity_get_local_player()

			if me == nil then
				return
			end

			local entity_info = c_entity(me)

			if entity_info == nil then
				return
			end

			local anim_state = entity_info:get_anim_state()

			if anim_state == nil then
				return
			end

			local current_time = globals_curtime()
			local server_states = anim_data.server_anim_states

			if #server_states < 2 then
				return
			end

			local state1, state2

			for i = #server_states - 1, 1, -1 do
				if server_states[i].time <= current_time and server_states[i + 1].time >= current_time then
					state1 = server_states[i]
					state2 = server_states[i + 1]
					break
				end
			end

			if not state1 or not state2 then
				state1 = server_states[#server_states - 1]
				state2 = server_states[#server_states]
			end

			local t = (current_time - state1.time) / (state2.time - state1.time)
			t = math_max(0, math_min(t, 1))

			for layer_idx, _ in pairs(anim_data.layers) do
				local layer = entity_info:get_anim_overlay(layer_idx)

				if layer and state1.layers[layer_idx] and state2.layers[layer_idx] then
					local cycle1 = state1.layers[layer_idx].cycle
					local cycle2 = state2.layers[layer_idx].cycle
					local weight1 = state1.layers[layer_idx].weight
					local weight2 = state2.layers[layer_idx].weight

					if (layer_idx == 1 or layer_idx == 2) and state1.weapon ~= state2.weapon then
						layer.cycle = cycle2
						layer.weight = weight2
					else
						layer.cycle = lerp(cycle1, cycle2, t)
						layer.weight = lerp(weight1, weight2, t)
					end
				end
			end

			local velocity = lerp(state1.velocity, state2.velocity, t)
			local duck_amount = lerp(state1.duck_amount, state2.duck_amount, t)

			local current_weapon = state1.weapon

			anim_data.last_velocity = velocity
			anim_data.last_duck_amount = duck_amount
			anim_data.last_weapon = current_weapon
		end

		client_set_event_callback("setup_command", update_animfix_data)

		client.set_event_callback("pre_render", function()
			if not menu.misc.animations:get() then
				leg_movement_ref:override(nil)
				return
			end

			me = entity_get_local_player()
			if not me or not entity_is_alive(me) then
				leg_movement_ref:override(nil)
				return
			end

			local entity_info = c_entity(me)
			if entity_info == nil then
				leg_movement_ref:override(nil)
				return
			end

			local animstate = entity_info:get_anim_state()
			if animstate == nil then
				leg_movement_ref:override(nil)
				return
			end

			local layer_move = entity_info:get_anim_overlay(ANIMATION_LAYER_MOVEMENT_MOVE)
			local layer_lean = entity_info:get_anim_overlay(ANIMATION_LAYER_LEAN)
			update_animfix_render()

			local flags = entity_get_prop(me, "m_fFlags")
			local duck = entity_get_prop(me, "m_flDuckAmount") or 0
			local vx, vy = entity_get_prop(me, "m_vecVelocity")
			local speed = math_sqrt((vx or 0)^2 + (vy or 0)^2)
			local air = bit_band(flags, 1) == 0
			local crouching = duck > 0.1

			if menu.misc.m_elements:get("Move lean") and not air and not crouching then
				local lean_value = menu.misc.move_lean_amount:get() * 0.01
				if lean_value > 0 then
					if layer_lean then layer_lean.weight = lean_value end
					entity_set_prop(me, "m_flPoseParameter", (client_random_int(0, 100) / 100 - 0.5) * lean_value, 4)
				end
			end

			local preset = air and menu.misc.air_preset:get() or (not crouching and menu.misc.ground_preset:get() or "Off")
			leg_movement_ref:override('off')

			if preset == "Off" then
			leg_movement_ref:override('never slide')	
			elseif preset == "Static" then
				local slot = air and 6 or (speed > 5 and 0 or 6)
				entity_set_prop(me, "m_flPoseParameter", 1, slot)
				leg_movement_ref:override('always slide')
			elseif preset == "Jitter" then
				local tickcount = globals_tickcount()
				local offset_1 = menu.misc.legs_offset_1:get() or 100
				local offset_2 = menu.misc.legs_offset_2:get() or 100
				local speed_j = menu.misc.legs_jitter_time:get() or 2
				local mul = 1.0 / (tickcount % (speed_j * 4) >= (speed_j * 2) and 200 or 400)
				local offset = tickcount % (speed_j * 2) >= (speed_j) and offset_1 or offset_2
				entity_set_prop(me, 'm_flPoseParameter', offset * mul, 0)
				leg_movement_ref:override('always slide')
			elseif preset == "Moonwalk" then
				if not air and speed > 5 and layer_move then
					layer_move.weight = 0.5
					layer_move.cycle = (globals.curtime() * 0.6) % 1
				end
				leg_movement_ref:override('never slide')
			else
				leg_movement_ref:override(nil)
			end

			if has_multiselect_option(menu.misc.m_elements, 'HappyMeal') then
				local ov = entity_info:get_anim_overlay(3)
				if ov then ov.weight = 0; ov.cycle = 0; ov.sequence = 979; end
			end
			if has_multiselect_option(menu.misc.m_elements, 'Smooth yaw') then
				ctx.smooth_yaw_interp = ctx.smooth_yaw_interp or 0
				local cur = entity_get_prop(me, 'm_flPoseParameter', 11) or 0
				ctx.smooth_yaw_interp = ctx.smooth_yaw_interp + (cur - ctx.smooth_yaw_interp) * 0.15
				entity_set_prop(me, 'm_flPoseParameter', ctx.smooth_yaw_interp, 11)
			end
		end)

		client.set_event_callback("shutdown", function()
			leg_movement_ref:override(nil)
		end)
	end

	-- defensive peek fix
	local defensive_peek = {} do 
		local function player_will_peek()
			local enemies = entity.get_players(true)
			if not enemies or #enemies == 0 then return false end
			local lp = entity.get_local_player()
			if not lp or not entity.is_alive(lp) then return false end
			local eye = vector(client.eye_position())
			local vel = vector(entity.get_prop(lp, "m_vecVelocity"))
			local ti = globals.tickinterval()
			local tickTime = ti * 16
			local flags = entity.get_prop(lp, "m_fFlags")
			if bit.band(flags,1)==0 then tickTime = ti * 8 end
			local predEye = eye + vel * tickTime
			for _, enemy in ipairs(enemies) do
				if not entity.is_alive(enemy) then goto cont end
				local evel = vector(entity.get_prop(enemy, "m_vecVelocity"))
				local eorigin = vector(entity.get_prop(enemy, "m_vecOrigin"))
				local calc = eorigin + evel * tickTime
				if (calc - predEye):lengthsqr() > 24088*24088 then goto cont end
				if client.trace_line(lp, predEye.x,predEye.y,predEye.z, calc.x,calc.y,calc.z+72) <= 0.97 then goto cont end
				for _, hb in ipairs({0,4,3,2}) do
					local hp = vector(entity.hitbox_position(enemy, hb))
					local predHP = hp + evel * tickTime
					local _, dmg = client.trace_bullet(lp, predEye.x,predEye.y,predEye.z, predHP.x,predHP.y,predHP.z)
					if dmg > 0 then return true end
				end
				::cont::
			end
			return false
		end
		local function defensive_in_peek_cmd(cmd)
			if not menu.misc.defensive_in_peek:get() then return end
			if player_will_peek() then
				cmd.force_defensive = true
				cmd.allow_send_packet = false
			else
				cmd.force_defensive = false
			end
		end
		client.set_event_callback("setup_command", defensive_in_peek_cmd)
	end

	-- manual shot(with issue)
	local manual_shot = {} do
		client.set_event_callback("setup_command", function(cmd)
			if not menu.misc.manual_shot then return end
			local active = select(1, menu.misc.manual_shot:get())
			if not active then return end
			local os = is_on_shot_aa()
			if os then return end
			local me = entity_get_local_player()
			if not me or not entity_is_alive(me) then return end
			local enemies = entity_get_players(true)
			if not enemies or #enemies == 0 then return end
			local eye = vector(client.eye_position())
			local best, best_dist = nil, math_huge
			for _, e in ipairs(enemies) do
				if not entity_is_alive(e) then goto cont end
				if entity_is_dormant and entity_is_dormant(e) then goto cont end
				local pos = vector(entity.hitbox_position(e, 0) or entity_get_origin(e))
				local dist = (pos - eye):lengthsqr()
				if dist < best_dist then best_dist = dist; best = e; end
				::cont::
			end
			if not best then return end
			local target_pos = vector(entity.hitbox_position(best, 0) or entity_get_origin(best))
			local delta = target_pos - eye
			local yaw = math_deg(math_atan2(delta.y, delta.x))
			local pitch = -math_deg(math_atan2(delta.z, math_sqrt(delta.x*delta.x + delta.y*delta.y)))
			while pitch > 89 do pitch = pitch - 178 end; while pitch < -89 do pitch = pitch + 178 end
			while yaw > 180 do yaw = yaw - 360 end; while yaw < -180 do yaw = yaw + 360 end
			cmd.pitch = pitch
			cmd.yaw = yaw
			cmd.in_attack = 1
			cmd.no_choke = true
			cmd.allow_send_packet = true
		end)
	end

	-- resolver
	local resolver = {} do
		client.set_event_callback("setup_command", function(cmd)
			if not menu.misc.resolver or not menu.misc.resolver:get() then return end
			if cmd.chokedcommands ~= 0 then return end
			ctx.resolver_yaw = client_random_int(-60, 60)
			local threat = client_current_threat()
			if threat and entity_is_alive(threat) then
			end
		end)
	end

	-- buybot
	local buybot = {} do
		local buy_command_exec = ''
		local buy_time = nil
		
		local primary_weapons = {
			{ name = 'AWP', command = 'buy awp'},
			{ name = 'AUTO', command = 'buy scar20; buy g3sg1'},
			{ name = 'SSG08', command = 'buy ssg08'}
		}

		local secondary_weapons = {
			{ name = 'Berettas', command = 'buy elite'},
			{ name = 'P250', command = 'buy p250'},
			{ name = 'Five-seven/Tec-9', command = 'buy tec9; buy fiveseven'},
			{ name = 'R8/Deagle', command = 'buy deagle; buy revolver'}
		}

		local gears = {
			{ name = 'Molotov', command = 'buy molotov; buy incgrenade'},
			{ name = 'HE', command = 'buy hegrenade'},
			{ name = 'Smoke', command = 'buy smokegrenade'},
			{ name = 'Taser', command = 'buy taser'},
			{ name = 'Kevlar', command = 'buy vest'},
			{ name = 'Helmet', command = 'buy vesthelm'},
			{ name = 'Defuse kit', command = 'buy defuser'}
		}

		local function command_check(table, name)
			for i = 1, #table do
				if table[i].name == name then
					return table[i].command
				end
			end
			return nil
		end

		local function buy_command()
			local setup = {}
		
			local primary_name = menu.misc.buybot_main_weapon:get()
			if primary_name ~= 'Off' then
				local cmd = command_check(primary_weapons, primary_name)
				if cmd then
					table.insert(setup, cmd)
				end
			end
		
			local secondary_name = menu.misc.buybot_secondary_weapon:get()
			if secondary_name ~= 'Off' then
				local cmd = command_check(secondary_weapons, secondary_name)
				if cmd then
					table.insert(setup, cmd)
				end
			end
		
			local gear_selected = menu.misc.buybot_gear:get()
			local gear_items = {'Molotov', 'HE', 'Smoke', 'Taser', 'Kevlar', 'Helmet', 'Defuse kit'}
			for i = 1, #gear_items do
				if gear_selected[i] then
					local cmd = command_check(gears, gear_items[i])
					if cmd then
						table.insert(setup, cmd)
					end
				end
			end
		
			return table.concat(setup, ';')
		end
		
		local function on_round_start()
			local delay = 0.001
			buy_command_exec = buy_command()
			if buy_command_exec then
				buy_time = globals.realtime() + delay
				return
			end
		end
		
		local function on_paint()
			if buy_time == nil then return end

			local game_rules = entity.get_game_rules()
			if not game_rules then buy_time = nil return end
			
			local total_rounds = entity.get_prop(game_rules, 'm_totalRoundsPlayed')
			local pistol_round = cvar.game_mode:get_int() == 2 and (total_rounds == 0 or total_rounds == math.floor(cvar.mp_maxrounds:get_int() * 0.5)) or (total_rounds == 0 or total_rounds == math.floor(cvar.mp_maxrounds:get_int() * 0.5))
			if pistol_round then buy_time = nil return end

			if globals.realtime() >= buy_time then
				client.exec(buy_command_exec)
				buy_time = nil
				return
			end
		end

		menu.misc.buybot:set_event('round_prestart', on_round_start)
		menu.misc.buybot:set_event('paint', on_paint)
	end

	-- cvar manip
	local cvar_manipulation = {} do
		 local function update_cvars()
            if menu.misc.cvar_manipulation:get() then
                cvar.cl_interp:set_float(0.019630)
                cvar.cl_extrapolate_amount:set_float(0.34)
                cvar.cl_interp_ratio:set_int(1)
            else
				cvar.cl_interp:set_float(0.015625)
				cvar.cl_extrapolate_amount:set_float(0.25)
				cvar.cl_interp_ratio:set_int(2)
			end
		end

		update_cvars()

		menu.misc.cvar_manipulation:set_callback(update_cvars)

		client.set_event_callback('shutdown', function()
			cvar.cl_interp:set_float(0.015625)
			cvar.cl_extrapolate_amount:set_float(0.25)
			cvar.cl_interpolate:set_int(1)
			cvar.cl_interp_ratio:set_int(2)
		end)
end

-- ffis
local PAGE_EXECUTE_READWRITE = 0x40
local MEM_COMMIT_RESERVE = 0x3000

local function safe_write(addr, src, size)
	if not ffi_vp then return false end
	local old = ffi.new('unsigned long[1]')
	local ptr = ffi.cast('void*', addr)
	if ffi_vp(ffi_vp_addr, 0, ptr, size, PAGE_EXECUTE_READWRITE, old) == 0 then return false end
	ffi.copy(ptr, src, size)
	ffi_vp(ffi_vp_addr, 0, ptr, size, old[0], old)
	return true
end

local function backup_original(addr, size)
	local ptr = ffi.cast('uint8_t*', addr)
	local backup = ffi.new('uint8_t[?]', size)
	ffi.copy(backup, ptr, size)
	return backup
end

local function apply_patch(addr, bytes, size)
	if not ffi_vp then return false end
	local buf = ffi.new('uint8_t[?]', size)
	for i = 1, size do buf[i-1] = bytes[i] end
	return safe_write(addr, buf, size)
end

local function restore_patch(addr, backup, size)
	if not ffi_vp or not backup then return false end
	return safe_write(addr, backup, size)
end

local NOP6 = {0x90, 0x90, 0x90, 0x90, 0x90, 0x90}

local static_patches = {
	scope = { addr = 0x433ABFFE, size = 6, bytes = NOP6 },
	distance = { addr = 0x433AC167, size = 6, bytes = NOP6 }
}

for _, p in pairs(static_patches) do
	p.backup = backup_original(p.addr, p.size)
end

local viera_ptr = ffi.cast('uintptr_t', 0x43359F00)
local viera_size = 10
local viera_backup = backup_original(viera_ptr, viera_size)
local viera_nop = {0x90, 0x90, 0x90, 0x90, 0x90, 0x90, 0x90, 0x90, 0x90, 0x90}
local dtws_PATCH_ADDR = 0x433AC224
local dtws_RETURN_ADDR = 0x433AC29E
local dtws_CONTINUE_ADDR = 0x433AC22B
local dtws_orig_size = 7
local dtws_original = ffi.new('uint8_t[7]', {0xC7, 0x43, 0x08, 0xFF, 0xFF, 0x7F, 0x7F})
local dtws_hook_jmp = nil
local dtws_cave_addr = nil

local function dtws_put_u32(buf, off, val)
	if val < 0 then val = val + 0x100000000 end
	buf[off] = val % 0x100
	val = math.floor(val / 0x100)
	buf[off+1] = val % 0x100
	val = math.floor(val / 0x100)
	buf[off+2] = val % 0x100
	val = math.floor(val / 0x100)
	buf[off+3] = val % 0x100
end

local function dtws_make_jmp(from, to, sz)
	local patch = ffi.new('uint8_t[?]', sz)
	patch[0] = 0xE9
	dtws_put_u32(patch, 1, to - (from + 5))
	for i = 5, sz - 1 do patch[i] = 0x90 end
	return patch
end

if ffi_va then
	local cave = ffi_va(ffi_va_addr, 0, ffi.cast('void*', 0), 40, MEM_COMMIT_RESERVE, PAGE_EXECUTE_READWRITE)
	dtws_cave_addr = tonumber(ffi.cast('uintptr_t', cave))
	if dtws_cave_addr and dtws_cave_addr ~= 0 then
		local c = ffi.cast('uint8_t*', cave)
		c[0], c[1], c[2], c[3] = 0x83, 0x7B, 0x38, 0x00
		c[4], c[5] = 0x74, 0x05
		c[6] = 0xE9
		dtws_put_u32(c, 7, dtws_RETURN_ADDR - (dtws_cave_addr + 11))
		c[11], c[12], c[13], c[14], c[15], c[16], c[17] = 0xC7, 0x43, 0x08, 0xFF, 0xFF, 0x7F, 0x7F
		c[18] = 0xE9
		dtws_put_u32(c, 19, dtws_CONTINUE_ADDR - (dtws_cave_addr + 23))
		dtws_hook_jmp = dtws_make_jmp(dtws_PATCH_ADDR, dtws_cave_addr, dtws_orig_size)
	end
end

local ffi_patch_state = {}

local function update_static_patch(name, enabled)
	local p = static_patches[name]
	if not p then return end
	if enabled and not p.applied then
		apply_patch(p.addr, p.bytes, p.size)
		p.applied = true
	elseif not enabled and p.applied then
		restore_patch(p.addr, p.backup, p.size)
		p.applied = false
	end
end

local function update_dtws(enabled)
	if not dtws_hook_jmp or not dtws_cave_addr then return end
	if enabled and not ffi_patch_state.dtws then
		safe_write(dtws_PATCH_ADDR, dtws_hook_jmp, dtws_orig_size)
		ffi_patch_state.dtws = true
	elseif not enabled and ffi_patch_state.dtws then
		safe_write(dtws_PATCH_ADDR, dtws_original, dtws_orig_size)
		ffi_patch_state.dtws = false
	end
end

local function update_viera(enabled)
	if enabled and not ffi_patch_state.viera then
		local buf = ffi.new('uint8_t[?]', viera_size)
		for i = 1, viera_size do buf[i-1] = viera_nop[i] end
		safe_write(viera_ptr, buf, viera_size)
		ffi_patch_state.viera = true
	elseif not enabled and ffi_patch_state.viera then
		safe_write(viera_ptr, viera_backup, viera_size)
		ffi_patch_state.viera = false
	end
end

function update_ffi_patch()
	local weapon = has_multiselect_option(menu.misc.ffi_patch, 'Weapon')
	local dist = has_multiselect_option(menu.misc.ffi_patch, 'Distance')
	update_static_patch('scope', weapon)
	update_static_patch('distance', dist)
	update_dtws(weapon)
	update_viera(menu.misc.recharge_ot_viera:get())
end

menu.misc.ffi_patch:set_callback(function() update_ffi_patch() end, true)
menu.misc.recharge_ot_viera:set_callback(function() update_ffi_patch() end, true)

client.set_event_callback('shutdown', function()
	update_static_patch('scope', false)
	update_static_patch('distance', false)
	update_dtws(false)
	update_viera(false)
end)

local function patch_bytes(address, bytes)
	local size = #bytes
	local buf = ffi.new('uint8_t[?]', size)
	for i = 1, size do buf[i-1] = bytes[i] end
	safe_write(address, buf, size)
end

local ptr_legs = ffi.cast("uintptr_t", 0x433F15C3)
local function update_break_legs()
	if not menu.antiaim.break_legs:get() then
		patch_bytes(ptr_legs, {0x75, 0x05})
		return
	end
	patch_bytes(ptr_legs, {0x7E, 0x05})
end

menu.antiaim.break_legs:set_callback(function() update_break_legs() end, true)
client.set_event_callback("setup_command", update_break_legs)
client.set_event_callback("shutdown", function()
	patch_bytes(ptr_legs, {0x75, 0x05})
end)

-- custom scope
local custom_scope = {} do
    local switch = menu.visuals.custom_scope
    local cs_color1 = menu.visuals.cs_color1
    local cs_color2 = menu.visuals.cs_color2
    local animation_speed_setting = menu.visuals.cs_anim
    local lines_offset = menu.visuals.cs_lines or 10
    local gap_size = menu.visuals.cs_gap or 4

    local alpha = 0.0
    local last_frame_time = 0

    local function lerp(a, b, t) return a + (b - a) * t end

    local function animate_alpha(scoped, delta_time)
        local target = scoped and 1 or 0

        if animation_speed_setting:get() == 0 then
            alpha = target
            return
        end

        local speed = animation_speed_setting:get() * 0.1 or 1
        alpha = lerp(alpha, target, delta_time * speed * 10)
        if math.abs(target - alpha) < 0.01 then alpha = target end
    end

    local function draw_gradient(x, y, w, h, r1, g1, b1, a1, r2, g2, b2, a2, horizontal)
        local fade = 2
        if horizontal then
            local half_w = math.floor(w * fade * 0.5)
            renderer.gradient(x, y, half_w, h, r2, g2, b2, a2, r1, g1, b1, a1, true)
            renderer.gradient(x + half_w, y, w - half_w, h, r1, g1, b1, a1, r2, g2, b2, a2, true)
        else
            local half_h = math.floor(h * fade * 0.5)
            renderer.gradient(x, y, w, half_h, r2, g2, b2, a2, r1, g1, b1, a1, false)
            renderer.gradient(x, y + half_h, w, h - half_h, r1, g1, b1, a1, r2, g2, b2, a2, false)
        end
    end

    function custom_scope.paint_ui()
        local me = entity.get_local_player()
        if not me then return end
        if interface.reference and interface.reference.visuals and interface.reference.visuals.scope then
            interface.reference.visuals.scope:override(true)
        end
    end

    function custom_scope.render()
        local me = entity.get_local_player()
        if not me or not entity.is_alive(me) then return end

        if interface.reference and interface.reference.visuals and interface.reference.visuals.scope then
            interface.reference.visuals.scope:override(false)
        end

        local scoped = entity.get_prop(me, 'm_bIsScoped') == 1
        local current_time = globals.realtime()
        local delta_time = current_time - (last_frame_time or current_time)
        last_frame_time = current_time

        animate_alpha(scoped, delta_time)
        if alpha <= 0.01 then return end

        local screen_w, screen_h = client.screen_size()
        local cx, cy = screen_w / 2, screen_h / 2

        local r1, g1, b1, a1 = cs_color1:get()
        local r2, g2, b2, a2 = cs_color2:get()
        local col1 = {r = r1, g = g1, b = b1, a = (a1 or 255) * alpha}
        local col2 = {r = r2, g = g2, b = b2, a = (a2 or 255) * alpha}

        local offset = math.floor((lines_offset:get() or 10) * alpha + 0.5)
        local gap = math.floor((gap_size:get() or 4) * alpha + 0.5)

        -- LEFT
        draw_gradient(cx - gap - offset, cy, offset, 1, col1.r, col1.g, col1.b, col1.a, col2.r, col2.g, col2.b, 0, true)
        -- RIGHT
        draw_gradient(cx + gap, cy, offset, 1, col2.r, col2.g, col2.b, 0, col1.r, col1.g, col1.b, col1.a, true)
        -- UP
        draw_gradient(cx, cy - gap - offset, 1, offset, col1.r, col1.g, col1.b, col1.a, col2.r, col2.g, col2.b, 0, false)
        -- DOWN
        draw_gradient(cx, cy + gap, 1, offset, col2.r, col2.g, col2.b, 0, col1.r, col1.g, col1.b, col1.a, false)
    end

    switch:set_event('paint', custom_scope.render, function(this)
        return this:get()
    end)

    switch:set_event('paint_ui', custom_scope.paint_ui)
end
end

-- hs fix (default)
local hideshots_fix do
    local fake_lag_ref = { safe_ref('AA', 'Fake lag', 'Enabled') }

    local function restore()
        if fake_lag_ref[1] then
            pcall(function() fake_lag_ref[1]:override(false) end)
        end
    end

    local function disable()
        if fake_lag_ref[1] then
            pcall(function() fake_lag_ref[1]:override(true) end)
        end
    end

    client.set_event_callback('setup_command', function()
        local is_fake_duck = is_fake_duck()
        local is_double_tap = is_double_tap()
        local is_on_shot = is_on_shot_aa()

        if is_on_shot and not is_double_tap and not is_fake_duck then
            disable()
        end
    end)

    client.set_event_callback('shutdown', restore)
end

init_cvars()
