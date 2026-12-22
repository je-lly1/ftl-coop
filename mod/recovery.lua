---------------------------------------------------------------------------------------
-- Second chance
--
-- While the other player is still flying, lethal damage or loss of the last crew leaves the ship
-- disabled: it cannot fire, and the enemy turns to the other player. At a store, the other player
-- can pay shared scrap to get it going again, with 7 hull and at least 2 crew. The price
-- grows with the sector, and doubles with each revival in the run.
---------------------------------------------------------------------------------------
more.DOWN, more.REVIVE_ASKED, more.REVIVE_DONE = 2052, 2053, 2054

function more.peerDown() return state.linked and state.peer.words[more.DOWN] == 1 end

-- May this game go down now rather than be destroyed?
function more.mayGoDown()
    if state.down then return true end
    if state.lost then return false end -- already destroyed
    local ally = state.linked and readShip(state.peer)
    return ally and not ally.lost and ally.hull > 0 and not more.peerDown() or false
end

-- Called with our own ship as damage lands; nil damage means it has landed already
-- Fires and sabotage can deal hull damage without a projectile callback.
-- Keep a small buffer so the engine never sees zero between updates.
more.DISABLED_HULL, more.REVIVE_HULL = 3, 7
function more.hullLoss(ship, point, damage)
    local n = damage.iDamage
    if not damage.bHullBuster or not point then return n end
    local rooms = ship.ship.vRoomList
    for i = 0, rooms:size() - 1 do
        local rect = rooms[i].rect
        if point.x >= rect.x and point.x < rect.x + rect.w and point.y >= rect.y and point.y < rect.y + rect.h then
            return ship:GetSystemInRoom(i) and n or n * 2
        end
    end
    return n
end
function more.keepAfloat(ship, damage, point)
    if ship.iShipId ~= 0 or not more.mayGoDown() then return end
    local hull = ship.ship.hullIntegrity
    if damage then
        if hull.first <= more.hullLoss(ship, point, damage) then
            damage.iDamage = damage.bHullBuster and 0 or math.max(0, int(hull.first) - more.DISABLED_HULL)
            hull.first = more.DISABLED_HULL + damage.iDamage
            more.goDown()
        end
    elseif hull.first <= 0 then hull.first = more.DISABLED_HULL; more.goDown() end
end

function more.goDown()
    if state.down then return end
    state.down = true
    local v = Hyperspace.playerVariables
    v.coop_down, v.coop_episode = 1, (v.coop_episode or 0) + 1
    state.news, state.newsTime = "Your ship is disabled. ALLY can get it going again at a store", 12
end

-- Count our people even while mind controlled, lent or boarding. Visiting
-- helpers and drones cannot keep our run alive.
function more.survivors(ship)
    local total, last, cloning = 0, nil, false
    for _, where in ipairs{ship, Hyperspace.ships.enemy} do
        local list = where.vCrewList
        for i = 0, list:size() - 1 do
            local c = list[i]
            if c.iShipId == 0 and not c:IsDrone() and not isStandIn(c) then
                if isAlive(c) then total, last = total + 1, c
                elseif c.clone_ready then cloning = true end
            end
        end
    end
    return total, last, cloning
end

function more.rescueCrew(ship)
    local app, run = Hyperspace.App, state.run
    if not run or ship.iShipId ~= 0 or not app.world.bStartedGame or app.world.bLoadingGame
        or app.menu.shipBuilder.bOpen or state.lost or not (state.linked or state.down) then return end
    local count, last, cloning = more.survivors(ship)
    if count > 0 then
        run.hadCrew, run.lastCrew, run.absent = true, last and int(last.extend.selfId), 0
        -- Keep a pilot alive for the trip to the store.
        if state.down and count == 1 and last.currentShipId == 0 and last.x >= 0 and last.health.first < last.health.second / 2 then
            last:DirectModifyHealth(last.health.second / 2 - last.health.first)
        end
        return
    end
    if not run.hadCrew or not more.mayGoDown() then return end
    -- A death is actionable immediately. During teleportation the last
    -- living crew member may be absent from both ship lists for a moment.
    local knownDead = false
    for _, where in ipairs{ship, Hyperspace.ships.enemy} do
        local c = more.ownById(where, run.lastCrew)
        if c and not isAlive(c) then knownDead = true end
    end
    if not knownDead and not cloning then
        run.absent = (run.absent or 0) + 1
        if run.absent <= 30 then return end
    end
    local bay = ship.cloneSystem
    if bay and bay:GetEffectivePower() > 0 and (cloning or bay.clone or
        (Hyperspace.CrewFactory and Hyperspace.CrewFactory:GetCloneReadyList(true):size() > 0)) then return end
    local pilot = ship:HasSystem(6) and ship:GetSystem(6)
    if ship:AddCrewMemberFromString("Rescue", "human", false, pilot and int(pilot.roomId) or 0, true, true) then
        more.goDown()
        ship.ship.hullIntegrity.first = more.DISABLED_HULL
    end
