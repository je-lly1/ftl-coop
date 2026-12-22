---------------------------------------------------------------------------------------
-- Helping aboard
--
-- At the same beacon, while the other player has intruders, crew in your teleporter room can go
-- over to fight them. In the other game they are stand-ins that player cannot command: you steer
-- them by clicking them and then a room in the large view of that ship. That game counts their
-- health, and it holds here as well, death included. They come back to your teleporter room once
-- the intruders are gone, at a jump, or when called back.
---------------------------------------------------------------------------------------
more.LEND, more.LEND_SLOTS, more.LEND_WORDS, more.LEND_RACE, more.LEND_NAME = 2028, 4, 6, 3, 2
more.LENT_BACK = 1772 -- per slot of the other player: number | health in tenths << 16, which is 0 once dead
more.LEND_CALM = 3 -- seconds without intruders before they come back
more.LEND_BUTTON = {886, 96, 150, 22} -- in the large view, right of the hull and shields

function more.ownById(ship, id)
    local list = ship.vCrewList
    for i = 0, list:size() - 1 do
        local crew = list[i]
        if int(crew.extend.selfId) == id and not crew.bOutOfGame then return crew end
    end
end

function more.intruders(ally)
    if not ally then return false end
    for _, crew in ipairs(ally.crew) do if crew.hostile then return true end end
    return false
end

function more.teleporterRoom(ship)
    local tele = ship:HasSystem(9) and ship:GetSystem(9)
    return tele and int(tele.roomId) or nil
end

-- The crew who can go now, or nil and why not
function more.lendable(ship)
    if not together() or state.busy or not more.intruders(readShip(state.peer)) then return nil end
    local room = more.teleporterRoom(ship)
    local tele = room and ship.teleportSystem
    if not tele then return nil, "No teleporter" end
    local enemy = Hyperspace.ships.enemy
    if tele:GetEffectivePower() <= 0 then return nil, "Teleporter off" end
    -- Out of a fight a teleporter does not charge, nor does it need to
    if enemy and not enemy.bDestroyed and not tele:Charged() then return nil, "Teleporter charging" end
    local free = 0
    for slot = 0, more.LEND_SLOTS - 1 do if not state.lent[slot] then free = free + 1 end end
    local crew = {}
    for _, c in ipairs(ownCrew(ship)) do
        if int(c.iRoomId) == room and #crew < free then crew[#crew + 1] = c end
    end
    if #crew == 0 then return nil, free == 0 and "All crew slots used" or "Crew to the teleporter room" end
    return crew, tele
end

function more.hideOwn(crew) crew:SetPosition(Hyperspace.Point(-3000, -3000)) end

function more.comeBack(ship, crew)
    local room = more.teleporterRoom(ship) or 0
    local center = ship:GetRoomCenter(room)
    crew:SetPosition(Hyperspace.Point(int(center.x), int(center.y)))
    local slot = ship.ship:GetAvailableRoomSlot(room, false)
    crew:MoveToRoom(room, slot >= 0 and slot or 0, true)
end

function more.lend(ship)
    local crew, tele = more.lendable(ship)
    if not crew then return end
    for _, c in ipairs(crew) do
        local slot = 0
        while state.lent[slot] do slot = slot + 1 end
        state.lendNumber = (state.lendNumber or 0) % 65535 + 1
        state.lent[slot] = {number = state.lendNumber, id = int(c.extend.selfId), race = c.species, name = c:GetLongName():match("%S+$") or "",
            male = c.blueprint.male and 1 or 0, hp = math.max(1, int(c.health.first * 10)), age = 0, selected = true}
        more.hideOwn(c)
    end
    if tele and Hyperspace.ships.enemy and not Hyperspace.ships.enemy.bDestroyed then tele.chargeLevel = 0 end
    state.lendCalm, state.lendDrag = 0, nil
    pcall(function() Hyperspace.Sounds:PlaySoundMix("teleport", -1, false) end)
    more.count("helps")
end

function more.recall()
    for _, r in pairs(state.lent) do r.recall = true end
