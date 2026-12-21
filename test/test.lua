local VISIT_DELAY_SECONDS = 1
local SWITCH_TO_TAMRIEL = true
local AVOID_EMPTY = false
local TAMRIEL_MAP_ID = 27
local STRESS = true


local test = {
	running = false,
	runId = 0,
	locations = nil,
	currentVisit = 0,
	totalVisits = 0,
	pinTypeCount = 0,
	timerId = nil,
}

local function GetPinTypeCount()
	return 33
end

local function EnableAllPinTypes()
	local pinTypeCount = GetPinTypeCount()
	local changed = 0

	for customType = 1, pinTypeCount do
		if not MP.sv[customType] then
			MP.sv[customType] = true
			changed = changed + 1
		end

		-- local checkBox = MP.typeToCheckboxControl and MP.typeToCheckboxControl[customType]
		-- if checkBox then
		-- 	ZO_CheckButton_SetCheckState(checkBox, true)
		-- end

		-- local gamepadCheckBox = MP.typeToCheckboxControlGamepad and MP.typeToCheckboxControlGamepad[customType]
		-- if gamepadCheckBox then
		-- 	gamepadCheckBox.currentValue = true
		-- end
	end

	return pinTypeCount, changed
end

local function BuildLocations()
	local locations = {}

	for mapIndex = 1, GetNumMaps() do
		local mapName, mapType, mapContentType, zoneIndex, description = GetMapInfoByIndex(mapIndex)

		-- Same source ZO_MapLocationsData uses for the world map locations list.
		local zoneId = 0
		if zoneIndex and zoneIndex > 0 then
			zoneId = GetZoneId(zoneIndex)
		end

		locations[#locations + 1] = {
			mapIndex = mapIndex,
			zoneIndex = zoneIndex or 0,
			zoneId = zoneId,
			name = mapName,
		}
	end

	return locations
end

local function IsKnownEmptyZone(zoneId)
	if not ImpData1 then return false end

	local activeTypes = ImpData1[zoneId]
	return activeTypes and #activeTypes == 0
end

local function CancelTimer()
	if test.timerId then
		zo_removeCallLater(test.timerId)
		test.timerId = nil
	end
end

local function Schedule(delaySeconds, callback)
	local runId = test.runId

	test.timerId = zo_callLater(function()
		test.timerId = nil
		if test.runId ~= runId then return end
		callback()
	end, delaySeconds * 1000)
end

local function CollectActiveTypes()
	local activeTypes = {}
	local addonActiveTypes = MP.activeTypes or {}

	for customType = 1, test.pinTypeCount do
		if addonActiveTypes[customType] then
			activeTypes[#activeTypes + 1] = customType
		end
	end

	return activeTypes
end

local function StopTest(reason)
	if not test.running then return end

	test.running = false
	test.runId = test.runId + 1
	CancelTimer()

	df('NewMapPins test stopped: %s', reason)
end

local function SwitchToTamriel()
	WORLD_MAP_MANAGER:SetMapById(TAMRIEL_MAP_ID)
end

local VisitNextZone, StartTest

local function CompleteVisit(location, visitIndex)
	local activeTypes = CollectActiveTypes()

	ImpData1 = ImpData1 or {}
	ImpData1[location.zoneId] = activeTypes

	df('%d/%d zoneId=%d name=%s active types (%d): %s',
		visitIndex, test.totalVisits, location.zoneId, location.name, #activeTypes,
		#activeTypes > 0 and table.concat(activeTypes, ', ') or 'none')

	if not test.running then return end

	if visitIndex >= test.totalVisits then
		test.running = false
		test.runId = test.runId + 1
		df('NewMapPins test finished: all %d locations visited', test.totalVisits)

		if STRESS then
			Schedule(1, StartTest)
		end

		return
	end

	if SWITCH_TO_TAMRIEL then
		SwitchToTamriel()
		Schedule(1, VisitNextZone)
	else
		VisitNextZone()
	end
end

VisitNextZone = function()
	local visitIndex = test.currentVisit + 1
	if visitIndex > test.totalVisits then
		test.running = false
		test.runId = test.runId + 1
		df('NewMapPins test finished: all %d locations visited', test.totalVisits)
		return
	end

	test.currentVisit = visitIndex
	local location = test.locations[visitIndex]

	WORLD_MAP_MANAGER:SetMapByIndex(location.mapIndex)

	-- df('zoneId=%d, name=%s, visit %d/%d', location.zoneId, location.name, visitIndex, test.totalVisits)

	Schedule(VISIT_DELAY_SECONDS, function()
		CompleteVisit(location, visitIndex)
	end)
end

StartTest = function()
	ImpData1 = ImpData1 or {}

	local pinTypeCount, enabledCount = EnableAllPinTypes()
	test.pinTypeCount = pinTypeCount
	df('Enabled all %d custom pin types (%d changed)', pinTypeCount, enabledCount)

	if not ZO_WorldMap_IsWorldMapShowing() then
		ZO_WorldMap_ShowWorldMap()
	end

	-- MP:UpdateAllPins()
	-- MP:UpdateFilters()

	local locations = {}
	local skipped = 0
	for _, location in ipairs(BuildLocations()) do
		if AVOID_EMPTY and IsKnownEmptyZone(location.zoneId) then
			df('%s is empty', location.name)
			skipped = skipped + 1
		else
			locations[#locations + 1] = location
		end
	end

	if skipped > 0 then
		df('Skipping %d previously empty zones', skipped)
	end

	if #locations == 0 then
		df('NewMapPins test: nothing to visit')
		return
	end

	test.locations = locations
	test.totalVisits = #locations
	test.currentVisit = 0
	test.runId = test.runId + 1
	test.running = true

	df('Starting NewMapPins test: %d locations, delay=%ds, SWITCH_TO_TAMRIEL=%s, AVOID_EMPTY=%s',
		test.totalVisits, VISIT_DELAY_SECONDS, tostring(SWITCH_TO_TAMRIEL), tostring(AVOID_EMPTY))

	VisitNextZone()
end

SLASH_COMMANDS['/mptest'] = function()
	if test.running then
		StopTest('stopped by /mptest')
	else
		StartTest()
	end
end
