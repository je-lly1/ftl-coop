---------------------------------------------------------------------------------------
-- Jumps
--
-- A click on a beacon, or on the next sector, is a vote. Once both votes are the same, the host
-- announces the jump ("go") and both make it; the guest never decides, so no late message can send
-- only one of them away. A script cannot start a jump, so each bridge repeats the click.
-- Players at different beacons, or alone, jump freely: that is how they find each other again.
---------------------------------------------------------------------------------------
local MAP_X, MAP_Y, BEACON_SIZE = 385, 123, 11      -- beacons on the screen
local SECTOR_X, SECTOR_Y, SECTOR_DX, SECTOR_DY, SECTOR_SIZE = 415, 375, 66, 50, 13
local SECTOR_VOTE = 100 -- votes: 1 + beacon, or this + sector
local TRIES, TRY_TICKS = 2, 42

local function near(x, y, place, size)
    return place and math.abs(x - place.x) <= size and math.abs(y - place.y) <= size
end

local function readPlace(map)
    local locations, sector = map.locations, state.sector
    local count = int(locations:size())
    if count == 0 or not map.currentLoc then state.location = -1; return end
    -- Arriving in another sector replaces all beacons
    local first = locations[0].loc
    local tag = table.concat({count, map.worldLevel, tostring(map.bSecretSector), first.x, first.y}, "/")
    if sector.tag ~= tag then
        sector = {tag = tag, beacons = {}}
        local all = {tag}
        for i = 0, count - 1 do
            local loc = locations[i].loc
            sector.beacons[i] = {x = int(loc.x) + MAP_X, y = int(loc.y) + MAP_Y}
            all[#all + 1] = int(loc.x) .. "," .. int(loc.y)
        end
        sector.key = hash(table.concat(all, "/"))
        sector.at = -1 -- the sector's place in the list of all sectors, the same in both games
        for i = 0, map.sectors:size() - 1 do if map.sectors[i] == map.currentSector then sector.at = i end end
        state.sector = sector
    end
    local x, y = int(map.currentLoc.loc.x) + MAP_X, int(map.currentLoc.loc.y) + MAP_Y
    local at = -1
    for i, beacon in pairs(sector.beacons) do if beacon.x == x and beacon.y == y then at = i end end
    if at ~= state.location or state.voteSector ~= sector.key then state.vote, state.votePoints, state.voteSector = 0, {}, sector.key end
    state.location = at
end

local function placeKey() return hash(state.sector.key .. "/" .. state.location) end

-- The sector map shows one column per level, centered
local function sectorPlaces(map)
    local columns, places = {}, {}
    for i = 0, map.sectors:size() - 1 do
        local level = int(map.sectors[i].level)
        columns[level] = columns[level] or {}
        table.insert(columns[level], i)
    end
    for level, column in pairs(columns) do
        for k, i in ipairs(column) do
            places[i] = {x = SECTOR_X + level * SECTOR_DX, y = SECTOR_Y + int((k - 1 - (#column - 1) / 2) * SECTOR_DY), level = level}
        end
    end
    return places
end

local function targetPlace(map, vote)
    if vote >= SECTOR_VOTE then return sectorPlaces(map)[vote - SECTOR_VOTE] end
    return state.sector.beacons and state.sector.beacons[vote - 1]
end

local function peerAlive()
    local ship = state.linked and readShip(state.peer)
    return ship and not ship.lost
end

local function together()
    return peerAlive() and state.location >= 0 and state.peer.sector == state.sector.key and state.peer.location == state.location
end

-- The other player has still to make the jump we agreed on
local function peerOnTheWay()
    if not peerAlive() then return false end
    local number = box[ROLE] == HOST and state.goNumber or state.peer.goNumber
    return number > 0 and state.goDone == number and state.peer.goDone ~= number
end

local function startTravel(number, target, generation)
    state.travel = {number = number, generation = generation, target = target, tries = 0, wait = 0, point = state.votePoints[target]}
    state.vote = 0
end

local function endTravel()
    if state.travel then
        state.run.generation = state.travel.generation
        Hyperspace.playerVariables.coop_gen = state.run.generation
        state.goDone, state.travel, state.vote = state.travel.number, nil, 0
        state.votePoints = {}
        box[CLICK] = 0
    end
end

-- FTL translates the raw window point, including DPI and any letterboxing.
-- Require the same native hover as the original vote. Never force potentialLoc.
function more.overDestination(map, target, x, y)
    if not map.bOpen or map.bChoosingNewSector ~= (target >= SECTOR_VOTE) then return false end
    if target == more.waitVote() then return more.canWait() and more.onWait(x, y) end
    local place = targetPlace(map, target)
    if target >= SECTOR_VOTE then
        return place and place.level == int(map.worldLevel) + 1 and near(x, y, place, SECTOR_SIZE)
    end
    return place and map.potentialLoc == map.locations[target - 1] and near(x, y, place, BEACON_SIZE)
end

function more.confirmByHand(travel,reason)
    if not travel.manual then
        log("[coop] manual jump "..travel.number.." role "..box[ROLE].." target "..travel.target
            .." attempts "..travel.tries.." reason "..(reason or "unknown"))
    end
    box[CLICK] = 0
    travel.manual, travel.wait, travel.hovered = true, 480, nil
end

-- A cursor movement or a late FTL hover update can invalidate either step.
-- Discard that request. A fresh move still needs both native checks.
local function retryHover(t,reason)
    box[CLICK],t.hovered = 0,nil
    if t.manual or t.tries>=TRIES then more.confirmByHand(t,reason); return end
    t.wait = 5
    log("[coop] retry jump "..t.number.." role "..box[ROLE].." reason "..reason)
end

local function syncTravel(app, ship)
    local map, gui = app.world.starMap, app.gui
    readPlace(map)
    state.ready = ship.jump_timer.first >= ship.jump_timer.second
    if state.location < 0 then return end
    if not state.linked and not state.travel then state.proposal = nil end
    if state.linked and not state.travel then
        local peer = state.peer
        -- The host proposes against a specific guest vote revision. Only
        -- an acknowledged proposal can commit. No input is posted before then.
        if box[ROLE] == HOST then
            local match = state.ready and state.vote ~= 0 and peer.vote == state.vote and together() and not peerOnTheWay()
            if not match or (state.proposal and (state.proposal.revision ~= peer.revision or state.proposal.target ~= state.vote)) then
                state.proposal = nil
            end
            if match and not state.proposal then
                state.serial = math.max(state.serial, peer.goDone) + 1
                state.proposal = {number = state.serial, target = state.vote, revision = peer.revision}
            end
            local p = state.proposal
            if p and peer.accepted == p.number then
                state.goNumber, state.goTarget, state.goFrom = p.number, p.target, placeKey()
                state.goGeneration, state.proposal = newSeed() & 0xFFFFFF, nil
                state.goGeneration = state.goGeneration + 1
                log("[coop] jump " .. p.number .. " to " .. p.target)
                startTravel(p.number, p.target, state.goGeneration)
            end
        elseif state.accepted > 0 and peer.goNumber == state.accepted and peer.goFrom == placeKey()
                and peer.goTarget == state.vote then
            state.accepted = 0 -- committed
            startTravel(peer.goNumber, peer.goTarget, peer.generation)
        elseif peer.proposalId > 0 and peer.proposed == state.revision and peer.vote == state.vote
                and state.vote > 0 and state.ready and together() then
            state.accepted = peer.proposalId
        else state.accepted = 0 end
    end

    local travel = state.travel
    if not travel then return end
    if not state.linked then
        more.confirmByHand(travel,"link lost")
        return
    end
    if travel.departed then return end
    if not state.ready or gui.event_pause or gui.choiceBox.bOpen or (gui.menu_pause and not map.bOpen) then
        box[CLICK] = 0
        travel.hovered = nil
        return
    end
    travel.wait = travel.wait - 1
    local sector = travel.target >= SECTOR_VOTE
    if not targetPlace(map, travel.target) or (travel.manual and travel.wait <= 0) then
        state.news, state.newsTime = "Jump pending. Confirm the agreed destination or restore together", 8
        more.confirmByHand(travel,"destination unavailable")
        return
    end
    if not map.bOpen or map.bChoosingNewSector ~= sector then
        box[CLICK] = 0
        travel.hovered = nil
        if travel.manual then return end
        map.bOpen, map.bChoosingNewSector = true, sector
        -- Closing a map interrupts the hover. Only count attempts on a continuously open map.
        travel.wait, travel.tries = 6, 0
        return
    end
    if travel.manual then return end
    if travel.hovered then
        local m = Hyperspace.Mouse.position
        if not more.overDestination(map, travel.target, m.x, m.y) then retryHover(travel,"hover changed"); return end
        travel.hovered, travel.wait = nil, TRY_TICKS
        box[CLICK] = travel.request
        return
    end
    if travel.wait > 0 then return end
    if not travel.point or travel.tries >= TRIES then
        more.confirmByHand(travel,not travel.point and "no vote point" or box[CLICK]>0 and "press timeout" or "hover timeout")
        return
    end

    -- Only this player's own previously voted pixels can reach the bridge.
    -- Move first. The game must confirm the translated target before a press.
    state.clicks = state.clicks + 1
    travel.request, travel.tries, travel.wait = state.clicks, travel.tries + 1, TRY_TICKS
    box[CLICK + 1], box[CLICK + 2] = travel.point.x, travel.point.y
    box[CLICK] = -travel.request
end

-- The next sector is always chosen together while both are alive: the first to reach the exit
-- waits, and whoever is left behind can only follow. Returns why a sector cannot be picked.
more.WAIT_AT_EXIT = "Wait for ALLY at the exit: you choose the next sector together"
more.FOLLOW = "ALLY went ahead: follow them to the sector marked ALLY"
function more.peerSector(map) -- the sector the other player went to, if it is one of ours to choose
    local i = state.peer.sectorAt
    if not i or i < 0 or i >= map.sectors:size() or int(map.sectors[i].level) ~= int(map.worldLevel) + 1 then return nil end
    return i
end
function more.sectorBlock(map, vote)
    if not peerAlive() then return nil end
    if state.peer.sector == state.sector.key then return more.WAIT_AT_EXIT end
    local ahead = more.peerSector(map)
    if ahead and vote ~= SECTOR_VOTE + ahead then return more.FOLLOW end
    return nil
end

-- Waiting: the map's WAIT button works without fuel, and at the Last Stand while no enemy is
-- there (each wait moves the flagship on). When both can wait, it is chosen together like a jump:
-- its vote is the beacon we are at.
more.WAIT_BUTTON, more.WAIT_W, more.WAIT_H = {x = 860, y = 587}, 46, 20
function more.canWait()
    local ship, map, enemy = Hyperspace.ships.player, Hyperspace.App.world.starMap, Hyperspace.ships.enemy
    if not ship or map.bChoosingNewSector then return false end
    if int(ship.fuel_count) == 0 then return true end
    return int(map.worldLevel) == 7 and not (enemy and enemy._targetable.hostile)
end
function more.waitVote() return state.location >= 0 and 1 + state.location or -1 end
function more.onWait(x, y)
    local b = more.WAIT_BUTTON
    return math.abs(x - b.x) <= more.WAIT_W and math.abs(y - b.y) <= more.WAIT_H
end

-- Returns true if the click must not reach the game
local function clickMap(x, y, windowX, windowY)
    local map = Hyperspace.App.world.starMap
    if state.travel then
        local travel, gui = state.travel, Hyperspace.App.gui
        if not map.bOpen then
            -- Do not swallow real clicks on a dialog delaying the agreed jump.
            return box[CLICK] > 0 and near(windowX, windowY, travel.point, 1)
        end
        if travel.departed or not state.linked or not state.ready or gui.choiceBox.bOpen or gui.event_pause then return true end
        if not more.overDestination(map, travel.target, x, y) then retryHover(travel,"destination changed before press"); return true end
        box[CLICK] = 0
        if travel.target == more.waitVote() then endTravel() end
        return false
    end
    if not map.bOpen then return false end
    if state.accepted > 0 or state.run and state.run.mismatch then return true end
    if not state.linked or state.location < 0 then return false end
    local vote
    if more.onWait(x, y) and more.canWait() then
        if not together() or state.peer.waitable ~= 1 then
            -- At the Last Stand each wait moves the flagship on, in this game only: never alone
            if int(map.worldLevel) ~= 7 or not peerAlive() then return false end -- out of fuel: on your own
            state.news, state.newsTime = "ALLY cannot wait yet: at the Last Stand you wait together", 6
            return true
        end
        if peerOnTheWay() then return true end
        local wait = more.waitVote()
        state.revision = state.revision + 1
        state.votePoints[wait] = {x = windowX, y = windowY}
        state.vote = state.vote ~= wait and wait or 0
        return true
    end
    if map.bChoosingNewSector then
        for i, place in pairs(sectorPlaces(map)) do
            if place.level == int(map.worldLevel) + 1 and near(x, y, place, SECTOR_SIZE) then vote = SECTOR_VOTE + i end
        end
    elseif map.potentialLoc then
        for i, beacon in pairs(state.sector.beacons) do
            if i ~= state.location and map.potentialLoc == map.locations[i] and near(x, y, beacon, BEACON_SIZE) then vote = 1 + i end
        end
    end
    if not vote then return false end
    if peerOnTheWay() then return true end
    if map.bChoosingNewSector and not together() then
        local why = more.sectorBlock(map, vote)
        if why then state.news, state.newsTime = why, 6 end
        return why ~= nil
    end
    if not together() then return false end
    state.revision, state.proposal = state.revision + 1, nil
    state.votePoints[vote] = {x = windowX, y = windowY}
    state.vote = state.vote ~= vote and vote or 0 -- a second click takes it back
    return true
end

-- Corners like those around the place the game would jump to
local function drawMark(place, size, text, rgb, above)
    local x1, y1, x2, y2, long = place.x - size, place.y - size, place.x + size, place.y + size, size // 2
    for _, x in ipairs{x1, x2 - long} do for _, y in ipairs{y1, y2 - 2} do ui.rect(x, y, long, 2, rgb) end end
    for _, x in ipairs{x1, x2 - 2} do for _, y in ipairs{y1, y2 - long} do ui.rect(x, y, 2, long, rgb) end end
    ui.label(x2 + 12, place.y + (above and -24 or 6), text, rgb)
end

local function drawTravel()
    if not state.linked or state.location < 0 then return end
    local app = Hyperspace.App
    local map, peer = app.world.starMap, state.peer
    local here = together()
    if not map.bOpen then
        if state.travel and state.travel.manual and not app.gui.menu_pause and not app.gui.event_pause then
            ui.label(470, 92, "Open the map to confirm the agreed jump")
        elseif here and peer.vote ~= 0 and peer.vote ~= state.vote and not app.gui.menu_pause and not app.gui.event_pause then
            ui.label(540, 92, peer.vote == more.waitVote() and "ALLY wants to wait: open the map" or "ALLY wants to jump: open the map")
        end
        return
    end
    local sectors = map.bChoosingNewSector
    local function mark(vote, size, text, rgb, above)
        if vote ~= 0 and (vote >= SECTOR_VOTE) == sectors then
            local place = targetPlace(map, vote)
            if place then drawMark(place, size, text, rgb, above) end
        end
    end
    local text
    if state.travel and state.travel.manual then
        local target = state.travel.target
        if target == more.waitVote() then text = "Both agreed - click WAIT again to confirm"
        else
            mark(target, 14, "CONFIRM", ui.GREEN, true)
            text = "Both agreed - click the marked destination to confirm"
        end
    elseif state.travel then text = "Jumping"
    elseif state.accepted > 0 then text = "Vote locked - confirming jump"
    elseif peerOnTheWay() then text = "Wait for ALLY to arrive"
    elseif not here then
        text = peerAlive() and "ALLY is somewhere else: you can jump freely" or "You are on your own: you can jump freely"
        if sectors and peerAlive() then
            local ahead = peer.sector ~= state.sector.key and more.peerSector(map)
            if peer.sector == state.sector.key then text = more.WAIT_AT_EXIT
            elseif ahead then text = more.FOLLOW; mark(SECTOR_VOTE + ahead, 15, "ALLY", ui.GREEN, true) end
        end
        if not sectors and peer.sector == state.sector.key and peer.location ~= state.location then mark(peer.location + 1, 12, "ALLY is here", ui.GREEN, true) end
    else
        mark(state.vote, 12, "YOU", ui.YELLOW, false)
        mark(peer.vote, 15, "ALLY", ui.GREEN, true)
        if peer.vote >= SECTOR_VOTE and not sectors then text = "ALLY chose the next sector: press NEXT SECTOR to choose yours"
        elseif peer.vote == more.waitVote() and state.vote ~= peer.vote then text = "ALLY wants to wait: press WAIT to wait together"
        elseif state.vote == more.waitVote() and peer.vote ~= state.vote then text = "Waiting for ALLY to press WAIT too"
        elseif peer.vote ~= 0 and state.vote ~= 0 then text = "You chose different places: one of you has to change"
        elseif peer.vote ~= 0 then text = "ALLY has chosen: pick the same place to jump"
        elseif state.vote ~= 0 then text = "Waiting for ALLY to pick the same place"
        else text = "Both must pick the same place to jump" end
    end
    if sectors then ui.label(380, 598, text) else ui.label(350, 664, text) end -- below the CLOSE button
end
