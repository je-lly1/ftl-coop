---------------------------------------------------------------------------------------
-- Sending crew, supplies and cargo
--
-- A gift leaves the sender at once and is repeated in every frame until the other side reports
-- it. Each game has a session number, so a restarted game neither gets old gifts again nor
-- misses new ones.
---------------------------------------------------------------------------------------
local writeGift, ownCrew, syncGifts, drawGifts, clickGifts
do

local FUEL, MISSILES, DRONE_PARTS, ITEM, PERSON = 1, 2, 3, 4, 5
local SKILLS, MAX_CREW = 6, 8
local GIFT_BAR = {230, 498, 820, 100} -- above the weapons, whose tooltips would cover it

local function giveAway(gift)
    if state.giftCount - state.giftBase >= GIFT_SLOTS then return false end
    state.giftCount = state.giftCount + 1
    gift.number = state.giftCount
    local slot = gift.number % GIFT_SLOTS
    state.gifts[slot] = gift
    local v, words = Hyperspace.playerVariables, {}
    writeGift(words, 0, gift)
    -- Hyperspace stores numeric variables as floats. Two halves preserve
    -- every byte of the bounded pending transfer, including UTF-8 names.
    for i = 0, GIFT_WORDS - 1 do
        local key = "coop_g" .. slot .. "_" .. i
        local w = words[i] or 0
        v[key], v[key .. "h"] = w & 65535, (w >> 16) & 65535
    end
    v.coop_sent = state.giftCount
    more.count("gifts")
    return true
end

function writeGift(words, at, gift)
    if gift.saved then
        for i = 0, GIFT_WORDS - 1 do words[at + i] = gift.saved[i] end
        return
    end
    words[at], words[at + 1], words[at + 2], words[at + 3] = gift.number, gift.kind, gift.amount or 1, gift.male or 0
    packText(words, at + 4, gift.name or "", GIFT_NAME_WORDS)
    packText(words, at + 4 + GIFT_NAME_WORDS, gift.race or "", RACE_WORDS)
    for i = 1, SKILLS do words[at + 3 + GIFT_NAME_WORDS + RACE_WORDS + i] = gift.skills and gift.skills[i] or 0 end
end

