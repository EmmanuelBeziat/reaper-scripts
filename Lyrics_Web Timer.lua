-- @description Lyrics Web Timer: karaoke-style bar that fills up until the next lyrics change, on top of X-Raym's lyrics web interface
-- @version 1.0.0
-- @author Emmanuel Béziat
-- @provides
--   [main] .
--   [webinterface] EB_Lyrics_Timer.html
-- @about
--    Publishes the bounds of the current item of the "Lyrics" track for "EB_Lyrics_Timer.html".
--    Also starts X-Raym's "Convert Lyrics track items notes for dedicated web browser interface", which stays unmodified.
-- @changelog
--    # Initial release

local EXT_NAME, EXT_KEY = "EB_LyricsTimer", "range"
local XRAYM_LYRICS_CMD = "_RSbeb6e16868f5698e43e54241474522e32274cb99"

local _, _, section, command = reaper.get_action_context()
local lyrics_track, last_range

local function SetButtonState(state)
	reaper.SetToggleCommandState(section, command, state)
	reaper.RefreshToolbar2(section, command)
end

local function StartLyricsScript()
	local id = reaper.NamedCommandLookup(XRAYM_LYRICS_CMD)
	if id == 0 then
		reaper.MB("X-Raym's lyrics script was not found in the action list.", "Lyrics timer", 0)
	elseif reaper.GetToggleCommandStateEx(0, id) ~= 1 then
		reaper.Main_OnCommand(id, 0)
	end
end

local function FindLyricsTrack()
	for i = 0, reaper.CountTracks(0) - 1 do
		local track = reaper.GetTrack(0, i)
		local _, name = reaper.GetTrackName(track)
		if name:lower() == "lyrics" then return track end
	end
end

-- Bounds of the item under pos, or of the gap leading to the next item.
local function GetRangeAtPos(track, pos)
	local gap_start = 0
	for i = 0, reaper.GetTrackNumMediaItems(track) - 1 do
		local item = reaper.GetTrackMediaItem(track, i)
		local item_start = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
		local item_end = item_start + reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
		if item_start > pos then return gap_start, item_start end
		if item_end > pos then return item_start, item_end end
		gap_start = math.max(gap_start, item_end)
	end
end

local function Main()
	if not reaper.ValidatePtr(lyrics_track, "MediaTrack*") then
		lyrics_track = FindLyricsTrack()
	end

	local range = ""
	if lyrics_track then
		local pos = reaper.GetPlayState() > 0 and reaper.GetPlayPosition() or reaper.GetCursorPosition()
		local range_start, range_end = GetRangeAtPos(lyrics_track, pos)
		if range_start then range = string.format("%.6f %.6f", range_start, range_end) end
	end

	if range ~= last_range then
		reaper.SetExtState(EXT_NAME, EXT_KEY, range, false)
		last_range = range
	end
	reaper.defer(Main)
end

reaper.atexit(function()
	reaper.DeleteExtState(EXT_NAME, EXT_KEY, false)
	SetButtonState(0)
end)

SetButtonState(1)
StartLyricsScript()
Main()
