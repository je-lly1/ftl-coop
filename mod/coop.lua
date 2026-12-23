-- FTL co-op prototype: two games, one ship each, fighting the same enemy.
-- Shared: run seed, scrap, pause, and the enemy: hull, shields, systems, crew, fires, breaches and
-- attacks, which go to one player at a time. Each player also sees the other's shots, boarders, ship
-- and story choices. Jumps and answers during a fight, such as to a surrender, need both players. They can send each other crew, supplies and cargo.
--
-- Scripts have no network or file access, so this one keeps a block of integers in
-- memory that the FtlCoop bridge finds by its magic numbers. The layout must match
-- src/Bridge.cs. Each side publishes running totals, never events: applying the same
-- frame twice, or missing some, always ends in the same state. Shots are the exception;
-- the last few are repeated in every frame and carry a number, so each is shown once.

---------------------------------------------------------------------------------------
-- Layout
---------------------------------------------------------------------------------------
local MAGIC = {0x46544C43, 0x4F4F5031, 0x5AC35AC3, 0x1D2E3F40}
local VERSION = 9
local WORDS = 4192
local OUT, ROLE, CONNECTED, PEER = 8, 2096, 2097, 2104
local PING, JITTER = 2098, 2099 -- milliseconds, measured by the bridge
local CLICK = 2100 -- local request, x, y. Negative moves only, positive confirms, zero cancels.
local FRAME_WORDS = 2088
local HOST, GUEST = 1, 2

-- Single values inside a frame
local F = {
    inRun = 0, seedLo = 1, seedHi = 2, offerLo = 3, offerHi = 4,
    scrap = 5, encounter = 6, damage = 7, pauseVersion = 8, paused = 9, busy = 10,
    enemyPresent = 11, shield = 12, shieldCharge = 13, pops = 14, popsSeen = 15, superPops = 16,
    shotCount = 17, spending = 18, balance = 19, hullBase = 20, hullNow = 21, healthFlag = 22,
}
-- One word per enemy system
local SYSTEMS = 16
local S = {health = 24, dealt = 40, dealtSeen = 56, ion = 72}
-- The latest shots, each in slot (number % SHOT_SLOTS)
local SHOTS, SHOT_SLOTS, SHOT_WORDS = 88, 32, 22
local SHOT_FIELDS = {"number", "kind", "space", "x", "y", "heading", "targetX", "targetY",
    "target2X", "target2Y", "length", "entryAngle", "fragment", "outcome"}
local OUTCOME_AT, NAME_AT, NAME_WORDS = 13, 14, 8
-- What became of a shot; 0 while it is still on its way
local MISSED, ON_SHIELD, ON_HULL, SHOT_DOWN = 1, 2, 3, 4
local BY_ENEMY = 16 -- added to the kind of shots the enemy fires at the sender

-- The sender's own ship; positions below are relative to SHIP
local SHIP = 792
local V = {
    present = 0, hull = 1, hullMax = 2, shield = 3, shieldMax = 4, super = 5, image = 6, floor = 10, ellipse = 14,
    roomCount = 18, doorCount = 19, crewCount = 20, thrusters = 21, blueprint = 24, imageName = 32, -- thrusters: 2 words
}
local ROOMS_AT, ROOMS = 40, 32 -- two words each
local DOORS_AT, DOORS = 104, 64
local CREW_AT, CREW, CREW_WORDS, CREW_NAME_WORDS, CREW_LAYERS = 168, 20, 10, 5, 3
local NO_SYSTEM = 31
-- Travelling; see "Jumps"
local T = {sector = 1160, location = 1161, vote = 1162, goNumber = 1163, goTarget = 1164, goFrom = 1165, goDone = 1166, sectorAt = 1167}
-- The sender's latest story choices, each in slot (number % CHOICE_SLOTS): number, event, option, text
local CHOICES, CHOICE_SLOTS, CHOICE_WORDS, CHOICE_TEXT_WORDS = 1168, 4, 28, 25
-- Gifts, and what the enemy does; "target" is 1 for the host, 2 for the guest, 0 for no choice
local X = {
    -- Protocol 9. 2055..2058 hold helper health values, 2077..2083 the title menu.
    battle = 2084, strikeTarget = 2085,
    paid = 2063, echo = 2059, origin = 2060, initial = 2061, loaded = 2062,
    revision = 2064, proposed = 2065, accepted = 2066, committed = 2067, generation = 2068,
    episode = 2069, reviveFor = 2070, checkpoint = 2071, proposalId = 2072,
    sectorNumber = 2075, paired = 2076, -- launcher diagnostics only
    advanced = 2073, hangar = 2074, -- 0 unknown, 1 off, 2 on for Advanced Edition
    session = 1280, giftBase = 1281, giftCount = 1282, giftEcho = 1283, giftSeen = 1284, crewTotal = 1285,
    target = 1286, engaged = 1287, volleys = 1288, cloaked = 1289, cloakTime = 1290, escape = 1291, mindControl = 1292,
    acting = 1293, -- the enemy attacks the sender, who has its true weapon charge
    super = 1294, superSeen = 1295, -- Zoltan shield
    -- See "Answers during a fight"
    question = 2000, answerVote = 2001, decided = 2002, answer = 2003, peace = 2004,
    -- See "The rebel fleet": how many changes, then the latest in slots of key and amount
    fleetCount = 2005,
    -- The sender's boarding drones on the enemy, see "Drones": how many, then position and health of each
    drones = 2014,
    strength = 2023, -- how strong the sender's ship is, see chooseTarget
    waitable = 2024, -- 1 if the sender's WAIT button works, see "Waiting"
    strike = 2025, -- support strikes sent, see "Support strike"
}
local CHARGE, WEAPONS = 1296, 8
-- Per room of the enemy: its fires and breaches; those the guest's hits made; how many of these the host has counted
local ROOM_STATE, MADE, MADE_SEEN = 1312, 1344, 1376
local HACKED, LOCKS = 1408, 1424 -- per system of the enemy
-- The enemy's crew, then the sender's boarders
local PEOPLE, ENEMY_CREW, BOARDERS, PERSON_WORDS, RACE_WORDS = 1440, 12, 8, 13, 5
local CREW_DEALT, CREW_SEEN = 1700, 1728 -- the guest's hits on people, in tenths, and what the host has counted
local STAND_INS = 1756 -- number and health of the other player's boarders here
local GIFTS, GIFT_SLOTS, GIFT_WORDS, GIFT_NAME_WORDS = 1776, 6, 28, 10 -- 1944 on: see "Help with events"
local DEAD, ON_ENEMY, ON_HOST, ON_GUEST = 0, 1, 2, 3 -- where someone is
local ALIVE, LOST = 1, 2 -- values of V.present
local LOST_TICKS = 60
local SHIP_TICKS = 3 -- describe the ship again every few ticks only

local LIMIT = 1000000 -- no real value gets near this; frames with larger ones are ignored

-- Projectile:GetType()
local LASER, MISSILE, BOMB, BEAM = 1, 3, 4, 5
-- Systems that also lock themselves after use are left out, as that is not ion damage
local ION_SYSTEMS = {[0] = true, [1] = true, [2] = true, [3] = true, [4] = true, [5] = true, [11] = true, [13] = true}

-- Show the other player's shots slightly late, so their outcome is known on impact. A steady
-- delay of the link affects both alike; only its variation needs extra time.
local SHOT_DELAY, SHOT_DELAY_MAX = 0.1, 0.8
-- Height at which the other player's shots cross the screen, above your own ship, when their
-- ship is not in view (see "The other ship in the background")
local ALLY_Y = -60

local box = Hyperspace.vector_int()
for _ = 1, WORDS do box:push_back(0) end
box[4] = VERSION
for i = 4, 1, -1 do box[i - 1] = MAGIC[i] end -- last, so stale copies from growth never match

if os and os.time then math.randomseed(os.time()) end
-- Fresh per-process salt from the local bridge, including when both Lua
-- VMs start on the same clock tick. No change to a running session on reconnect.
local function newSeed()
    local salt = math.tointeger(box[6]) or 0
    return 1 + ((math.random(1, 0x7FFFFFFE) - 1 + salt * 65537) % 0x7FFFFFFE)
end

local state = {
    offer = newSeed(), offerUsed = false,
    run = nil,          -- scrap bookkeeping for the current run
    strangers = {},     -- intruders who do not belong to the enemy, by id
    encounter = nil,    -- latest enemy; kept after it is gone so the other player still gets the kill
    enemyPresent = false,
    enemyCount = 0,     -- enemies met at this beacon
    enemyPlace = nil,
    newEnemy = false,   -- the game has just built another one
    pauseVersion = 0, paused = false, pauseShown = false, held = false,
    peer = nil, peerChecksum = nil, linked = false,
    written = {},       -- what is in the outgoing frame now
    shotCount = 0, shots = {},   -- own recent shots, by slot
    ownShots = {},      -- own projectiles in flight: selfId -> shot
    incoming = {},      -- the enemy's projectiles that may reach us: selfId -> true
    peerShotCount = nil,-- last of the other player's shots already handled
    waiting = {},       -- the other player's shots about to appear
    ghosts = {},        -- the other player's shots on screen: selfId -> {number, outcome}
    currentGhost = nil, -- set while the game updates one of them
    ship = {}, shipAge = 0, -- own ship as described in the frame
    votePoints = {}, -- raw local pixels for each vote on this map
    lost = false, lostTicks = 0, -- our run is over
    sector = {}, location = -1, -- where we are
    vote = 0, travel = nil, goNumber = 0, goTarget = 0, goFrom = 0, goDone = 0, clicks = 0,
    dialog = nil, choices = {}, choiceCount = 0, -- own story choices
    peerChoices = {}, peerChoiceCount = nil, news = nil, newsTime = 0,
    decided = 0, answer = 0, graceFor = 0, graceTime = 0, -- answers during a fight
    special = {},       -- crew with changed abilities: selfId -> rules
    led = false,        -- the host's game runs the enemy we see
    spared = false,     -- the enemy attacks the other player now
    beforeHit = nil,    -- the enemy before the hit that is being worked out
    droneRooms = {},    -- where our boarding drones are
    session = 0, gifts = {}, giftCount = 0, giftBase = 0, -- sent; the first giftBase have arrived
    giftFrom = nil, giftSeen = 0, giftAsked = nil,
    refundTicks = 0,    -- a shared answer is being paid; see "Answers to a ship"
    fleetCount = 0, fleetSlots = {}, fleetOwn = {}, fleetTaken = {}, fleetFrom = nil, fleetSeen = 0, fleetTexts = {},
    strikeCount = 0, strikeSeen = 0, strikeFrom = nil, strikeCharge = 60, -- see "Support strike" -- see "The rebel fleet"
    viewLarge = false, viewTime = 0, viewCrew = {}, viewInteriors = {},
    lent = {}, lentHere = {}, lentHereIds = {}, lentBack = {}, lendSpecial = {}, lendCalm = 0, lendDrag = nil,
}
local more = {FLEET = 2006, FLEET_SLOTS = 4, DRONES = 2015, DRONE_SLOTS = 4} -- frame places and functions added later, kept in a table as the main chunk is near its limit of locals
FtlCoop = {box = box, state = state, more = more} -- global, so the block is never garbage collected; "more" for tests

---------------------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------------------
local TILE = 35

local function int(x) return math.floor(x + 0.5) end

local function clamp(x, low, high) return math.max(low, math.min(high, int(x))) end

local function hash(text)
    local h = 5381
    for i = 1, #text do h = (h * 33 + text:byte(i)) & 0x7FFFFFFF end
    return h
end

local function checksum(words)
    local h = 17
    for i = 0, FRAME_WORDS - 2 do h = (h * 31 + (words[i] & 0xFFFFFFFF)) & 0x7FFFFFFF end
    return h
end

