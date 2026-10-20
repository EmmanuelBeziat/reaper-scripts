-- @description Click: give every Click source item the sounds of the project metronome
-- @version 1.0.0
-- @author Emmanuel Béziat
-- @changelog
--    # Initial release

local reaper = reaper

local TITLE = "Click sync"
local MSG_UNSAVED = "Save the project first: the metronome settings are read from the .rpp file."
local MSG_NO_FILE = "Cannot read the project file:\n%s"
local MSG_NO_METRONOME = "No metronome samples found in the project file."
local MSG_DIRTY = "Unsaved changes: metronome read from the last saved version."
local MSG_RESULT = "%d Click source item(s), %d fixed."
local MSG_FIXED = "Fixed at:"
local MSG_MISSING = "Metronome sample(s) not found on this machine:"
local MAX_LISTED = 10

-- Lines that define the click sounds (samples, beat volumes, synth frequencies).
-- Tempo, signature and pattern lines belong to each item and are left untouched
local SOUND_KEYS = { VOL = true, FREQ = true, SAMPLES = true, SPLIGNORE = true, SPLDEF = true }

local function Trim(text)
	return text:match("^%s*(.-)%s*$")
end

local function IsSoundLine(line)
	return SOUND_KEYS[line:match("^(%S+)")] ~= nil
end

-- Split an .rpp line into tokens (quoted or bare)
local function Tokens(line)
	local tokens, pos = {}, 1
	while true do
		pos = line:match("^%s*()", pos)
		if pos > #line then
			return tokens
		end
		local quote = line:sub(pos, pos)
		if quote == "\"" or quote == "'" or quote == "`" then
			local close = line:find(quote, pos + 1, true) or #line + 1
			tokens[#tokens + 1] = line:sub(pos + 1, close - 1)
			pos = close + 1
		else
			local word = line:match("^%S+", pos)
			tokens[#tokens + 1] = word
			pos = pos + #word
		end
	end
end

-- Sound lines of the <METRONOME> block of the saved project
-- Returns: list of trimmed lines, or nil + error message
local function ReadMetronomeSounds(project_file)
	local file = io.open(project_file, "r")
	if not file then
		return nil, MSG_NO_FILE:format(project_file)
	end
	local sounds, inside = {}, false
	for line in file:lines() do
		local trimmed = Trim(line)
		if inside then
			if trimmed == ">" then
				break
			end
			if IsSoundLine(trimmed) then
				sounds[#sounds + 1] = trimmed
			end
		elseif trimmed:match("^<METRONOME") then
			inside = true
		end
	end
	file:close()
	for _, line in ipairs(sounds) do
		if line:match("^SAMPLES") then
			return sounds
		end
	end
	return nil, MSG_NO_METRONOME
end

-- Metronome sample files that do not exist on this machine (relative paths resolved from the project folder)
local function MissingSamples(sounds, project_dir)
	local missing = {}
	for _, line in ipairs(sounds) do
		if line:match("^SAMPLES") then
			local tokens = Tokens(line)
			for i = 2, #tokens do
				local path = tokens[i]
				local absolute = path:match("^/") or path:match("^%a:[\\/]")
				local full = absolute and path or project_dir .. "/" .. path
				if path ~= "" and not reaper.file_exists(full) then
					missing[#missing + 1] = path
				end
			end
		end
	end
	return missing
end

local function SameLines(a, b)
	if #a ~= #b then
		return false
	end
	for i = 1, #a do
		if a[i] ~= b[i] then
			return false
		end
	end
	return true
end

-- Rebuild one <SOURCE CLICK> block with the metronome sound lines, in place of its own
local function SyncBlock(block, sounds)
	local current = {}
	for i = 2, #block - 1 do
		local trimmed = Trim(block[i])
		if IsSoundLine(trimmed) then
			current[#current + 1] = trimmed
		end
	end
	if SameLines(current, sounds) then
		return block, false
	end
	local indent = (block[2] or ""):match("^(%s*)")
	local out, inserted = { block[1] }, false
	for i = 2, #block - 1 do
		if IsSoundLine(Trim(block[i])) then
			if not inserted then
				for _, line in ipairs(sounds) do
					out[#out + 1] = indent .. line
				end
				inserted = true
			end
		else
			out[#out + 1] = block[i]
		end
	end
	if not inserted then
		for k, line in ipairs(sounds) do
			table.insert(out, 1 + k, indent .. line)
		end
	end
	out[#out + 1] = block[#block]
	return out, true
end

-- Item chunk with every Click source synced to the metronome
-- Returns: new chunk, or nil if nothing changed
local function SyncChunk(chunk, sounds)
	local out, block, changed = {}, nil, false
	for line in (chunk .. "\n"):gmatch("(.-)\r?\n") do
		local trimmed = Trim(line)
		if block then
			block[#block + 1] = line
			if trimmed == ">" then
				local synced, block_changed = SyncBlock(block, sounds)
				for _, synced_line in ipairs(synced) do
					out[#out + 1] = synced_line
				end
				changed = changed or block_changed
				block = nil
			end
		elseif trimmed:match("^<SOURCE CLICK") then
			block = { line }
		else
			out[#out + 1] = line
		end
	end
	return changed and table.concat(out, "\n") or nil
end

local function HasClickSource(item)
	for t = 0, reaper.CountTakes(item) - 1 do
		local take = reaper.GetTake(item, t)
		local source = take and reaper.GetMediaItemTake_Source(take)
		if source and reaper.GetMediaSourceType(source, "") == "CLICK" then
			return true
		end
	end
	return false
end

local _, project_file = reaper.EnumProjects(-1)
if project_file == "" then
	reaper.ShowMessageBox(MSG_UNSAVED, TITLE, 0)
	return
end

local sounds, err = ReadMetronomeSounds(project_file)
if not sounds then
	reaper.ShowMessageBox(err, TITLE, 0)
	return
end

local was_dirty = reaper.IsProjectDirty(0) == 1

reaper.Undo_BeginBlock()
reaper.PreventUIRefresh(1)

local found, fixed = 0, {}
for i = 0, reaper.CountMediaItems(0) - 1 do
	local item = reaper.GetMediaItem(0, i)
	if HasClickSource(item) then
		found = found + 1
		local _, chunk = reaper.GetItemStateChunk(item, "", false)
		local synced = SyncChunk(chunk, sounds)
		if synced then
			reaper.SetItemStateChunk(item, synced, false)
			fixed[#fixed + 1] = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
		end
	end
end

reaper.PreventUIRefresh(-1)
reaper.UpdateArrange()
reaper.Undo_EndBlock("Click: sync sources to metronome", -1)

local report = { MSG_RESULT:format(found, #fixed) }
if #fixed > 0 then
	report[#report + 1] = "\n" .. MSG_FIXED
	for i = 1, math.min(#fixed, MAX_LISTED) do
		report[#report + 1] = "  " .. reaper.format_timestr_pos(fixed[i], "", 2)
	end
	if #fixed > MAX_LISTED then
		report[#report + 1] = ("  … +%d"):format(#fixed - MAX_LISTED)
	end
end
local missing = MissingSamples(sounds, project_file:match("^(.*)[/\\]") or ".")
if #missing > 0 then
	report[#report + 1] = "\n" .. MSG_MISSING
	for _, path in ipairs(missing) do
		report[#report + 1] = "  " .. path
	end
end
if was_dirty then
	report[#report + 1] = "\n" .. MSG_DIRTY
end
reaper.ShowMessageBox(table.concat(report, "\n"), TITLE, 0)