end

function more.revivePrice()
    local level = int(Hyperspace.App.world.starMap.worldLevel) + 1
    return (40 + 10 * level) * 2 ^ more.statsRevives()
end
function more.statsRevives() return math.tointeger(Hyperspace.playerVariables.coop_revives) or 0 end

function more.atStore()
    if state.storeBeacon then return true end
    local ok, store = pcall(function() return Hyperspace.App.world.starMap.currentLoc.event.store end)
    return ok and store == true
end

-- What the revive button says, and whether it works now
function more.reviveButton()
    if not more.peerDown() or state.down then return nil end
    if not together() then return "Meet ALLY at a store to revive", false end
    if state.reviveAsked and state.reviveAsked > (state.peer.words[more.REVIVE_DONE] or 0) then return "Reviving ALLY...", false end
    local price = int(more.revivePrice())
    if not more.atStore() then return "ALLY disabled: revive at a store, " .. price .. " scrap", false end
    if Hyperspace.ships.player.currentScrap < price then return "Revive ALLY: needs " .. price .. " scrap", false end
    return "REVIVE ALLY: " .. price .. " SCRAP", true
end

function more.revive(ship)
    local text, active = more.reviveButton()
    if not active then return end
    ship:ModifyScrapCount(-int(more.revivePrice()), false)
    Hyperspace.playerVariables.coop_revives = more.statsRevives() + 1
    state.reviveAsked = math.max(state.reviveAsked or 0, state.peer.words[more.REVIVE_DONE] or 0) + 1
    local v = Hyperspace.playerVariables
    v.coop_request, v.coop_for = state.reviveAsked, state.peer.episode
end

function more.syncDown(ship)
    local vars = Hyperspace.playerVariables
    if state.down == nil then state.down = math.tointeger(vars.coop_down) == 1 end -- a saved game
    state.reviveDone = state.reviveDone or math.tointeger(vars.coop_revived) or 0
    if not state.down then more.keepAfloat(ship) end
    more.rescueCrew(ship)
    if not state.down then return end
    if (vars.coop_episode or 0) <= 0 then vars.coop_episode = 1 end
    local hull = ship.ship.hullIntegrity
    if hull.first < more.DISABLED_HULL then hull.first = more.DISABLED_HULL end
    -- Asked to get going again
    local asked = state.linked and state.peer.words[more.REVIVE_ASKED] or 0
    if asked > state.reviveDone and state.peer.reviveFor == vars.coop_episode then
        state.reviveDone, state.down = asked, false
        vars.coop_down, vars.coop_revived = 0, asked
        -- Preserve any repairs the player already paid for at the store.
        hull.first = math.max(hull.first, math.min(more.REVIVE_HULL, hull.second))
        local crew = more.survivors(ship)
        for _ = crew + 1, 2 do ship:AddCrewMemberFromString("", "human", false, 0, true, math.random() < 0.5) end
        state.news, state.newsTime = "ALLY got your ship going again", 10
        return
    end
    -- Nobody left to come for us
    local ally = state.linked and readShip(state.peer)
    if ally and (ally.lost or ally.hull <= 0 or more.peerDown()) then
        state.down, vars.coop_down = false, 0
        hull.first = 0
        return
    end
    if state.newsTime <= 0 then state.news, state.newsTime = "Your ship is disabled. ALLY can get it going again at a store", 1 end
    -- Disabled: weapons do not charge
    local weapons = ship:HasSystem(3) and ship:GetWeaponList()
    for i = 0, weapons and weapons:size() - 1 or -1 do weapons[i].cooldown.first = 0 end
end

function more.publishDown(words)
    words[more.DOWN] = state.down and 1 or 0
    local v = Hyperspace.playerVariables
    words[X.episode], words[X.reviveFor] = math.tointeger(v.coop_episode) or 0, math.tointeger(v.coop_for) or 0
    words[more.REVIVE_ASKED] = state.reviveAsked or 0
    words[more.REVIVE_DONE] = state.reviveDone or 0
end