local function unpackText(words, at, count)
    local bytes = {}
    for i = 0, count * 4 - 1 do
        local b = words[at + i // 4] >> (i % 4 * 8) & 0xFF
        if b == 0 then break end
        bytes[#bytes + 1] = string.char(b)
    end
    return table.concat(bytes)
end

local function packText(words, at, text, count)
    for i = 0, count - 1 do
        local a, b, c, d = text:byte(i * 4 + 1, i * 4 + 4)
        words[at + i] = (a or 0) | (b or 0) << 8 | (c or 0) << 16 | (d or 0) << 24
    end
end

local function decodeShot(words, at)
    local shot = {}
    for i, field in ipairs(SHOT_FIELDS) do shot[field] = words[at + i - 1] end
    shot.weapon = unpackText(words, at + NAME_AT, NAME_WORDS)
    return shot
end

local function encodeShot(words, at, shot)
    for i, field in ipairs(SHOT_FIELDS) do words[at + i - 1] = shot[field] end
    packText(words, at + NAME_AT, shot.weapon, NAME_WORDS)
end

local function readPeer()
    -- The helper can disappear without clearing CONNECTED. Word 5 advances only on valid traffic.
    local beat = box[5]
    if beat ~= state.beat then state.beat, state.beatAge = beat, 0 end
    if beat and beat > 0 then state.beatAge = (state.beatAge or 0) + 1 end
    if box[CONNECTED] ~= 1 or (state.beatAge or 0) > 240 then
        state.peerChecksum = nil
        return nil
    end
    local sum = box[PEER + FRAME_WORDS - 1]
    if state.peer and sum == state.peerChecksum then return state.peer end
    local words = {}
    -- The API hands out floats; integers are needed for the bit operations and as text
    for i = 0, FRAME_WORDS - 1 do words[i] = math.tointeger(box[PEER + i]) end
    -- The bridge may be writing right now; if so keep the previous frame
    if checksum(words) ~= words[FRAME_WORDS - 1] then return state.peer end
    for i = F.scrap, SHOTS - 1 do
        if math.abs(words[i]) > LIMIT and i ~= F.encounter then return state.peer end
    end
    state.peerChecksum = sum
    local peer = {
        words = words,
        inRun = words[F.inRun] == 1,
        seed = words[F.seedLo] | words[F.seedHi] << 16,
        offer = words[F.offerLo] | words[F.offerHi] << 16,
        paused = words[F.paused] == 1, busy = words[F.busy] == 1,
        enemyPresent = words[F.enemyPresent] == 1,
    }
    for _, field in ipairs{"scrap", "encounter", "damage", "pauseVersion", "shield", "shieldCharge",
        "pops", "popsSeen", "superPops", "shotCount"} do peer[field] = words[F[field]] end
    for field, at in pairs(T) do peer[field] = words[at] end
    for field, at in pairs(X) do peer[field] = words[at] end
    return peer
end

-- On a new run both starting amounts go into the pot. A loaded save already holds the
-- shared total on both sides, so only the host's copy counts.
local function scrapTotal()
    local run = state.run
    if not run or not run.lastSeen then return 0 end
    return run.change + ((run.newGame or box[ROLE] == HOST) and run.start or 0)
end

-- @include wallet.lua

---------------------------------------------------------------------------------------
-- The enemy
--
-- Hull only changes through damage, so both sides add up both totals. Shields recharge and
-- systems get repaired, so for those the host's copy is the reference: the host applies the
-- guest's hits and reports how many it has counted ("seen"); the guest shows the host's value
-- minus its own hits that the host has not counted yet.
---------------------------------------------------------------------------------------
local function encounterKey(seed, enemy)
    local map = Hyperspace.App.world.starMap
    local loc = map.currentLoc
    local place = table.concat({seed, map.worldLevel, math.floor(loc.loc.x), math.floor(loc.loc.y), loc.visited}, "/")
    state.enemyCount = place == state.enemyPlace and state.enemyCount + 1 or 1
    state.enemyPlace = place
    return hash(place .. "/" .. state.enemyCount .. "/" .. enemy.myBlueprint.blueprintName)
end

-- The flagship has several artillery systems, all with the same id; asked for that id, the game
-- returns the last one. The further ones take the places of systems the flagship does not have:
-- battery, clone bay and weapons.
local eachSystem
do
local ARTILLERY, ARTILLERY_PLACES = 11, {[0] = 11, 12, 13, 3}
function eachSystem(enemy, visit)
    for id = 0, SYSTEMS - 1 do
        if id ~= ARTILLERY and enemy:HasSystem(id) then
            local system = enemy:GetSystem(id)
            if system then visit(id, system) end
        end
    end
    if not enemy:HasSystem(ARTILLERY) then return end
    local guns = enemy.artillerySystems
    for i = 0, math.min(int(guns:size()) - 1, #ARTILLERY_PLACES) do
        local place = ARTILLERY_PLACES[i]
        if i == 0 or not enemy:HasSystem(place) then visit(place, guns[i]) end
    end
end
end

local function canBeIoned(system) return ION_SYSTEMS[int(system:GetId())] end

local function shieldPower(enemy)
    local system = enemy.shieldSystem
    return system and system.shields.power, system and system.shields
end

local function startEncounter(seed, enemy)
    local key = encounterKey(seed, enemy)
    local fight = (hash(state.enemyPlace .. "/fight/" .. state.enemyCount) & 0xFFFFFF) + 1
    local boost = more.toughen(key, enemy, fight) -- see "Difficulty"; before the hull is read
    local hull = enemy.ship.hullIntegrity
    local e = {
        key = key, fight = fight, boost = boost, start = hull.first, lastSeen = hull.first, dealt = 0,
        shield = 0, shieldCharge = 0, pops = 0, popsSeen = 0, super = 0, superPops = 0, superPopsSeen = 0,
        systems = {}, met = false,
        hits = {hull = 0, systems = {}}, -- by our own shots since the last tick, while the host's game leads
        people = {}, boarders = {}, standIns = {}, orders = {}, strays = {}, crewDealt = {}, crewSeen = {}, rooms = {},
        target = 0, turns = 0, turnTime = 0, turnStart = 0, volleys = 0, engaged = false, charge = {}, locks = {}, locked = {},
        cloaked = 0, cloakTime = 0, escape = 0, mindControl = 0, hacked = {}, hackedByAlly = {},
    }
    eachSystem(enemy, function(id, system)
        local health = int(system.healthState.first)
        e.systems[id] = {health = health, dealt = 0, dealtSeen = 0, ion = 0, ionSeen = 0, lock = int(system.iLockCount)}
    end)
    state.encounter = e
    log("[coop] encounter " .. e.key .. " " .. enemy.myBlueprint.blueprintName .. " hull " .. hull.first .. "/" .. hull.second ..
        (boost and " boost " .. boost.name .. (boost.vet and " veteran " .. boost.vet or "") .. (boost.restored and " restored" or "") or ""))
end

-- Our own boarding drones have no stand-in, so what happens where they are counts as our doing
local function findDrones(enemy)
    local rooms, list = {}, enemy.vCrewList
    for i = 0, list:size() - 1 do
        local crew = list[i]
        if crew.iShipId == 0 and crew:IsDrone() and not crew.bDead then rooms[int(crew.iRoomId)] = true end
    end
    return rooms
end

local function syncHull(e, enemy, shared)
    local hull = enemy.ship.hullIntegrity
    local counted = state.led and not next(state.droneRooms)
    e.dealt = e.dealt + (counted and e.hits.hull or e.lastSeen - hull.first)
    e.hits.hull = 0
    if shared then
        local target = math.max(0, math.min(hull.second, e.start - e.dealt - state.peer.damage))
        if target < hull.first then
            enemy:DamageHull(hull.first - target, true)
        elseif target > hull.first and hull.first > 0 then
            hull.first = target -- the other player's copy was repaired
        end
    end
    e.lastSeen = hull.first
    if e.boost then
        local vars = Hyperspace.playerVariables
        if math.tointeger(vars.coop_key) == (e.key & 0xFFFFFF) then
            vars.coop_hull_max, vars.coop_hull_now = int(hull.second), int(hull.first)
        end
    end
end

local function syncShields(e, enemy, shared)
    local power, shields = shieldPower(enemy)
    if not power then return end
    if shared then
        local peer = state.peer
        if box[ROLE] == HOST then
            local new = peer.pops - e.popsSeen
            if new > 0 then power.first = math.max(0, power.first - new) end
            e.popsSeen = peer.pops
        elseif peer.enemyPresent then
            local target = math.max(0, peer.shield - (e.pops - peer.popsSeen))
            if power.first ~= target then power.first = target end
            if math.abs(shields.charger - peer.shieldCharge / 10) > 0.3 then shields.charger = peer.shieldCharge / 10 end
        end
        -- The flagship renews its Zoltan shield
        if box[ROLE] == HOST or not peer.enemyPresent then
            local new = peer.superPops - e.superPopsSeen
            if new > 0 then power.super.first = math.max(0, power.super.first - new) end
            e.superPopsSeen = peer.superPops
        else
            local target = math.max(0, peer.super - (e.superPops - peer.superSeen))
            if power.super.first ~= target then
                power.super.first, power.super.second = target, math.max(target, power.super.second)
            end
            e.superPopsSeen = peer.superPops
        end
    end
    e.shield, e.shieldCharge, e.super = int(power.first), int(shields.charger * 10), int(power.super.first)
end

local function syncSystems(e, enemy, shared)
    eachSystem(enemy, function(id, system)
        local s = e.systems[id]
        if not s then return end
        local health = int(system.healthState.first)
        local counted = state.led and not state.droneRooms[int(system.roomId)]
        s.dealt = s.dealt + (counted and (e.hits.systems[id] or 0) or math.max(0, s.health - health))
        e.hits.systems[id] = nil
        local lock = int(system.iLockCount)
        if canBeIoned(system) and lock > s.lock and s.lock >= 0 then s.ion = s.ion + lock - s.lock end
        if shared then
            local words = state.peer.words
            local target = health
            if box[ROLE] == HOST then
                target = health - (words[S.dealt + id] - s.dealtSeen)
                s.dealtSeen = words[S.dealt + id]
            elseif state.peer.enemyPresent then
                target = words[S.health + id] - (s.dealt - words[S.dealtSeen + id])
            end
            target = math.max(0, math.min(int(system.healthState.second), target))
            if target ~= health then system:AddDamage(health - target) end -- negative repairs
            local ion = words[S.ion + id] - s.ionSeen
            if ion > 0 and canBeIoned(system) then system:IonDamage(ion) end
            s.ionSeen = words[S.ion + id]
        end
        s.health, s.lock = int(system.healthState.first), int(system.iLockCount)
    end)
end

---------------------------------------------------------------------------------------
-- People on the enemy ship
--
-- The host's game runs the enemy ship. In the guest's game its crew are puppets: they go where
-- the host's crew go and have their health. Each player's boarders appear in the other game as
-- stand-ins, so they really fight there; the host decides how those fights end.
-- Enemy crew who board one player are hidden in the other game. They cannot simply be taken away,
-- or that game would think the enemy has no crew left.
---------------------------------------------------------------------------------------
local isStandIn, isAlive, noteStrangers, removeStandIns, syncPeople, syncRooms, syncAttack, syncCloak, syncHacking, syncEscape, publishEnemy, beforeHit, afterHit, USED_STATS
do

local STAND_IN = "ALLY-" -- display only. Never infer ownership from a name.
local MISSING_TICKS = 30 -- someone being teleported is on neither ship for a moment

local STAT = Hyperspace.CrewStat
local PUPPET = {[STAT.NO_AI] = true, [STAT.REPAIR_SPEED_MULTIPLIER] = 0, [STAT.SABOTAGE_SPEED_MULTIPLIER] = 0}
local BOARDER = {[STAT.SABOTAGE_SPEED_MULTIPLIER] = 0} -- the stand-in at the host does the work
local ALLY_HERE = {[STAT.NO_AI] = true, [STAT.CONTROLLABLE] = false, [STAT.NO_SLOT] = true, [STAT.NO_CLONE] = true,
    [STAT.CAN_TELEPORT] = false, [STAT.NO_WARNING] = true}
local ALLY_PUPPET = {[STAT.REPAIR_SPEED_MULTIPLIER] = 0, [STAT.SABOTAGE_SPEED_MULTIPLIER] = 0}
for stat, value in pairs(ALLY_HERE) do ALLY_PUPPET[stat] = value end
-- Only the host resolves hand-to-hand and ranged crew combat on the enemy
-- ship. A lethal local blow on the guest can otherwise award salvage before
-- the next host health update. Keep animations and projectile damage active.
for _, rules in ipairs{PUPPET, BOARDER, ALLY_PUPPET} do
    rules[STAT.DAMAGE_MULTIPLIER], rules[STAT.RANGED_DAMAGE_MULTIPLIER] = 0, 0
end
local HIDDEN = {[STAT.NO_AI] = true, [STAT.VALID_TARGET] = false, [STAT.CAN_FIGHT] = false, [STAT.CAN_MAN] = false,
    [STAT.CAN_REPAIR] = false, [STAT.CAN_SABOTAGE] = false, [STAT.CAN_TELEPORT] = false, [STAT.CAN_SUFFOCATE] = false,
    [STAT.CAN_BURN] = false, [STAT.ALL_DAMAGE_TAKEN_MULTIPLIER] = 0}
-- See "Helping aboard": your crew while they are on the other ship, and the other player's here
local LENT = {[STAT.CONTROLLABLE] = false}
for stat, value in pairs(HIDDEN) do LENT[stat] = value end
local LENT_HERE = {[STAT.NO_AI] = true, [STAT.CONTROLLABLE] = false, [STAT.NO_SLOT] = true, [STAT.NO_CLONE] = true,
    [STAT.CAN_TELEPORT] = false}
more.LENT, more.LENT_HERE, more.STAND_IN = LENT, LENT_HERE, STAND_IN
USED_STATS = {}
for _, rules in ipairs{PUPPET, BOARDER, ALLY_PUPPET, HIDDEN, LENT, LENT_HERE} do for stat in pairs(rules) do USED_STATS[stat] = true end end

-- Only IDs registered at creation are temporary. On Continue require
-- matching ID, name, race and ship. Preserve any ambiguous crew.
function more.helperKey(crew)
    return 1 + (hash(crew:GetLongName() .. "/" .. crew.species .. "/" .. int(crew.currentShipId)) & 0xFFFFFF)
end
function more.registerHelper(crew, slot)
    local id = int(crew.extend.selfId)
    state.helpers[id] = slot
    local v = Hyperspace.playerVariables
    v["coop_helper" .. slot], v["coop_mark" .. slot] = id, more.helperKey(crew)
end
function more.forgetHelper(id)
    local slot = state.helpers[id]
    if slot then
        local v = Hyperspace.playerVariables
        v["coop_helper" .. slot], v["coop_mark" .. slot] = 0, 0
        state.helpers[id] = nil
    end
end
function isStandIn(crew) return state.helpers[int(crew.extend.selfId)] ~= nil end
function more.cleanLoadedHelpers(ship)
    if state.run.cleaned then return end
    state.run.cleaned = true
    if state.run.newGame then return end
    local v = Hyperspace.playerVariables
    for slot = 0, BOARDERS + more.LEND_SLOTS - 1 do
        local id = math.tointeger(v["coop_helper" .. slot]) or 0
        if id > 0 then
            for _, where in ipairs{ship, Hyperspace.ships.enemy} do
                local crew = more.ownById(where, id)
                if crew and crew.iShipId == 0 and more.helperKey(crew) == v["coop_mark" .. slot] then
                    crew:SetOutOfGame()
                end
            end
            v["coop_helper" .. slot], v["coop_mark" .. slot] = 0, 0
        end
    end
end

function isAlive(crew) return not crew.bDead and not crew.bOutOfGame and crew.health.first > 0 end

local function setHealth(crew, health)
    if health <= 0 then crew:DirectModifyHealth(-10000)
    elseif math.abs(crew.health.first - health) > 0.05 then crew.health.first = math.min(health, crew.health.second) end
end
more.setHealth = setHealth

-- Intruders left from an earlier enemy are that player's own trouble, not crew of the next one
function noteStrangers()
    state.strangers = {}
    local ship = Hyperspace.ships.player
    local list = ship and ship.vCrewList
    for i = 0, list and list:size() - 1 or -1 do
        local crew = list[i]
        if crew.iShipId == 1 and not crew:IsDrone() then state.strangers[int(crew.extend.selfId)] = true end
    end
end

-- Pointers to crew do not stay valid, so everyone is looked up again in each tick
local function findPeople(enemy)
    local people = {}
    for _, ship in ipairs{Hyperspace.ships.player, enemy} do
        local list = ship.vCrewList
        for i = 0, list:size() - 1 do
            local crew = list[i]
            if isAlive(crew) and not crew:IsDrone() then
                local id = int(crew.extend.selfId)
                if crew.currentShipId ~= 0 then state.strangers[id] = nil end
                if not state.strangers[id] then people[id] = crew end
            end
        end
    end
    return people
end

local function sortedIds(people, wanted)
    local ids = {}
    for id, crew in pairs(people) do if wanted(crew, id) then ids[#ids + 1] = id end end
    table.sort(ids)
    return ids
end

local function describePerson(r, crew)
    local goal = crew.finalGoal
    local settled = goal.roomId < 0 or goal.slotId < 0
    r.room = int(settled and crew.iRoomId or goal.roomId)
    r.slot = int(settled and crew.currentSlot.slotId or goal.slotId)
    r.health = math.max(1, int(crew.health.first * 10))
    if not r.race or r.race == "" then
        r.race, r.name, r.male = crew.species, crew:GetLongName(), crew.blueprint.male and 1 or 0
    end
end

local function writePerson(words, at, r)
    words[at], words[at + 1], words[at + 2] = r.number, r.where, r.health or 1
    words[at + 3] = clamp(r.room or 0, 0, 255) | clamp(r.slot or 0, 0, 15) << 8 | (r.male or 0) << 12
    packText(words, at + 4, r.race or "", RACE_WORDS)
    packText(words, at + 4 + RACE_WORDS, r.name or "", PERSON_WORDS - 4 - RACE_WORDS)
end

local function readPerson(at)
    local words = state.peer.words
    if words[at] == 0 then return nil end
    local place = words[at + 3]
    return {number = words[at], where = words[at + 1], health = words[at + 2], room = place & 255, slot = place >> 8 & 15, male = place >> 12 & 1 == 1,
        race = unpackText(words, at + 4, RACE_WORDS), name = unpackText(words, at + 4 + RACE_WORDS, PERSON_WORDS - 4 - RACE_WORDS)}
end

local FAR_AWAY = -3000
local function hide(id, crew)
    state.special[id] = HIDDEN
    crew:SetPosition(Hyperspace.Point(FAR_AWAY, FAR_AWAY))
end

-- Brings someone back who was hidden; they do not find the way by themselves
local function show(crew, room)
    if crew.x > FAR_AWAY / 2 or crew.currentShipId ~= 1 then return false end
    local center = Hyperspace.ships.enemy:GetRoomCenter(room)
    crew:SetPosition(Hyperspace.Point(int(center.x), int(center.y)))
    return true
end

-- Copies follow the room the other game has them in, not the place in it: places differ between
-- the games, and a copy pushed into a taken place makes the game shuffle everyone in the room
-- (the green outline of where your own crew would stand flickers).
local function walk(e, id, crew, r)
    if show(crew, r.room) then e.orders[id] = nil end
    local order = e.orders[id]
    local stuck = order and order.age > 120 and int(crew.iRoomId) ~= r.room
    if not order or order.goal ~= r.room or stuck then
        local ship = Hyperspace.ships.enemy.ship
        local slot = ship.GetAvailableRoomSlot and ship:GetAvailableRoomSlot(r.room, crew.iShipId ~= 1) or -1
        if int(crew.iRoomId) == r.room and not stuck then slot = nil end -- already there
        if slot then crew:MoveToRoom(r.room, slot >= 0 and slot or r.slot, slot < 0) end
        order = {goal = r.room, age = 0}
        e.orders[id] = order
    end
    order.age = order.age + 1
end

-- Hits by the guest that the host has not counted yet
local function uncounted(e, slot)
    return math.max(0, (e.crewDealt[slot] or 0) - state.peer.words[CREW_SEEN + slot])
end

local function applyCrewHits(e, slot, crew)
    local dealt = state.peer.words[CREW_DEALT + slot]
    local new = dealt - (e.crewSeen[slot] or 0)
    if new > 0 and crew then crew:DirectModifyHealth(-new / 10) end
    e.crewSeen[slot] = dealt
end

local function hostEnemyCrew(e, people, partner)
    local known = {}
    for _, r in pairs(e.people) do known[r.number] = true end
    for _, id in ipairs(sortedIds(people, function(crew, id) return crew.iShipId == 1 and not known[id] end)) do
        for slot = 0, ENEMY_CREW - 1 do
            if not e.people[slot] then e.people[slot] = {number = id, where = ON_ENEMY, missing = 0}; break end
        end
    end
    for slot, r in pairs(e.people) do
        local crew = people[r.number]
        if partner then applyCrewHits(e, slot, not r.away and crew or nil) end
        if not crew or not isAlive(crew) then
            r.missing = r.missing + 1
            if r.missing > MISSING_TICKS then r.where, r.away = DEAD, false end
        else
            r.missing = 0
            local other = partner and readPerson(PEOPLE + slot * PERSON_WORDS)
            if not other or other.number ~= r.number then r.away = false
            elseif other.where == ON_GUEST then
                r.away = true
                setHealth(crew, math.max(0.1, other.health / 10))
            elseif r.away then -- back from the guest's ship, or dead there
                r.away = false
                setHealth(crew, other.where == DEAD and 0 or other.health / 10)
                if other.where ~= DEAD then r.room, r.slot = other.room, other.slot end
            end
            if not r.away and show(crew, r.room or 0) then crew:MoveToRoom(r.room or 0, r.slot or 0, true) end
            describePerson(r, crew)
            if r.away then hide(r.number, crew) end
            r.where = crew.currentShipId == 0 and ON_HOST or r.away and ON_GUEST or ON_ENEMY
        end
    end
end

function more.rename(crew, name)
    local text = Hyperspace.TextString()
    text.data, text.isLiteral = name, true
    crew:SetName(text, true)
end

local function guestEnemyCrew(e, enemy, people)
    local claimed, full, any, survivor = {}, true, false, false
    for _, r in pairs(e.people) do if r.id then claimed[r.id] = true end end
    local function claim(wanted)
        local id = sortedIds(people, function(crew, id) return crew.iShipId == 1 and not claimed[id] and wanted(crew) end)[1]
        if id then claimed[id] = true end
        return id
    end
    for slot = 0, ENEMY_CREW - 1 do
        local host, r = readPerson(PEOPLE + slot * PERSON_WORDS), e.people[slot]
        if not host then full, e.people[slot] = false, nil
        else
            any, survivor = true, survivor or host.where ~= DEAD
            if not r or r.number ~= host.number then
                r = {number = host.number, missing = 0}
                e.people[slot] = r
                r.id = claim(function(crew) return crew.species == host.race and crew:GetLongName():sub(1, #host.name) == host.name end)
                    or claim(function(crew) return crew.species == host.race end)
            end
            local crew = r.id and people[r.id]
            if crew and not r.named and host.name ~= "" and #host.name < (PERSON_WORDS - 4 - RACE_WORDS) * 4 then
                r.named = true -- the same name as in the host's game, unless it was cut short
                if crew:GetLongName() ~= host.name then more.rename(crew, host.name) end
            end
            if crew and crew.currentShipId == 0 and host.where ~= ON_HOST then r.mine = true end -- it boarded us
            r.where = ON_ENEMY
            if r.mine then
                if crew then
                    r.missing = 0
                    describePerson(r, crew)
                    if crew.currentShipId == 0 then r.where = ON_GUEST
                    elseif host.where ~= ON_GUEST then r.mine = false end -- the host knows that it is back
                else
                    r.missing = r.missing + 1
                    r.where = r.missing > MISSING_TICKS and DEAD or ON_GUEST
                    if host.where == DEAD then r.mine = false end
                end
            elseif host.where == DEAD then
                if crew then setHealth(crew, 0) end
            else
                if crew and crew.currentShipId == 0 then crew:SetOutOfGame(); crew = nil end -- it boarded both; the host's counts
                r.missing = crew and 0 or r.missing + 1
                if not crew and (not r.id or r.missing > MISSING_TICKS) then
                    crew = enemy:AddCrewMemberFromString(host.name, host.race, false, host.room, false, host.male)
                    r.id, r.missing = int(crew.extend.selfId), 0
                    claimed[r.id] = true
                end
                if crew then
                    setHealth(crew, math.max(0.1, (host.health - uncounted(e, slot)) / 10))
                    if host.where == ON_HOST or host.where == ON_GUEST then hide(r.id, crew)
                    else
                        state.special[r.id] = PUPPET
                        walk(e, r.id, crew, host)
                    end
                end
            end
        end
    end
    -- The host may already be looking at salvage. Give the guest time to
    -- finish the last death animation before mirroring that menu pause.
    if any and not survivor then
        if not e.noDefenders then e.finishCrew = 2.5 end
        e.noDefenders = true
    else e.noDefenders, e.finishCrew = false, nil end
    if full then return end
    for id, crew in pairs(people) do -- those the host does not have
        if crew.iShipId == 1 and crew.currentShipId == 1 and not claimed[id] then
            e.strays[id] = (e.strays[id] or 0) + 1
            if e.strays[id] > 2 * MISSING_TICKS then crew:SetOutOfGame() end
        end
    end
end

-- All but the ones in "keep"
function removeStandIns(keep)
    local ships = Hyperspace.ships
    for _, ship in ipairs{ships.player or false, ships.enemy or false} do
        local list = ship and ship.vCrewList
        for i = 0, list and list:size() - 1 or -1 do
            local crew = list[i]
            local id = int(crew.extend.selfId)
            if not crew.bOutOfGame and isStandIn(crew) and not (keep and keep[id]) and not state.lentHereIds[id] then
                more.forgetHelper(id)
                crew:SetOutOfGame()
            end
        end
    end
end

-- Damage slots of boarders: after the enemy crew come the host's, then the guest's
local function boarderSlot(role, i) return ENEMY_CREW + (role - 1) * BOARDERS + i end

local function syncBoarders(e, enemy, people, partner)
    local host, led = box[ROLE] == HOST, state.led
    -- Our own
    local known = {}
    for i, r in pairs(e.boarders) do
        local crew = people[r.number]
        if not crew or crew.currentShipId ~= 1 then e.boarders[i] = nil else known[r.number] = true end
    end
    for _, id in ipairs(sortedIds(people, function(crew, id) return crew.iShipId == 0 and crew.currentShipId == 1 and not known[id] and not isStandIn(crew) end)) do
        for i = 0, BOARDERS - 1 do
            if not e.boarders[i] then e.boarders[i] = {number = id, where = ON_ENEMY}; break end
        end
    end
    for i, r in pairs(e.boarders) do
        local crew = people[r.number]
        describePerson(r, crew)
        if led then
            state.special[r.number] = BOARDER
            local words = state.peer.words
            if words[STAND_INS + i * 2] == r.number then
                local health = words[STAND_INS + i * 2 + 1]
                setHealth(crew, health <= 0 and 0 or math.max(0.1, (health - uncounted(e, boarderSlot(GUEST, i))) / 10))
            end
        elseif partner then applyCrewHits(e, boarderSlot(HOST, i), crew) end
    end
    -- The other player's
    local keep = {}
    for i = 0, BOARDERS - 1 do
        local other, r = partner and readPerson(PEOPLE + (ENEMY_CREW + i) * PERSON_WORDS), e.standIns[i]
        if r and (not other or other.number ~= r.number) then r, e.standIns[i] = nil, nil end
        local crew = r and people[r.id]
        if other and not r then
            -- Of a longer name the game only shows the last word
            crew = enemy:AddCrewMemberFromString(STAND_IN .. (other.name:match("%S+$") or other.name), other.race, true, other.room, false, other.male)
            if crew then
                more.registerHelper(crew, i)
                r = {number = other.number, id = int(crew.extend.selfId), health = other.health}
                e.standIns[i] = r
                setHealth(crew, other.health / 10)
                if host then e.crewSeen[boarderSlot(GUEST, i)] = state.peer.words[CREW_DEALT + boarderSlot(GUEST, i)] end
            end
        end
        if r then keep[r.id] = true end
        if crew then
            state.special[r.id] = host and ALLY_HERE or ALLY_PUPPET
            if host then applyCrewHits(e, boarderSlot(GUEST, i), crew)
            else setHealth(crew, math.max(0.1, (other.health - uncounted(e, boarderSlot(HOST, i))) / 10)) end
            if isAlive(crew) then walk(e, r.id, crew, other) end
            r.health = isAlive(crew) and math.max(1, int(crew.health.first * 10)) or 0
        elseif r then r.health = 0 end
    end
    removeStandIns(keep)
end

-- Mind control by one player also shows, and works, in the other game
local function syncMindControl(e, people, partner)
    local mask = 0
    local theirs = partner and state.peer.mindControl or 0
    for slot, r in pairs(e.people) do
        local crew = people[r.id or r.number]
        if crew then
            local wanted = theirs >> slot & 1 == 1
            if wanted and not r.controlled and not crew.bMindControlled then
                crew:SetMindControl(true)
                r.controlled = true
            elseif not wanted and r.controlled then
                crew:SetMindControl(false)
                r.controlled = false
            elseif crew.bMindControlled and not r.controlled then mask = mask | 1 << slot end
        end
    end
    e.mindControl = mask
end

function syncPeople(e, enemy, partner)
    state.special = {}
    local people = findPeople(enemy)
    if state.led then guestEnemyCrew(e, enemy, people)
    elseif box[ROLE] == HOST then hostEnemyCrew(e, people, partner) end
    syncBoarders(e, enemy, people, partner)
    syncMindControl(e, people, partner)
    -- If the link broke, nobody stays hidden
    for id, crew in pairs(people) do
        if state.special[id] ~= HIDDEN and show(crew, int(crew.iRoomId)) then crew:MoveToRoom(int(crew.iRoomId), 0, true) end
    end
    for id in pairs(e.orders) do if not people[id] then e.orders[id] = nil end end
end

---------------------------------------------------------------------------------------
-- Fires and breaches
--
-- The host's count. The guest reports what its own hits started.
---------------------------------------------------------------------------------------
local function roomCount(enemy) return math.min(int(enemy.ship.vRoomList:size()), ROOMS) end

local function countHoles(enemy)
    local counts, holes = {}, enemy.ship:GetHullBreaches(true)
    for i = 0, holes:size() - 1 do
        local room = int(holes[i].roomId)
        counts[room] = (counts[room] or 0) + 1
    end
    return counts
end

local function setFires(enemy, room, wanted)
    local count = int(enemy:GetFireCount(room))
    for _ = 1, count < wanted and 4 or 0 do -- may pick a tile that burns already
        enemy:StartFire(room)
        if enemy:GetFireCount(room) >= wanted then return end
    end
    if count <= wanted then return end
    local rect = enemy.ship.vRoomList[room].rect
    for x = int(rect.x) // TILE, int(rect.x + rect.w) // TILE - 1 do
        for y = int(rect.y) // TILE, int(rect.y + rect.h) // TILE - 1 do
            local fire = enemy:GetFire(x, y)
            if count > wanted and fire.fDamage > 0 then fire.fDamage = 0; count = count - 1 end
        end
    end
end

local function setHoles(enemy, room, count, wanted)
    for _ = count + 1, wanted do enemy.ship:BreachRandomHull(room) end
    if count <= wanted then return end
    local holes = enemy.ship:GetHullBreaches(true)
    for i = 0, holes:size() - 1 do
        if count > wanted and int(holes[i].roomId) == room then holes[i].fDamage = 0; count = count - 1 end
    end
end

function syncRooms(e, enemy, partner)
    local holes = countHoles(enemy)
    local words = partner and state.peer.words
    for room = 0, roomCount(enemy) - 1 do
        local r = e.rooms[room]
        if not r then r = {fires = 0, holes = 0, madeFires = 0, madeHoles = 0, seen = 0}; e.rooms[room] = r end
        if words and not state.led then
            local made = words[MADE + room]
            local fires, breaches = (made & 4095) - (r.seen & 4095), (made >> 12) - (r.seen >> 12)
            if fires > 0 then setFires(enemy, room, int(enemy:GetFireCount(room)) + fires) end
            if breaches > 0 then setHoles(enemy, room, holes[room] or 0, (holes[room] or 0) + breaches) end
            r.seen = made
        elseif words and words[MADE_SEEN + room] == (r.madeFires | r.madeHoles << 12) then
            setFires(enemy, room, words[ROOM_STATE + room] & 15)
            setHoles(enemy, room, holes[room] or 0, words[ROOM_STATE + room] >> 4)
        end
        r.fires = clamp(enemy:GetFireCount(room), 0, 15)
        r.holes = holes[room] or 0
    end
end

---------------------------------------------------------------------------------------
-- The guest's own hits
--
-- Fire, lack of air, sabotage and repairs go on in both games, but only the host's count. So the
-- guest must know what its shots did: it compares the enemy before and after each hit.
---------------------------------------------------------------------------------------
local function examine(enemy)
    local e = state.encounter
    local now = {hull = enemy.ship.hullIntegrity.first, systems = {}, crew = {}, fires = {}, holes = countHoles(enemy)}
    eachSystem(enemy, function(id, system) now.systems[id] = int(system.healthState.first) end)
    local list, slots = enemy.vCrewList, {}
    for slot, r in pairs(e.people) do slots[r.id or r.number] = slot end
    for i, r in pairs(e.boarders) do slots[r.number] = boarderSlot(GUEST, i) end
    for i, r in pairs(e.standIns) do slots[r.id] = boarderSlot(HOST, i) end
    for i = 0, list:size() - 1 do
        local slot = slots[int(list[i].extend.selfId)]
        if slot then now.crew[slot] = math.max(0, list[i].health.first) end
    end
    for room = 0, roomCount(enemy) - 1 do now.fires[room] = int(enemy:GetFireCount(room)) end
    return now
end

function beforeHit(ship, projectile)
    if state.led and ship.iShipId == 1 and not state.currentGhost and not state.beforeHit
        and projectile and projectile.ownerId == 0 then state.beforeHit = examine(ship) end
end

function afterHit()
    local before, enemy, e = state.beforeHit, Hyperspace.ships.enemy, state.encounter
    state.beforeHit = nil
    if not before or not enemy or not e then return end
    local now = examine(enemy)
    e.hits.hull = e.hits.hull + math.max(0, before.hull - now.hull)
    for id, health in pairs(before.systems) do
        e.hits.systems[id] = (e.hits.systems[id] or 0) + math.max(0, health - (now.systems[id] or health))
    end
    for slot, health in pairs(before.crew) do
        e.crewDealt[slot] = (e.crewDealt[slot] or 0) + math.max(0, int((health - (now.crew[slot] or 0)) * 10))
    end
    for room, r in pairs(e.rooms) do -- while jumping, the next enemy may be here already, with fewer rooms
        r.madeFires = r.madeFires + math.max(0, (now.fires[room] or 0) - (before.fires[room] or 0))
        r.madeHoles = r.madeHoles + math.max(0, (now.holes[room] or 0) - (before.holes[room] or 0))
    end
end

---------------------------------------------------------------------------------------
-- What the enemy does
--
-- The enemy attacks one player at a time; the host picks who. In that player's game it acts by
-- itself. In the other game its weapons only copy the charge, stopping just short of firing, and
-- its teleporter, mind control and hacking are locked. Anything it still fires there, such as the
-- flagship's surges, is taken away.
---------------------------------------------------------------------------------------
local TURN_TIME, TURN_MIN, TURNS_IN_A_ROW = 25, 3, 2 -- seconds; weaponless enemies change after TURN_TIME
local TELEPORTER, CLOAKING, MIND, HACKING = 9, 10, 14, 15

local function enemyWeapons(enemy)
    local weapons = {}
    if enemy:HasSystem(3) then
        local list = enemy:GetWeaponList()
        for i = 0, list:size() - 1 do weapons[#weapons + 1] = list[i] end
    end
    if enemy:HasSystem(11) then
        local list = enemy.artillerySystems
        for i = 0, list:size() - 1 do weapons[#weapons + 1] = list[i].projectileFactory end
    end
    return weapons
end

-- How strong a ship is: hull, shield layers and weapon power. The enemy opens on the stronger
-- ship, and later leans toward it.
function more.strength(ship)
    if not ship then return 0 end
    local power, weapons = shieldPower(ship), 0
    if ship:HasSystem(3) then weapons = int(ship:GetSystemPowerMax(3)) end
    return int(ship.ship.hullIntegrity.first) + 6 * (power and int(power.second) or 0) + 3 * weapons
end
more.LEAN = 0.6 -- the chance a later turn goes to the stronger ship

local function chooseTarget(e, weapons, paused)
    -- A disabled ship is left alone, see "Second chance"
    local downHere, downThere = state.down == true, more.peerDown()
    if downHere ~= downThere then e.target = downHere and GUEST or HOST; return end
    if not paused then e.turnTime = e.turnTime + Hyperspace.FPS.SpeedFactor / 16 end
    local powered = 0
    for _, weapon in ipairs(weapons) do if weapon.powered then powered = powered + 1 end end
    local fired = e.volleys + state.peer.volleys - e.turnStart
    if e.target ~= 0 and (e.turnTime < TURN_MIN or fired < math.max(1, powered)) and e.turnTime < TURN_TIME then return end
    local mine, theirs = more.strength(Hyperspace.ships.player), state.peer.strength or 0
    local stronger = mine >= theirs and HOST or GUEST
    local target
    if e.target == 0 then target = mine == theirs and math.random(1, 2) or stronger
    else target = (mine == theirs and 0.5 or more.LEAN) > math.random() and stronger or 3 - stronger end
    if target == e.target and e.turns >= TURNS_IN_A_ROW then target = 3 - target end
    e.turns = target == e.target and e.turns + 1 or 1
    e.target, e.turnTime, e.turnStart = target, 0, e.volleys + state.peer.volleys
end

function syncAttack(e, enemy, partner)
    local role, weapons, peer = int(box[ROLE]), enemyWeapons(enemy), state.peer
    e.engaged = enemy._targetable.hostile and not state.lost
    if e.engaged then e.wasHostile = true end
    if not partner or not e.engaged or peer.engaged ~= 1 then
        -- Only one of us is still fighting it
        e.target, e.turns = 0, 0
    elseif role == HOST then chooseTarget(e, weapons, state.pauseShown or state.busy)
    else e.target = peer.target end
    local mine = e.target == 0 or e.target == role
    -- Whoever is attacked has the true charge. It is handed over as a turn starts; until the other
    -- player has taken it, ours must stay as it is.
    local copy = partner and (mine and e.spared or not mine and peer.acting == 1)
    e.acting = mine and e.target ~= 0
    state.spared, e.spared = not mine, not mine

    for i = 1, math.min(#weapons, WEAPONS) do
        local weapon = weapons[i]
        local cooldown = weapon.cooldown
        local full = math.max(0.01, cooldown.second)
        -- The charge level counts stored shots (a plain weapon has 1 when ready). The enemy fires
        -- a stored shot whenever it likes, so only the game it attacks has them; the other keeps
        -- the count in e.charge until its turn.
        local stored, level = e.charge[i] or 0, int(weapon.chargeLevel)
        if copy then
            local word = peer.words[CHARGE + i - 1]
            cooldown.first, level = (word & 1023) / 1000 * full, word >> 10
        elseif not mine then cooldown.first, level = (stored & 1023) / 1000 * full, stored >> 10 end
        if not mine then
            cooldown.first = math.max(0, math.min(cooldown.first, full * 0.97, full - 0.25))
            if weapon.chargeLevel > 0 then weapon.chargeLevel = 0 end
        elseif int(weapon.chargeLevel) ~= level then weapon.chargeLevel = level end
        local charge = clamp(cooldown.first / full * 1000, 0, 1000)
        if mine and not copy and weapon.powered then
            -- A shot: stored shots were used, or a plain weapon started over. A weapon that stores
            -- several also starts over each time it stores one, which is not a shot.
            local levels = math.max(1, int(weapon.blueprint and weapon.blueprint.chargeLevels or 1))
            if level < stored >> 10 or levels == 1 and stored & 1023 > 900 and charge < 500 then e.volleys = e.volleys + 1 end
        end
        e.charge[i] = charge | clamp(level, 0, 15) << 10
    end

    local boarded = false
    for _, r in pairs(e.people) do if r.where == role + 1 then boarded = true end end
    for _, id in ipairs{TELEPORTER, MIND, HACKING} do
        local system = enemy:HasSystem(id) and enemy:GetSystem(id)
        if system then
            if mine or (id == TELEPORTER and boarded) then -- boarders may go home
                if e.locked[id] then system.iLockCount, e.locked[id] = partner and peer.words[LOCKS + id] or 0, nil end
                e.locks[id] = math.max(0, int(system.iLockCount))
            else
                if system.iLockCount < 1 then system:LockSystem(1) end
                e.locked[id] = true
            end
        end
    end
end

function syncCloak(e, enemy)
    local cloak = enemy:HasSystem(CLOAKING) and enemy.cloakSystem
    if not cloak then return end
    if state.led then
        local on = state.peer.cloaked == 1
        if on and not cloak.bTurnedOn then
            cloak.bTurnedOn = true
            cloak.timer:Start_Float(state.peer.cloakTime / 10)
        elseif not on then
            if cloak.bTurnedOn then cloak.timer.currTime = cloak.timer.currGoal end
            if cloak.iLockCount < 1 then cloak:LockSystem(1) end
        end
    end
    e.cloaked, e.cloakTime = cloak.bTurnedOn and 1 or 0, int(cloak.timer.currGoal * 10)
end

-- Hacking by one player also works in the other game
function syncHacking(e, enemy, partner)
    e.hacked = {}
    local player = Hyperspace.ships.player
    local own = player:HasSystem(HACKING) and player.hackingSystem
    local target = own and own.bHacking and own.currentSystem
    eachSystem(enemy, function(id, system)
        if target and int(system.roomId) == int(target.roomId) then e.hacked[id] = int(target.iHackEffect) end
        local level = partner and state.peer.words[HACKED + id] or 0
        if level > 0 and not e.hacked[id] then
            system.iHackEffect, system.bUnderAttack = level, true
            e.hackedByAlly[id] = true
        elseif e.hackedByAlly[id] then
            if not e.hacked[id] then system:StopHacking() end
            e.hackedByAlly[id] = nil
        end
    end)
end

function syncEscape(e, enemy)
    local timer = enemy.jump_timer
    if state.led then
        local wanted = state.peer.escape / 10
        if math.abs(timer.first - wanted) > 0.3 then timer.first = math.min(wanted, timer.second) end
    end
    e.escape = int(timer.first * 10)
end

function publishEnemy(words, e)
    if e.wasHostile and not e.closedForJump then
        words[X.battle] = e.boost and e.boost.vet and e.fight or -e.fight
    end
    words[X.target], words[X.engaged], words[X.volleys] = e.target, e.engaged and 1 or 0, e.volleys
    words[X.acting] = e.acting and 1 or 0
    words[X.super], words[X.superSeen] = e.super, e.superPopsSeen
    words[X.cloaked], words[X.cloakTime], words[X.escape], words[X.mindControl] = e.cloaked, e.cloakTime, e.escape, e.mindControl
    for i, charge in pairs(e.charge) do words[CHARGE + i - 1] = charge end
    for room, r in pairs(e.rooms) do
        words[ROOM_STATE + room] = r.fires | r.holes << 4
        words[MADE + room], words[MADE_SEEN + room] = r.madeFires | r.madeHoles << 12, r.seen
    end
    for id, level in pairs(e.hacked) do if id >= 0 and id < SYSTEMS then words[HACKED + id] = level end end
    for id, lock in pairs(e.locks) do words[LOCKS + id] = lock end
    for slot, r in pairs(e.people) do
        if box[ROLE] == HOST or r.mine then writePerson(words, PEOPLE + slot * PERSON_WORDS, r) end
    end
    for i, r in pairs(e.boarders) do writePerson(words, PEOPLE + (ENEMY_CREW + i) * PERSON_WORDS, r) end
    for i, r in pairs(e.standIns) do words[STAND_INS + i * 2], words[STAND_INS + i * 2 + 1] = r.number, r.health end
    for slot, dealt in pairs(e.crewDealt) do words[CREW_DEALT + slot] = dealt end
    for slot, seen in pairs(e.crewSeen) do words[CREW_SEEN + slot] = seen end
end

end

---------------------------------------------------------------------------------------
-- All about the enemy
---------------------------------------------------------------------------------------
local syncPeace

local function syncEnemy(seed, enemy)
    state.led, state.spared = false, false
    if not enemy then
        state.special = {}
        state.enemyPresent = false
        state.inEncounter = false
        noteStrangers()
        return
    end
    -- A wreck can still be around when the next enemy shows up
    local wrecked = enemy.bDestroyed
    if not state.inEncounter or state.newEnemy or (state.wrecked and not wrecked) then
        if state.inEncounter then noteStrangers() end
        state.inEncounter, state.newEnemy = true, false
        startEncounter(seed, enemy)
    end
    local e = state.encounter
    if e.boost then more.keepBoost(e.boost, enemy) end
    local shared = state.linked and state.peer.encounter == e.key and not enemy.bJumping
    if shared and state.peer.enemyPresent and state.peer.words[F.hullBase] ~= int(e.start) then
        shared = false
        state.run.conflict = true
    else state.run.conflict = false end
    if shared and not e.met then
        e.met = true
        -- Layers popped before we arrived have recharged since
        e.popsSeen = state.peer.pops
    end
    local partner = shared and state.peer.enemyPresent and not wrecked and e.lastSeen > 0
    state.led = partner and box[ROLE] == GUEST
    state.droneRooms = findDrones(enemy)
    syncHull(e, enemy, shared)
    syncShields(e, enemy, shared)
    syncSystems(e, enemy, shared)
    if wrecked or enemy.bJumping then
        e.engaged, e.acting, e.target = false, false, 0
        state.special = {}
        removeStandIns()
    else
        syncPeople(e, enemy, partner)
        syncRooms(e, enemy, partner)
        syncPeace(e, enemy, partner)
        syncAttack(e, enemy, partner)
        syncCloak(e, enemy)
        syncHacking(e, enemy, partner)
        syncEscape(e, enemy)
    end
    state.enemyPresent = e.lastSeen > 0 and not wrecked
    state.wrecked = wrecked
end

---------------------------------------------------------------------------------------
-- Pause
--
-- The latest change wins; if both press pause at once, the host wins. While the other player
-- has a menu or event open during a shared fight, this game waits too ("held"). If that is a
-- question to both, such as a surrender, this game first needs a moment to ask it as well.
---------------------------------------------------------------------------------------
local function syncPause(gui)
    state.busy = gui.menu_pause or gui.event_pause or gui.bAutoPaused
    if gui.bPaused ~= state.pauseShown then
        -- Pressing the key while held only takes back an own pause
        local wanted = gui.bPaused
        if not state.held or state.paused then
            state.paused = wanted
            state.pauseVersion = math.max(state.pauseVersion, state.linked and state.peer.pauseVersion or 0) + 1
        end
    end
    state.held = false
    if state.linked then
        local peer = state.peer
        if peer.pauseVersion > state.pauseVersion
            or (peer.pauseVersion == state.pauseVersion and peer.paused ~= state.paused and box[ROLE] == GUEST) then
            state.pauseVersion, state.paused = peer.pauseVersion, peer.paused
        end
        state.held = peer.busy and peer.words[SHIP + V.present] ~= LOST and peer.enemyPresent and state.enemyPresent and peer.encounter == state.encounter.key
        local e = state.encounter
        if e and e.finishCrew and state.led then
            if state.busy or e.finishCrew <= 0 then e.finishCrew = nil
            else
                e.finishCrew = e.finishCrew - Hyperspace.FPS.SpeedFactor / 16
                state.held = false
            end
        end
        if peer.question ~= state.graceFor then state.graceFor, state.graceTime = peer.question, 0 end
        if state.held and peer.question ~= 0 and not state.dialog and state.graceTime < 0.5 then
            state.graceTime = state.graceTime + Hyperspace.FPS.SpeedFactor / 16
            state.held = false
        end
    end
    state.pauseShown = state.paused or state.held
    if gui.bPaused ~= state.pauseShown then gui.bPaused = state.pauseShown end
end

---------------------------------------------------------------------------------------
-- Shots
--
-- Every shot at the enemy is repeated in the other game as a harmless copy ("ghost"), which
-- is made to miss, hit the shield or hit the hull just as the original did. It keeps some
-- damage, as the game lets shots without any fly through shields; the hooks at the end of
-- this file cancel what that would do.
---------------------------------------------------------------------------------------
local function fragmentIndex(blueprint, image)
    local list = blueprint.miniProjectiles
    for i = 0, list:size() - 1 do if list[i].image == image then return i end end
    return -1
end

local function recordShot(projectile, blueprint)
    if not state.linked then return end
    local kind = math.tointeger(projectile:GetType())
    local byEnemy = projectile.ownerId == 1 and projectile.destinationSpace == 0 and (kind == LASER or kind == MISSILE)
    if not byEnemy and (projectile.ownerId ~= 0 or projectile.destinationSpace ~= 1) then return end
    if kind ~= LASER and kind ~= MISSILE and kind ~= BOMB and kind ~= BEAM then return end
    local angle = math.random(0, 359)
    if not byEnemy then projectile.entryAngle = angle end
    state.shotCount = state.shotCount + 1
    local shot = {
        number = state.shotCount, kind = kind, space = int(projectile.currentSpace),
        x = 0, y = 0, heading = int(projectile.heading),
        targetX = int(projectile.target.x), targetY = int(projectile.target.y),
        target2X = 0, target2Y = 0, length = 0, entryAngle = angle,
        fragment = -1, outcome = 0, weapon = blueprint.name,
    }
    if kind ~= BOMB then shot.x, shot.y = int(projectile.position.x), int(projectile.position.y) end
    if kind == BEAM then
        shot.targetX, shot.targetY = int(projectile.target1.x), int(projectile.target1.y)
        shot.target2X, shot.target2Y = int(projectile.target2.x), int(projectile.target2.y)
        shot.length = int(projectile.length)
    elseif kind == LASER and blueprint.typeName == "BURST" then
        shot.fragment = fragmentIndex(blueprint, projectile.flight_animation.animName)
    end
    state.shots[shot.number % SHOT_SLOTS] = shot
    if byEnemy then shot.kind = kind + BY_ENEMY; return end -- the other player only sees it leave
    state.ownShots[math.tointeger(projectile.selfId)] = shot
end

local function harmless(projectile)
    local d = projectile.damage
    d.iDamage = math.max(1, d.iDamage)
    d.fireChance, d.breachChance, d.stunChance, d.iIonDamage = 0, 0, 0, 0
    d.iSystemDamage, d.iPersDamage, d.iStun = 0, 0, 0
    d.bHullBuster, d.bLockdown = false, false
    projectile.extend.customDamage:Clear()
end

local function showShot(shot)
    local blueprint = Hyperspace.Blueprints:GetWeaponBlueprint(shot.weapon)
    if not blueprint or blueprint.name ~= shot.weapon then return end
    local space = Hyperspace.App.world.space
    local target = Hyperspace.Pointf(shot.targetX, shot.targetY)
    local byEnemy = shot.kind >= BY_ENEMY
    local owner, goal = byEnemy and 1 or 0, byEnemy and 0 or 1
    if byEnemy then shot.kind = shot.kind - BY_ENEMY end
    -- Shots from a drone start next to the enemy; the rest start beside our own ship
    local from = Hyperspace.Pointf(shot.x, shot.space == 1 and shot.y or ALLY_Y)
    if shot.space == 0 and not byEnemy then
        local x, y = more.backGuns()
        if x then from = Hyperspace.Pointf(x, y) end
    end
    local p
    if shot.kind == BOMB then
        p = space:CreateBomb(blueprint, 0, target, 1)
    elseif shot.kind == MISSILE then
        p = space:CreateMissile(blueprint, from, shot.space, owner, target, goal, shot.heading)
    elseif shot.kind == BEAM then
        p = space:CreateBeam(blueprint, from, shot.space, 0, target,
            Hyperspace.Pointf(shot.target2X, shot.target2Y), 1, shot.length, shot.heading)
    elseif shot.fragment >= 0 and shot.fragment < blueprint.miniProjectiles:size() then
        p = space:CreateBurstProjectile(blueprint, blueprint.miniProjectiles[shot.fragment].image, true,
            from, shot.space, owner, target, goal, shot.heading)
    elseif shot.kind == LASER then
        p = space:CreateLaserBlast(blueprint, from, shot.space, owner, target, goal, shot.heading)
    end
    if not p then return end
    p.entryAngle = shot.entryAngle
    harmless(p)
    -- A copy is not fired by a weapon here, so the game plays no sound for it
    if shot.fragment <= 0 then
        local sounds = blueprint.effects and blueprint.effects.launchSounds
        if sounds and sounds:size() > 0 then Hyperspace.Sounds:PlaySoundMix(sounds[math.random(0, sounds:size() - 1)], -1, false) end
    end
    state.ghosts[math.tointeger(p.selfId)] = {session = state.shotSession, number = shot.number, kind = shot.kind, outcome = shot.outcome, byEnemy = byEnemy}
end

local function syncShots(gamePaused)
    local peer = state.peer
    if not state.linked then
        state.peerShotCount, state.waiting = nil, {}
        return
    end
    -- Shots from before we were linked, or from before the other game restarted, are old news
    if not state.peerShotCount or peer.shotCount < state.peerShotCount or state.shotSession ~= peer.session then
        state.peerShotCount, state.shotSession, state.waiting = peer.shotCount, peer.session, {}
    end
    local visible = state.enemyPresent and peer.encounter == state.encounter.key
    for number = math.max(state.peerShotCount, peer.shotCount - SHOT_SLOTS) + 1, peer.shotCount do
        local shot = decodeShot(peer.words, SHOTS + number % SHOT_SLOTS * SHOT_WORDS)
        if visible and shot.number == number then
            shot.delay = math.min(SHOT_DELAY + box[JITTER] / 1000, SHOT_DELAY_MAX)
            state.waiting[#state.waiting + 1] = shot
        end
    end
    state.peerShotCount = peer.shotCount

    local function update(shot)
        local at = SHOTS + shot.number % SHOT_SLOTS * SHOT_WORDS
        if peer.words[at] == shot.number then shot.outcome = peer.words[at + OUTCOME_AT] end
    end
    for _, ghost in pairs(state.ghosts) do
        if ghost.session == peer.session then update(ghost) end
    end
    for _, shot in ipairs(state.waiting) do update(shot) end

    if gamePaused then return end
    local later = {}
    for _, shot in ipairs(state.waiting) do
        shot.delay = shot.delay - Hyperspace.FPS.SpeedFactor / 16
        if not visible then -- the enemy is gone
        elseif shot.delay > 0 then later[#later + 1] = shot
        else showShot(shot) end
    end
    state.waiting = later
end

local function clearShots()
    state.ownShots, state.ghosts, state.incoming, state.waiting, state.currentGhost = {}, {}, {}, {}, nil
end

---------------------------------------------------------------------------------------
-- The other player's ship
--
-- Each side describes its own ship in the frame: which images to use, rooms, doors, crew and
-- damage. The other side only draws that; no second ship exists in its game.
---------------------------------------------------------------------------------------
-- Send the current cell of the native animation, including attacks, repairs,
-- firefighting and console work. The receiver uses its own installed art.
function more.crewCell(look)
    local dir, status = int(look.direction), int(look.status or -1)
    local row = look.anims and dir >= 0 and dir < look.anims:size() and look.anims[dir]
    if not row or status < 0 or status >= row:size() then return 0 end
    local anim = row[status]
    local info = anim.info
    if info.frameWidth <= 0 or info.frameHeight <= 0 or info.numFrames < 1 then return 0 end
    local x = int(info.stripStartX / info.frameWidth) + clamp(anim.currentFrame, 0, int(info.numFrames) - 1)
    local y = int(info.stripStartY / info.frameHeight)
    return 1 << 23 | clamp(x, 0, 255) << 7 | clamp(y, 0, 255) << 15
end

local function describeShip(ship)
    local words, hullShip = {}, ship.ship
    local function put(at, value) words[SHIP + at] = value end
    put(V.present, state.lost and LOST or ALIVE)
    put(V.hull, int(hullShip.hullIntegrity.first)); put(V.hullMax, int(hullShip.hullIntegrity.second))
    local power = shieldPower(ship)
    if power then
        put(V.shield, int(power.first)); put(V.shieldMax, int(power.second)); put(V.super, int(power.super.first))
    end
    -- Images are placed relative to the rooms' bounding box, the shield to its center
    local bounds = Hyperspace.ShipGraph.GetShipInfo(0).shipBox
    for at, image in pairs{[V.image] = hullShip.shipImage, [V.floor] = hullShip.shipFloor} do
        put(at, int(bounds.x + image.x)); put(at + 1, int(bounds.y + image.y)); put(at + 2, int(image.w)); put(at + 3, int(image.h))
    end
    local ellipse = hullShip.baseEllipse
    put(V.ellipse, int(bounds.x + bounds.w / 2 + ellipse.center.x)); put(V.ellipse + 1, int(bounds.y + bounds.h / 2 + ellipse.center.y))
    put(V.ellipse + 2, int(ellipse.a)); put(V.ellipse + 3, int(ellipse.b))
    -- Its engine flames, where the game puts them, while the engines run
    local engines = ship:GetSystem(1)
    if hullShip.bShowEngines and engines and engines:GetEffectivePower() > 0 and engines.healthState.first > 0 then
        -- Only the first of the two flames can be read; the second is its mirror image
        local anim = hullShip.engineAnim
        if anim and anim.info.numFrames > 0 then
            put(V.thrusters, clamp(anim.position.x + 1024, 0, 2047) | clamp(anim.position.y + 1024, 0, 2047) << 11 | 1 << 23)
            put(V.thrusters + 1, clamp(anim.info.frameWidth, 0, 255) | clamp(anim.info.frameHeight, 0, 255) << 8)
        end
    end
    packText(words, SHIP + V.blueprint, ship.myBlueprint.blueprintName, NAME_WORDS)
    packText(words, SHIP + V.imageName, ship.myBlueprint.imgFile, NAME_WORDS)

    local systems, breaches = {}, {}
    for i = 0, ship.vSystemList:size() - 1 do
        local system = ship.vSystemList[i]
        systems[int(system.roomId)] = system
    end
    local holes = hullShip:GetHullBreaches(true)
    for i = 0, holes:size() - 1 do
        local room = int(holes[i].roomId)
        breaches[room] = (breaches[room] or 0) + 1
    end
    local rooms = hullShip.vRoomList
    local roomCount = math.min(int(rooms:size()), ROOMS)
    put(V.roomCount, roomCount)
    for i = 0, roomCount - 1 do
        local rect, system = rooms[i].rect, systems[i]
        local id = system and int(system:GetId()) or NO_SYSTEM
        if id < 0 or id > NO_SYSTEM then id = NO_SYSTEM end
        put(ROOMS_AT + i * 2, clamp(rect.x + 256, 0, 1023) | clamp(rect.y + 256, 0, 1023) << 10
            | clamp(rect.w / TILE, 0, 7) << 20 | clamp(rect.h / TILE, 0, 7) << 23 | id << 26)
        local oxygen = ship.oxygenSystem and ship.oxygenSystem.oxygenLevels[i] or 100
        local condition = clamp(oxygen, 0, 100) | clamp(ship:GetFireCount(i), 0, 15) << 7 | clamp(breaches[i] or 0, 0, 7) << 11
        if system then
            condition = condition | clamp(system.healthState.first, 0, 15) << 14 | clamp(system.healthState.second, 0, 15) << 18
                | clamp(system:GetEffectivePower(), 0, 15) << 22 | (system.iLockCount > 0 and 1 or 0) << 26
        end
        if ship:GetFireCount(i) > 0 and ship.GetFire and rect.w * rect.h <= 4 * TILE * TILE then
            local bit = 27
            for y = int(rect.y) // TILE, int(rect.y + rect.h) // TILE - 1 do
                for x = int(rect.x) // TILE, int(rect.x + rect.w) // TILE - 1 do
                    if ship:GetFire(x, y).fDamage > 0 then condition = condition | 1 << bit end
                    bit = bit + 1
                end
            end
        end
        put(ROOMS_AT + i * 2 + 1, condition)
    end

    local doors, airlocks, doorCount = hullShip.vDoorList, hullShip.vOuterAirlocks, 0
    for _, list in ipairs{doors, airlocks} do
        for i = 0, list:size() - 1 do
            if doorCount == DOORS then break end
            local door = list[i]
            put(DOORS_AT + doorCount, clamp(door.x + 256, 0, 1023) | clamp(door.y + 256, 0, 1023) << 10
                | (door.bVertical and 1 or 0) << 20 | ((door.bOpen or door.bFakeOpen) and 1 or 0) << 21
                | clamp((door.doorLevel or 1) - 1, 0, 3) << 22)
            doorCount = doorCount + 1
        end
    end
    put(V.doorCount, doorCount)

    local crewCount = 0
    for i = 0, ship.vCrewList:size() - 1 do
        local crew = ship.vCrewList[i]
        if crewCount == CREW then break end
        if not crew.bDead and not crew.bOutOfGame and crew.currentShipId == 0 and crew.x > -1000 then -- not ours that help the other player
            local at, look = CREW_AT + crewCount * CREW_WORDS, crew.crewAnim
            local moving = math.abs(crew.speed_x) + math.abs(crew.speed_y) > 0.01
            put(at, clamp(crew.x + 256, 0, 2047) | clamp(crew.y + 256, 0, 2047) << 11
                | clamp(look.direction, 0, 3) << 22 | (crew.iShipId ~= 0 and 1 or 0) << 24 | (moving and 1 or 0) << 25
                | (state.lentHereIds[int(crew.extend.selfId)] or -1) + 1 << 26) -- 1 + their slot, if the other player lent them
            put(at + 1, clamp(100 * crew.health.first / math.max(1, crew.health.second), 0, 100) | more.crewCell(look))
            packText(words, SHIP + at + 2, look.race, CREW_NAME_WORDS)
            local colors = look.layerColors
            for c = 0, CREW_LAYERS - 1 do
                if c < colors:size() then
                    local color = colors[c]
                    put(at + 2 + CREW_NAME_WORDS + c, clamp(color.a * 127, 0, 127) << 24 | clamp(color.r * 255, 0, 255) << 16
                        | clamp(color.g * 255, 0, 255) << 8 | clamp(color.b * 255, 0, 255))
                end
            end
            crewCount = crewCount + 1
        end
    end
    put(V.crewCount, crewCount)
    return words
end

-- The game does not tell when a run is over. It is if the hull is gone, or if nobody is left on
-- either ship and the "game over" window is open. (A clone bay can bring everyone back.)
local function syncLost(ship)
    local alive = more.survivors(ship) > 0
    state.lostTicks = not alive and state.busy and state.lostTicks + 1 or 0
    state.lost = state.lostTicks >= LOST_TICKS or ship.ship.hullIntegrity.first <= 0
end

local function readShip(peer)
    if peer.ship ~= nil then return peer.ship end
    local words = peer.words
    local function get(at) return words[SHIP + at] end
    peer.ship = false
    if get(V.present) ~= ALIVE and get(V.present) ~= LOST then return false end
    local function box4(at) return {x = get(at), y = get(at + 1), w = get(at + 2), h = get(at + 3)} end
    local ship = {
        hull = get(V.hull), hullMax = get(V.hullMax), shield = get(V.shield), shieldMax = get(V.shieldMax), super = get(V.super),
        image = box4(V.image), floor = box4(V.floor), ellipse = box4(V.ellipse),
        blueprint = unpackText(words, SHIP + V.blueprint, NAME_WORDS), imageName = unpackText(words, SHIP + V.imageName, NAME_WORDS),
        rooms = {}, doors = {}, crew = {}, lost = get(V.present) == LOST,
    }
    ship.thrusters = {}
    local a, size = get(V.thrusters), get(V.thrusters + 1)
    if a >> 23 & 1 == 1 then
        local x, y, w, h = (a & 2047) - 1024, (a >> 11 & 2047) - 1024, size & 255, size >> 8 & 255
        ship.thrusters[1] = {x = x, y = y, w = w, h = h}
        ship.thrusters[2] = {x = x, y = 2 * ship.image.y + ship.image.h - y - h, w = w, h = h}
    end
    for i = 0, math.min(get(V.roomCount), ROOMS) - 1 do
        local a, b = get(ROOMS_AT + i * 2), get(ROOMS_AT + i * 2 + 1)
        ship.rooms[#ship.rooms + 1] = {
            x = (a & 1023) - 256, y = (a >> 10 & 1023) - 256, w = (a >> 20 & 7) * TILE, h = (a >> 23 & 7) * TILE, system = a >> 26 & 31,
            oxygen = b & 127, fires = b >> 7 & 15, fireMask = b >> 27 & 15, breaches = b >> 11 & 7,
            health = b >> 14 & 15, healthMax = b >> 18 & 15, power = b >> 22 & 15, ion = b >> 26 & 1 == 1,
        }
    end
    for i = 0, math.min(get(V.doorCount), DOORS) - 1 do
        local a = get(DOORS_AT + i)
        ship.doors[#ship.doors + 1] = {x = (a & 1023) - 256, y = (a >> 10 & 1023) - 256, vertical = a >> 20 & 1 == 1, open = a >> 21 & 1 == 1, level = a >> 22 & 3}
    end
    for i = 0, math.min(get(V.crewCount), CREW) - 1 do
        local at = CREW_AT + i * CREW_WORDS
        local a = get(at)
        local crew = {
            x = (a & 2047) - 256, y = (a >> 11 & 2047) - 256, direction = a >> 22 & 3, hostile = a >> 24 & 1 == 1, moving = a >> 25 & 1 == 1,
            lent = (a >> 26 & 7) > 0 and (a >> 26 & 7) - 1 or nil,
            health = math.min(100, get(at + 1) & 127), cell = get(at + 1) >> 7, race = unpackText(words, SHIP + at + 2, CREW_NAME_WORDS), colors = {},
        }
        for c = 0, CREW_LAYERS - 1 do
            local rgb = get(at + 2 + CREW_NAME_WORDS + c)
            if rgb ~= 0 then
                crew.colors[c + 1] = {(rgb >> 16 & 255) / 255, (rgb >> 8 & 255) / 255, (rgb & 255) / 255, (rgb >> 24 & 127) / 127}
            end
        end
        ship.crew[#ship.crew + 1] = crew
    end
    peer.ship = ship
    return ship
end

-- Where the view goes: {x, y, width, height} on the 1280x720 screen
local SMALL, IDLE, LARGE = {662, 594, 350, 118}, {936, 70, 334, 270}, {230, 84, 820, 412}
local viewPlace
do
local ABOVE = {735, 474, 140, 118} -- when weapons and drones leave no room at the bottom
local SLOT = 100

-- Where the weapon and drone slots at the bottom end
local function panelsEnd()
    local ship, control, right = Hyperspace.ships.player, Hyperspace.App.gui.combatControl, 0
    for system, panel in pairs{[3] = control.weapControl, [4] = control.droneControl} do
        local count = ship and ship:HasSystem(system) and panel.boxes:size() or 0
        if count > 0 then right = math.max(right, int(panel.location.x + panel.boxes[count - 1].location.x) + SLOT) end
    end
    return right
end

function viewPlace()
    if state.viewLarge then return LARGE end
    local enemy, x = Hyperspace.ships.enemy, Hyperspace.App.gui.shipPosition.x
    if not enemy then return IDLE end
    -- The enemy's window stays for a while after the end; our own ship moves back when it closes
    if not enemy.bDestroyed and not enemy.bJumping then state.fightX = x end
    if x ~= state.fightX then return IDLE end
    local left, right = panelsEnd() + 8, SMALL[1] + SMALL[3]
    if left <= SMALL[1] + 60 then return {math.max(left, SMALL[1]), SMALL[2], right - math.max(left, SMALL[1]), SMALL[4], beside = true} end
    return right - left >= ABOVE[3] and {left, SMALL[2], right - left, SMALL[4]} or ABOVE
end
end

local images = {}
local function drawImage(name, x, y, color)
    local key = name .. "/" .. x .. "/" .. y
    if images[key] == nil then
        local exists = Hyperspace.Resources:ImageExists(name)
        images[key] = exists and Hyperspace.Resources:CreateImagePrimitiveString(name, x, y, 0, Graphics.GL_Color(1, 1, 1, 1), 1, false) or false
    end
    if not images[key] then return false end
    if color then Graphics.CSurface.GL_RenderPrimitiveWithColor(images[key], color)
    else Graphics.CSurface.GL_RenderPrimitive(images[key]) end
    return true
end

---------------------------------------------------------------------------------------
-- Looks: the game's own window frame, icons, fonts and colors
---------------------------------------------------------------------------------------
local ui = {
    WHITE = {0.92, 0.96, 0.9}, DARK = {0.1, 0.09, 0.09}, BACK = {0.17, 0.16, 0.16}, YELLOW = {1, 0.9, 0.37}, GREEN = {0.39, 1, 0.39},
    ORANGE = {1, 0.7, 0.2}, RED = {1, 0.3, 0.3}, GREY = {0.55, 0.55, 0.55},
    TEXT = 12, SMALL = 10, TITLE = 13, -- fonts
}
do
local LINE = 16

function ui.color(rgb, alpha) return Graphics.GL_Color(rgb[1], rgb[2], rgb[3], alpha or 1) end

function ui.rect(x, y, w, h, rgb, alpha) Graphics.CSurface.GL_DrawRect(x, y, w, h, ui.color(rgb, alpha)) end

function ui.width(font, text) return int(Graphics.freetype.easy_measureWidth(font, text)) end

function ui.print(font, x, y, text, rgb)
    Graphics.CSurface.GL_SetColor(ui.color(rgb or ui.WHITE))
    Graphics.freetype.easy_print(font, x, y, text)
    Graphics.CSurface.GL_SetColor(Graphics.GL_Color(1, 1, 1, 1))
end

-- As around events
local frames = {}
function ui.window(x, y, w, h)
    local key = w .. "/" .. h
    if not frames[key] then frames[key] = Hyperspace.WindowFrame(0, 0, w, h) end
    frames[key]:Draw(x, y)
end

-- As around weapons and rewards
function ui.panel(x, y, w, h, rgb)
    ui.rect(x, y, w, h, ui.BACK, 0.88)
    Graphics.CSurface.GL_DrawRectOutline(x, y, w, h, ui.color(rgb or ui.WHITE), 2)
end

-- A filled shape without its corners, with dark text
function ui.tab(x, y, w, h, font, text, rgb)
    ui.rect(x + 2, y, w - 4, h, rgb or ui.WHITE)
    ui.rect(x, y + 2, w, h - 4, rgb or ui.WHITE)
    ui.print(font, x + (w - ui.width(font, text)) // 2, y + h // 2 - 7, text, ui.DARK)
end

function ui.button(x, y, w, h, text, chosen)
    local mouse = Hyperspace.Mouse.position
    local over = mouse.x >= x and mouse.x < x + w and mouse.y >= y and mouse.y < y + h
    ui.tab(x, y, w, h, ui.TEXT, text, (over or chosen) and ui.YELLOW or ui.WHITE)
end

function ui.label(x, y, text, rgb)
    ui.panel(x - 6, y - 5, ui.width(ui.TEXT, text) + 12, 23, rgb)
    ui.print(ui.TEXT, x, y, text, rgb)
end

-- Centered above events, with as many lines as needed
function ui.message(text)
    local center, bottom, limit = 485, 144, 560
    local lines, width = {}, 0
    for part in text:gmatch("[^\n]+") do
        local line = ""
        for word in part:gmatch("%S+") do
            local longer = line == "" and word or line .. " " .. word
            if line ~= "" and ui.width(ui.TEXT, longer) > limit then lines[#lines + 1], line = line, word else line = longer end
        end
        lines[#lines + 1] = line
    end
    for _, line in ipairs(lines) do width = math.max(width, ui.width(ui.TEXT, line)) end
    local height = #lines * LINE + 8
    ui.panel(center - width // 2 - 10, bottom - height, width + 20, height)
    for i, line in ipairs(lines) do ui.print(ui.TEXT, center - ui.width(ui.TEXT, line) // 2, bottom - height + 5 + (i - 1) * LINE, line) end
end

function ui.hull(x, y, w, hull, most)
    local part = most > 0 and math.max(0, math.min(1, hull / most)) or 0
    ui.rect(x, y, w, 10, ui.DARK, 0.8)
    ui.rect(x + 2, y + 2, (w - 4) * part, 6, part > 0.66 and ui.GREEN or part > 0.33 and ui.ORANGE or ui.RED)
    Graphics.CSurface.GL_DrawRectOutline(x, y, w, 10, ui.color(ui.WHITE), 1)
end

-- The same icons as in the enemy's window
function ui.shields(x, y, ship)
    for i = 1, ship.shieldMax do
        drawImage("combatUI/box_hostiles_shield" .. (i <= ship.shield and 1 or 2) .. ".png", x, y)
        x = x + 20
    end
    if ship.super > 0 then ui.print(ui.TEXT, x + 4, y + 4, "+" .. ship.super, ui.GREEN) end
end
end

local DIRECTIONS = {[0] = "down", "right", "up", "left"}
local looks = {}
-- A picture made smaller shows only every second or third pixel and looks rough. Drawing it a few
-- times, shifted by part of a screen pixel and blended, shows the average of all its pixels instead.
more.samples, more.scale = 1, 1
function more.each(draw)
    local n, surface = more.samples, Graphics.CSurface
    if n == 1 then draw(1); return end
    local k = 0
    for i = 0, n - 1 do
        for j = 0, n - 1 do
            k = k + 1
            local dx, dy = i / n / more.scale, j / n / more.scale
            surface.GL_Translate(dx, dy, 0)
            draw(1 / k)
            surface.GL_Translate(-dx, -dy, 0)
        end
    end
end

local function drawCrew(crew, x, y)
    local surface, color = Graphics.CSurface, Graphics.GL_Color
    local key = crew.race .. "_" .. (crew.action or "walk") .. "_" .. DIRECTIONS[crew.direction]
    local look = looks[key]
    if look == nil then
        local resources, base = Hyperspace.Resources, "people/" .. crew.race .. "_base.png"
        look = false
        if resources:ImageExists(base) then
            look = {animation = Hyperspace.Animations:GetAnimation(key), strips = {resources:GetImageId(base)}}
            local side = "people/" .. crew.race .. "_color.png"
            look.side = resources:ImageExists(side) and resources:GetImageId(side) or nil
            for i = 1, CREW_LAYERS do
                local layer = "people/" .. crew.race .. "_layer" .. i .. ".png"
                look.strips[i + 1] = resources:ImageExists(layer) and resources:GetImageId(layer) or nil
            end
        end
        looks[key] = look
    end
    if look then
        local animation = look.animation
        local frames = math.max(1, int(animation.info.numFrames))
        surface.GL_PushMatrix()
        surface.GL_Translate(x - animation.info.frameWidth / 2, y - animation.info.frameHeight / 2, 0)
        animation:SetCurrentFrame((crew.moving or crew.action) and int(state.viewTime * 6) % frames or 0)
        local info, cell = animation.info, crew.cell or 0
        local col, row = cell & 255, cell >> 8 & 255
        local native = cell >> 16 & 1 == 1 and (col + 1) * info.frameWidth <= info.imageWidth
            and (row + 1) * info.frameHeight <= info.imageHeight and info.imageWidth > 0 and info.imageHeight > 0
        local function layer(strip, tint)
            if native then
                local u, v = info.frameWidth / info.imageWidth, info.frameHeight / info.imageHeight
                surface.GL_BlitImagePartial(strip, 0, 0, info.frameWidth, info.frameHeight,
                    col * u, (col + 1) * u, row * v, (row + 1) * v, 1, tint, false)
            else
                animation:SetAnimationId(strip)
                animation:OnRender(1, tint, false)
            end
        end
        more.each(function(a)
            if look.side then layer(look.side, crew.hostile and color(1, 0.2, 0.2, a) or color(0.95, 0.84, 0.18, a)) end
            layer(look.strips[1], color(1, 1, 1, a))
            for i = 1, CREW_LAYERS do
                local rgb = crew.colors[i]
                if look.strips[i + 1] and rgb then layer(look.strips[i + 1], color(rgb[1], rgb[2], rgb[3], rgb[4] * a)) end
            end
        end)
        surface.GL_PopMatrix()
    else
        surface.GL_DrawCircle(x, y, 8, crew.hostile and color(1, 0.2, 0.2, 1) or color(0.3, 1, 0.3, 1))
    end
    if crew.hostile or crew.health < 100 then
        surface.GL_DrawRect(x - 13, y - 19, 26, 5, color(0, 0, 0, 1))
        surface.GL_DrawRect(x - 12, y - 18, 24 * crew.health / 100, 3, crew.hostile and color(1, 0.2, 0.2, 1) or color(0.3, 1, 0.3, 1))
    end
end

more.drawCrew = drawCrew

function more.texture(name)
    if not more.textures then more.textures = {} end
    if more.textures[name] == nil then
        local res = Hyperspace.Resources
        more.textures[name] = res:ImageExists(name) and res:GetImageId(name) or false
    end
    return more.textures[name]
end

function more.drawDoor(door)
    local sheet, surface = more.texture("effects/door_sheet.png"), Graphics.CSurface
    surface.GL_PushMatrix()
    surface.GL_Translate(door.x, door.y, 0)
    if not door.vertical then surface.GL_Rotate(90, 0, 0, 1) end
    if sheet then
        local u, v = door.open and 0.8 or 0, door.level / 5
        surface.GL_BlitImagePartial(sheet, -17, -17, 35, 35, u, u + 0.2, v, v + 0.2, 1, Graphics.GL_Color(1, 1, 1, 1), false)
    elseif not door.open then surface.GL_DrawRect(-2, -10, 4, 20, Graphics.GL_Color(1, 0.65, 0.2, 1)) end
    surface.GL_PopMatrix()
end

local function drawRoom(room, interiors)
    local surface, color = Graphics.CSurface, Graphics.GL_Color
    local x, y, w, h = room.x, room.y, room.w, room.h
    local air = room.oxygen / 100
    surface.GL_DrawRect(x, y, w, h, color(0.9, 0.35 + 0.55 * air, 0.35 + 0.53 * air, 1))
    if more.scale > 0.4 then
        for tx = x, x + w - 1, TILE do
            for ty = y, y + h - 1, TILE do surface.GL_DrawRectOutline(tx, ty, TILE, TILE, color(0.25, 0.23, 0.19, 0.13), 1) end
        end
    end
    if interiors[room.system] then
        more.each(function(a) drawImage("ship/interior/" .. interiors[room.system] .. ".png", x, y, color(1, 1, 1, a)) end)
    end
    surface.GL_DrawRectOutline(x, y, w, h, color(0, 0, 0, 1), math.max(2, 1 / more.scale)) -- at least a pixel wide
    if room.system ~= NO_SYSTEM then
        local tint = {0.25, 0.25, 0.25}
        if room.health == 0 then tint = {1, 0.1, 0.1}
        elseif room.health < room.healthMax then tint = {1, 0.6, 0}
        elseif room.ion then tint = {0.2, 0.5, 1} end
        local name = Hyperspace.ShipSystem.SystemIdToName(room.system)
        more.each(function(a) drawImage("icons/s_" .. name .. "_overlay.png", x + w // 2 - 16, y + h // 2 - 16, color(tint[1], tint[2], tint[3], a)) end)
    end
    if room.fires > 0 and w >= TILE then
        local strip = more.texture("effects/fire_S1_strip8.png")
        local mask = room.fireMask ~= 0 and room.fireMask or (1 << room.fires) - 1
        for i = 0, (w // TILE) * (h // TILE) - 1 do
            if mask >> i & 1 == 1 then
                local fx, fy = x + (i % (w // TILE)) * TILE, y + (i // (w // TILE)) * TILE
                local u = (int(state.viewTime * 12) + i * 3) % 8 / 8
                if strip then surface.GL_BlitImagePartial(strip, fx + 1, fy, 32, 32, u, u + 0.125, 0, 1, 1, color(1, 1, 1, 1), false)
                else surface.GL_DrawCircle(fx + 17, fy + 17, 10, color(1, 0.35, 0, 0.8)) end
            end
        end
    end
    if w < TILE then return end
    for i = 0, room.breaches - 1 do
        local bx, by = x + (i % (w // TILE)) * TILE + TILE / 2, y + h - TILE / 2
        surface.GL_DrawCircle(bx, by, 11, color(0.25, 0.3, 0.4, 1))
        surface.GL_DrawCircle(bx, by, 7, color(0, 0, 0, 1))
    end
end

local function drawShip()
    if Hyperspace.App.gui.menu_pause then return end -- it would cover the star map and other windows
    local ship = state.linked and state.peer and readShip(state.peer)
    if not ship or ship.image.w <= 0 or ship.image.h <= 0 then return end
    local surface, color = Graphics.CSurface, Graphics.GL_Color
    if not state.pauseShown then state.viewTime = state.viewTime + Hyperspace.FPS.SpeedFactor / 16 end
    local place = viewPlace()
    local left, top, width, height = place[1], place[2], place[3], place[4]
    if state.viewLarge then
        ui.window(left, top, width, height)
        left, top, width, height = left + 14, top + 12, width - 28, height - 24
    else ui.panel(left, top, width, height) end

    -- The small view is wide but low, so there the text goes beside the ship
    local small = place.beside
    local narrow = width < 300
    local image, bubble, header, side = ship.image, ship.ellipse, small and 0 or 24, small and 110 or 0
    local x1, y1 = math.min(image.x, bubble.x - bubble.w), math.min(image.y, bubble.y - bubble.h)
    local x2, y2 = math.max(image.x + image.w, bubble.x + bubble.w), math.max(image.y + image.h, bubble.y + bubble.h)
    -- Reserve the whole shield ellipse even when down so the crew hit boxes stay put.
    local scale = math.min((width - side - 8) / (x2 - x1), (height - header - 8) / (y2 - y1), 1)
    surface.GL_PushMatrix()
    surface.GL_Translate(left + side + (width - side) / 2, top + header + (height - header) / 2, 0)
    surface.GL_Scale(scale, scale, 1)
    -- Where it is, for clicks on rooms and crew (see "Helping aboard")
    state.viewMap = {x = left + side + (width - side) / 2, y = top + header + (height - header) / 2, scale = scale, cx = (x1 + x2) / 2, cy = (y1 + y2) / 2}
    surface.GL_Translate(-(x1 + x2) / 2, -(y1 + y2) / 2, 0)
    more.samples, more.scale = scale < 0.9 and math.min(3, math.ceil(1 / scale)) or 1, scale
    if ship.hull > 0 then
        if ship.shield > 0 or ship.super > 0 then
            local shield = more.texture("ship/" .. ship.imageName .. "_shields1.png")
            local tint = ship.super > 0 and color(0.35, 1, 0.45, 0.65) or color(1, 1, 1, 0.4 + 0.1 * ship.shield)
            if shield then
                surface.GL_BlitImagePartial(shield, bubble.x - bubble.w, bubble.y - bubble.h, bubble.w * 2, bubble.h * 2, 0, 1, 0, 1, 1, tint, false)
            else surface.GL_DrawEllipse(bubble.x, bubble.y, bubble.w, bubble.h, color(0.2, 0.5, 0.8, 0.18)) end
        end
        if state.viewBlueprint ~= ship.blueprint then
            state.viewBlueprint, state.viewInteriors = ship.blueprint, {}
            local blueprint = Hyperspace.Blueprints:GetShipBlueprint(ship.blueprint, -1)
            local info = blueprint.systemInfo
            state.viewFloor = blueprint.floorFile ~= "" and blueprint.floorFile or ship.imageName
            for id = 0, NO_SYSTEM - 1 do
                if info:has_key(id) and info[id].image ~= "" then state.viewInteriors[id] = info[id].image end
            end
        end
        more.each(function(a)
            drawImage("ship/" .. ship.imageName .. "_base.png", image.x, image.y, color(1, 1, 1, a))
            drawImage("ship/" .. state.viewFloor .. "_floor.png", ship.floor.x, ship.floor.y, color(1, 1, 1, a))
        end)
        more.drawThrusters(ship.thrusters, 1)
        for _, room in ipairs(ship.rooms) do drawRoom(room, state.viewInteriors) end
        more.markOrders(ship)
        for _, door in ipairs(ship.doors) do more.drawDoor(door) end
        for i, crew in ipairs(ship.crew) do
            -- Positions arrive a few times per second; glide between them
            local shown = state.viewCrew[i]
            if not shown or shown.lent ~= crew.lent or shown.race ~= crew.race or math.abs(shown.x - crew.x) + math.abs(shown.y - crew.y) > 2 * TILE then
                shown = {x = crew.x, y = crew.y, lent = crew.lent, race = crew.race}
                state.viewCrew[i] = shown
            end
            shown.x, shown.y = shown.x + (crew.x - shown.x) * 0.25, shown.y + (crew.y - shown.y) * 0.25
            drawCrew(crew, shown.x, shown.y)
            if crew.lent then more.markLent(crew.lent, shown.x, shown.y) end
        end
    end
    surface.GL_PopMatrix()
    more.samples, more.scale = 1, 1 -- drones on the enemy ship are drawn full size

    -- Name, hull and shields
    ui.tab(left, top, 54, 20, ui.TITLE, "ALLY")
    if ship.lost then ui.print(ui.TEXT, left + 8, top + 30, ship.hull <= 0 and "Destroyed" or "Crew lost", ui.RED); return end
    local amount = ship.hull .. "/" .. ship.hullMax
    if small then
        ui.print(ui.SMALL, left + 62, top + 4, amount)
        ui.hull(left + 8, top + 30, 94, ship.hull, ship.hullMax)
        ui.shields(left + 8, top + 48, ship)
    elseif narrow then ui.print(ui.SMALL, left + 62, top + 4, amount)
    else
        ui.hull(left + 64, top + 6, 90, ship.hull, ship.hullMax)
        ui.print(ui.SMALL, left + 160, top + 4, amount)
        ui.shields(left + 206, top + 1, ship)
    end
end

-- @include travel.lua

---------------------------------------------------------------------------------------
-- Story choices
--
-- Everyone decides for themselves; the other player only gets to see it. The exception are
-- answers during a fight, see below.
---------------------------------------------------------------------------------------
-- Cuts between characters, not inside one
local function shorten(text, bytes)
    text = text:gsub("%s+", " ")
    if #text <= bytes then return text end
    local cut = bytes - 3
    while cut > 0 and text:byte(cut + 1) & 0xC0 == 0x80 do cut = cut - 1 end
    return text:sub(1, cut) .. "..."
end

local syncChoices, clickOption, drawChoices
do
local askBoth, syncAnswer, answerText

local function finishDialog()
    local dialog = state.dialog
    state.dialog = nil
    local text = dialog and dialog.pick and dialog.options[dialog.pick]
    if not text or #dialog.options < 2 then return end -- "Continue" is no choice
    state.choiceCount = state.choiceCount + 1
    state.choices[state.choiceCount % CHOICE_SLOTS] = {
        number = state.choiceCount, event = dialog.event, option = hash(text), text = shorten(text, CHOICE_TEXT_WORDS * 4),
    }
end

function syncChoices(gui)
    local dialog = gui.choiceBox
    if not dialog.bOpen then finishDialog()
    else
        local text = dialog.mainText
        if not state.dialog or state.dialog.text ~= text then
            finishDialog()
            local options, types, costs = {}, {}, {}
            for i = 0, dialog.choices:size() - 1 do
                local choice = dialog.choices[i]
                options[i + 1] = choice.text
                types[i + 1] = int(choice.type)
                local reward = choice.rewards or choice.reward
                costs[i + 1] = reward and math.max(0, -int(reward.scrap or 0)) or 0
            end
            state.dialog = {text = text, event = hash(placeKey() .. (state.eventKey or text)), options = options,
                costs = costs, types = types, question = askBoth(state.eventKey, costs, types), time = 0}
            state.eventKey = nil
        end
        syncAnswer(dialog)
    end

    if not state.linked then state.peerChoiceCount = nil; return end
    local words, newest = state.peer.words, 0
    for slot = 0, CHOICE_SLOTS - 1 do newest = math.max(newest, words[CHOICES + slot * CHOICE_WORDS]) end
    if state.peerChoiceCount and newest < state.peerChoiceCount then state.peerChoiceCount = nil end
    if newest == state.peerChoiceCount then return end
    local known = state.peerChoiceCount
    state.peerChoiceCount = newest
    state.peerChoices = {}
    for number = math.max(1, newest - CHOICE_SLOTS + 1), newest do
        local at = CHOICES + number % CHOICE_SLOTS * CHOICE_WORDS
        if words[at] == number then
            state.peerChoices[words[at + 1]] = words[at + 2]
            if known and number > known then
                state.news, state.newsTime = "ALLY chose: " .. unpackText(words, at + 3, CHOICE_TEXT_WORDS), 12
            end
        end
    end
end

---------------------------------------------------------------------------------------
-- Answers to a ship
--
-- While another ship is there, its questions (a bribe, a surrender) are asked in both games. Both players have to choose the same answer; the
-- host's game notices that they did, so a last-moment change cannot split them. If only one
-- player is asked, that answer counts alone, and making peace ends the fight for both.
---------------------------------------------------------------------------------------
local ALONE = 1.5     -- by then the other game would have asked, too
local PEACE_DELAY = 1 -- time for the other game to make peace by itself

local function seconds() return Hyperspace.FPS.SpeedFactor / 16 end

local function hasCrew(enemy)
    for i = 0, enemy.vCrewList:size() - 1 do
        local crew = enemy.vCrewList[i]
        if crew.iShipId == 1 and isAlive(crew) and not crew:IsDrone() then return true end
    end
    return false
end

-- Returns a number for the question, or nil if everyone answers for themselves
-- Options the player cannot pick for now, such as one that costs more scrap than there is, and
-- blue ones, which only some ships get. Scrap is shared, so the first are the same in both games.
local GREYED, BLUE = 1, 2

function askBoth(eventKey, options, types)
    local e, enemy = state.encounter, Hyperspace.ships.enemy
    local blue = false
    for _, kind in ipairs(types) do if kind == BLUE then blue = true end end
    if #options < 2 or blue or not e or not enemy or not state.enemyPresent then return nil end
    if not hasCrew(enemy) then return nil end
    e.asked = true
    e.questions = (e.questions or 0) + 1
    return hash(table.concat({e.key, eventKey or "combat", e.questions, table.concat(options, ","), table.concat(types, ",")}, "/"))
end

local function inSameFight()
    return peerAlive() and state.enemyPresent and state.peer.enemyPresent and state.peer.encounter == state.encounter.key
end

-- The other player has the same question, or may still get it
local function isShared(dialog)
    return dialog.question and inSameFight() and (state.peer.question == dialog.question or dialog.time < ALONE)
end

local REFUND_TICKS = 60
local function choose(gameBox, dialog, index, together)
    -- What the answer costs comes out of the shared scrap once, from the host's game
    local cost = dialog.costs[index]
    if together and cost and cost > 0 then
        state.payment = {id = hash(dialog.question .. "/" .. index .. "/" .. cost), cost = cost, left = REFUND_TICKS}
    end
    state.decided, state.answer = dialog.question, index
    dialog.done = dialog.time
    gameBox.selectedChoice = index - 1
end

function syncAnswer(gameBox)
    local dialog = state.dialog
    if not dialog.question then return end
    dialog.time = dialog.time + seconds()
    if dialog.done then
        if dialog.time - dialog.done > 1 then dialog.done, dialog.vote = nil, nil end -- did not work
        return
    end
    local peer = state.peer
    if inSameFight() and peer.decided == dialog.question and dialog.options[peer.answer] then choose(gameBox, dialog, peer.answer, true)
    elseif not dialog.vote then return
    elseif not isShared(dialog) then
        dialog.pick = dialog.vote
        choose(gameBox, dialog, dialog.vote)
    elseif box[ROLE] == HOST and peer.question == dialog.question and peer.answerVote == dialog.vote then choose(gameBox, dialog, dialog.vote, true) end
end

-- Returns true if the game itself must not see this click or key yet
function clickOption(index)
    local dialog = state.dialog
    if not dialog or not dialog.options[index] then return false end
    if not dialog.question then dialog.pick = index; return false end
    if dialog.types[index] == GREYED then return true end
    if not dialog.done then dialog.vote = index end
    return true
end

function answerText(dialog)
    if dialog.done or not isShared(dialog) then return nil end
    local function wish(who, index) return who .. index .. ". " .. shorten(dialog.options[index], 60) .. "\n" end
    local own, other = dialog.vote, state.peer.question == dialog.question and dialog.options[state.peer.answerVote] and state.peer.answerVote
    if own and other then return wish("You want: ", own) .. wish("ALLY wants: ", other) .. "Choose the same answer to go on" end
    if own then return wish("You want: ", own) .. "Waiting for ALLY" end
    if other then return wish("ALLY wants: ", other) .. "Choose the same to agree" end
    return "You both have to choose the same answer"
end

function syncPeace(e, enemy, partner)
    local target = enemy._targetable
    if target.hostile and not state.busy then e.fought = (e.fought or 0) + seconds() end
    -- An enemy without crew is not hostile either, but then both get their reward
    e.peace = not target.hostile and (e.peace or e.asked and hasCrew(enemy)) or false
    if not (partner and target.hostile and state.peer.peace == 1) or state.dialog then e.calm = 0; return end
    e.calm = (e.calm or 0) + seconds()
    if e.calm < PEACE_DELAY then return end
    target.hostile, e.peace = false, true
    state.news, state.newsTime = "ALLY made peace with this ship", 12
end

function drawChoices()
    -- Counted in game frames, which some screens hold up; the clock makes sure a message goes
    local now = os and os.time and os.time()
    if state.newsTime > (state.newsLeft or 0) + 0.01 then state.newsSince = now end -- a new message
    state.newsTime = math.max(0, state.newsTime - Hyperspace.FPS.SpeedFactor / 16)
    if now and state.newsSince and now - state.newsSince > 15 then state.newsTime = 0 end
    state.newsLeft = state.newsTime
    local text = state.newsTime > 0 and state.news
    local dialog = state.dialog
    if state.linked and dialog and Hyperspace.App.gui.choiceBox.bOpen then
        -- The same dialog: name the number as well, and keep it on the screen
        local option = state.peerChoices[dialog.event]
        for i, own in ipairs(dialog.options) do
            if option == hash(own) then text = "ALLY chose " .. i .. ". " .. shorten(own, CHOICE_TEXT_WORDS * 4) end
        end
    end
    if dialog and Hyperspace.App.gui.choiceBox.bOpen then
        text = answerText(dialog) or text
        if not text and state.allyHelped then text = "ALLY's crew or ship opens some of these options" end
    end
    if text then ui.message(text) end
end

end

local function drawTarget()
    local gui, e = Hyperspace.App.gui, state.encounter
    if not state.linked or not state.enemyPresent or not e or not e.engaged or e.target == 0
        or gui.menu_pause or gui.event_pause or gui.choiceBox.bOpen then return end
    -- Below "Relationship" in the enemy's window, which is elsewhere for the flagship
    local boss = Hyperspace.ships.enemy and Hyperspace.ships.enemy.myBlueprint.blueprintName:find("^BOSS")
    local text, rgb = "Targeting: You", ui.RED
    if state.spared then text, rgb = "Targeting: ALLY", ui.GREEN end
    ui.print(8, (boss and 1232 or 1251) - ui.width(8, text), boss and 73 or 111, text, rgb)
end

-- @include gifts.lua

local function publish(inRun, seed)
    local words = {}
    for i = 0, FRAME_WORDS - 1 do words[i] = 0 end
    words[F.inRun] = inRun and 1 or 0
    words[F.seedLo], words[F.seedHi] = seed & 0xFFFF, seed >> 16 & 0xFFFF
    words[F.offerLo], words[F.offerHi] = state.offer & 0xFFFF, state.offer >> 16 & 0xFFFF
    words[F.scrap] = int(scrapTotal())
    if inRun then
        local r = state.run
        if state.payment and state.payment.debited then words[X.paid] = state.payment.id end
        words[X.echo], words[X.origin], words[X.initial] = r.offerTo or 0, r.origin or 0, r.initial or 0
        words[X.loaded], words[X.checkpoint] = r.reload and 1 or 0, r.previousPlace or 0
        if r.reload and r.offerTo ~= r.partner then words[F.scrap] = box[ROLE] == HOST and r.initial or 0 end
    end
    if inRun then
        words[F.balance] = int(state.run.lastSeen or 0)
        words[X.sectorNumber] = int(Hyperspace.App.world.starMap.worldLevel) + 1
        words[X.paired] = state.linked and 1 or 0
        words[F.healthFlag] = state.settingsIssue and 4 or state.run.mismatch and 5
            or (state.run.conflict and state.enemyPresent) and 6
            or (state.peer and state.peer.inRun and state.peer.seed ~= seed) and 7
            or state.run.warning or 0
        if state.enemyPresent and state.encounter then
            words[F.hullBase], words[F.hullNow] = int(state.encounter.start), int(state.encounter.lastSeen)
        end
    end
    words[F.spending] = state.run and state.run.spending or 0
    words[F.pauseVersion], words[F.paused] = state.pauseVersion, state.paused and 1 or 0
    words[F.busy] = state.busy and 1 or 0
    more.publishRules(words, inRun)
    if inRun then more.publishLending(words); more.publishEquipment(words); more.publishStats(words); more.publishDown(words) end
    local e = state.encounter
    if e then
        words[F.encounter], words[F.damage] = e.key, int(e.dealt)
        words[F.enemyPresent] = state.enemyPresent and 1 or 0
        words[F.shield], words[F.shieldCharge] = e.shield, e.shieldCharge
        words[F.pops], words[F.popsSeen], words[F.superPops] = e.pops, e.popsSeen, e.superPops
        for id, s in pairs(e.systems) do
            words[S.health + id], words[S.dealt + id] = s.health, s.dealt
            words[S.dealtSeen + id], words[S.ion + id] = s.dealtSeen, s.ion
        end
        publishEnemy(words, e)
        if state.enemyPresent and Hyperspace.ships.enemy then more.writeDrones(words, Hyperspace.ships.enemy) end
        local dialog = state.dialog
        if dialog and dialog.question then words[X.question], words[X.answerVote] = dialog.question, dialog.vote or 0 end
        words[X.decided], words[X.answer], words[X.peace] = state.decided, state.answer, e.peace and 1 or 0
    end
    words[F.shotCount] = state.shotCount
    for slot, shot in pairs(state.shots) do encodeShot(words, SHOTS + slot * SHOT_WORDS, shot) end
    if inRun then
        for i, word in pairs(state.ship) do words[i] = word end
        words[T.sector], words[T.location], words[T.vote] = state.sector.key or 0, state.location, state.ready and state.vote or 0
        words[T.goNumber], words[T.goTarget] = state.goNumber, state.goTarget
        words[X.revision], words[X.accepted], words[X.generation] = state.revision, state.accepted, state.goGeneration
        if state.proposal then words[X.proposalId], words[X.proposed] = state.proposal.number, state.proposal.revision end
        words[T.goFrom], words[T.goDone] = state.goFrom, state.goDone
        words[T.sectorAt] = state.sector.at or -1
        words[X.strength] = more.strength(Hyperspace.ships.player)
        words[X.waitable] = more.canWait() and 1 or 0
        words[X.strike], words[X.strikeTarget] = state.strikeCount, state.strikeTarget or 0
        words[X.fleetCount] = state.fleetCount
        for slot, shift in pairs(state.fleetSlots) do words[more.FLEET + slot * 2], words[more.FLEET + slot * 2 + 1] = shift.key, shift.amount end
        words[X.session], words[X.giftBase], words[X.giftCount] = state.session, state.giftBase, state.giftCount
        words[X.giftEcho], words[X.giftSeen], words[X.crewTotal] = state.giftFrom or 0, state.giftSeen, state.crewTotal or 0
        for slot, gift in pairs(state.gifts) do writeGift(words, GIFTS + slot * GIFT_WORDS, gift) end
        for slot, choice in pairs(state.choices) do
            local at = CHOICES + slot * CHOICE_WORDS
            words[at], words[at + 1], words[at + 2] = choice.number, choice.event, choice.option
            packText(words, at + 3, choice.text, CHOICE_TEXT_WORDS)
        end
    end
    more.publishLobby(words,inRun)
    words[FRAME_WORDS - 1] = checksum(words)
    for i = 0, FRAME_WORDS - 1 do
        if state.written[i] ~= words[i] then
            -- The block holds signed 32-bit integers
            box[OUT + i] = words[i] < 0x80000000 and words[i] or words[i] - 0x100000000
        end
    end
    state.written = words
end

---------------------------------------------------------------------------------------
-- The rebel fleet
--
-- Events that delay or speed up the fleet count for both. Each change has a key (beacon, event
-- text, and how often that text came up there): at the same beacon both games often show the same
-- event, which must count once.
---------------------------------------------------------------------------------------
function more.ownFleetShift(event)
    local amount = int(event.modifyPursuit)
    if amount == 0 or Hyperspace.App.world.bLoadingGame or state.location < 0 then return end
    local text = placeKey() .. "/" .. (more.eventId(event) or "shift") .. "/" .. amount
    state.fleetTexts[text] = (state.fleetTexts[text] or 0) + 1
    local key = hash(text .. "/" .. state.fleetTexts[text])
    state.fleetOwn[key] = amount
    -- Already taken over from the other game: then this one is not new
    if state.fleetTaken[key] then Hyperspace.App.world.starMap:ModifyPursuit(-amount) end
    state.fleetCount = state.fleetCount + 1
    state.fleetSlots[state.fleetCount % more.FLEET_SLOTS] = {key = key, amount = amount}
end

function more.syncFleet(map)
    local peer = state.peer
    if not state.linked then return end
    if state.fleetFrom ~= peer.session then state.fleetFrom, state.fleetSeen = peer.session, peer.fleetCount; return end
    local words = peer.words
    for number = math.max(state.fleetSeen + 1, peer.fleetCount - more.FLEET_SLOTS + 1), peer.fleetCount do
        local slot = number % more.FLEET_SLOTS
        local key, amount = words[more.FLEET + slot * 2], words[more.FLEET + slot * 2 + 1]
        if amount ~= 0 and not state.fleetOwn[key] and not state.fleetTaken[key] and peer.sector == state.sector.key then
            state.fleetTaken[key] = amount
            map:ModifyPursuit(amount)
            local jumps = math.abs(amount) == 1 and " jump" or " jumps"
            -- Less is a delay
            state.news = amount < 0 and "ALLY delayed the rebel fleet by " .. -amount .. jumps or "The rebel fleet is " .. amount .. jumps .. " closer: ALLY was spotted"
            state.newsTime = 10
        end
    end
    state.fleetSeen = math.max(state.fleetSeen, peer.fleetCount)
end

---------------------------------------------------------------------------------------
-- Drones
--
-- The other player's boarding drones on the enemy are only drawn here; what they do already
-- counts through the shared enemy.
---------------------------------------------------------------------------------------
function more.writeDrones(words, enemy)
    local count, list = 0, enemy.vCrewList
    for i = 0, list:size() - 1 do
        local crew = list[i]
        if count < more.DRONE_SLOTS and crew.iShipId == 0 and crew:IsDrone() and not crew.bDead and crew.currentShipId == 1 then
            local moving = math.abs(crew.speed_x) + math.abs(crew.speed_y) > 0.01
            words[more.DRONES + count * 2] = clamp(crew.x + 256, 0, 2047) | clamp(crew.y + 256, 0, 2047) << 11
                | clamp(crew.crewAnim.direction, 0, 3) << 22 | (moving and 1 or 0) << 24 | (crew.bFighting and 1 or 0) << 25
            words[more.DRONES + count * 2 + 1] = clamp(100 * crew.health.first / math.max(1, crew.health.second), 0, 100)
            count = count + 1
        end
    end
    words[X.drones] = count
end

function more.drawAllyDrones()
    local peer = state.peer
    if not state.linked or not state.enemyPresent or peer.encounter ~= state.encounter.key then return end
    local words = peer.words
    for i = 0, math.min(words[X.drones], more.DRONE_SLOTS) - 1 do
        local place = words[more.DRONES + i * 2]
        local x, y = (place & 2047) - 256, (place >> 11 & 2047) - 256
        more.drawCrew({race = "battle", direction = place >> 22 & 3, moving = place >> 24 & 1 == 1, action = place >> 25 & 1 == 1 and "shoot" or nil,
            colors = {},
            hostile = false, health = words[more.DRONES + i * 2 + 1]}, x, y)
    end
end

---------------------------------------------------------------------------------------
-- Difficulty
--
-- Two ships hit the enemy twice as hard and share its fire, so the host picks a co-op level in
-- the launcher. Its bridge hands that to the host's game (SETTINGS); the guest's game takes it
-- from the host's frame. Enemies met after a jump made together get more hull and, from Normal
-- on, faster weapons and shields; missiles and bombs keep their charge time. A fight one player
-- meets alone stays as it is. Both games change the same enemy the same way when they build it,
-- so the shared hull and systems still add up. The change is noted in the run's variables, so an
-- enemy that comes back from a saved game gets its faster weapons and shields back.
-- With veteran enemies on, about one eligible shared fight in five has a stronger enemy that pays more.
---------------------------------------------------------------------------------------
more.SETTINGS = 2103 -- written by the bridge: level | veterans << 4 | 0x100
more.RULES, more.FTL_LEVEL = 2026, 2027 -- in a frame: the host's settings, and the sender's FTL difficulty + 1
more.LEVELS = {
    {name = "EASY", hull = 0.30, flagship = 0.50, weapons = 0, shields = 0},
    {name = "NORMAL", hull = 0.50, flagship = 0.75, weapons = 0.10, shields = 0.15},
    {name = "HARD", hull = 0.75, flagship = 1.00, weapons = 0.20, shields = 0.30, layerFrom = 5, boarder = true},
}
more.FTL_LEVELS = {[0] = "EASY", "NORMAL", "HARD"}
more.VETERAN_ONE_IN, more.VETERAN_SCRAP, more.VETERAN_PAY_TIME = 5, 0.25, 30
-- A veteran's weapon one step up in its family; missiles and bombs are left alone
more.BETTER = {
    LASER_BURST_1 = "LASER_BURST_2", LASER_BURST_2 = "LASER_BURST_3", LASER_BURST_2_A = "LASER_BURST_3",
    LASER_HEAVY_1 = "LASER_HEAVY_2", LASER_HULL_1 = "LASER_HULL_2", LASER_CHARGEGUN = "LASER_CHARGEGUN_2",
    ION_1 = "ION_2", BEAM_1 = "BEAM_2", BEAM_2 = "BEAM_3", SHOTGUN = "SHOTGUN_2",
}
more.SHIELDS, more.ENGINES, more.WEAPONS, more.TELEPORTER = 0, 1, 3, 9

function more.syncRules()
    local word = (math.tointeger(box[more.SETTINGS]) or 0) & 0x1FF
    if box[ROLE] ~= HOST then
        local remote = state.linked and state.peer.words[more.RULES] or 0
        word = remote & 0x100 ~= 0 and remote or state.rules or word
    end
    if word and word & 0x100 ~= 0 then state.rules = word end
end

function more.level()
    local rules = state.rules or 0
    return rules & 0x100 ~= 0 and more.LEVELS[rules & 15] or nil
end

function more.publishRules(words, inRun)
    if box[ROLE] == HOST then words[more.RULES] = state.rules or 0 end
    local hangar = Hyperspace.App.menu.shipBuilder.bOpen
    words[X.hangar] = hangar and 1 or 0
    if inRun or hangar then
        words[more.FTL_LEVEL], words[X.advanced] = more.ftlLevel(), more.advanced()
    end
end

-- FTL's own difficulty + 1 (Easy 1, Normal 2, Hard 3), or 0 if it cannot be read
function more.ftlLevel()
    local level = Hyperspace.Settings and math.tointeger(Hyperspace.Settings.difficulty)
    return level and level >= 0 and level <= 2 and level + 1 or 0
end

-- The host's co-op rules are separate from FTL's native run settings.
function more.advanced()
    local settings = Hyperspace.Settings
    if not settings or type(settings.bDlcEnabled) ~= "boolean" then return 0 end
    return settings.bDlcEnabled and 2 or 1
end

function more.settingsIssue(peer)
    local level, ae = more.ftlLevel(), more.advanced()
    local other, otherAE = peer.words[more.FTL_LEVEL], peer.advanced
    if level == 0 or ae == 0 or not more.FTL_LEVELS[other - 1] or (otherAE ~= 1 and otherAE ~= 2) then
        return "CO-OP: waiting for difficulty and Advanced Edition settings"
    end
    if level == other and ae == otherAE then return nil end
    local function describe(d, a)
        return more.FTL_LEVELS[d - 1] .. (a == 2 and " / AE ON" or " / AE OFF")
    end
    return "CO-OP: you " .. describe(level, ae) .. "   ALLY " .. describe(other, otherAE) .. "   Match settings in the hangar"
end

function more.hangarBlock()
    if box[ROLE] == 0 then return nil end
    local peer = state.peer
    if not peer or (not peer.inRun and peer.hangar ~= 1) then return "CO-OP: both players must open the hangar" end
    local issue = more.settingsIssue(peer)
    if issue then return issue end
    if box[ROLE] == GUEST and not peer.inRun then return "CO-OP: settings match - wait for the host to start" end
end

-- Raises a system's capacity and the enemy's reactor alike, so the enemy powers it as usual
function more.addPower(enemy, id, amount)
    local system = enemy:HasSystem(id) and enemy:GetSystem(id)
    if not system or amount <= 0 then return false end
    system:UpgradeSystem(amount)
    local reactor = Hyperspace.PowerManager.GetPowerManager(1)
    if reactor then reactor.currentPower.second = reactor.currentPower.second + amount end
    system:ForceIncreasePower(amount)
    return true
end

-- One weapon one step up in its family. Returns false if it has none of those.
function more.betterWeapon(enemy)
    if not enemy:HasSystem(more.WEAPONS) then return false end
    local list = enemy:GetWeaponList()
    for i = 0, list:size() - 1 do
        local old = list[i].blueprint
        local name = old and more.BETTER[old.name]
        local new = name and Hyperspace.Blueprints:GetWeaponBlueprint(name)
        if new then
            more.addPower(enemy, more.WEAPONS, math.max(0, int(new.power) - int(old.power)))
            enemy.weaponSystem:RemoveWeapon(i)
            enemy:AddWeapon(new, i)
            return true
        end
    end
    return false
end

-- Extra crew on ships that board, of the kind already aboard
function more.addBoarder(enemy)
    if not enemy:HasSystem(more.TELEPORTER) then return end
    local list = enemy.vCrewList
    for i = 0, list:size() - 1 do
        local crew = list[i]
        if crew.iShipId == 1 and not crew:IsDrone() then
            enemy:AddCrewMemberFromString("", crew.species, false, int(crew.iRoomId), true, true)
            return
        end
    end
end

-- Only a real hostile encounter consumes the cooldown. A late arrival
-- seeing its partner's report for the same fight must still roll identically.
function more.noteBattle()
    local r,e,p=state.run,state.encounter,state.peer
    local vars=Hyperspace.playerVariables
    local function record(tag)
        local lock=math.tointeger(vars.coop_vet_lock) or 0
        if tag>0 then
            vars.coop_vet_lock=tag
        elseif lock>0 and lock~=-tag then
            -- Remember WHICH fight used the cooldown. If the partner is
            -- still reading the event, their copy must skip this fight too.
            vars.coop_vet_lock=tag
        end
    end
    if e and e.wasHostile and not e.noted and not e.closedForJump then
        e.noted=true
        record(e.boost and e.boost.vet and e.fight or -e.fight)
    end
    if state.linked and p.battle~=0 and math.abs(p.battle)<=0x1000000 and r.lastBattle~=p.battle
        and together() and not state.travel then
        r.lastBattle=p.battle
        record(p.battle)
    end
end

-- Called as an encounter starts, before its hull is read. Returns what was done, or nil.
function more.toughen(key, enemy, fight)
    local fresh, vars = state.fresh, Hyperspace.playerVariables
    state.fresh = false
    local level, boss = more.level(), enemy.myBlueprint.blueprintName:find("BOSS") ~= nil
    local stored = math.tointeger(vars.coop_boost) or 0
    if math.tointeger(vars.coop_key) == key & 0xFFFFFF then
        -- FTL can recreate the ship with blueprint hull on Continue. Restore
        -- the saved pair once, without boosting again or resurrecting a wreck.
        local saved = more.LEVELS[stored & 15]
        local hull = enemy.ship.hullIntegrity
        local cap, hp = math.tointeger(vars.coop_hull_max) or 0, math.tointeger(vars.coop_hull_now) or 0
        if saved and cap > hull.second and cap < LIMIT and hp > 0 and hull.first > 0 then
            hull.second, hull.first = cap, math.min(hp, cap)
        end
        return saved and setmetatable({restored = true, vet = stored >> 8 ~= 0 and stored >> 8 or nil}, {__index = saved}) or nil
    end
    if not (fresh or boss) then return nil end
    vars.coop_boost, vars.coop_key = 0, key & 0xFFFFFF
    vars.coop_hull_max, vars.coop_hull_now = 0, 0
    if not (level and state.joint) then return nil end

    -- The flagship keeps its ship from stage to stage: its hull is raised once, and it gets nothing else
    local hull = enemy.ship.hullIntegrity
    if not (boss and math.tointeger(vars.coop_boss_hull) == int(hull.second)) then
        local most = int(hull.second * (1 + (boss and level.flagship or level.hull)))
        hull.first, hull.second = hull.first + most - hull.second, most
        if boss then vars.coop_boss_hull = most end
    end
    if not boss and level.layerFrom and Hyperspace.App.world.starMap.worldLevel + 1 >= level.layerFrom then more.addPower(enemy, more.SHIELDS, 2) end
    -- Not tried on a real boarding ship: should the game refuse, the fight goes on without the extra boarder
    if not boss and level.boarder then local ok, err = pcall(more.addBoarder, enemy); if not ok then log("[coop] no extra boarder: " .. tostring(err)) end end

    local vet
    local lock = math.tointeger(vars.coop_vet_lock) or 0
    local blocked = lock > 0 and lock ~= fight or lock == -fight
    if state.rules & 0x10 ~= 0 and not boss and not blocked and key % more.VETERAN_ONE_IN == 0 then
        -- The same pick in both games; what the enemy lacks moves on to the next
        local first = key // more.VETERAN_ONE_IN % 3
        for k = 0, 2 do
            local kind = (first + k) % 3 + 1
            if kind == 1 and more.addPower(enemy, more.SHIELDS, 2) or kind == 2 and more.addPower(enemy, more.ENGINES, 2)
                or kind == 3 and more.betterWeapon(enemy) then vet = kind; break end
        end
    end
    vars.coop_hull_max, vars.coop_hull_now = int(hull.second), int(hull.first)
    vars.coop_boost = (state.rules & 15) | (vet or 0) << 8
    return setmetatable({vet = vet}, {__index = level})
end

-- Each tick while the encounter lasts: shields charge faster
function more.keepBoost(boost, enemy)
    local system = enemy.shieldSystem
    if not system or boost.shields <= 0 then return end
    boost.shieldTime = boost.shieldTime or system.chargeTime
    local wanted = boost.shieldTime / (1 + boost.shields)
    if math.abs(system.chargeTime - wanted) > 0.001 then system.chargeTime = wanted end
end

-- How much faster the enemy's weapon charges, or nil
function more.weaponBoost(weapon)
    local e = state.encounter
    local boost = e and e.boost
    if not boost or boost.weapons <= 0 or weapon.iShipId ~= 1 then return nil end
    local kind = weapon.blueprint and weapon.blueprint.typeName
    if kind == "MISSILES" or kind == "BOMB" then return nil end
    return 1 + boost.weapons
end

-- A veteran pays a quarter more of what its end brings in
function more.veteranBonus(change)
    local e = state.encounter
    local boost = e and e.boost
    if change <= 0 or not boost or not boost.vet or e.vetPaid then return 0 end
    local enemy = Hyperspace.ships.enemy
    if enemy and not enemy.bDestroyed and enemy._targetable.hostile and e.lastSeen > 0 then return 0 end
    e.vetPaid = true
    return int(change * more.VETERAN_SCRAP)
end

function more.drawRules()
    local e, enemy = state.encounter, Hyperspace.ships.enemy
    local gui = Hyperspace.App.gui
    -- Not while the text before the fight is up: the enemy's window is not there yet
    if e and e.boost and e.boost.vet and enemy and not enemy.bDestroyed and state.enemyPresent and enemy._targetable.hostile
        and not gui.choiceBox.bOpen and not gui.event_pause and not gui.menu_pause then
        ui.tab(1012, 56, 96, 20, ui.SMALL, "VETERAN", ui.YELLOW) -- in the header of the enemy's window, by TARGET
    end
end

-- The enemy's last crew may be boarding the other player: here they are hidden, and the fight
-- seems over without a reward. Say where they are.
function more.drawCrewNote()
    local enemy, gui = Hyperspace.ships.enemy, Hyperspace.App.gui
    if not (state.linked and enemy and state.enemyPresent and not enemy.bDestroyed) or gui.choiceBox.bOpen or gui.menu_pause then return end
    local aboard, away = 0, 0
    local list = enemy.vCrewList
    for i = 0, list:size() - 1 do
        local crew = list[i]
        if crew.iShipId == 1 and crew.currentShipId == 1 and isAlive(crew) and not crew:IsDrone() then
            if crew.x < -1000 then away = away + 1 else aboard = aboard + 1 end
        end
    end
    if aboard == 0 and away > 0 then ui.message("The enemy's last crew are boarding ALLY: the fight ends once they are dead") end
end

function more.levelText()
    local level = more.level()
    return level and ", " .. level.name:sub(1, 1) .. level.name:sub(2):lower() .. " co-op" .. ((state.rules or 0) & 0x10 ~= 0 and " with veterans" or "") or ""
end

---------------------------------------------------------------------------------------
-- Game hooks
---------------------------------------------------------------------------------------
-- @include boarding.lua

---------------------------------------------------------------------------------------
-- Run stats
--
-- Each game counts its own, kept with the saved game, and sends them. At the end of a run, lost
-- or won, both players' are shown side by side.
---------------------------------------------------------------------------------------
more.STATS = 1984
more.STAT_LIST = {
    {"jumps", "Jumps"}, {"ships", "Enemy ships beaten"}, {"dealt", "Hull damage dealt"}, {"taken", "Hull damage taken"},
    {"lost", "Crew lost"}, {"scrap", "Scrap gained (shared)"}, {"gifts", "Gifts sent"}, {"strikes", "Support strikes"},
    {"helps", "Trips to help ALLY"},
}

function more.stat(name) return math.tointeger(Hyperspace.playerVariables["coop_st_" .. name]) or 0 end
function more.count(name, amount)
    if not state.run then return end
    Hyperspace.playerVariables["coop_st_" .. name] = more.stat(name) + (amount or 1)
end

function more.syncStats(ship)
    local s = state.statTrack
    if Hyperspace.App.world.bLoadingGame then s.hull, s.scrap = nil, nil; return end
    local hull, scrap = int(ship.ship.hullIntegrity.first), int(ship.currentScrap) -- the sharing keeps it the same in both games
    if s.hull and hull < s.hull then more.count("taken", s.hull - hull) end
    if s.scrap and scrap > s.scrap then more.count("scrap", scrap - s.scrap) end
    s.hull, s.scrap = hull, scrap
    local list = ship.vCrewList
    for i = 0, list:size() - 1 do
        local crew = list[i]
        if crew.iShipId == 0 and not crew:IsDrone() and not isStandIn(crew) and not crew.bOutOfGame then
            local id, dead = int(crew.extend.selfId), crew.bDead or crew.health.first <= 0
            if dead and s.alive[id] then more.count("lost") end
            s.alive[id] = not dead
        end
    end
    -- Enemies: our share of the damage, and each one beaten while we were there
    local enemy, e = Hyperspace.ships.enemy, state.encounter
    if not enemy or not e then return end
    if s.key ~= e.key then s.key, s.dealt, s.beaten, s.crewSeen, s.met = e.key, int(e.dealt), false, false, false end
    s.met = s.met or e.lastSeen > 0 and not enemy.bDestroyed -- lastSeen is its hull, 0 once destroyed
    if int(e.dealt) > s.dealt then more.count("dealt", int(e.dealt) - s.dealt); s.dealt = int(e.dealt) end
    local crew = false
    for _, where in ipairs{enemy, ship} do
        local people = where.vCrewList
        for i = 0, people:size() - 1 do
            local c = people[i]
            if c.iShipId == 1 and isAlive(c) and not c:IsDrone() then crew = true end
        end
    end
    s.crewSeen = s.crewSeen or crew
    -- The Flagship switches to its automated AI when the last rebel dies.
    -- Losing its crew never ends a phase or consumes the final victory.
    local flagship = enemy.myBlueprint.blueprintName:find("^BOSS_[123]")
    if not s.beaten and s.met and (enemy.bDestroyed or not flagship and s.crewSeen and not crew) then
        s.beaten = true
        more.count("ships")
        if enemy.myBlueprint.blueprintName:find("^BOSS_3") and enemy.bDestroyed then state.won = true end
    end
end

function more.publishStats(words)
    for i, entry in ipairs(more.STAT_LIST) do words[more.STATS + i - 1] = more.stat(entry[1]) end
end

function more.drawStats()
    if not (state.lost or state.won) or not state.run then return end
    if state.linked and state.peer.inRun then
        local values = {}
        for i = 1, #more.STAT_LIST do values[i] = state.peer.words[more.STATS + i - 1] end
        state.allyStats = values
    end
    local x, y, rows = 24, 150, #more.STAT_LIST
    ui.window(x, y, 340, 58 + rows * 20)
    ui.tab(x, y, 120, 20, ui.TITLE, state.won and "CO-OP WIN" or "CO-OP RUN")
    ui.print(ui.SMALL, x + 222, y + 28, "You", ui.WHITE)
    ui.print(ui.SMALL, x + 282, y + 28, "ALLY", ui.YELLOW)
    for i, entry in ipairs(more.STAT_LIST) do
        local row = y + 30 + i * 20
        ui.print(ui.SMALL, x + 14, row, entry[2])
        ui.print(ui.SMALL, x + 222, row, tostring(more.stat(entry[1])))
        ui.print(ui.SMALL, x + 282, row, state.allyStats and tostring(state.allyStats[i]) or "-", ui.YELLOW)
    end
end

-- @include recovery.lua

-- Hyperspace saves these variables with each ship. Keep values exactly representable as floats.
function more.checkpoint()
    if not state.run or state.location < 0 or not state.sector.key then return end
    local seed, vars = math.tointeger(Hyperspace.Global.currentSeed), Hyperspace.playerVariables
    vars.coop_run_lo, vars.coop_run_hi = (seed & 65535) + 1, ((seed >> 16) & 65535) + 1
    vars.coop_place = (placeKey() & 0xFFFFFF) + 1
end

-- Use summaries for diagnostics only. Neither peer can directly replace the other ship or wallet.
function more.checkSync()
    local r, p, e = state.run, state.peer, state.encounter
    local issue = 0
    if state.linked and state.location >= 0 and not state.travel and not peerOnTheWay() then
        if p.location >= 0 and (p.sector ~= state.sector.key or p.location ~= state.location) then issue = 1
        elseif p.words[F.balance] ~= int(r.lastSeen or 0) then issue = 2
        elseif r.conflict or state.enemyPresent and p.enemyPresent and e and e.met and e.key == p.encounter and
            (p.words[F.hullBase] ~= int(e.start) or p.words[F.hullNow] ~= int(e.lastSeen)) then issue = 3 end
    end
    r.ticks = issue ~= 0 and (issue == r.issue and r.ticks + 1 or 1) or 0
    r.issue = issue
    r.warning = r.ticks >= 180 and issue or 0
end

local function tick()
    local app = Hyperspace.App
    local inRun = state.run ~= nil and app.world.bStartedGame and not app.menu.shipBuilder.bOpen
    local seed = inRun and math.tointeger(Hyperspace.Global.currentSeed) & 0xFFFFFFFF or 0
    state.pendingHit = nil
    if not state.salted and not state.offerUsed and box[6] > 0 then
        state.offer, state.salted = newSeed(), true
    end
    -- Word 7 is a local sequence, advanced only when both launchers have the new token.
    if box[7] ~= state.checkpointNotice then
        state.checkpointNotice = box[7]
        state.checkpointTime = inRun and box[7] > 0 and 3 or 0
    elseif (state.checkpointTime or 0) > 0 then
        state.checkpointTime = inRun and state.checkpointTime - Hyperspace.FPS.SpeedFactor / 16 or 0
    end
    local previouslyLinked = state.linked
    state.peer = readPeer()
    state.linked = false
    -- Continue and restart bypass the hangar. Never pair mismatched runs,
    -- even if they have the same seed, checkpoint and wallet.
    state.settingsIssue = inRun and state.peer and state.peer.inRun and more.settingsIssue(state.peer) or nil
    if state.settingsIssue then
        state.paused, state.pauseShown, app.gui.bPaused = true, true, true
        state.vote, box[CLICK] = 0, 0
        publish(true, seed)
        return
    end
    if inRun then
        local ship = Hyperspace.ships.player
        if ship then
            if not app.world.bLoadingGame then more.cleanLoadedHelpers(ship) end
            state.linked = more.linkRun(ship, state.peer and state.peer.seed == seed and state.peer)
            more.syncRules()
            syncScrap(ship)
            syncEnemy(seed, Hyperspace.ships.enemy)
            more.noteBattle()
            if ((previouslyLinked and not state.linked and state.run.paired) or state.run.mismatch)
                and not app.world.bLoadingGame and not state.run.interrupted then
                -- A normal pause survives reconnect. Players can deliberately unpause for solo play.
                state.paused, state.pauseShown, app.gui.bPaused = true, true, true
                state.pauseVersion = state.pauseVersion + 1
                state.run.interrupted = true
            end
            if state.linked then state.run.paired = true end
            syncPause(app.gui)
            if state.run.mismatch or (state.run.conflict and state.enemyPresent) then state.paused, state.pauseShown, app.gui.bPaused = true, true, true end
            if not state.paused then state.run.interrupted = nil end
            more.syncDown(ship)
            syncLost(ship)
            syncShots(state.pauseShown or state.busy or app.gui.bPaused or app.gui.choiceBox.bOpen)
            syncTravel(app, ship)
            more.checkpoint()
            more.checkSync()
            more.syncFleet(app.world.starMap)
            more.syncStrike(app.gui)
            syncGifts(ship)
            more.syncLending(ship)
            more.syncStats(ship)
            if state.location >= 0 then syncChoices(app.gui) end
            state.shipAge = state.shipAge + 1
            if state.shipAge >= SHIP_TICKS then state.ship, state.shipAge, state.crewTotal = describeShip(ship), 0, #ownCrew(ship); state.equipment = more.describeEquipment(ship) end
        end
    end
    publish(inRun, seed)
end

local events, Chain = Defines.InternalEvents, Defines.Chain



script.on_init(function(newGame)
    state.run = {newGame = newGame and true or false, change = 0}
    state.helpers, state.pendingHit = {}, nil
    state.linked, state.ship, state.shipAge, state.equipment = false, {}, SHIP_TICKS, nil
    state.encounter, state.enemyPresent, state.inEncounter, state.enemyCount = nil, false, false, 0
    state.enemyPlace, state.newEnemy = nil, false
    state.pauseVersion, state.paused, state.pauseShown, state.held = 0, false, false, false
    state.sector, state.location, state.vote, state.travel = {}, -1, 0, nil
    state.votePoints, box[CLICK] = {}, 0
    state.goNumber, state.goTarget, state.goFrom, state.goDone = 0, 0, 0, 0
    state.proposal, state.revision, state.accepted, state.serial, state.goGeneration = nil, 0, 0, 0, 0
    state.lost, state.lostTicks = false, 0
    state.dialog, state.choices, state.choiceCount = nil, {}, 0
    state.peerChoices, state.peerChoiceCount, state.newsTime = {}, nil, 0
    state.decided, state.answer, state.graceFor, state.graceTime = 0, 0, 0, 0
    state.session, state.gifts, state.giftCount, state.giftBase = newSeed(), {}, 0, 0
    state.shotSession, state.peerShotCount, state.shots, state.shotCount = nil, nil, {}, 0
    local v = Hyperspace.playerVariables
    state.giftFrom, state.giftSeen, state.giftAsked = nil, math.tointeger(v.coop_received) or 0, nil
    state.giftCount, state.giftBase = math.tointeger(v.coop_sent) or 0, math.tointeger(v.coop_ack) or 0
    for n = math.max(state.giftBase + 1, state.giftCount - GIFT_SLOTS + 1), state.giftCount do
        local slot, saved = n % GIFT_SLOTS, {}
        for i = 0, GIFT_WORDS - 1 do
            local key = "coop_g" .. slot .. "_" .. i
            saved[i] = (math.tointeger(v[key]) or 0) | ((math.tointeger(v[key .. "h"]) or 0) << 16)
        end
        if saved[0] == n then state.gifts[slot] = {saved = saved} end
    end
    state.payment, state.eventKey = nil, nil
    state.fleetCount, state.fleetSlots, state.fleetOwn, state.fleetTaken, state.fleetFrom, state.fleetSeen = 0, {}, {}, {}, nil, 0
    state.fleetTexts = {}
    state.strikeCount, state.strikeSeen, state.strikeFrom, state.strikeCharge = 0, 0, nil, more.STRIKE_TIME
    state.strikeTarget = nil
    state.special, state.beforeHit, state.led, state.spared = {}, nil, false, false
    state.lent, state.lentHere, state.lentHereIds, state.lentBack, state.lendSpecial, state.lendDrag = {}, {}, {}, {}, {}, nil
    state.statTrack, state.won, state.allyStats = {alive = {}}, false, nil
    state.lendLeft, state.lendRight, state.viewLarge, state.viewMap, state.viewCrew = nil, nil, false, nil, {}
    state.down, state.reviveDone, state.reviveAsked = nil, nil, math.tointeger(Hyperspace.playerVariables.coop_request) or 0
    state.joint, state.fresh, state.storeBeacon = false, false, false
    clearShots()
end)

script.on_internal_event(events.JUMP_LEAVE, function(ship)
    if ship.iShipId == 0 then
        if state.encounter then state.encounter.closedForJump = true end
        -- Only enemies met after a jump made together are made tougher, see "Difficulty"
        state.joint, state.fresh, state.storeBeacon = state.travel ~= nil, false, false
        if state.travel then
            state.travel.departed, box[CLICK] = true, 0
            state.run.generation = state.travel.generation
            Hyperspace.playerVariables.coop_gen = state.run.generation
        end
        removeStandIns()
        more.recall()
    end
end)

script.on_internal_event(events.SHIP_LOOP, more.rescueCrew)
script.on_internal_event(events.ON_TICK, tick)

-- Stable data keys are shared across languages. Anonymous events use their
-- occurrence and effect at this beacon, never rendered sentences.
function more.eventId(event)
    if not event then return nil end
    if event.eventName and event.eventName ~= "" then return event.eventName end
    local t = event.text
    if t and not t.isLiteral and t.data and t.data ~= "" then return t.data end
end

script.on_internal_event(events.PRE_CREATE_CHOICEBOX, function(event)
    state.eventKey = more.eventId(event)
    -- A choice can lead into a store even if the original beacon was another event.
    if state.run and event and event.store then state.storeBeacon = true end
    state.allyHelped = false -- see "Help with events"
    if state.run then more.ownFleetShift(event) end
end)

---------------------------------------------------------------------------------------
-- The other ship in the background
--
-- At the same beacon, the other player's ship floats behind yours, small and faded as if further
-- away, and their shots leave from it.
---------------------------------------------------------------------------------------
more.BACK = {x = 715, y = 148, w = 250, h = 120} -- its center and largest size on the screen
function more.backPlace()
    if not (together() and state.peer) then return nil end
    local ship = readShip(state.peer)
    if not ship or ship.lost or ship.hull <= 0 or ship.image.w <= 0 or ship.image.h <= 0 then return nil end
    local b = more.BACK
    local scale = math.min(b.w / ship.image.w, b.h / ship.image.h)
    return ship, scale, b.x - ship.image.w * scale / 2, b.y - ship.image.h * scale / 2
end
-- The game's own engine flames: 4 frames side by side
function more.drawThrusters(thrusters, alpha)
    if not thrusters or #thrusters == 0 then return end
    if more.thrusterImage == nil then
        local name = "effects/thrusters_on.png"
        more.thrusterImage = Hyperspace.Resources:ImageExists(name) and Hyperspace.Resources:GetImageId(name) or false
    end
    if not more.thrusterImage then return end
    local frame = int(state.viewTime * 8) % 4
    for _, t in ipairs(thrusters) do
        Graphics.CSurface.GL_BlitImagePartial(more.thrusterImage, t.x, t.y, t.w, t.h, frame / 4, (frame + 1) / 4, 0, 1, alpha,
            Graphics.GL_Color(1, 1, 1, 1), false)
    end
end
function more.drawBackShip()
    if Hyperspace.App.gui.menu_pause then return end
    local ship, scale, x, y = more.backPlace()
    if not ship then return end
    local surface, color = Graphics.CSurface, Graphics.GL_Color
    surface.GL_PushMatrix()
    surface.GL_LoadIdentity() -- screen places, whatever the game had set for our own ship
    surface.GL_Translate(x, y, 0)
    surface.GL_Scale(scale, scale, 1)
    surface.GL_Translate(-ship.image.x, -ship.image.y, 0)
    more.samples, more.scale = math.min(3, math.ceil(1 / scale)), scale
    more.each(function(a) drawImage("ship/" .. ship.imageName .. "_base.png", ship.image.x, ship.image.y, color(0.62, 0.7, 0.9, a * 0.75)) end)
    more.drawThrusters(ship.thrusters, 0.75) -- on the hull, as in the game
    more.samples, more.scale = 1, 1
    surface.GL_PopMatrix()
end
-- Where the other player's shots start, in the space of our own ship
function more.backGuns()
    local ship, scale, x, y = more.backPlace()
    local at = Hyperspace.App.gui.shipPosition
    if not ship or not at then return nil end
    return x + ship.image.w * scale * 0.97 - at.x, y + ship.image.h * scale * 0.5 - at.y -- at its nose, as shots pass under it
end

---------------------------------------------------------------------------------------
-- Support strike
--
-- When the other player fights an enemy that is not in our game, we can help: a button sends a
-- missile from our ship in their background, and then needs a long time to be ready again.
---------------------------------------------------------------------------------------
more.STRIKE_WEAPON, more.STRIKE_TIME = "MISSILES_3", 60 -- seconds of play
function more.canStrike()
    if state.down or state.travel or not state.linked or state.lost or not together() or not state.peer.enemyPresent or state.peer.engaged ~= 1 then return false end
    if Hyperspace.App.world.starMap.bOpen or Hyperspace.App.gui.menu_pause or Hyperspace.App.gui.event_pause then return false end
    local enemy = Hyperspace.ships.enemy
    return not (enemy and enemy._targetable.hostile and not enemy.bDestroyed) -- not while we fight too
end
function more.strikeRect()
    local place = viewPlace()
    if place == LARGE then return place[1] + place[3] - 200, place[2] - 34, 200, 28 end
    if place[2] + place[4] + 40 < 720 then return place[1], place[2] + place[4] + 6, 200, 28 end
    return place[1], place[2] - 34, 200, 28
end
function more.syncStrike(gui)
    local peer = state.peer
    if not (gui.bPaused or gui.menu_pause or gui.event_pause) then
        state.strikeCharge = math.min(more.STRIKE_TIME, state.strikeCharge + Hyperspace.FPS.SpeedFactor / 16)
    end
    if not state.linked then return end
    if state.strikeFrom ~= peer.session then state.strikeFrom, state.strikeSeen = peer.session, peer.strike or 0; return end
    if (peer.strike or 0) <= state.strikeSeen then return end
    state.strikeSeen = peer.strike
    local enemy = Hyperspace.ships.enemy
    -- A delayed request belongs only to the original fight. Consume stale requests once.
    local e = state.encounter
    if not e or e.closedForJump or peer.strikeTarget ~= e.key or not e.engaged or not state.enemyPresent then return end
    if not (enemy and enemy._targetable.hostile and not enemy.bDestroyed and not enemy.bJumping) then return end
    if not together() or state.travel or more.peerDown() or (peer.enemyPresent and peer.engaged == 1) or state.lost then return end
    local blueprint = Hyperspace.Blueprints:GetWeaponBlueprint(more.STRIKE_WEAPON)
    local rooms = enemy.ship.vRoomList:size()
    if not blueprint or rooms < 1 then return end
    local x, y = more.backGuns()
    local from = Hyperspace.Pointf(x or 0, y or ALLY_Y)
    local target = enemy:GetRoomCenter(math.random(0, rooms - 1))
    Hyperspace.App.world.space:CreateMissile(blueprint, from, 0, 0, target, 1, 0)
    local sounds = blueprint.effects and blueprint.effects.launchSounds
    if sounds and sounds:size() > 0 then Hyperspace.Sounds:PlaySoundMix(sounds[0], -1, false) end
    state.news, state.newsTime = "ALLY sent a support strike", 8
end
function more.drawStrike()
    if Hyperspace.App.gui.menu_pause or not more.canStrike() then return end
    local x, y, w, h = more.strikeRect()
    local left = math.ceil(more.STRIKE_TIME - state.strikeCharge)
    if left <= 0 then ui.button(x, y, w, h, "SUPPORT STRIKE")
    else ui.tab(x, y, w, h, ui.TEXT, "STRIKE READY IN " .. left .. "s", ui.GREY) end
end
function more.clickStrike(x, y)
    if not more.canStrike() then return false end
    local bx, by, w, h = more.strikeRect()
    if x < bx or x >= bx + w or y < by or y >= by + h then return false end
    if state.strikeCharge >= more.STRIKE_TIME then
        state.strikeTarget = state.peer.encounter
        state.strikeCount, state.strikeCharge = state.strikeCount + 1, 0
        more.count("strikes")
        state.news, state.newsTime = "Support strike sent to ALLY", 6
    end
    return true
end

script.on_render_event(Defines.RenderEvents.SHIP_MANAGER, function(ship)
    if ship.iShipId == 0 then more.drawBackShip() end
end, function(ship)
    if ship.iShipId == 1 then more.drawAllyDrones() end
end)

script.on_internal_event(events.JUMP_ARRIVE, function(ship)
    if ship.iShipId == 0 then endTravel(); clearShots(); more.count("jumps"); readPlace(Hyperspace.App.world.starMap); more.checkpoint() end
end)

-- Jumping from one enemy straight to another, there is no moment without any. A ship built is also
-- what "Difficulty" may make tougher, unless it comes back from a saved game.
script.on_internal_event(events.CONSTRUCT_SHIP_MANAGER, function(ship)
    if ship.iShipId == 1 then state.newEnemy, state.fresh = true, true end
end)

script.on_internal_event(events.WEAPON_COOLDOWN_MOD, function(weapon, mod, artillery)
    local faster = more.weaponBoost(weapon)
    if faster then return Chain.CONTINUE, mod / faster end
    return Chain.CONTINUE, mod
end)


---------------------------------------------------------------------------------------
-- Help with events
--
-- At the same beacon, an event's blue options also count the other player's crew, systems,
-- weapons, drones and augments. Each game sends a list of what its ship has: a short hash of each
-- name with its level or count.
---------------------------------------------------------------------------------------
more.EQUIP, more.EQUIP_SLOTS = 1944, 39 -- how many, then hash | level << 24

function more.equipKey(name) return hash(name:lower()) & 0xFFFFFF end

function more.describeEquipment(ship)
    local list = {}
    local function add(name, value)
        if name and name ~= "" and value > 0 then
            local key = more.equipKey(name)
            list[key] = math.max(list[key] or 0, math.min(int(value), 127))
        end
    end
    for id = 0, 20 do
        local system = ship:HasSystem(id) and ship:GetSystem(id)
        if system and system.healthState then add(Hyperspace.ShipSystem.SystemIdToName(id), system.healthState.second) end
    end
    local races = {}
    for _, crew in ipairs(ownCrew(ship)) do races[crew.species] = (races[crew.species] or 0) + 1 end
    for race, count in pairs(races) do add(race, count) end
    local weapons = ship:HasSystem(3) and ship:GetWeaponList()
    for i = 0, weapons and weapons:size() - 1 or -1 do add(weapons[i].blueprint.name, 1) end
    local drones = ship:HasSystem(4) and ship:GetDroneList()
    for i = 0, drones and drones:size() - 1 or -1 do add(drones[i].blueprint.name, 1) end
    local augments = ship:GetAugmentationList()
    for i = 0, augments and augments:size() - 1 or -1 do add(augments[i], 1) end
    return list
end

function more.publishEquipment(words)
    local count = 0
    for key, value in pairs(state.equipment or {}) do
        if count == more.EQUIP_SLOTS then break end
        words[more.EQUIP + 1 + count] = key | value << 24
        count = count + 1
    end
    words[more.EQUIP] = count
end

-- What the other player's ship has of this, or of anything on a list of that name
function more.allyHas(name)
    if not together() then return 0 end
    local words = state.peer.words
    if state.allyEquipFrom ~= words then -- a new frame
        state.allyEquip, state.allyEquipFrom = {}, words
        for i = 1, math.min(words[more.EQUIP], more.EQUIP_SLOTS) do
            local w = words[more.EQUIP + i]
            state.allyEquip[w & 0xFFFFFF] = w >> 24
        end
    end
    local best = state.allyEquip[more.equipKey(name)] or 0
    local ok, members = pcall(function() return Hyperspace.Blueprints:GetBlueprintList(name) end)
    if ok and members then
        for i = 0, members:size() - 1 do best = math.max(best, state.allyEquip[more.equipKey(members[i])] or 0) end
    end
    return best
end

script.on_internal_event(events.HAS_EQUIPMENT, function(ship, name, value)
    if ship.iShipId ~= 0 or not state.linked then return Chain.CONTINUE, value end
    local ally = more.allyHas(name)
    if ally > value then
        state.allyHelped = true
        return Chain.CONTINUE, ally
    end
    return Chain.CONTINUE, value
end)

script.on_internal_event(events.CALCULATE_STAT_POST, function(crew, stat, _, amount, value)
    if not USED_STATS[stat] or not (next(state.special) or next(state.lendSpecial)) then return Chain.CONTINUE, amount, value end
    local id = int(crew.extend.selfId)
    local rules = state.special[id] or state.lendSpecial[id]
    local rule = rules and rules[stat]
    if type(rule) == "number" then amount = rule elseif rule ~= nil then value = rule end
    return Chain.CONTINUE, amount, value
end)

script.on_internal_event(events.PROJECTILE_FIRE, function(projectile, weapon)
    recordShot(projectile, weapon.blueprint)
end)

script.on_internal_event(events.DRONE_FIRE, function(projectile)
    if state.spared and projectile.ownerId == 1 and projectile.destinationSpace == 0 then projectile:Kill(); return end
    local name = projectile.extend.name
    local blueprint = name ~= "" and Hyperspace.Blueprints:GetWeaponBlueprint(name)
    if blueprint then recordShot(projectile, blueprint) end
end)

local function setOutcome(projectile, outcome)
    local shot = projectile and state.ownShots[math.tointeger(projectile.selfId)]
    if shot and shot.outcome == 0 then shot.outcome = outcome end
end

-- While the game moves a ghost, the enemy's shield is made to fit the original's outcome
script.on_internal_event(events.PROJECTILE_PRE, function(projectile)
    local id = math.tointeger(projectile.selfId)
    local ghost = state.ghosts[id]
    state.currentGhost = ghost
    if not ghost then
        -- What the enemy fired before it turned to the other player still arrives
        if projectile.ownerId == 1 and projectile.destinationSpace == 0 and not state.incoming[id] then
            if state.spared then projectile:Kill() else state.incoming[id] = true end
        end
        return Chain.CONTINUE
    end
    if ghost.byEnemy then
        if projectile.currentSpace ~= 1 then projectile:Kill() end -- it has left for the other player
        return Chain.CONTINUE
    end
    if ghost.outcome == SHOT_DOWN and ghost.kind ~= BEAM then projectile:Kill() end
    local enemy = Hyperspace.ships.enemy
    local power = enemy and shieldPower(enemy)
    if power then
        ghost.shield, ghost.super = power.first, power.super.first
        if ghost.outcome == ON_SHIELD and power.super.first <= 0 then
            power.first = power.first + 1 -- the layer it took down is already gone here
        elseif ghost.outcome == ON_HULL then
            power.first, power.super.first = 0, 0
        end
    end
    return Chain.CONTINUE
end)

script.on_internal_event(events.PROJECTILE_POST, function(projectile)
    afterHit()
    local id = math.tointeger(projectile.selfId)
    local ghost = state.currentGhost
    state.currentGhost = nil
    if ghost and ghost.shield then
        local enemy = Hyperspace.ships.enemy
        local power = enemy and shieldPower(enemy)
        if power then power.first, power.super.first = ghost.shield, ghost.super end
        ghost.shield = nil
    end
    if projectile.missed then setOutcome(projectile, MISSED) end
    if projectile.dead then
        setOutcome(projectile, SHOT_DOWN)
        state.ownShots[id], state.ghosts[id], state.incoming[id] = nil, nil, nil
    end
    return Chain.CONTINUE
end)

script.on_internal_event(events.GET_DODGE_FACTOR, function(ship, value)
    local ghost = state.currentGhost
    if ghost and ship.iShipId == 1 then return Chain.CONTINUE, ghost.outcome == MISSED and 1000 or 0 end -- below 0 always dodges
    return Chain.CONTINUE, value
end)

script.on_internal_event(events.DAMAGE_AREA, function(ship, projectile, point, damage, forceHit, friendlyFire)
    beforeHit(ship, projectile)
    state.pendingHit = nil
    if not state.currentGhost and ship.iShipId == 0 and forceHit ~= Defines.Evasion.MISS and more.mayGoDown() then
        local hp = ship.ship.hullIntegrity.first
        if more.hullLoss(ship, point, damage) >= hp then
            -- Evasion can still cancel the hit. Cap the impending loss, commit only on HIT.
            damage.iDamage = 0
            state.pendingHit = true
        end
    end
    local ghost = state.currentGhost
    if not ghost then return Chain.CONTINUE, forceHit, friendlyFire end
    -- Without preempting, a miss still shows its message
    if ghost.outcome == MISSED then return Chain.CONTINUE, Defines.Evasion.MISS, friendlyFire end
    return Chain.PREEMPT, Defines.Evasion.HIT, friendlyFire
end)

script.on_internal_event(events.DAMAGE_AREA_HIT, function(ship, projectile)
    if state.pendingHit and ship.iShipId == 0 then
        more.goDown()
        ship.ship.hullIntegrity.first = more.DISABLED_HULL
    end
    state.pendingHit = nil
    more.keepAfloat(ship) -- a hull breaker can still have gone below 0
    if ship.iShipId == 1 then setOutcome(projectile, ON_HULL) end
    return Chain.CONTINUE
end)

script.on_internal_event(events.DRONE_COLLISION, function(_, _, _, response)
    if not state.currentGhost then return Chain.CONTINUE end
    response.collision_type = 0
    return Chain.PREEMPT
end)

script.on_internal_event(events.DAMAGE_BEAM, function(ship, projectile, point, damage, _, beamHit)
    beforeHit(ship, projectile)
    if not state.currentGhost and Defines.BeamHit and beamHit == Defines.BeamHit.NEW_ROOM then more.keepAfloat(ship, damage, point) end
    if state.currentGhost then return Chain.PREEMPT, beamHit end
    return Chain.CONTINUE, beamHit
end)

-- Count the shield layers our own shots take down. Layers also drop when the shield system
-- loses power, but that follows from the system damage and must not be counted twice.
script.on_internal_event(events.SHIELD_COLLISION_PRE, function(ship)
    if ship.iShipId == 1 and not state.currentGhost then
        local power = shieldPower(ship)
        state.shieldBefore = {int(power.first), int(power.super.first)}
    end
    return Chain.CONTINUE
end)

script.on_internal_event(events.SHIELD_COLLISION, function(ship, projectile)
    if ship.iShipId == 1 then setOutcome(projectile, ON_SHIELD) end
    local e, before = state.encounter, state.shieldBefore
    if ship.iShipId == 1 and not state.currentGhost and e and before then
        local power = shieldPower(ship)
        e.pops = e.pops + math.max(0, before[1] - int(power.first))
        e.superPops = e.superPops + math.max(0, before[2] - int(power.super.first))
    end
    state.shieldBefore = nil
    return Chain.CONTINUE
end)

-- Both players get the host's seed, so they get the same map and enemies
script.on_internal_event(events.GET_RUN_SEED, function(isCustom, seed)
    if box[CONNECTED] ~= 1 then return isCustom, seed end
    if box[ROLE] == HOST then
        if state.offerUsed then state.offer = newSeed() end
        state.offerUsed = true
        return true, state.offer
    end
    local peer = readPeer()
    if peer then return true, peer.offer end
    return isCustom, seed
end)

-- @include lobby.lua
local function statusText()
    if more.menuHelper() then return more.menuStatus() end
    if box[ROLE] == 0 then return "CO-OP: bridge not running" end
    if Hyperspace.App.menu.shipBuilder.bOpen then
        return more.hangarBlock() or "CO-OP: settings match - ready to start"
    end
    if state.settingsIssue then return state.settingsIssue end
    if state.accepted and state.accepted > 0 and not state.linked then return "CO-OP: vote locked - reconnect or restore together" end
    if state.run and state.run.mismatch then return "CO-OP: saves differ - restore a shared checkpoint together" end
    if not state.peer and state.run and state.run.interrupted then return "CO-OP: paused - reconnecting, unpause to play alone" end
    if not state.peer then return "CO-OP: waiting for other player" end
    if state.linked then
        if state.run.warning == 1 then return "CO-OP: different beacons - meet at the same beacon" end
        if state.run.warning == 2 then return "CO-OP: scrap mismatch - pause and check the last shared save" end
        if state.run.warning == 3 then return "CO-OP: enemy hull mismatch - pause and check the last shared save" end
        if state.run.interrupted then return "CO-OP: link restored - check your ships before unpausing" end
        if (state.run.debt or 0) > 0 then return "CO-OP: shared debt " .. int(state.run.debt) .. " scrap (paid from next earnings)" end
        if state.peer.busy and together() and more.atStore() then return "CO-OP: ally in a menu at the store - check before spending" end
        if (state.peer.words[F.spending] or 0) > 0 then return "CO-OP: ally just spent shared scrap" end
        if state.held and not state.dialog then return "CO-OP: waiting, other player has a menu or event open" end
        return "CO-OP: linked, " .. int(box[PING]) .. " ms" .. more.levelText()
    end
    if not state.run then return "CO-OP: connected, start a new game" end
    if not state.peer.inRun then return "CO-OP: other player is not in a run" end
    return "CO-OP: different runs, guest must restart after host"
end

-- Local bridge feedback, outside the peer frame. Never consume a click or change pause here.
function more.linkColor(ping, jitter)
    if ping >= 250 or jitter >= 100 then return ui.RED end
    if ping >= 120 or jitter >= 40 then return ui.YELLOW end
    return ui.GREEN
end

function more.feedback()
    local r, app = state.run, Hyperspace.App
    if state.settingsIssue then return ui.RED end
    if not r or not app.world.bStartedGame or app.menu.shipBuilder.bOpen then return ui.WHITE end
    if r.mismatch then return ui.RED, "SAVES DIFFER", "Close both games. In the lobby, restore the same shared save." end
    if r.interrupted and not state.peer then
        return ui.RED, "CONNECTION LOST - RECONNECTING", "Stay paused. Leave both games and launchers open."
    end
    if not state.linked then return ui.YELLOW end
    if r.conflict and state.enemyPresent then
        return ui.RED, "COMBAT OUT OF SYNC", "Save reports in both launchers with F9. Restore a shared save."
    end
    if r.warning == 1 then return ui.YELLOW, "DIFFERENT BEACONS", "Compare your maps and meet at the same beacon." end
    if r.warning == 2 or r.warning == 3 then
        return ui.RED, r.warning == 2 and "SCRAP MISMATCH" or "ENEMY HULL MISMATCH",
            "Pause and compare ships. If this persists, press F9 in both launchers."
    end
    if r.interrupted then return ui.GREEN, "LINK RESTORED", "Check both ships and unpause when ready." end
    return more.linkColor(box[PING], box[JITTER])
end

function more.drawFeedback()
    local rgb, title, advice = more.feedback()
    local gui = Hyperspace.App.gui
    if state.linked and (state.checkpointTime or 0) > 0 and not title then title = "SHARED CHECKPOINT SAVED" end
    if title and not gui.menu_pause and not gui.event_pause and not gui.choiceBox.bOpen then
        local color = advice and rgb or ui.GREEN
        local y = advice and 538 or 665
        local width = math.max(ui.width(ui.TEXT, title), advice and ui.width(ui.SMALL, advice) or 0) + 28
        ui.panel(640 - width // 2, y, width, advice and 46 or 26, color)
        ui.print(ui.TEXT, 640 - ui.width(ui.TEXT, title) // 2, y + 5, title, color)
        if advice then ui.print(ui.SMALL, 640 - ui.width(ui.SMALL, advice) // 2, y + 24, advice) end
    end
    ui.print(ui.SMALL, 320, 702, statusText(), rgb)
end

script.on_render_event(Defines.RenderEvents.GUI_CONTAINER, function() end, function()
    drawShip()
    drawGifts()
    more.drawLend()
    more.drawStats()
    more.drawStrike()
    more.drawRules()
    more.drawCrewNote()
    drawTarget()
    drawTravel()
    drawChoices()
end)

-- A click on the view makes it large or small again
script.on_internal_event(events.ON_MOUSE_L_BUTTON_DOWN, function(windowX, windowY)
    if more.lobbyClick() then return Chain.PREEMPT end
    local mouse = Hyperspace.Mouse.position
    local x, y = mouse.x, mouse.y
    if Hyperspace.App.menu.shipBuilder.bOpen then
        -- Hyperspace exposes the hangar but not its Start button. Use FTL's
        -- logical mouse position here. The run check also covers missed input.
        if x >= 1050 and y >= 15 and y < 75 and more.hangarBlock() then return Chain.PREEMPT end
        return Chain.CONTINUE
    end
    if clickMap(x, y, windowX, windowY) then return Chain.PREEMPT end
    -- An approved map press belongs to FTL. Never pass it on to a
    -- hidden support strike, gift or crew button underneath the map.
    if Hyperspace.App.world.starMap.bOpen then return Chain.CONTINUE end
    local dialog = Hyperspace.App.gui.choiceBox
    if dialog.bOpen and clickOption(int(dialog.potentialChoice) + 1) then return Chain.PREEMPT end
    if more.clickLend(x, y) then state.lendLeft = true; return Chain.PREEMPT end
    if clickGifts(x, y) then return Chain.PREEMPT end
    if more.clickStrike(x, y) then return Chain.PREEMPT end
    if state.linked and not state.busy and state.peer.ship then
        local place = viewPlace()
        if x >= place[1] and x < place[1] + place[3] and y >= place[2] and y < place[2] + place[4] then
            state.viewLarge = not state.viewLarge
            return Chain.PREEMPT
        end
    end
    return Chain.CONTINUE
end)

script.on_internal_event(events.ON_MOUSE_L_BUTTON_UP, function()
    if not state.lendLeft then return Chain.CONTINUE end
    state.lendLeft = nil
    local mouse = Hyperspace.Mouse.position
    more.selectHelpers(mouse.x, mouse.y)
    return Chain.PREEMPT
end)

script.on_internal_event(events.ON_MOUSE_R_BUTTON_DOWN, function()
    local mouse = Hyperspace.Mouse.position
    if not more.boardingView(mouse.x, mouse.y) then return Chain.CONTINUE end
    state.lendRight = true
    more.orderHelpers(mouse.x, mouse.y)
    return Chain.PREEMPT
end)

script.on_internal_event(events.ON_MOUSE_R_BUTTON_UP, function()
    if not state.lendRight then return Chain.CONTINUE end
    state.lendRight = nil
    return Chain.PREEMPT
end)

-- ON_MOUSE_MOVE runs before FTL updates the hover. Validate on the next tick.
script.on_internal_event(events.ON_MOUSE_MOVE, function(windowX, windowY)
    more.menuMoved()
    local t = state.travel
    if t and t.request and box[CLICK] == -t.request then
        t.hovered = near(windowX, windowY, t.point, 1)
    end
    return Chain.CONTINUE
end)

script.on_internal_event(events.ON_KEY_DOWN, function(key)
    if key==27 and more.closeLobby() then return Chain.PREEMPT end
    local digit = int(key) - 48
    if digit < 1 or digit > 9 then return Chain.CONTINUE end
    local app = Hyperspace.App
    if app.gui.choiceBox.bOpen then
        if clickOption(digit) then return Chain.PREEMPT end
    elseif app.world.starMap.bOpen and (state.travel or peerOnTheWay() or together() or app.world.starMap.bChoosingNewSector and peerAlive()) then
        return Chain.PREEMPT
    end -- picks a sector right away
    return Chain.CONTINUE
end)

script.on_render_event(Defines.RenderEvents.MOUSE_CONTROL, function() end, function()
    more.drawFeedback()
end)