end

-- Ours over there
function more.syncLent(ship, peer)
    local any = false
    for slot, r in pairs(state.lent) do
        local crew = more.ownById(ship, r.id)
        local back = peer and peer.words[more.LENT_BACK + slot] or 0
        local seen = back & 0xFFFF == r.number
        local final = seen and (back & (1 << 30)) ~= 0
        local hp = (back >> 16) & 0x3FFF
        r.age = r.age + Hyperspace.FPS.SpeedFactor / 16
        if not crew or not isAlive(crew) then state.lent[slot] = nil
        elseif seen and hp == 0 then -- died there
            state.lent[slot] = nil
            more.setHealth(crew, 0)
        elseif not peer or final or (r.seen and not seen) or (not r.seen and r.age > 10) then
            state.lent[slot] = nil
            if seen then more.setHealth(crew, hp / 10) end
            more.comeBack(ship, crew)
        else
            if seen then r.seen = true; more.setHealth(crew, hp / 10) end
            state.lendSpecial[r.id] = more.LENT
            if crew.x > -1000 then more.hideOwn(crew) end
            any = true
        end
    end
    if not any then state.lendDrag, state.lendCalm = nil, 0; return end
    if more.intruders(readShip(peer)) then state.lendCalm = 0
    else
        state.lendCalm = state.lendCalm + Hyperspace.FPS.SpeedFactor / 16
        if state.lendCalm > more.LEND_CALM then more.recall() end
    end
end

-- Theirs here
function more.syncLentHere(ship, peer)
    state.lentBack, state.lentHereIds = {}, {}
    for slot = 0, more.LEND_SLOTS - 1 do
        local at = more.LEND + slot * more.LEND_WORDS
        local word = peer and peer.words[at] or 0
        local number, order = word & 0xFFFF, (word >> 16 & 255) - 1
        if order >= ship.ship.vRoomList:size() then order = -1 end
        local r = state.lentHere[slot]
        if r and r.number ~= number and r.final then state.lentHere[slot], r = nil, nil end
        if r and r.number ~= number then
            local crew = more.ownById(ship, r.id)
            if crew and isStandIn(crew) then crew:SetOutOfGame() end
            more.forgetHelper(r.id)
            state.lentHere[slot], r = nil, nil
        end
        -- A recall closes this visit. Repeat the final health until the
        -- sender retires the visit, even when the last reply was dropped.
        local recalling = (word & (1 << 25)) ~= 0
        if number > 0 and not r and recalling then
            r = {number = number, final = number | (peer.words[2055 + slot] << 16) | (1 << 30)}
            state.lentHere[slot] = r
        end
        if number > 0 and not r then
            local room = order
            if room < 0 then -- next to the first intruder
                local list = ship.vCrewList
                for i = 0, list:size() - 1 do
                    if room < 0 and list[i].iShipId == 1 and list[i].currentShipId == 0 and isAlive(list[i]) then room = int(list[i].iRoomId) end
                end
            end
            local name = unpackText(peer.words, at + 1 + more.LEND_RACE, more.LEND_NAME)
            local crew = ship:AddCrewMemberFromString(more.STAND_IN .. name, unpackText(peer.words, at + 1, more.LEND_RACE), false,
                math.max(room, 0), false, word >> 24 & 1 == 1)
            if crew then
                more.registerHelper(crew, BOARDERS + slot)
                more.setHealth(crew, math.max(0.1, peer.words[2055 + slot] / 10))
                r = {number = number, id = int(crew.extend.selfId)}
                state.lentHere[slot] = r
            end
        end
        if r and r.final then
            state.lentBack[slot] = r.final
        elseif r then
            local crew = more.ownById(ship, r.id)
            state.lentHereIds[r.id] = slot
            if crew and isAlive(crew) then
                state.lendSpecial[r.id] = more.LENT_HERE
                if order >= 0 and (r.order ~= order or (r.age or 0) > 120 and int(crew.iRoomId) ~= order) then
                    local free = ship.ship:GetAvailableRoomSlot(order, false)
                    crew:MoveToRoom(order, free >= 0 and free or 0, free < 0)
                    r.order, r.age = order, 0
                end
                r.age = (r.age or 0) + 1
                state.lentBack[slot] = number | math.max(1, int(crew.health.first * 10)) << 16
            else state.lentBack[slot] = number end
            if recalling then
                r.final = state.lentBack[slot] | (1 << 30)
                state.lentBack[slot] = r.final
                if crew and isStandIn(crew) then crew:SetOutOfGame() end
                more.forgetHelper(r.id)
                state.lendSpecial[r.id], state.lentHereIds[r.id] = nil, nil
                r.id = nil
            end
        end
    end