function ownCrew(ship)
    local crew = {}
    for i = 0, ship.vCrewList:size() - 1 do
        local c = ship.vCrewList[i]
        if c.iShipId == 0 and c.currentShipId == 0 and isAlive(c) and not c:IsDrone() and not c.bMindControlled and not isStandIn(c) and c.x > -1000 then crew[#crew + 1] = c end
    end
    return crew
end

local function itemTitle(name)
    local blueprints = Hyperspace.Blueprints
    for _, get in ipairs{blueprints.GetWeaponBlueprint, blueprints.GetDroneBlueprint, blueprints.GetAugmentBlueprint} do
        local blueprint = get(blueprints, name)
        if blueprint and blueprint.name == name then return blueprint.desc.title:GetText() end
    end
    return name
end

local function receiveGift(ship, at)
    local words = state.peer.words
    local kind, amount = words[at + 1], words[at + 2]
    local name = unpackText(words, at + 4, GIFT_NAME_WORDS)
    local text
    if kind == FUEL then ship.fuel_count = ship.fuel_count + amount; text = amount .. " fuel"
    elseif kind == MISSILES then ship:ModifyMissileCount(amount); text = amount .. " missile"
    elseif kind == DRONE_PARTS then ship:ModifyDroneCount(amount); text = amount .. " drone part"
    elseif kind == ITEM then
        -- With all 4 slots taken the game puts it in its "over capacity" box, which counts as cargo too,
        -- and it is left behind at the next jump unless swapped in
        local screen = Hyperspace.App.gui.equipScreen
        local stored = screen:GetCargoHold():size() < 4
        screen:AddToCargo(name)
        text = itemTitle(name) .. (stored and " (in your cargo)" or ". Cargo full: swap it in before you jump")
    elseif kind == PERSON then
        local race, room = unpackText(words, at + 4 + GIFT_NAME_WORDS, RACE_WORDS), 0
        for i = 0, ship.ship.vRoomList:size() - 1 do if ship.ship:EmptySlots(i) > 0 then room = i; break end end
        local crew = ship:AddCrewMemberFromString(name, race, false, room, false, words[at + 3] == 1)
        if not crew then return false end
        for i = 0, SKILLS - 1 do crew:SetSkillProgress(i, words[at + 4 + GIFT_NAME_WORDS + RACE_WORDS + i]) end
        crew.health.first = math.max(1, math.min(crew.health.second, amount / 10))
        text = name .. " (" .. race .. ")"
    end
    if text then state.news, state.newsTime = "ALLY sent you " .. text, 10 end
    return text ~= nil
end

function syncGifts(ship)
    if not state.linked then return end
    local peer = state.peer
    if peer.giftEcho == state.session then state.giftBase = math.max(state.giftBase, math.min(peer.giftSeen, state.giftCount)) end
    local v = Hyperspace.playerVariables
    v.coop_ack = state.giftBase
    state.giftFrom = peer.session
    state.giftSeen = math.max(state.giftSeen, peer.giftBase)
    for number = state.giftSeen + 1, peer.giftCount do
        local at = GIFTS + number % GIFT_SLOTS * GIFT_WORDS
        if peer.words[at] ~= number then break end
        if not receiveGift(ship, at) then break end
        state.giftSeen, v.coop_received = number, number
    end
end

local function canGive()
    return together() and not state.busy and state.giftCount - state.giftBase < GIFT_SLOTS
end

local function equipped(ship, name)
    for system, list in pairs{[3] = "GetWeaponList", [4] = "GetDroneList"} do
        local items = ship:HasSystem(system) and ship[list](ship)
        for i = 0, items and items:size() - 1 or -1 do if items[i].blueprint.name == name then return true end end
    end
    return ship:HasAugmentation(name) > 0
end

local function sendPerson(crew)
    local skills, levels = {}, crew.blueprint.skillLevel
    for i = 1, SKILLS do skills[i] = i <= levels:size() and int(levels[i - 1].first) or 0 end
    if giveAway{kind = PERSON, amount = int(crew.health.first * 10), male = crew.blueprint.male and 1 or 0,
        name = crew:GetLongName(), race = crew.species, skills = skills} then crew:SetOutOfGame() end
end

-- The buttons under the enlarged view, in rows
local function giftButtons()
    local ship, rows = Hyperspace.ships.player, {{}, {}, {}}
    local function add(row, key, label, act) table.insert(rows[row], {key = key, label = label, act = act}) end
    if ship.fuel_count > 0 then
        add(1, "fuel", "1 fuel", function() if giveAway{kind = FUEL} then ship.fuel_count = ship.fuel_count - 1 end end)
    end
    if ship:GetMissileCount() > 0 then
        add(1, "missile", "1 missile", function() if giveAway{kind = MISSILES} then ship:ModifyMissileCount(-1) end end)
    end
    if ship:GetDroneCount() > 0 then
        add(1, "drone", "1 drone part", function() if giveAway{kind = DRONE_PARTS} then ship:ModifyDroneCount(-1) end end)
    end
    local fighting = state.enemyPresent and state.encounter.engaged or state.peer.enemyPresent and state.peer.engaged == 1
    if fighting then return rows, "Crew and cargo: only outside fights" end
    local crew = ownCrew(ship)
    if #crew > 1 and state.peer.crewTotal < MAX_CREW then
        for _, c in ipairs(crew) do add(2, "crew" .. int(c.extend.selfId), c:GetName(), function() sendPerson(c) end) end
    end
    local cargo = Hyperspace.App.gui.equipScreen:GetCargoHold()
    for i = 0, cargo:size() - 1 do
        local name = cargo[i]
        -- If one like it is equipped, the game would take that one instead
        if name ~= "" and #name <= GIFT_NAME_WORDS * 4 and not equipped(ship, name) then
            add(3, "item" .. i .. name, itemTitle(name), function() if giveAway{kind = ITEM, name = name} then ship:RemoveItem(name, true) end end)
        end
    end
    return rows
end

local GIFT_ROWS = {"Send supplies", "Send crew", "Send cargo"}
local function eachButton(visit)
    local rows, note = giftButtons()
    for r, row in ipairs(rows) do
        local x, y = GIFT_BAR[1] + 140, GIFT_BAR[2] + 12 + (r - 1) * 27
        if #row > 0 then visit(nil, GIFT_BAR[1] + 18, y, 0, GIFT_ROWS[r]) end
        for _, button in ipairs(row) do
            local label = state.giftAsked == button.key and "Send " .. button.label .. "?" or button.label
            local width = Graphics.freetype.easy_measureWidth(ui.TEXT, label) + 16
            if x + width < GIFT_BAR[1] + GIFT_BAR[3] - 8 then visit(button, x, y, width, label) end
            x = x + width + 8
        end
    end
    if note then visit(nil, GIFT_BAR[1] + 18, GIFT_BAR[2] + 39, 0, note) end
end

function drawGifts()
    if not state.viewLarge or Hyperspace.App.gui.menu_pause or not canGive() then state.giftAsked = nil; return end
    ui.window(GIFT_BAR[1], GIFT_BAR[2], GIFT_BAR[3], GIFT_BAR[4])
    eachButton(function(button, x, y, width, label)
        if button then ui.button(x, y, width, 22, label, state.giftAsked == button.key) else ui.print(ui.TEXT, x, y + 4, label) end
    end)
end

-- Returns true if the click was on the bar. Crew and cargo need a second click.
function clickGifts(x, y)
    if not state.viewLarge or not canGive() then return false end
    if x < GIFT_BAR[1] or x >= GIFT_BAR[1] + GIFT_BAR[3] or y < GIFT_BAR[2] or y >= GIFT_BAR[2] + GIFT_BAR[4] then return false end
    local hit
    eachButton(function(button, left, top, width)
        if button and x >= left and x < left + width and y >= top and y < top + 22 then hit = button end
    end)
    local sure = hit and (state.giftAsked == hit.key or hit.key == "fuel" or hit.key == "missile" or hit.key == "drone")
    state.giftAsked = hit and not sure and hit.key or nil
    if sure then hit.act() end
    return true
end

end
