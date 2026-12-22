---------------------------------------------------------------------------------------
-- Scrap
---------------------------------------------------------------------------------------
-- Reconnect preserves contributions. Continue needs a matching baseline
-- from both current sessions, held stable until the peer sees it.
function more.linkRun(ship, peer)
    local r, v = state.run, Hyperspace.playerVariables
    if not r.savedPlace then r.savedPlace = math.tointeger(v.coop_place) or 0 end
    r.generation = r.generation or math.tointeger(v.coop_gen) or 0
    if not peer or not peer.inRun or peer.session <= 0 then return false end
    if r.partner == peer.session then return true end
    if r.offerTo ~= peer.session then
        r.offerTo, r.origin = peer.session, r.generation
        r.initial = int(ship.currentScrap) - (math.tointeger(v.coop_debt) or 0)
        r.reload = not r.newGame or r.partner ~= nil
        r.previousPlace = r.partner and (math.tointeger(v.coop_place) or 0) or r.savedPlace
    end
    if peer.echo ~= state.session then return false end
    if r.reload ~= (peer.loaded == 1) or r.origin ~= peer.origin or
        (r.reload and (r.initial ~= peer.initial or r.previousPlace ~= peer.checkpoint)) then
        r.mismatch = true
        return false
    end
    r.mismatch = nil
    if r.reload then
        r.newGame, r.change, r.start, r.lastSeen = false, 0, r.initial, ship.currentScrap
        state.travel, state.votePoints, state.vote, box[CLICK] = nil, {}, 0, 0
        state.goNumber, state.goDone, state.committed, state.accepted = 0, 0, 0, 0
        state.proposal, state.goFrom, state.goTarget = nil, 0, 0
    end
    local host = box[ROLE] == HOST
    r.generation = 1 + (hash(table.concat({r.origin, host and state.session or peer.session,
        host and peer.session or state.session}, "/")) & 0xFFFFFF)
    v.coop_gen, r.partner = r.generation, peer.session
    return true
end

local function syncScrap(ship)
    local run = state.run
    if not run.lastSeen then
        run.start, run.lastSeen = ship.currentScrap, ship.currentScrap
        if not run.newGame and box[ROLE] == HOST then
            run.start = run.start - (math.tointeger(Hyperspace.playerVariables.coop_debt) or 0)
        end
    end
    local change = ship.currentScrap - run.lastSeen
    local bonus = more.veteranBonus(change) -- see "Difficulty"
    if bonus > 0 then
        ship:ModifyScrapCount(bonus, false)
        change = change + bonus
    end
    -- Only refund the selected option's advertised charge, once both
    -- games have seen that debit. A free answer never arms a refund.
    local pay = state.payment
    if pay then
        if change < 0 and not pay.debited then
            if change == -pay.cost then pay.debited = true else state.payment = nil end
        end
        if pay.debited and box[ROLE] == GUEST and state.linked and state.peer.paid == pay.id then
            change, state.payment = change + pay.cost, nil
        elseif not Hyperspace.App.gui.choiceBox.bOpen then
            pay.left = pay.left - 1
            if pay.left <= 0 then state.payment = nil end
        end
    end
    run.spending = change < 0 and 120 or math.max(0, (run.spending or 0) - 1)
    run.change = run.change + change
    if state.linked then
        -- Both players can spend the last scrap at the same moment. The total then goes
        -- below zero: show 0 and let the next income pay it off.
        local balance = scrapTotal() + state.peer.scrap
        run.debt = math.max(0, -balance)
        Hyperspace.playerVariables.coop_debt = run.debt
        local target = math.max(0, balance)
        if target ~= ship.currentScrap then
            ship:ModifyScrapCount(target - ship.currentScrap, false)
        end
    end
    run.lastSeen = ship.currentScrap
end