end

function more.syncLending(ship)
    state.lendSpecial = {}
    local peer = together() and state.peer or nil
    more.syncLent(ship, peer)
    more.syncLentHere(ship, peer)
    -- After loading a saved game, or if something went wrong: nobody of ours stays hidden
    local list = ship.vCrewList
    for i = 0, list:size() - 1 do
        local crew = list[i]
        if crew.iShipId == 0 and crew.currentShipId == 0 and crew.x < -1000 and isAlive(crew) and not state.lendSpecial[int(crew.extend.selfId)] then more.comeBack(ship, crew) end
    end
end

function more.publishLending(words)
    for slot, r in pairs(state.lent) do
        local at = more.LEND + slot * more.LEND_WORDS
        words[2055 + slot] = r.hp
        words[at] = r.number | (r.recall and (1 << 25) or 0) | (r.order and r.order + 1 or 0) << 16 | r.male << 24
        packText(words, at + 1, r.race, more.LEND_RACE)
        packText(words, at + 1 + more.LEND_RACE, r.name, more.LEND_NAME)
    end
    for slot, value in pairs(state.lentBack) do words[more.LENT_BACK + slot] = value end
end

-- Inside the large view
function more.markLent(slot, x, y)
    local selected = state.lent[slot] and state.lent[slot].selected
    local color = Graphics.GL_Color(0.3, 1, 0.4, selected and 1 or 0.45)
    Graphics.CSurface.GL_DrawRectOutline(x - 15, y - 17, 30, 34, color, selected and 3 or 2)
end
function more.markOrders(ship)
    for slot, r in pairs(state.lent) do
        local room = r.order and ship.rooms[r.order + 1]
        if room then
            local strong = r.selected
            Graphics.CSurface.GL_DrawRectOutline(room.x + 2, room.y + 2, room.w - 4, room.h - 4, Graphics.GL_Color(0.3, 1, 0.4, strong and 0.9 or 0.35), 2)
        end
    end
end

-- Right-aligned in the large view; wider for a longer text
function more.buttonPlace(text)
    if not state.viewLarge then
        local p = viewPlace()
        return {p[1] + 5, p[2] + p[4] - 28, p[3] - 10, 23}
    end
    local b = more.LEND_BUTTON
    local w = math.max(b[3], ui.width(ui.TEXT, text) + 20)
    return {b[1] + b[3] - w, b[2], w, b[4]}
end

function more.lendButton()
    local ship = Hyperspace.ships.player
    if not state.linked or state.busy or Hyperspace.App.gui.menu_pause or not ship then return nil end
    local revive, ready = more.reviveButton()
    if not state.viewLarge then
        if not revive then return nil end
        if viewPlace()[3] < 220 then return ready and "REVIVE ALLY" or "ALLY disabled", ready, true end
        if not ready then return more.atStore() and "Disabled - check ALLY" or "Disabled - find a store", false, true end
    end
    if state.viewLarge and next(state.lent) then return "CALL BACK", true end
    if revive then return revive, ready, true end
    local crew, why = more.lendable(ship)
    if crew then return "SEND " .. #crew .. " CREW", true end
    return why, false
end

function more.drawLend()
    if state.viewLarge and state.linked and next(state.lent) and not Hyperspace.App.gui.menu_pause then
        local drag, mouse = state.lendDrag, Hyperspace.Mouse.position
        if drag then
            local x, y = math.min(mouse.x, drag.x), math.min(mouse.y, drag.y)
            local w, h = math.abs(mouse.x - drag.x), math.abs(mouse.y - drag.y)
            if w + h > 4 then
                Graphics.CSurface.GL_DrawRect(x, y, w, h, Graphics.GL_Color(0.25, 1, 0.45, 0.12))
                Graphics.CSurface.GL_DrawRectOutline(x, y, w, h, Graphics.GL_Color(0.35, 1, 0.45, 1), 1)
            end
        end
        ui.button(604, 96, 80, 22, "CLOSE")
    else state.lendDrag = nil end
    local text, active = more.lendButton()
    if not text then return end
    local b = more.buttonPlace(text)
    if active then
        ui.button(b[1], b[2], b[3], b[4], text)
        if state.viewLarge and next(state.lent) then
            local hint = "Click or drag to select    Right-click to move"
            ui.print(ui.SMALL, b[1] + b[3] - ui.width(ui.SMALL, hint), b[2] + 28, hint, ui.YELLOW)
        end
    elseif not state.viewLarge then ui.tab(b[1], b[2], b[3], b[4], ui.SMALL, text, ui.YELLOW)
    else ui.print(ui.SMALL, b[1] + b[3] - ui.width(ui.SMALL, text), b[2] + 4, text, ui.YELLOW) end
end

-- Returns true if the click was for the crew who help
function more.clickLend(x, y)
    local text, active, revive = more.lendButton()
    if not text then return false end
    local b = more.buttonPlace(text)
    if (active or state.viewLarge) and x >= b[1] and x < b[1] + b[3] and y >= b[2] and y < b[2] + b[4] then
        if active then
            if revive then more.revive(Hyperspace.ships.player)
            elseif next(state.lent) then more.recall() else more.lend(Hyperspace.ships.player) end
        end
        return true
    end
    if not more.boardingView(x, y) then return false end
    if y < 120 then return false end -- click the header to close
    state.lendDrag = {x = x, y = y}
    return true
end

function more.boardingView(x, y)
    return state.viewLarge and state.linked and not state.busy and not Hyperspace.App.gui.menu_pause
        and next(state.lent) and state.viewMap and readShip(state.peer)
        and x >= LARGE[1] and x < LARGE[1] + LARGE[3] and y >= LARGE[2] and y < LARGE[2] + LARGE[4]
end

function more.selectHelpers(x, y)
    local drag, map = state.lendDrag, state.viewMap
    state.lendDrag = nil
    if not drag or not more.boardingView(drag.x, drag.y) then return end
    local single = math.abs(x - drag.x) + math.abs(y - drag.y) <= 4
    local nearest, distance = nil, math.huge
    for _, r in pairs(state.lent) do r.selected = false end
    for i, c in ipairs(readShip(state.peer).crew) do
        local r = state.lent[c.lent]
        if r then
            local shown = state.viewCrew[i]
            if not shown or shown.lent ~= c.lent then shown = c end
            local cx, cy = map.x + (shown.x - map.cx) * map.scale, map.y + (shown.y - map.cy) * map.scale
            if single then
                local d = (x - cx)^2 + (y - cy)^2
                if d < distance and d <= (18 * map.scale)^2 then nearest, distance = r, d end
            elseif cx >= math.min(x, drag.x) and cx <= math.max(x, drag.x)
                and cy >= math.min(y, drag.y) and cy <= math.max(y, drag.y) then r.selected = true end
        end
    end
    if nearest then nearest.selected = true end
end

function more.orderHelpers(x, y)
    local map = state.viewMap
    local sx, sy = (x - map.x) / map.scale + map.cx, (y - map.y) / map.scale + map.cy
    for i, room in ipairs(readShip(state.peer).rooms) do
        if sx >= room.x and sx < room.x + room.w and sy >= room.y and sy < room.y + room.h then
            for _, r in pairs(state.lent) do if r.selected then r.order = i - 1 end end
            return
        end
    end
end
