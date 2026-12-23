-- Runs two copies of mod/coop.lua against a mock of the Hyperspace API.
-- Usage: lua sim.lua <path to coop.lua>
local path = assert(arg[1], "path to coop.lua")
math.randomseed(tonumber(arg[2] or 1))
local function source(file)
    local f = assert(io.open(file,"rb"))
    local text = f:read("*a"):gsub("\r\n","\n")
    f:close()
    return text
end
local scriptText = source(path):gsub("%-%- @include ([a-z]+%.lua)\n", function(module)
    return source((path:match("^.*[/\\]") or "") .. module)
end)

local OUT, ROLE, CONNECTED, PEER, FRAME = 8, 2096, 2097, 2104, 2088
local JITTER, CLICK = 2099, 2100
local LASER, BEAM = 1, 5
local CONTINUE, PREEMPT, MISS, HIT = 0, 2, 1, 2

local function list(items) -- like the vectors of the API, counted from 0
    local v = {size = function() return #items + 0.0 end}
    for i, item in ipairs(items) do v[i - 1] = item end
    return v
end

-- A ship's crew list changes, so this one is looked up each time
local function liveList(items)
    return setmetatable({size = function() return #items + 0.0 end}, {__index = function(_, i) return items[math.tointeger(i) + 1] end})
end

local nextPerson = 100
local function person(name, race, owner, on, room)
    nextPerson = nextPerson + 1
    local c = {
        extend = {selfId = nextPerson + 0.0}, name = name, species = race, iShipId = owner + 0.0, currentShipId = on + 0.0, iRoomId = room + 0.0,
        health = {first = 100.0, second = 100.0}, bDead = false, bOutOfGame = false, bMindControlled = false, x = 100.0, y = 100.0, speed_x = 0.0, speed_y = 0.0,
        blueprint = {male = true, skillLevel = list{{first = 20.0}, {first = 3.0}}}, skills = {}, crewAnim = {race = race, direction = 1.0, layerColors = list{}},
        currentSlot = {slotId = 0.0}, finalGoal = {roomId = -1.0, slotId = -1.0},
    }
    function c:GetLongName() return self.name end
    function c:GetName() return self.name end
    function c:SetName(text, force) self.name = text.data end
    function c:IsDrone() return self.drone or false end
    function c:DirectModifyHealth(n) self.health.first = math.max(0.0, self.health.first + n); if self.health.first == 0 then self.bDead = true end end
    function c:MoveToRoom(r) if self.x > -1000 then self.iRoomId = r + 0.0 end; return true end
    function c:SetPosition(p) self.x = p.x end
    function c:SetOutOfGame() self.bOutOfGame, self.bDead, self.removed = true, true, true end
    function c:SetMindControl(on_) self.bMindControlled = on_ end
    function c:SetSkillProgress(i, n) self.skills[i] = n end
    return c
end

local function anyText(g, part) for text in pairs(g.texts) do if text:find(part, 1, true) then return true end end return false end

-- The parts of a ship that the view
-- The parts of a ship that the view of the other player's ship needs
local function shipParts()
    local shields = {GetId = function() return 0.0 end, roomId = 0.0, healthState = {first = 2.0, second = 2.0}, iLockCount = 0.0, GetEffectivePower = function() return 2.0 end}
    local crew = person("Jill", "human", 0, 0, 0)
    crew.x, crew.y, crew.health.first, crew.crewAnim.layerColors = 507.0, 157.0, 50.0, list{{r = 1.0, g = 0.5, b = 0.0, a = 1.0}}
    return {
        iShipId = 0.0, myBlueprint = {blueprintName = "PLAYER_SHIP_HARD", imgFile = "kestral"},
        ship = {
            hullIntegrity = {first = 30.0, second = 30.0}, shipImage = {x = -59.0, y = -103.0, w = 652.0, h = 418.0}, shipFloor = {x = -14.0, y = -10.0, w = 0.0, h = 0.0},
            baseEllipse = {center = {x = -30.0, y = 0.0}, a = 350.0, b = 220.0},
            vRoomList = list{{rect = {x = 0.0, y = 70.0, w = 70.0, h = 35.0}}, {rect = {x = 70.0, y = 70.0, w = 35.0, h = 70.0}}},
            vDoorList = list{{x = 70.0, y = 87.0, bVertical = true, bOpen = true}}, vOuterAirlocks = list{{x = 0.0, y = 87.0, bVertical = true, bOpen = false}},
            GetHullBreaches = function() return list{{roomId = 1.0}} end, EmptySlots = function(_, room) return room end,
            GetAvailableRoomSlot = function() return 1.0 end,
            bShowEngines = true, engineAnim = {position = {x = 1.0, y = 6.0}, info = {numFrames = 4.0, frameWidth = 22.0, frameHeight = 70.0}},
        },
        shieldSystem = {shields = {power = {first = 1.0, second = 2.0, super = {first = 0.0}}}},
        oxygenSystem = {oxygenLevels = list{100.0, 40.0}}, vSystemList = list{shields}, vCrewList = list{crew},
        HasSystem = function() return false end, HasAugmentation = function() return 0.0 end,
        GetSystem = function(_, id) return id == 1 and {healthState = {first = 2.0, second = 2.0}, GetEffectivePower = function() return 1.0 end} or nil end,
        GetRoomCenter = function() return {x = 50.0, y = 100.0} end,
        GetAugmentationList = function(s) return list(s.augments or {}) end,
        GetFireCount = function(_, room) return room == 0 and 2.0 or 0.0 end,
    }
end

local SECTORS = {1, 2, 3}
local function newMap(level, at)
    local beacons, sectors = {}, {}
    for i = 0, 5 do beacons[i + 1] = {loc = {x = 50.0 + i * 60 + level, y = 100.0 + i % 2 * 80}, visited = 0.0} end
    for l, count in ipairs(SECTORS) do for _ = 1, count do sectors[#sectors + 1] = {level = l - 1.0} end end
    local locations = list(beacons)
    return {worldLevel = level + 0.0, bSecretSector = false, bOpen = false, bChoosingNewSector = false,
        locations = locations, currentLoc = locations[0], sectors = list(sectors), currentSector = sectors[(at or 0) + 1],
        pursuitDelay = 0.0, ModifyPursuit = function(self, n) self.pursuitDelay = self.pursuitDelay + n end}
end

local function newGame(role)
    local g = {callbacks = {}, seedUsed = nil}
    local vector = {}
    vector.__index = function(v, k)
        if k == "push_back" then return function(self, x) self.data[self.n] = x; self.n = self.n + 1 end end
        assert(k >= 0 and k < v.n, "index out of range")
        return v.data[k] + 0.0 -- like the real API
    end
    vector.__newindex = function(v, k, x)
        assert(x == math.floor(x) and x >= -2^31 and x < 2^31, "not an int32: " .. tostring(x))
        assert(k >= 0 and k < v.n, "index out of range")
        v.data[k] = x
    end
    local function panel(x, count)
        local boxes = {}
        for i = 1, count do boxes[i] = {location = {x = 16.0 + 97 * (i - 1), y = 16.0}} end
        return {location = {x = x + 0.0, y = 607.0}, boxes = list(boxes)}
    end
    local app = {
        world = {bStartedGame = false, bLoadingGame = false, starMap = newMap(0)},
        menu = {shipBuilder = {bOpen = false}},
        gui = {shipPosition = {x = 350.0, y = 170.0}, combatControl = {weapControl = panel(270, 4), droneControl = panel(670, 2), position = {x = 820.0, y = 130.0}}, bPaused = false, menu_pause = false, event_pause = false, bAutoPaused = false,
            choiceBox = {bOpen = false, mainText = "", potentialChoice = -1.0, choices = list{}}},
    }
    g.drawn = {}
    g.app, g.ships, g.shown, g.nextId = app, {}, {}, 100
    -- A projectile as the API shows it
    function g:projectile(kind, target, owner)
        self.nextId = self.nextId + 1
        return {
            selfId = self.nextId + 0.0, ownerId = (owner or 0) + 0.0, destinationSpace = 1.0, currentSpace = 0.0,
            position = {x = 400.0, y = 200.0}, target = target, heading = 0.0, entryAngle = -1.0, missed = false, dead = false,
            target1 = target, target2 = {x = 90.0, y = 91.0}, length = 60.0, flight_animation = {animName = "x"},
            damage = {iDamage = 2, iIonDamage = 1, fireChance = 5}, extend = {name = "", customDamage = {Clear = function() end}},
            GetType = function() return kind + 0.0 end, Kill = function(p) p.dead = true end,
        }
    end
    local function create(kind, targetArg)
        return function(_, blueprint, ...)
            local p = g:projectile(kind, (select(targetArg, ...)))
            p.weapon, p.from = blueprint.name, (select(1, ...))
            g.shown[#g.shown + 1] = p
            return p
        end
    end
    app.world.space = {CreateLaserBlast = create(1, 4), CreateMissile = create(3, 4), CreateBomb = create(4, 2), CreateBeam = create(5, 4)}
    local env = setmetatable({
        os = false, -- keep the suite seed, even when two mock games start in one second
        Hyperspace = {
            vector_int = function()
                return setmetatable({data = {}, n = 0}, {__index = function(v, k)
                    return vector.__index(v, k)
                end, __newindex = vector.__newindex})
            end,
            CrewStat = setmetatable({}, {__index = function(_, k) return k end}), Point = function(x, y) return {x = x, y = y} end,
            TextString = function() return {} end,
            App = app, ships = g.ships, Global = {currentSeed = 0}, FPS = {SpeedFactor = 1.0}, Settings = {difficulty = 1.0, bDlcEnabled = false},
            playerVariables = {}, PowerManager = {GetPowerManager = function() return {currentPower = {first = 8.0, second = 8.0}} end},
            ShipGraph = {GetShipInfo = function() return {shipBox = {x = 0.0, y = 70.0, w = 525.0, h = 210.0}} end},
            ShipSystem = {SystemIdToName = function(id) return "system" .. id end},
            Resources = {ImageExists = function(_, name) return not name:find("_layer[23]") end, GetImageId = function(_, name) return name end,
                CreateImagePrimitiveString = function(_, name) return name end},
            Animations = {GetAnimation = function() return {info = {numFrames = 4.0, frameWidth = 35.0, frameHeight = 35.0, imageWidth = 315, imageHeight = 455},
                SetCurrentFrame = function() end, SetAnimationId = function() end, OnRender = function() g.drawn[#g.drawn + 1] = "crew" end} end},
            Mouse = {position = {x = 0.0, y = 0.0}}, WindowFrame = function() return {Draw = function() end} end,
            Pointf = function(x, y) return {x = x, y = y} end,
            Blueprints = {
                GetShipBlueprint = function() return {floorFile = "", systemInfo = setmetatable({has_key = function(_, id) return id == 0 end}, {__index = function() return {image = "inside"} end})} end,
                GetDroneBlueprint = function() end, GetAugmentBlueprint = function() end,
                GetBlueprintList = function(_, name) return list(name == "LIST_TEST" and {"ENGI", "SCRAP_COLLECTOR"} or {}) end,
                GetWeaponBlueprint = function(_, name) return {name = name, desc = {title = {GetText = function() return "Title " .. name end}}, typeName = "LASER", miniProjectiles = {size = function() return 0.0 end},
                    effects = {launchSounds = list{"laser1"}}} end},
            Sounds = {played = 0, PlaySoundMix = function(self) self.played = self.played + 1 end},
        },
        Defines = {
            InternalEvents = setmetatable({ON_TICK = "tick", JUMP_ARRIVE = "arrive", GET_RUN_SEED = "seed"}, {__index = function(_, k) return k end}),
            Chain = {CONTINUE = CONTINUE, PREEMPT = PREEMPT}, Evasion = {MISS = MISS, HIT = HIT},
            RenderEvents = {MAIN_MENU = "title", MOUSE_CONTROL = "mouse", GUI_CONTAINER = "gui", SHIP_MANAGER = "ship"},
        },
        Graphics = {GL_Color = function(...) return {...} end, CSurface = setmetatable({
            GL_RenderPrimitive = function(name) g.drawn[#g.drawn + 1] = name end, GL_RenderPrimitiveWithColor = function(name) g.drawn[#g.drawn + 1] = name end,
            GL_BlitImagePartial = function(name) g.drawn[#g.drawn + 1] = name end,
            GL_PushMatrix = function() g.depth = (g.depth or 0) + 1 end, GL_PopMatrix = function() g.depth = g.depth - 1 end,
        }, {__index = function() return function() end end}), freetype = {easy_measureWidth = function(_, text) return #text * 6.0 end, easy_print = function(_, _, _, text) g.status = text; g.texts = g.texts or {}; g.texts[text] = true end}},
        script = {
            on_init = function(f) g.init = f end,
            on_internal_event = function(e, f) g.callbacks[e] = f end,
            on_render_event = function(event, before, after) if event == "title" then g.renderTitle = after elseif event == "gui" then g.renderGui = after elseif event == "ship" then g.renderShip, g.renderShipBefore = after, before else g.render = after end end,
        },
        log = function() end,
    }, {__index = _G})
    g.env = env
    assert(load(scriptText, "@" .. path, "t", env))()
    g.box = env.FtlCoop.box
    g.box[ROLE] = role

    function g:start(scrap, isNew)
        if isNew then
            local _, seed = self.callbacks.seed(false, math.random(1, 1000))
            env.Hyperspace.Global.currentSeed = seed + 0.0
            env.Hyperspace.playerVariables = {} -- a new run starts without them
        end
        app.world.bStartedGame = true
        local ship = shipParts()
        ship.currentScrap = scrap + 0.0
        ship.jump_timer = {first = 85.0, second = 85.0}
        ship.crew = {ship.vCrewList[0]}
        ship.vCrewList = liveList(ship.crew)
        ship.AddCrewMemberFromString = function(s, name, race, intruder, room) local c = person(name, race, 0, 0, room); s.crew[#s.crew + 1] = c; return c end
        ship.fuel_count, ship.missiles, ship.drones, ship.cargo = 10.0, 8, 2, {"BOMB_1"}
        ship.GetMissileCount = function(s) return s.missiles + 0.0 end
        ship.GetDroneCount = function(s) return s.drones + 0.0 end
        ship.ModifyMissileCount = function(s, n) s.missiles = s.missiles + n end
        ship.ModifyDroneCount = function(s, n) s.drones = s.drones + n end
        ship.RemoveItem = function(s, name) for i, item in ipairs(s.cargo) do if item == name then table.remove(s.cargo, i); return end end end
        app.gui.equipScreen = {GetCargoHold = function() return list(ship.cargo) end, AddToCargo = function(_, name) if #ship.cargo >= 4 then ship.overCapacity = name end; table.insert(ship.cargo, name) end}
        ship.ModifyScrapCount = function(s, n, income)
            assert(income == false, "shared scrap must not count as income")
            s.currentScrap = math.max(0, s.currentScrap + n)
        end
        self.ships.player = ship
        self.ships.enemy = nil
        self.init(isNew)
    end
    function g:spawn(name, hull)
        if self.callbacks.CONSTRUCT_SHIP_MANAGER then self.callbacks.CONSTRUCT_SHIP_MANAGER({iShipId = 1.0}) end
        local systems = {}
        local function newSystem(id)
            return {
                healthState = {first = 4.0, second = 4.0}, iLockCount = 0.0, roomId = id % 3 + 0.0, iHackEffect = 0.0, bUnderAttack = false,
                GetId = function() return id + 0.0 end, LockSystem = function(s, n) s.iLockCount = n + 0.0 end,
                StopHacking = function(s) s.iHackEffect, s.bUnderAttack = 0.0, false end,
                AddDamage = function(s, n) local h = s.healthState; h.first = math.max(0.0, math.min(h.second, h.first - n)) end,
                IonDamage = function(s, n) s.iLockCount = s.iLockCount + n end,
                UpgradeSystem = function(s, n) s.healthState.second, s.healthState.first = s.healthState.second + n, s.healthState.first + n end,
                ForceIncreasePower = function() end,
            }
        end
        local boss = name:find("^BOSS_") ~= nil
        for _, id in ipairs(boss and {0, 1, 11} or {0, 1, 3}) do systems[id] = newSystem(id) end
        local guns = boss and {newSystem(11), newSystem(11), newSystem(11), systems[11]} or {}
        systems[9] = {GetId = function() return 9.0 end, iLockCount = 0.0, roomId = 2.0, healthState = {first = 2.0, second = 2.0}, AddDamage = systems[0].AddDamage, LockSystem = systems[0].LockSystem}
        local crew = {person("Ann", "human", 1, 1, 0), person("Bo", "mantis", 1, 1, 1), person("Cy", "human", 1, 1, 2)}
        local rooms, tiles, holes = {}, {}, {}
        for i = 0, 2 do rooms[i + 1] = {rect = {x = i * 70.0, y = 0.0, w = 70.0, h = 70.0}} end
        for x = 0, 5 do tiles[x] = {}; for y = 0, 1 do tiles[x][y] = {fDamage = 0.0} end end
        self.weapons = {}
        for i = 1, 2 do self.weapons[i] = {cooldown = {first = 0.0, second = 10.0}, powered = true, chargeLevel = 0.0} end
        for _, gun in ipairs(guns) do gun.projectileFactory = {cooldown = {first = 0.0, second = 10.0}, powered = true, chargeLevel = 0.0} end
        self.ships.enemy = {
            iShipId = 1.0, bDestroyed = false, systems = systems, guns = guns, artillerySystems = list(guns), crew = crew, vCrewList = liveList(crew), holes = holes,
            _targetable = {hostile = true}, jump_timer = {first = 0.0, second = 85.0}, GetWeaponList = function() return list(self.weapons) end,
            GetFireCount = function(_, room) local n = 0.0; for x = room * 2, room * 2 + 1 do for y = 0, 1 do if tiles[math.tointeger(x)][y].fDamage > 0 then n = n + 1 end end end; return n end,
            GetFire = function(_, x, y) return tiles[x][y] end, GetRoomCenter = function() return {x = 100.0, y = 100.0} end,
            StartFire = function(_, room) for x = room * 2, room * 2 + 1 do for y = 0, 1 do if tiles[x][y].fDamage <= 0 then tiles[x][y].fDamage = 100.0; return end end end end,
            AddCrewMemberFromString = function(_, n, race, intruder, room) local c = person(n, race, intruder and 0 or 1, 1, room); crew[#crew + 1] = c; return c end,
            bJumping = false, myBlueprint = {blueprintName = name}, ship = {hullIntegrity = {first = hull + 0.0, second = hull + 0.0}, vRoomList = list(rooms),
                GetHullBreaches = function() local open = {}; for _, h in ipairs(holes) do if h.fDamage > 0 then open[#open + 1] = h end end; return list(open) end,
                BreachRandomHull = function(_, room) holes[#holes + 1] = {roomId = room + 0.0, fDamage = 100.0} end},
            DamageHull = function(e, n) local h = e.ship.hullIntegrity; h.first = math.max(0, h.first - n) end,
            HasSystem = function(_, id) return systems[id] ~= nil end, GetSystem = function(_, id) return systems[id] end,
            shieldSystem = {chargeTime = 2.0, shields = {charger = 0.0, power = {first = 4.0, second = 4.0, super = {first = 0.0, second = 0.0}}}},
        }
    end
    function g:power() return self.ships.enemy.shieldSystem.shields.power end
    function g:fire(kind, x, y)
        local p = self:projectile(kind, {x = x + 0.0, y = y + 0.0})
        self.callbacks.PROJECTILE_FIRE(p, {blueprint = {name = "LASER_BURST_3", typeName = "LASER"}})
        return p
    end
    -- One update of a projectile that reaches the enemy now; follows the game's own collision code
    function g:impact(p, dodges)
        local c, enemy, power = self.callbacks, self.ships.enemy, self:power()
        local result
        c.PROJECTILE_PRE(p)
        if p.dead then result = "gone"
        else
            local _, dodge = c.GET_DODGE_FACTOR(enemy, dodges and 100 or 0)
            if dodge < 0 then dodge = 100 end -- the game compares it as an unsigned number
            if power.first > 0 then
                if dodge >= 100 then p.missed = true; result = "miss"
                else
                    c.SHIELD_COLLISION_PRE(enemy, p)
                    power.first = power.first - 1
                    c.SHIELD_COLLISION(enemy, p)
                    p.dead = true; result = "shield"
                end
            else
                local chain, evasion = c.DAMAGE_AREA(enemy, p, p.target, p.damage, 0, true)
                if evasion == MISS or (chain ~= PREEMPT and dodge >= 100) then p.missed = true; result = "miss"
                else
                    if chain ~= PREEMPT then enemy:DamageHull(p.damage.iDamage); enemy.systems[3]:AddDamage(1); c.DAMAGE_AREA_HIT(enemy, p) end
                    p.dead = true; result = "hull"
                end
            end
        end
        c.PROJECTILE_POST(p, false)
        return result
    end
    -- The window may be larger than the game's own 1280x720
    g.scale, g.dx, g.dy = 1, 0, 0
    function g:press(x, y)
        env.Hyperspace.Mouse.position = {x = x + 0.0, y = y + 0.0}
        return self.callbacks.ON_MOUSE_L_BUTTON_DOWN(math.floor(x * self.scale + self.dx + 0.5), math.floor(y * self.scale + self.dy + 0.5))
    end
    -- The user clicks; as in the real game, a click on a beacon or sector jumps right away
    function g:hover(x, y)
        local map, jumps = app.world.starMap, nil
        env.Hyperspace.Mouse.position = {x = x, y = y}
        map.potentialLoc = nil
        for i = 0, map.locations:size() - 1 do
            local loc = map.locations[i].loc
            if math.abs(loc.x + 385 - x) <= 10 and math.abs(loc.y + 123 - y) <= 10 then map.potentialLoc = map.locations[i]; jumps = map.locations[i] ~= map.currentLoc and map.locations[i] or nil end
        end
        return jumps
    end
    function g:click(x, y)
        local map, jumps = app.world.starMap, self:hover(x, y)
        if self:press(x, y) == PREEMPT then return "blocked" end
        if not map.bOpen then return "nothing" end
        if not map.bChoosingNewSector and math.abs(x - 860) <= 46 and math.abs(y - 587) <= 20 then
            if self.ships.player.fuel_count > 0 and app.world.starMap.worldLevel ~= 7 then return "nothing" end
            self.waits = (self.waits or 0) + 1; return "waited"
        end
        if map.bChoosingNewSector then
            if math.abs(x - 481) > 13 or (math.abs(y - 350) > 13 and math.abs(y - 400) > 13) then return "nothing" end
            app.world.starMap = newMap(y < 375 and 1 or 2, y < 375 and 1 or 2)
        elseif jumps then
            map.currentLoc, map.bOpen, map.potentialLoc = jumps, false, nil
        else return "nothing" end
        self.jumps = (self.jumps or 0) + 1
        self.callbacks.JUMP_LEAVE({iShipId = 0.0}); self.callbacks.arrive({iShipId = 0.0})
        return "jumped"
    end
    function g:beacon(i) local loc = app.world.starMap.locations[i].loc; return self:click(loc.x + 385, loc.y + 123) end
    function g:at()
        local map = app.world.starMap
        for i = 0, map.locations:size() - 1 do if map.locations[i] == map.currentLoc then return map.worldLevel * 100 + i end end
    end
    -- What the bridge does with a requested click
    function g:bridge()
        if self.box[CLICK] ~= (self.clicked or 0) then
            self.clicked = self.box[CLICK]
            if not self.deaf and self.clicked ~= 0 then
                local x, y = self.box[CLICK + 1], self.box[CLICK + 2]
                local tx, ty = (x - self.dx) / self.scale, (y - self.dy) / self.scale
                if self.clicked < 0 then
                    self.callbacks.ON_MOUSE_MOVE(x, y)
                    self:hover(tx, ty)
                else
                    self.presses = (self.presses or 0) + 1
                    self:click(tx, ty)
                end
            end
        end
    end
    function g:dialog(text, ...)
        local choices = {}
        for i, option in ipairs{...} do choices[i] = {text = option, rewards = {scrap = 0}, type = option:sub(1, 1) == "(" and 2.0 or option:sub(1, 1) == "~" and 1.0 or 0.0} end
        app.gui.choiceBox = {bOpen = text ~= nil, mainText = text or "", potentialChoice = -1.0, selectedChoice = -1.0, choices = list(choices)}
        app.gui.event_pause = text ~= nil
    end
    -- An enemy that gives up. The game only asks while it runs, and acts on the answer later
    function g:surrenders() self.offer = "offered" end
    function g:loop()
        local gui, enemy = app.gui, self.ships.enemy
        if self.offer == "offered" and not gui.bPaused and not gui.event_pause and enemy._targetable.hostile then
            self:dialog("We give up", "Accept", "Refuse"); self.offer = "asked"
        elseif self.offer == "asked" and gui.choiceBox.selectedChoice >= 0 then
            self.offer = gui.choiceBox.selectedChoice == 0 and "accepted" or "refused"
            if self.offer == "accepted" then enemy._targetable.hostile = false; self.ships.player.currentScrap = self.ships.player.currentScrap + 5 end
            self:dialog(nil)
        end
    end
    function g:hull() return self.ships.enemy.ship.hullIntegrity.first end
    -- Something a weapon of ours does to the enemy
    function g:strike(act)
        local p, c = self:projectile(LASER, {x = 1.0, y = 1.0}), self.callbacks
        c.PROJECTILE_PRE(p); c.DAMAGE_AREA(self.ships.enemy, p, p.target, p.damage, 0, true)
        act(self.ships.enemy)
        p.dead = true; c.PROJECTILE_POST(p, false)
    end
    function g:hit(n) self:strike(function(enemy) enemy:DamageHull(n) end) end
    function g:find(name)
        for _, ship in ipairs{self.ships.enemy, self.ships.player} do
            for _, c in ipairs(ship.crew) do if c.name == name and not c.bDead then return c end end
        end
    end
    -- Crew walk over to the other ship, as after a teleport
    function g:teleport(name, to)
        local c, from = self:find(name), nil
        for _, ship in pairs(self.ships) do for i, x in ipairs(ship.crew) do if x == c then from = ship; table.remove(ship.crew, i); break end end end
        assert(from); table.insert((to == 0 and self.ships.player or self.ships.enemy).crew, c); c.currentShipId = to + 0.0
        return c
    end
    function g:clean() -- the game forgets the dead
        for _, ship in pairs(self.ships) do for i = #ship.crew, 1, -1 do if ship.crew[i].bDead then table.remove(ship.crew, i) end end end
    end
    function g:scrap() return self.ships.player.currentScrap end
    function g:tick() self.texts = {}; self:bridge(); self:loop(); self.callbacks.tick(); self.drawn = {}; self.renderGui(); self.render(); assert((self.depth or 0) == 0, "unbalanced matrix") end
    return g
end

local function carry(from, to)
    for i = 0, FRAME - 1 do to.box[PEER + i] = from.box[OUT + i] end
end

local function pair()
    local a, b = newGame(1), newGame(2)
    a:tick(); b:tick()
    carry(a, b); carry(b, a)
    a.box[CONNECTED], b.box[CONNECTED] = 1, 1
    return a, b
end

local function settle(a, b)
    for _ = 1, 8 do a:tick(); b:tick(); carry(a, b); carry(b, a) end
    a:tick(); b:tick()
end

local passed = 0
local function check(name, got, want)
    if got ~= want then error(name .. ": got " .. tostring(got) .. ", want " .. tostring(want), 2) end
    passed = passed + 1
end

local function started()
    local a, b = pair()
    a:start(30, true); b:start(10, true)
    settle(a, b)
    return a, b
end

do -- concurrent purchases, then a reload
    local a,b = started()
    a.ships.player.currentScrap, b.ships.player.currentScrap = 10, 10
    settle(a,b)
    check("debt shown", a.status:find("shared debt 20",1,true) ~= nil,true)
    a:start(0,false); b:start(0,false); settle(a,b)
    b.ships.player.currentScrap = 25; settle(a,b)
    check("debt paid once", a:scrap(), 5)
    check("guest balance", b:scrap(), 5)
end

do -- seeds and starting scrap
    local a, b = started()
    check("same seed", a.env.Hyperspace.Global.currentSeed, b.env.Hyperspace.Global.currentSeed)
    check("host status", a.status, "CO-OP: linked, 0 ms")
    check("guest status", b.status, "CO-OP: linked, 0 ms")
    local va, vb = a.env.Hyperspace.playerVariables, b.env.Hyperspace.playerVariables
    check("checkpoint present", (va.coop_place or 0) > 0, true)
    check("same checkpoint", va.coop_place, vb.coop_place)
    check("run ID", (va.coop_run_hi - 1) * 65536 + va.coop_run_lo - 1, a.env.Hyperspace.Global.currentSeed)
    check("pooled scrap, host", a:scrap(), 40)
    check("pooled scrap, guest", b:scrap(), 40)
end

do -- the guest may start first; a second host run gets a new seed
    local a, b = pair()
    b:start(10, true); a:start(10, true)
    settle(a, b)
    check("guest first", a.status, "CO-OP: linked, 0 ms")
    local first = a.env.Hyperspace.Global.currentSeed
    a:start(10, true); settle(a, b)
    check("new seed", a.env.Hyperspace.Global.currentSeed ~= first, true)
    check("unlinked while runs differ", b.status, "CO-OP: different runs, guest must restart after host")
    b:start(10, true); settle(a, b)
    check("relinked", b.status, "CO-OP: linked, 0 ms")
    check("fresh scrap", a:scrap(), 20)
end

do -- spending, and both spending the last scrap at once
    local a, b = started()
    a:scrap(); a.ships.player.currentScrap = 15 -- host spends 25
    settle(a, b)
    check("guest sees spending", b:scrap(), 15)
    a.ships.player.currentScrap, b.ships.player.currentScrap = 0, 5 -- 15 and 10 spent together
    settle(a, b)
    check("overspent host", a:scrap(), 0); check("overspent guest", b:scrap(), 0)
    b.ships.player.currentScrap = 25 -- income pays off the 10 owed
    settle(a, b)
    check("debt paid, host", a:scrap(), 15); check("debt paid, guest", b:scrap(), 15)
end

do -- damage adds up, simultaneous hits both count, a kill reaches the other side
    local a, b = started()
    a:spawn("PIRATE", 12); b:spawn("PIRATE", 12)
    settle(a, b)
    a:hit(2); b:hit(3); settle(a, b)
    check("hull host", a:hull(), 7); check("hull guest", b:hull(), 7)
    a.ships.enemy.ship.hullIntegrity.first = 9; settle(a, b) -- repaired by 2
    check("repair reaches guest", b:hull(), 9)
    a:hit(9); a:tick(); a.ships.enemy = nil -- gone on the host before the guest hears of it
    settle(a, b)
    check("kill reaches guest", b:hull(), 0)
end

do -- arriving late to a fight already under way, and a different enemy is left alone
    local a, b = started()
    a:spawn("PIRATE", 12); a:tick(); a:hit(5); settle(a, b)
    b:spawn("PIRATE", 12); settle(a, b)
    check("late arrival", b:hull(), 7); check("host unchanged", a:hull(), 7)
    b.callbacks.arrive({iShipId = 0}); b.app.world.starMap.currentLoc.visited = 2
    b.ships.enemy = nil; b:tick()
    b:spawn("REBEL", 10); settle(a, b)
    a:hit(3); settle(a, b)
    check("other enemy untouched", b:hull(), 10)
end

do -- pause
    local a, b = started()
    a.app.gui.bPaused = true; settle(a, b)
    check("host pauses guest", b.app.gui.bPaused, true)
    b.app.gui.bPaused = false; settle(a, b)
    check("guest unpauses host", a.app.gui.bPaused, false)
    a.app.gui.bPaused = true; b.app.gui.bPaused = true; settle(a, b)
    check("both press, host", a.app.gui.bPaused, true); check("both press, guest", b.app.gui.bPaused, true)
end

do -- loading a save must not double the shared scrap
    local a, b = started()
    local seed = a.env.Hyperspace.Global.currentSeed
    local c, d = pair()
    c.env.Hyperspace.Global.currentSeed, d.env.Hyperspace.Global.currentSeed = seed, seed
    c:start(40, false); d:start(40, false)
    settle(c, d)
    check("loaded host", c:scrap(), 40); check("loaded guest", d:scrap(), 40)
end

do -- playing on while disconnected, then catching up
    local a, b = started()
    a.box[CONNECTED], b.box[CONNECTED] = 0, 0
    a:tick(); b:tick()
    a.ships.player.currentScrap = 50; b.ships.player.currentScrap = 35
    a:tick(); b:tick()
    check("link loss", a.status, "CO-OP: paused - reconnecting, unpause to play alone")
    check("reconnection banner", anyText(a, "CONNECTION LOST"), true)
    check("safety pause", b.app.gui.bPaused, true)
    check("no sync while apart", b:scrap(), 35)
    carry(a, b); carry(b, a); a.box[CONNECTED], b.box[CONNECTED] = 1, 1
    settle(a, b)
    check("recover banner", anyText(a, "LINK RESTORED"), true)
    check("no surprise restart", a.app.gui.bPaused, true)
    a.app.gui.bPaused = false; settle(a,b)
    check("resume hides banner", anyText(a, "LINK RESTORED"), false)
    check("resume shared", b.app.gui.bPaused,false)
    check("caught up host", a:scrap(), 45); check("caught up guest", b:scrap(), 45)
end

do -- the launcher has confirmed matching checkpoints
    local a,b = started()
    check("no false confirmation", anyText(a,"SHARED CHECKPOINT"), false)
    a.box[7] = 1
    a:tick()
    check("matched", anyText(a,"SHARED CHECKPOINT"), true)
    for i=1,55 do a:tick() end
    check("no repeat", anyText(a,"SHARED CHECKPOINT"), false)
    a.box[7] = 2
    a:tick()
    check("new confirmation", anyText(a,"SHARED CHECKPOINT"), true)
    local color = a.env.FtlCoop.more.linkColor
    check("low latency green",color(20,5)[2],1)
    check("high jitter yellow",color(20,40)[2],0.9)
    check("high latency red",color(250,0)[2],0.3)
end

do -- the helper disappears and CONNECTED is stuck at one
    local a,b = started()
    a.box[5] = 1
    for _=1,245 do a:tick() end
    check("stale helper pause", a.app.gui.bPaused,true)
    check("old peer cleared", a.env.FtlCoop.state.peer,nil)
    a.box[5] = 2; settle(a,b)
    check("heartbeat restored", a.env.FtlCoop.state.linked,true)
end

do -- compare converged values, ignore short network delays
    local a,b = started()
    a.ships.player.currentScrap = 48
    for _=1,185 do a:tick() end
    check("scrap warning advice", anyText(a, "press F9"), true)
    check("stale balance warning", a.env.FtlCoop.state.run.warning,2)
    settle(a,b)
    check("warning clears", a.env.FtlCoop.state.run.warning,0)
end

do -- a half-written frame must not be applied, not even for one tick
    local a, b = started()
    a.ships.player.currentScrap = 500; a:tick()
    b.box[PEER + 5] = a.box[OUT + 5] -- only the scrap word has arrived so far
    b:tick()
    check("half-written frame ignored", b:scrap(), 40)
    carry(a, b); b:tick()
    check("complete frame applied", b:scrap(), 500)
end

do -- shield layers, system damage, repairs and ion reach the other side exactly once
    local a, b = started()
    a:spawn("PIRATE", 12); b:spawn("PIRATE", 12); settle(a, b)
    a:impact(a:projectile(LASER, {x = 1, y = 1})); b:impact(b:projectile(LASER, {x = 1, y = 1})); settle(a, b)
    check("both popped one, host", a:power().first, 2); check("both popped one, guest", b:power().first, 2)
    a:power().first = 3.0; settle(a, b)
    check("recharge reaches guest", b:power().first, 3)
    b:power().first = 4.0; settle(a, b)
    check("the host decides on recharging", b:power().first, 3); check("host not changed by it", a:power().first, 3)
    local sa, sb = a.ships.enemy.systems, b.ships.enemy.systems
    sa[3]:AddDamage(1); b:strike(function() sb[3]:AddDamage(1) end); settle(a, b)
    check("system damage, host", sa[3].healthState.first, 2); check("system damage, guest", sb[3].healthState.first, 2)
    sa[3]:AddDamage(-1); settle(a, b)
    check("repair reaches guest", sb[3].healthState.first, 3)
    sb[1]:IonDamage(2); settle(a, b)
    check("ion, host", sa[1].iLockCount, 2); check("ion, guest", sb[1].iLockCount, 2)
end

do -- no flicker: the guest keeps its own hits while the host has yet to count them
    local a, b = started()
    a:spawn("PIRATE", 12); b:spawn("PIRATE", 12); settle(a, b)
    b:impact(b:projectile(LASER, {x = 1, y = 1})); b:strike(function(enemy) enemy.systems[3]:AddDamage(1) end)
    b:tick(); b:tick()
    check("own pop kept", b:power().first, 3); check("own system damage kept", b.ships.enemy.systems[3].healthState.first, 3)
end

do -- the original hit the hull, but the shield is back up when the copy gets there
    local a, b = started()
    a:spawn("PIRATE", 12); b:spawn("PIRATE", 12)
    a:power().first, b:power().first = 0.0, 0.0; settle(a, b)
    local shot = a:fire(LASER, 1, 2); settle(a, b); a:impact(shot)
    a:power().first = 2.0; settle(a, b)
    check("copy passes the shield", b:impact(b.shown[1]), "hull"); check("shield still up", b:power().first, 2)
end

do -- a second enemy while the first one's wreck is still there
    local a, b = started()
    a:spawn("PIRATE", 12); b:spawn("PIRATE", 12); settle(a, b)
    a:hit(12); settle(a, b)
    a.ships.enemy.bDestroyed, b.ships.enemy.bDestroyed = true, true; settle(a, b)
    a:spawn("PIRATE", 12); b:spawn("PIRATE", 12); settle(a, b)
    check("second enemy is whole", b:hull(), 12)
    b:hit(2); settle(a, b)
    check("second enemy is shared", a:hull(), 10)
end

do -- an open menu or event holds the other game, then lets go without leaving a pause behind
    local a, b = started()
    a:spawn("PIRATE", 12); b:spawn("PIRATE", 12); settle(a, b)
    a.app.gui.menu_pause = true; settle(a, b)
    check("held", b.app.gui.bPaused, true); check("no pause at the menu itself", a.app.gui.bPaused, false)
    a.app.gui.menu_pause = false; settle(a, b)
    check("released", b.app.gui.bPaused, false); check("released, host", a.app.gui.bPaused, false)
end

-- Every outcome is repeated by the copy, which changes nothing itself, in both directions
for _, case in ipairs{{"miss", 4, true}, {"shield", 4}, {"shield", 1}, {"hull", 0}} do
    for shooter = 1, 2 do
        local a, b = started()
        a:spawn("PIRATE", 12); b:spawn("PIRATE", 12)
        a:power().first, b:power().first = case[2] + 0.0, case[2] + 0.0
        settle(a, b)
        local s, w = a, b
        if shooter == 2 then s, w = b, a end
        local shot = s:fire(LASER, 33, 44); settle(a, b)
        check("copy shown once", #w.shown, 1); check("none at the shooter", #s.shown, 0)
        check("its sound plays", w.env.Hyperspace.Sounds.played, 1)
        check("leaves from the ship in the background", math.floor(w.shown[1].from.x + 0.5) .. "," .. math.floor(w.shown[1].from.y + 0.5), "453,-22")
        check("weapon", w.shown[1].weapon, "LASER_BURST_3"); check("target", w.shown[1].target.x, 33)
        check("entry angle", w.shown[1].entryAngle, shot.entryAngle)
        check("original", s:impact(shot, case[3]), case[1]); settle(a, b)
        local layers, hull, health = w:power().first, w:hull(), w.ships.enemy.systems[3].healthState.first
        check("damage arrived", hull, s:hull()); check("shield arrived", layers, s:power().first)
        check("copy", w:impact(w.shown[1], not case[3]), case[1]); settle(a, b)
        check("copy leaves shield", w:power().first, layers); check("copy leaves hull", w:hull(), hull)
        check("copy leaves systems", w.ships.enemy.systems[3].healthState.first, health)
        check("shooter unaffected", s:hull(), hull); check("shooter shield unaffected", s:power().first, layers)
    end
end

do -- shot down on the way; shots by the enemy; shots fired before linking; pause
    local a, b = started()
    a:spawn("PIRATE", 12); b:spawn("PIRATE", 12); settle(a, b)
    local shot = a:fire(LASER, 1, 2); settle(a, b)
    shot.dead = true; a.callbacks.PROJECTILE_POST(shot, false); settle(a, b)
    check("copy vanishes too", b:impact(b.shown[1]), "gone")
    local theirs = a:projectile(LASER, {x = 1.0, y = 1.0}, 1); theirs.destinationSpace = 0.0; theirs.currentSpace = 1.0
    a.callbacks.PROJECTILE_FIRE(theirs, {blueprint = {name = "X"}}); settle(a, b)
    check("enemy shots at the ally are shown", #b.shown, 2)
    local copy = table.remove(b.shown); copy.currentSpace = 1.0
    b.callbacks.PROJECTILE_PRE(copy); check("while they leave", copy.dead, false); b.callbacks.PROJECTILE_POST(copy)
    copy.currentSpace = 0.0; b.callbacks.PROJECTILE_PRE(copy); check("but never arrive here", copy.dead, true); b.callbacks.PROJECTILE_POST(copy)
    a.app.gui.bPaused = true; settle(a, b)
    a:fire(BEAM, 5, 6); settle(a, b)
    check("nothing appears while paused", #b.shown, 1)
    a.app.gui.bPaused = false; settle(a, b)
    check("appears afterwards", #b.shown, 2); check("as a beam", b.shown[2]:GetType(), BEAM)
    b.box[CONNECTED] = 0; b:tick()
    a:fire(LASER, 1, 2); a:tick(); carry(a, b); b.box[CONNECTED] = 1; settle(a, b)
    check("reconnect still paused", b.app.gui.bPaused, true)
    b.app.gui.bPaused = false; settle(a,b)
    check("old shots are skipped", #b.shown, 2)
    for _ = 1, 5 do a:fire(LASER, 1, 2) end; settle(a, b)
    check("a whole volley in one tick", #b.shown, 7)
end

do -- the other player's ship
    local a, b = started()
    b.ships.player.ship.hullIntegrity.first = 19.0; settle(a, b)
    local ship = a.env.FtlCoop.state.peer.ship
    check("hull", ship.hull, 19); check("shield", ship.shield .. "/" .. ship.shieldMax, "1/2")
    check("image name", ship.imageName, "kestral"); check("blueprint", ship.blueprint, "PLAYER_SHIP_HARD")
    check("image", ship.image.x .. "," .. ship.image.y, "-59,-33"); check("bubble", ship.ellipse.x .. "," .. ship.ellipse.y, "233,175")
    check("rooms", #ship.rooms, 2)
    local r1, r2 = ship.rooms[1], ship.rooms[2]
    check("room", table.concat({r1.x, r1.y, r1.w, r1.h}, ","), "0,70,70,35"); check("system", r1.system, 0)
    check("fires", r1.fires, 2); check("health", r1.health .. "/" .. r1.healthMax, "2/2")
    check("no system", r2.system, 31); check("oxygen", r2.oxygen, 40); check("breach", r2.breaches, 1)
    check("doors", #ship.doors, 2); check("open door", ship.doors[1].open, true); check("closed door", ship.doors[2].open, false)
    local crew = ship.crew[1]
    check("crew", #ship.crew, 1); check("crew place", crew.x .. "," .. crew.y, "507,157"); check("crew health", crew.health, 50)
    check("race", crew.race, "human"); check("crew color", crew.colors[1][1], 1.0); check("friendly", crew.hostile, false)
    check("hull drawn", table.concat(a.drawn, " "):find("ship/kestral_base.png", 1, true) ~= nil, true);
    check("ally flames", table.concat(a.drawn, " "):find("effects/thrusters_on.png", 1, true) ~= nil, true); check("crew drawn", table.concat(a.drawn, " "):find(" crew ", 1, true) ~= nil, true)
    a.drawn = {}; a.renderShipBefore({iShipId = 0.0}); check("its ship in the background", a.drawn[1], "ship/kestral_base.png")
    check("then its flames", a.drawn[#a.drawn], "effects/thrusters_on.png"); check("two flames", #ship.thrusters .. " " .. ship.thrusters[1].x .. "," .. ship.thrusters[1].y .. " " .. ship.thrusters[2].y, "2 1,6 276")
    a.drawn = {}; a.renderShipBefore({iShipId = 1.0}); check("not behind the enemy", #a.drawn, 0)
    local function click(x, y) return a:press(x, y) end
    check("click elsewhere", click(400, 300), CONTINUE); check("click on the view", click(1000, 200), PREEMPT)
    check("large", a.env.FtlCoop.state.viewLarge, true); check("click to shrink", click(400, 300), PREEMPT)
    a:spawn("PIRATE", 12); a.app.gui.shipPosition.x = 200.0; a:tick(); a.ships.enemy.bDestroyed = true; a:tick()
    check("moves aside for the enemy, even a wreck", click(1000, 200), CONTINUE); check("small view", click(700, 650), PREEMPT)
    local hasSystem = a.ships.player.HasSystem
    click(400, 300); a.ships.player.HasSystem = function(_, id) return id == 3.0 or id == 3 or id == 4 end
    check("not over the drones", click(700, 650), CONTINUE); check("above them", click(800, 500), PREEMPT); a.ships.player.HasSystem = hasSystem
    click(400, 300); a.app.gui.shipPosition.x = 350.0
    check("back once the window closes", click(1000, 200), PREEMPT); click(400, 300); a.ships.enemy = nil
    b.ships.player.cloneSystem = {clone = true, GetEffectivePower = function() return 1 end}
    b.ships.player.crew[1] = nil; settle(a, b)
    check("crew gone", #a.env.FtlCoop.state.peer.ship.crew, 0)
    a.box[CONNECTED] = 0; a:tick()
    a.drawn = {}; a.renderShipBefore({iShipId = 0.0}); check("no ship in the background when alone", #a.drawn, 0)
    check("nothing drawn when alone", #a.drawn, 0); check("clicks pass when alone", click(1000, 200), CONTINUE)
end

-- Random play over a bad link: frames get lost, half-written, or arrive late
for _ = 1, 60 do
    local a, b = started()
    local hullMax, dealt, scrap, crewDealt = 400, 0, 40, 0
    a:spawn("BOSS", hullMax); b:spawn("BOSS", hullMax)
    settle(a, b) -- the game ticks before anything can hit a new enemy
    for _, g in ipairs{a, b} do local c = g:find("Ann"); c.health.second = 9000.0; c.health.first = 9000.0 end
    settle(a, b)
    for _ = 1, 200 do
        for _, g in ipairs{a, b} do
            local r = math.random()
            if r < 0.15 then local n = math.random(1, 3); if g:hull() > n then g:hit(n); dealt = dealt + n end
            elseif r < 0.3 then local n = math.random(1, 20); g.ships.player.currentScrap = g:scrap() + n; scrap = scrap + n
            elseif r < 0.35 and g:scrap() >= 5 then g.ships.player.currentScrap = g:scrap() - 5; scrap = scrap - 5
            elseif r < 0.4 then g.app.gui.bPaused = not g.app.gui.bPaused
            elseif r < 0.5 then if g:power().first > 0 then g:impact(g:projectile(LASER, {x = 1, y = 1})) end
            elseif r < 0.55 then local p = g:power(); p.first = math.min(p.second, p.first + 1)
            elseif r < 0.6 then g:strike(function(enemy) enemy.systems[math.random() < 0.5 and 1 or 3]:AddDamage(1) end)
            elseif r < 0.65 then g.ships.enemy.systems[math.random() < 0.5 and 1 or 3]:AddDamage(math.random() < 0.5 and 1 or -1)
            elseif r < 0.7 then g:strike(function(enemy) enemy:StartFire(math.random(0, 2)) end)
            elseif r < 0.73 then g:strike(function(enemy) enemy.ship:BreachRandomHull(math.random(0, 2)) end)
            elseif r < 0.76 then g.ships.enemy:GetFire(math.random(0, 5), math.random(0, 1)).fDamage = 0.0
            elseif r < 0.8 then g:strike(function(enemy) local c = enemy.crew[1]; if c and c.health.first > 6 then c:DirectModifyHealth(-5); crewDealt = crewDealt + 5 end end) end
            g:tick()
        end
        for _, p in ipairs{{a, b}, {b, a}} do
            local r = math.random()
            if r < 0.5 then carry(p[1], p[2])
            elseif r < 0.7 then for i = 0, math.random(0, FRAME - 1) do p[2].box[PEER + i] = p[1].box[OUT + i] end end
        end
    end
    settle(a, b)
    check("random: scrap equal", a:scrap(), b:scrap())
    check("random: scrap total", a:scrap(), math.max(0, scrap))
    check("random: hull equal", a:hull(), b:hull())
    check("random: hull total", a:hull(), math.max(0, hullMax - dealt))
    check("random: shield equal", a:power().first, b:power().first)
    for _, id in ipairs{0, 1, 3} do
        check("random: system equal", a.ships.enemy.systems[id].healthState.first, b.ships.enemy.systems[id].healthState.first)
    end
    for room = 0, 2 do
        check("random: fires equal", a.ships.enemy:GetFireCount(room), b.ships.enemy:GetFireCount(room))
        check("random: breaches equal", #a.ships.enemy.holes >= 0 and a.env.FtlCoop.state.encounter.rooms[room].holes, b.env.FtlCoop.state.encounter.rooms[room].holes)
    end
    check("random: crew health", a:find("Ann").health.first, 9000.0 - crewDealt); check("random: crew equal", b:find("Ann").health.first, 9000.0 - crewDealt)
    check("random: pause equal", a.app.gui.bPaused, b.app.gui.bPaused)
end

local function openMaps(a, b) a.app.world.starMap.bOpen, b.app.world.starMap.bOpen = true, true end
local function travel(a, b) for _ = 1, 3 do settle(a, b) end end

do -- a jump needs both players and the same beacon
    local a, b = started()
    openMaps(a, b)
    check("first vote", a:beacon(1), "blocked"); travel(a, b)
    check("host stays", a:at(), 0); check("guest stays", b:at(), 0)
    check("ally sees it", b.texts["ALLY has chosen: pick the same place to jump"], true)
    check("other vote", b:beacon(2), "blocked"); travel(a, b)
    check("no agreement, host", a:at(), 0); check("no agreement, guest", b:at(), 0)
    check("says so", a.texts["You chose different places: one of you has to change"], true)
    b:beacon(1); travel(a, b)
    check("host jumps", a:at(), 1); check("guest jumps", b:at(), 1)
    check("once, host", a.jumps, 1); check("once, guest", b.jumps, 1)
    openMaps(a, b); travel(a, b)
    check("old votes are gone", a:at() + b:at(), 2)
    b:beacon(3); travel(a, b); b:beacon(3); travel(a, b) -- takes it back
    a:beacon(3); travel(a, b)
    check("withdrawn vote", a:at() + b:at(), 2)
end

do -- with no fuel, both wait together; a player who cannot wait leaves the other on their own
    local a, b = started()
    a.ships.player.fuel_count, b.ships.player.fuel_count = 0.0, 0.0; settle(a, b); openMaps(a, b)
    check("first wait", a:click(860, 587), "blocked"); travel(a, b)
    check("nobody waited", (a.waits or 0) + (b.waits or 0), 0); check("ally told", b.texts["ALLY wants to wait: press WAIT to wait together"], true)
    check("second wait", b:click(860, 587), "blocked"); travel(a, b)
    check("both waited once", (a.waits or 0) .. "/" .. (b.waits or 0), "1/1"); check("still here", a:at() + b:at(), 0)
    openMaps(a, b); b.ships.player.fuel_count = 3.0; settle(a, b)
    check("alone", a:click(860, 587), "waited"); travel(a, b); check("only once more", (a.waits or 0) .. "/" .. (b.waits or 0), "2/1")
end

do -- a 1440p and a 1080p screen
    local a, b = started()
    a.scale, b.scale = 2, 1.5
    openMaps(a, b); check("1440p vote", a:beacon(3), "blocked"); check("1080p vote", b:beacon(3), "blocked"); travel(a, b)
    check("1440p", a:at(), 3); check("1080p", b:at(), 3); check("one try each", a.presses + b.presses, 2)
end

do -- independent offsets and scales, and a click elsewhere after voting
    local a, b = started()
    a.scale, a.dx, b.scale, b.dy = 1.333, 560, 0.85, 170
    openMaps(a, b); a:beacon(1); a:press(771, 541); b:beacon(1); travel(a, b)
    check("offset jumps", a:at() == 1 and b:at() == 1, true)
    check("no duplicate", a.presses + b.presses, 2)
end

do -- In two windows the guest can move off the hover while the host commits.
    for _,phase in ipairs{"move","press"} do
        local a,b=started()
        openMaps(a,b); b:beacon(3); a:beacon(3)
        local interrupted=false
        for i=1,40 do
            local number=b.box[CLICK]
            if not interrupted and (phase=="move" and number<0 or phase=="press" and number>0) then
                b.dx=120; interrupted=true
            end
            a:tick(); b:tick(); carry(a,b); carry(b,a)
            b.dx=0
        end
        check("guest interruption "..phase,interrupted,true)
        check("guest auto retry "..phase,b:at(),3)
        check("guest jumps once "..phase,b.jumps,1)
        check("host jumps once "..phase,a.jumps,1)
    end
end

do -- resizing puts the old cursor right on the wrong beacon
    local a, b = started()
    openMaps(a, b); a:beacon(3); a.dx = 120; b:beacon(3); travel(a, b)
    check("wrong hover never pressed", a.presses, nil)
    check("guest arrived", b:at(), 3)
    check("confirm offered", anyText(a, "click the marked destination"), true)
    check("wrong manual beacon blocked", a:beacon(1), "blocked")
    check("confirm correct beacon", a:beacon(3), "jumped")
    travel(a, b); check("one jump per player", a.jumps + b.jumps, 2)
end

do -- jump 21 of the lab campaign overlapped a hidden support-strike button
    local a, b = started()
    b.scale = 1.25
    for _, g in ipairs{a, b} do
        g.app.world.starMap.locations[3].loc = {x=617.0, y=249.0}
        g.env.FtlCoop.state.sector = {}
        g:spawn("AUTO_BASIC", 14)
    end
    settle(a,b)
    for _, g in ipairs{a, b} do
        g.ships.enemy.ship.hullIntegrity.first = 0
        g.ships.enemy.bDestroyed = true
    end
    settle(a,b)
    -- FTL closes the enemy panel after the explosion and returns to the idle layout.
    for _, g in ipairs{a,b} do g.ships.enemy = nil end
    settle(a,b)
    openMaps(a,b); a:beacon(3); b:beacon(3); travel(a,b)
    for _, g in ipairs{a,b} do
        check("no support strike under the map", g.env.FtlCoop.state.strikeCount, 0)
        check("overlapping exit confirmed", g:at(), 3)
        check("exit single arrival", g.jumps, 1)
        check("no extra presses", g.presses, 1)
    end
end

do -- closing the map during a hover does not use up both attempts
    local a, b = started()
    openMaps(a, b); a:beacon(1); b:beacon(1)
    local interruptions = 0
    for _ = 1, 50 do
        if interruptions < 3 and a.box[CLICK] < 0 then
            a.app.world.starMap.bOpen = false
            interruptions = interruptions + 1
        end
        a:tick(); b:tick(); carry(a, b); carry(b, a)
    end
    check("repeated interruptions", interruptions, 3)
    check("exactly one shared jump after reopening", a.jumps == 1 and b.jumps == 1 and a:at() == b:at(), true)
end

do -- movement between hover and press cannot override the destination
    local a, b = started()
    openMaps(a, b); a:beacon(3); b:beacon(3)
    for _ = 1, 12 do
        if a.box[CLICK] > 0 then a.dx = 120 end
        a:tick(); b:tick(); carry(a, b); carry(b, a)
    end
    check("changed hover rejected at press", a:at(), 0)
    check("only the voted destination can be confirmed", a:beacon(3), "jumped")
    travel(a, b); check("together after confirmation", a:at() == b:at(), true)
end

do -- votes work with the map closed, wait for a dialog and for the drive
    local a, b = started()
    openMaps(a, b); a:beacon(2); a.app.world.starMap.bOpen = false
    a:dialog("Hail", "Yes", "No"); b:beacon(2); travel(a, b)
    check("guest goes", b:at(), 2); check("host reads first", a:at(), 0)
    check("dialog clicks pass through during travel", a:press(123, 235), CONTINUE)
    b.app.world.starMap.bOpen = true; settle(a, b)
    check("guest waits for host", b:beacon(3), "blocked")
    a:dialog(nil); travel(a, b)
    check("host follows", a:at(), 2) -- the saved map point survives a temporary dialog
    openMaps(a, b); b.ships.player.jump_timer.first = 10.0; a:beacon(3); b:beacon(3); travel(a, b)
    check("drive not ready", a:at() + b:at(), 4)
    b.ships.player.jump_timer.first = 85.0; travel(a, b)
    check("drive ready", a:at() + b:at(), 6)
end

do -- the next sector
    local a, b = started()
    a.scale, a.dx, b.scale, b.dy = 1.5, 82, 2, 130
    openMaps(a, b); a.app.world.starMap.bChoosingNewSector = true
    check("sector vote", a:click(481, 400), "blocked")
    check("sector key blocked", a.callbacks.ON_KEY_DOWN(49), PREEMPT); travel(a, b)
    check("hint", b.texts["ALLY chose the next sector: press NEXT SECTOR to choose yours"], true)
    b.app.world.starMap.bChoosingNewSector = true
    b:click(481, 350); travel(a, b); check("different sectors", a:at() + b:at(), 0)
    b:click(481, 400); travel(a, b)
    check("host sector", a:at(), 200); check("guest sector", b:at(), 200)
end

do -- the next sector is chosen together even when apart: wait at the exit, or follow
    local a, b = started()
    b.box[CONNECTED] = 0; b:tick(); b.app.world.starMap.bOpen = true; check("apart", b:beacon(1), "jumped"); b.box[CONNECTED] = 1; travel(a, b)
    a.app.world.starMap.bOpen, a.app.world.starMap.bChoosingNewSector = true, true
    check("wait at the exit", a:click(481, 400), "blocked"); settle(a, b); check("told", a.texts["Wait for ALLY at the exit: you choose the next sector together"], true)
    check("no key either", a.callbacks.ON_KEY_DOWN(49), PREEMPT)
    a.box[CONNECTED] = 0; a:tick(); check("alone it goes", a:click(481, 400), "jumped")
    a.box[CONNECTED] = 1; travel(a, b); b.app.world.starMap.bOpen, b.app.world.starMap.bChoosingNewSector = true, true; settle(a, b)
    check("only where ALLY went", b:click(481, 350), "blocked"); settle(a, b); check("told to follow", b.texts["ALLY went ahead: follow them to the sector marked ALLY"], true)
    check("follows", b:click(481, 400), "jumped"); check("same sector", b:at(), 200)
end

do -- events that move the rebel fleet count for both, and once if both games show the same one
    local a, b = started()
    local function event(g, amount, text)
        local map = g.app.world.starMap
        map.pursuitDelay = map.pursuitDelay + amount -- what the game itself does
        g.callbacks.PRE_CREATE_CHOICEBOX({modifyPursuit = amount + 0.0, text = {GetText = function() return text end}})
    end
    local function delays() return a.app.world.starMap.pursuitDelay .. "/" .. b.app.world.starMap.pursuitDelay end
    event(a, -2, "You hide"); travel(a, b); check("taken over", delays(), "-2.0/-2.0"); check("told", b.texts["ALLY delayed the rebel fleet by 2 jumps"], true)
    event(b, -2, "You hide"); travel(a, b); check("same event once", delays(), "-2.0/-2.0")
    event(b, 1, "Spotted"); travel(a, b); check("closer", delays(), "-1.0/-1.0")
    travel(a, b); check("only once", delays(), "-1.0/-1.0")
    event(a, -2, "You hide"); travel(a, b); check("the same text again is new", delays(), "-3.0/-3.0")
end

do -- apart, alone, or with a dead ally, everyone jumps freely; they can meet again
    local a, b = started()
    a.box[CONNECTED] = 0; a:tick(); a.app.world.starMap.bOpen = true
    check("alone", a:beacon(1), "jumped")
    a.box[CONNECTED] = 1; travel(a, b); openMaps(a, b); settle(a, b)
    check("free when apart", b:beacon(1), "jumped"); travel(a, b); openMaps(a, b)
    check("together again", a:beacon(2), "blocked")
    b.env.FtlCoop.more.mayGoDown = function() return false end -- no second chance here
    b.ships.player.ship.hullIntegrity.first = 0.0; settle(a, b)
    check("ally is dead", a:beacon(2), "jumped")
end

do -- boarding, clone priority, last crew rescue and compact store button
    local a, b = started()
    a:spawn("PIRATE", 12); b:spawn("PIRATE", 12); settle(a, b)
    local crew = b:find("Jill")
    b:teleport("Jill", 1); b.app.gui.menu_pause = true
    for _ = 1, 10 do settle(a, b) end
    check("boarding the enemy is not the end", a.app.gui.bPaused, true)
    b.ships.player.cloneSystem = {GetEffectivePower = function() return 1 end}
    crew.clone_ready = true
    crew.health.first = 0.0; b.app.gui.menu_pause = false -- not flagged as dead
    crew = nil
    for _ = 1, 10 do settle(a, b) end
    a.app.world.starMap.bOpen = true; settle(a, b)
    check("a clone bay may still help", a:beacon(1), "blocked"); a.app.world.starMap.bOpen = false
    local sb = b.env.FtlCoop.state
    check("no emergency pilot during cloning", sb.down, false)
    b.ships.player.cloneSystem = nil
    b.callbacks.SHIP_LOOP(b.ships.player)
    settle(a, b)
    check("last crew rescue", sb.down, true)
    check("still in the run", sb.lost, false)
    check("one emergency pilot", b.env.FtlCoop.more.survivors(b.ships.player), 1)
    check("disabled status without expanding", anyText(a, "find a store"), true)
    a.app.world.starMap.currentLoc.event = {store = true}
    a.ships.player.currentScrap = 150.0; settle(a, b)
    check("small view revive", anyText(a, "REVIVE ALLY"), true)
    a:press(825, 699); a:press(825, 699); settle(a, b)
    check("crew revived", sb.down, false)
    check("crew rescue restores seven hull", b.ships.player.ship.hullIntegrity.first, 7)
    check("two survivors", b.env.FtlCoop.more.survivors(b.ships.player), 2)
    check("one charge", a.env.Hyperspace.playerVariables.coop_revives, 1)
end

do -- the click never works: give up and say so, without getting stuck
    local a, b = started()
    a.deaf = true; openMaps(a, b); a:beacon(1); b:beacon(1)
    for _ = 1, 80 do settle(a, b) end
    check("guest went", b:at(), 1); check("host did not", a:at(), 0)
    check("bounded retries", a.env.FtlCoop.state.clicks, 2)
    a.deaf = false; a.app.world.starMap.bOpen = true
    check("host follows by hand", a:beacon(1), "jumped")
    -- the host restarts its game at this beacon
    a:start(40, false); travel(a, b); openMaps(a, b)
    a:beacon(2); b:beacon(2); travel(a, b)
    check("after a restart", a:at() + b:at(), 4)
end

do -- story choices are free, but shown
    local a, b = started()
    a:dialog("A ship hails you", "Attack", "Leave"); b:dialog("A ship hails you", "Attack", "Leave", "(Engi) Hack"); settle(a, b)
    a.app.gui.choiceBox.potentialChoice = 1.0; a:click(250, 260); a:dialog("You leave", "Continue"); settle(a, b)
    check("same dialog", b.texts["ALLY chose 2. Leave"], true)
    a.callbacks.ON_KEY_DOWN(49); a:dialog(nil); settle(a, b)
    check("continue is no choice", b.texts["ALLY chose: Continue"], nil)
    check("guest still free", b.callbacks.ON_KEY_DOWN(51), CONTINUE)
    b:dialog(nil); settle(a, b)
    check("guest's own choice", a.texts["ALLY chose: (Engi) Hack"], true)
    b:dialog("Another", "x", ("\xC3\xA9"):rep(80)); settle(a, b); b.callbacks.ON_KEY_DOWN(50); b:dialog(nil); settle(a, b)
    check("long text", a.texts["ALLY chose:"] and a.texts[("\xC3\xA9"):rep(48) .. "..."], true)
    for i = 1, 6 do b:dialog("Event " .. i, "x" .. i, "y"); b:tick(); b.callbacks.ON_KEY_DOWN(49) end
    b:dialog(nil); settle(a, b)
    check("many at once: the latest", a.texts["ALLY chose: x6"], true)
end

do -- a surrender needs the same answer from both
    local function fighting()
        local a, b = started()
        a:spawn("PIRATE", 12); b:spawn("PIRATE", 12); for _ = 1, 8 do settle(a, b) end
        return a, b
    end
    local function key(g, digit) return g.callbacks.ON_KEY_DOWN(48 + digit) end
    local function wait(a, b, n) for _ = 1, n do a:tick(); b:tick(); carry(a, b); carry(b, a) end; a:tick(); b:tick() end
    for first = 1, 2 do
        local a, b = fighting()
        local g, o = first == 1 and a or b, first == 1 and b or a
        local scrap = a:scrap()
        g:surrenders(); g:tick(); g:tick(); carry(g, o); o:surrenders(); wait(a, b, 8)
        check("asked too, although the first one waits", o.offer, "asked")
        check("told", g.texts["You both have to choose the same answer"], true)
        check("the game has to wait", key(g, 1), PREEMPT); wait(a, b, 8)
        check("no answer yet", g.offer .. o.offer, "askedasked")
        check("own vote", g.texts["You want: 1. Accept"] and g.texts["Waiting for ALLY"], true)
        check("other vote", o.texts["ALLY wants: 1. Accept"] and o.texts["Choose the same to agree"], true)
        wait(a, b, 200); check("waits as long as it takes", g.offer .. o.offer, "askedasked")
        key(o, 2); wait(a, b, 8); check("no agreement", g.offer .. o.offer, "askedasked")
        check("told so", o.texts["You want: 2. Refuse"] and o.texts["ALLY wants: 1. Accept"] and o.texts["Choose the same answer to go on"], true)
        o.app.gui.choiceBox.potentialChoice = 0.0; check("a click works as well", o:press(250, 260), PREEMPT); wait(a, b, 8)
        check("agreed", g.offer .. o.offer, "acceptedaccepted"); check("both rewards", a:scrap(), scrap + 10); check("shared", b:scrap(), scrap + 10)
        check("nobody waits", a.app.gui.bPaused or b.app.gui.bPaused, false)
    end
    do -- both change their mind at the same moment
        local a, b = fighting()
        a:surrenders(); b:surrenders(); wait(a, b, 8); key(a, 1); key(b, 2); wait(a, b, 8); check("different", a.offer .. b.offer, "askedasked"); key(a, 2); key(b, 1); wait(a, b, 8)
        check("refused together", a.offer .. b.offer, "refusedrefused")
        check("the fight goes on", a.ships.enemy._targetable.hostile and b.ships.enemy._targetable.hostile, true)
        wait(a, b, 200); check("no peace", a.ships.enemy._targetable.hostile and b.ships.enemy._targetable.hostile, true)
    end
    for who = 1, 2 do -- only one is asked
        local a, b = fighting()
        local g, o = who == 1 and a or b, who == 1 and b or a
        g:surrenders(); wait(a, b, 4); key(g, 1); wait(a, b, 4); check("gives the other time", g.offer, "asked")
        wait(a, b, 150); check("answers alone", g.offer, "accepted")
        check("peace for both", o.ships.enemy._targetable.hostile, false); check("told why", o.texts["ALLY made peace with this ship"], true)
    end
    do -- asked later than the other, who refused alone
        local a, b = fighting()
        a:surrenders(); wait(a, b, 4); key(a, 2); wait(a, b, 150); check("alone", a.offer, "refused")
        check("no peace from that", b.ships.enemy._targetable.hostile, true)
        b:surrenders(); wait(a, b, 8); check("same answer", b.offer, "refused")
    end
    do -- the link breaks while waiting
        local a, b = fighting()
        a:surrenders(); b:surrenders(); wait(a, b, 8); key(b, 1); wait(a, b, 8); check("waiting", b.offer, "asked")
        a.box[CONNECTED], b.box[CONNECTED] = 0, 0; b:tick(); b:tick(); check("own vote counts", b.offer, "accepted")
        a:tick(); key(a, 2); a:tick(); a:tick(); check("free", a.offer, "refused")
    end
    do -- all of the crew dead is no peace: the other game still has to give its reward
        local a, b = fighting()
        a:surrenders(); b:surrenders(); wait(a, b, 8); key(a, 2); key(b, 2); wait(a, b, 8)
        for _, c in ipairs(a.ships.enemy.crew) do c.bDead = true end
        a.ships.enemy._targetable.hostile = false; wait(a, b, 100); check("left alone", b.ships.enemy._targetable.hostile, true)
    end
    do -- a question when a ship arrives needs both, and what it costs is paid once
        local a, b = started()
        a:spawn("PIRATE", 12); b:spawn("PIRATE", 12); a:dialog("Pay?", "Yes", "No"); b:dialog("Pay?", "Yes", "No")
        for _, g in ipairs{a, b} do g.app.gui.choiceBox.choices[0].rewards.scrap = -20 end
        settle(a, b)
        check("asks both", key(a, 1), PREEMPT); wait(a, b, 4); check("not yet", a.app.gui.choiceBox.selectedChoice, -1.0)
        key(b, 1); wait(a, b, 8)
        check("chosen", a.app.gui.choiceBox.selectedChoice .. "/" .. b.app.gui.choiceBox.selectedChoice, "0/0")
        local before = a:scrap()
        a.ships.player.currentScrap = a:scrap() - 20; b.ships.player.currentScrap = b:scrap() - 20; wait(a, b, 8)
        check("paid once", a:scrap() .. "/" .. b:scrap(), (before - 20) .. "/" .. (before - 20))
        b.ships.player.currentScrap = b:scrap() - 5; wait(a, b, 70); check("later spending counts", a:scrap(), before - 25)
        a:dialog("Hire?", "Yes", "No"); b:dialog("Hire?", "Yes", "No")
        for _, g in ipairs{a, b} do g.app.gui.choiceBox.choices[0].rewards.scrap = -5 end
        settle(a, b); key(a, 1); key(b, 1); wait(a, b, 100)
        before = a:scrap(); a:dialog(nil); b:dialog(nil); a.ships.player.currentScrap = a:scrap() - 5; b.ships.player.currentScrap = b:scrap() - 5; wait(a, b, 8)
        check("paid once when the window closes", a:scrap() .. "/" .. b:scrap(), (before - 5) .. "/" .. (before - 5))
    end
    do -- one with an option nobody can afford is still asked in both, and that option cannot be chosen
        local a, b = started()
        a:spawn("PIRATE", 12); b:spawn("PIRATE", 12); a:dialog("Hire?", "~Pay 25", "Pay 13"); b:dialog("Hire?", "~Pay 25", "Pay 13"); settle(a, b)
        check("greyed", key(a, 1), PREEMPT); key(b, 1); wait(a, b, 8); check("nothing chosen", a.app.gui.choiceBox.selectedChoice, -1.0)
        key(a, 2); key(b, 2); wait(a, b, 8)
        check("the other", a.app.gui.choiceBox.selectedChoice .. "/" .. b.app.gui.choiceBox.selectedChoice, "1/1")
    end
    do -- one with options only some ships have is everyone's own
        local a, b = fighting()
        a:dialog("Pay?", "Yes", "(Engi) Hack"); b:dialog("Pay?", "Yes"); settle(a, b); check("own options", key(a, 2), CONTINUE)
    end
end

do -- enemy crew get the names they have in the host's game
    local a, b = started()
    a:spawn("PIRATE", 12); b:spawn("PIRATE", 12)
    for _, c in ipairs(b.ships.enemy.crew) do c.name = "Other" .. c.name end
    settle(a, b); settle(a, b)
    local same = true
    for i, c in ipairs(b.ships.enemy.crew) do if c.name ~= a.ships.enemy.crew[i].name then same = false end end
    check("same names", same, true)
end

do -- an uneven link delays the copies of shots, up to a limit
    local a, b = started()
    a:spawn("PIRATE", 12); b:spawn("PIRATE", 12); settle(a, b)
    b.box[JITTER] = 300; a:fire(LASER, 1, 2); a:tick(); carry(a, b)
    for _ = 1, 5 do b:tick() end
    check("held back", #b.shown, 0); for _ = 1, 4 do b:tick() end
    check("then shown", #b.shown, 1)
end

local function fight() local a, b = started(); a:spawn("PIRATE", 12); b:spawn("PIRATE", 12); settle(a, b); return a, b end
local function long(a, b) for _ = 1, 10 do settle(a, b) end end

do -- the host's enemy crew lead, the guest's follow; the guest's own hits count once
    local a, b = fight()
    a:find("Bo").iRoomId = 2.0; a:find("Ann").health.first = 60.0; b:find("Ann").health.first = 10.0; settle(a, b)
    check("walks along", b:find("Bo").iRoomId, 2); check("host's health counts", b:find("Ann").health.first, 60); check("not the guest's", a:find("Ann").health.first, 60)
    b:strike(function() b:find("Ann"):DirectModifyHealth(-15) end); b:tick()
    check("own hit kept", b:find("Ann").health.first, 45); settle(a, b)
    check("guest's hit, host", a:find("Ann").health.first, 45); check("guest's hit, guest", b:find("Ann").health.first, 45)
    a:find("Cy"):DirectModifyHealth(-200); long(a, b); check("death reaches guest", b:find("Cy"), nil)
    local _, _, idle = b.callbacks.CALCULATE_STAT_POST(b:find("Bo"), "NO_AI", nil, 0, false); check("puppets do not think", idle, true)
    for _, stat in ipairs{"DAMAGE_MULTIPLIER", "RANGED_DAMAGE_MULTIPLIER"} do
        local _, remote = b.callbacks.CALCULATE_STAT_POST(b:find("Bo"), stat, nil, 1, false)
        local _, localDamage = a.callbacks.CALCULATE_STAT_POST(a:find("Bo"), stat, nil, 1, false)
        check("no duplicate boarding damage", remote, 0)
        check("host resolves hits", localDamage, 1)
    end
    local _, _, free = a.callbacks.CALCULATE_STAT_POST(a:find("Bo"), "NO_AI", nil, 0, false); check("the host's do", free, false)
    a.box[CONNECTED], b.box[CONNECTED] = 0, 0; a:tick(); b:tick()
    _, _, idle = b.callbacks.CALCULATE_STAT_POST(b:find("Bo"), "NO_AI", nil, 0, false); check("alone they wake up", idle, false)
end

do -- let the last death finish even if the host already sees salvage
    local a, b = fight()
    for _, c in ipairs(a.ships.enemy.crew) do c:DirectModifyHealth(-500) end
    a.app.gui.menu_pause = true
    for _ = 1, 4 do settle(a, b) end
    check("guest can finish death animation", b.app.gui.bPaused, false)
    long(a, b); long(a, b)
    check("grace ends", b.app.gui.bPaused, true)
end

do -- the guest's copy of the crew is wrong: one too many, one missing
    local a, b = started()
    a:spawn("PIRATE", 12); b:spawn("PIRATE", 12)
    table.remove(b.ships.enemy.crew, 2); table.insert(b.ships.enemy.crew, person("Zed", "rock", 1, 1, 0)); long(a, b)
    check("missing one is added", b:find("Bo") ~= nil, true); check("extra one goes", b:find("Zed"), nil)
end

for who = 1, 2 do -- boarders show up in the other game and the host's fight decides
    local a, b = fight()
    local s, w = a, b; if who == 2 then s, w = b, a end
    s:teleport("Jill", 1).iRoomId = 1.0; settle(a, b)
    local twin = w:find("ALLY-Jill")
    check("stand-in", twin ~= nil, true); check("on our side", twin.iShipId, 0); check("room", twin.iRoomId, 1); check("health", twin.health.first, 50)
    s:find("Jill").iRoomId = 2.0; settle(a, b); check("follows", twin.iRoomId, 2)
    local real, copy = s:find("Jill"), twin; if who == 2 then real, copy = twin, s:find("Jill") end
    real:DirectModifyHealth(-20); copy.health.first = 45.0; settle(a, b)
    check("host's fight counts", real.health.first, 30); check("copied", copy.health.first, 30)
    b:strike(function() copy:DirectModifyHealth(-10) end); settle(a, b)
    check("friendly fire by the guest", real.health.first, 20); check("also there", copy.health.first, 20)
    if who == 1 then
        s:teleport("Jill", 0); settle(a, b); check("stand-in leaves", w:find("ALLY-Jill"), nil); check("no one lost", s:find("Jill").health.first, 20)
    else
        real:DirectModifyHealth(-50); settle(a, b); check("boarder dies at home too", s:find("Jill"), nil)
        a:clean(); b:clean(); settle(a, b); check("no second stand-in", w:find("ALLY-Jill"), nil)
    end
end

do -- stand-ins go when the link does, and when a save brings one back
    local a, b = fight()
    b:teleport("Jill", 1); settle(a, b); a.box[CONNECTED] = 0; a:tick(); check("gone", a:find("ALLY-Jill"), nil)
    a.box[CONNECTED] = 1; settle(a, b); check("back", a:find("ALLY-Jill") ~= nil, true)
    table.insert(a.ships.enemy.crew, person("ALLY-Old", "human", 0, 1, 0)); settle(a, b); check("unregistered crew survives cleanup", a:find("ALLY-Old") ~= nil, true)
end

do -- enemy crew board one player: hidden, but alive, in the other game
    local a, b = fight()
    a:teleport("Bo", 0); settle(a, b)
    check("hidden at the guest", b:find("Bo").x, -3000); check("still there", b:find("Bo").currentShipId, 1)
    a:teleport("Bo", 1).iRoomId = 0.0; settle(a, b); check("shown again", b:find("Bo").x, 100)
    b:teleport("Bo", 0).health.first = 70.0; settle(a, b)
    check("hidden at the host", a:find("Bo").x, -3000); check("health from the guest", a:find("Bo").health.first, 70)
    check("guest's stays aboard", b:find("Bo").currentShipId, 0)
    b:teleport("Bo", 1).iRoomId = 2.0; settle(a, b)
    check("host has it back", a:find("Bo").x, 100); check("in the right room", a:find("Bo").iRoomId, 2)
    b:teleport("Bo", 0); settle(a, b); a.box[CONNECTED] = 0; a:tick(); a:tick(); check("alone: nobody hidden", a:find("Bo").x, 100); a.box[CONNECTED] = 1; settle(a, b); check("hidden again", a:find("Bo").x, -3000); b:teleport("Bo", 1); settle(a, b)
    b:teleport("Bo", 0); settle(a, b); b:find("Bo"):DirectModifyHealth(-500); long(a, b)
    check("killed by the guest's crew", a:find("Bo"), nil); check("the others live", a:find("Ann") ~= nil and b:find("Ann") ~= nil, true)
end

do -- fires, breaches; hacking and mind control
    local a, b = fight()
    local ea, eb = a.ships.enemy, b.ships.enemy
    ea:StartFire(1); ea:StartFire(1); ea.ship:BreachRandomHull(2); settle(a, b)
    check("fires at the guest", eb:GetFireCount(1), 2); check("breach at the guest", eb.ship:GetHullBreaches():size(), 1)
    eb:StartFire(0); settle(a, b); check("spreading is up to the host", eb:GetFireCount(0), 0)
    b:strike(function() eb:StartFire(0); eb.ship:BreachRandomHull(0) end); b:tick(); check("own fire kept", eb:GetFireCount(0), 1); settle(a, b)
    check("guest's fire", ea:GetFireCount(0), 1); check("guest's breach", ea.ship:GetHullBreaches():size(), 2)
    ea:GetFire(2, 0).fDamage, ea:GetFire(2, 1).fDamage, ea.holes[1].fDamage = 0.0, 0.0, 0.0; settle(a, b)
    check("put out", eb:GetFireCount(1), 0); check("sealed", eb.ship:GetHullBreaches():size(), 1)
    b.ships.player.HasSystem = function(_, id) return id == 15 end
    eb.systems[1].iHackEffect = 2.0; b.ships.player.hackingSystem = {bHacking = true, currentSystem = eb.systems[1]}; settle(a, b)
    check("hacked at the host", ea.systems[1].iHackEffect, 2); check("under attack", ea.systems[1].bUnderAttack, true)
    b.ships.player.hackingSystem.bHacking = false; settle(a, b); check("hack ends", ea.systems[1].bUnderAttack, false)
    b:find("Bo").bMindControlled = true; settle(a, b); check("mind control", a:find("Bo").bMindControlled, true)
    b:find("Bo").bMindControlled = false; settle(a, b); check("ends", a:find("Bo").bMindControlled, false); check("no echo", b:find("Bo").bMindControlled, false)
end

do -- what fire and boarders do in the guest's game must not count twice
    local a, b = fight()
    b.ships.enemy:DamageHull(2); b.ships.enemy.systems[1]:AddDamage(1); settle(a, b)
    check("hull, host", a:hull(), 12); check("hull, guest", b:hull(), 12); check("system", b.ships.enemy.systems[1].healthState.first, 4)
    a.ships.enemy:DamageHull(2); settle(a, b); check("the host's does", b:hull(), 10)
end

do -- intruders left from an earlier enemy are not crew of the next one
    local a, b = started()
    local old, crew = {}, a.ships.player.crew
    for i = 1, 12 do old[i] = person("Old" .. i, "human", 1, 0, 0); crew[#crew + 1] = old[i] end
    local stranger = person("Ann", "human", 1, 0, 0)
    table.insert(b.ships.player.crew, stranger)
    settle(a, b); a:spawn("PIRATE", 12); b:spawn("PIRATE", 12); long(a, b)
    a:find("Bo").iRoomId = 2.0; a:find("Cy").health.first = 40.0; long(a, b)
    check("leftovers: crew still follow", b:find("Bo").iRoomId, 2); check("leftovers: health", b:find("Cy").health.first, 40)
    local ann, n = a:find("Ann"), 0
    check("leftovers: nobody hidden", ann.x > -1000 and ann.currentShipId == 1, true)
    check("leftovers: guest keeps its own", not stranger.bDead and stranger.x > -1000, true)
    check("leftovers: host keeps its own", not old[1].bDead and old[1].x > -1000 and not old[12].bDead, true)
    for _, c in ipairs(b.ships.enemy.crew) do if not c.bDead then n = n + 1 end end
    check("leftovers: none added", n, 3)
    old[1].health.first = 10.0; long(a, b); check("leftovers: not mirrored", b:find("Ann").health.first, 100)
    stranger.bDead, stranger.health.first = true, 0.0; long(a, b); check("leftovers: guest's death is not the enemy's", a:find("Ann").bDead, false)
end

do -- a hit right after the enemy changed to a ship with fewer rooms
    local a, b = fight()
    b.env.FtlCoop.state.encounter.rooms[20] = {fires = 0, holes = 0, madeFires = 0, madeHoles = 0, seen = 0}
    check("fewer rooms: no error", pcall(b.strike, b, function() b.ships.enemy:StartFire(0) end), true)
    check("fewer rooms: fire counted", b.env.FtlCoop.state.encounter.rooms[0].madeFires, 1)
end

do -- straight from one living enemy to another, without a moment in between
    local a, b = fight()
    local first = a.env.FtlCoop.state.encounter.key
    a:find("Cy"):DirectModifyHealth(-200); long(a, b)
    for _, g in ipairs{a, b} do g.app.world.starMap.currentLoc.visited = 7; g:spawn("BOSS_1", 20) end
    settle(a, b)
    local ea, eb = a.env.FtlCoop.state.encounter, b.env.FtlCoop.state.encounter
    check("next enemy: is a new fight", ea.key ~= first, true); check("next enemy: the same one", ea.key, eb.key)
    a:strike(function() a.ships.enemy.guns[2]:AddDamage(1) end); long(a, b)
    check("next enemy: its systems", b.ships.enemy.guns[2].healthState.first, 3)
    check("next enemy: its crew", a:find("Cy") ~= nil and b:find("Cy") ~= nil, true)
    for _, g in ipairs{a, b} do g:spawn("BOSS_1", 20) end
    settle(a, b); check("a third, same kind and place", a.env.FtlCoop.state.encounter.key ~= ea.key, true)
    check("also the same", a.env.FtlCoop.state.encounter.key, b.env.FtlCoop.state.encounter.key)
end

do -- the flagship: several artillery systems, a Zoltan shield that comes back, surges, stages
    local a, b = started()
    a:spawn("BOSS_3", 20); b:spawn("BOSS_3", 20); settle(a, b)
    local ga, gb = a.ships.enemy.guns, b.ships.enemy.guns
    a:strike(function() ga[3]:AddDamage(2) end); settle(a, b)
    check("host hits gun 3", gb[3].healthState.first, 2); check("not gun 1", gb[1].healthState.first, 4)
    a:strike(function() ga[1]:AddDamage(1) end); settle(a, b); check("host hits gun 1", gb[1].healthState.first, 3); check("not gun 4", gb[4].healthState.first, 4)
    b:strike(function() gb[4]:AddDamage(1); gb[2]:IonDamage(1) end); settle(a, b)
    check("guest hits gun 4", ga[4].healthState.first, 3); check("ion", ga[2].iLockCount, 1); check("gun 4 stays so", gb[4].healthState.first, 3)
    local pa, pb = a:power().super, b:power().super
    local function pop(g)
        g.callbacks.SHIELD_COLLISION_PRE(g.ships.enemy); local s = g:power().super; s.first = s.first - 1
        g.callbacks.SHIELD_COLLISION(g.ships.enemy)
    end
    pa.first, pa.second = 5.0, 5.0; settle(a, b); check("shield at the guest", pb.first, 5)
    pop(b); b:tick(); check("no flicker", pb.first, 4); settle(a, b); check("guest's hit", pa.first, 4); check("once", pb.first, 4)
    pop(a); settle(a, b); check("host's hit", pb.first, 3)
    pa.first = 5.0; settle(a, b); check("comes back", pb.first, 5); pb.first = 5.0; pop(b); pop(a); settle(a, b); check("both", pa.first .. "/" .. pb.first, "3.0/3")
    local games = {a, b}
    local target = a.env.FtlCoop.state.encounter.target
    local t, o = games[target], games[3 - target]
    local function surge(g) local p = g:projectile(LASER, {x = 1.0, y = 1.0}, 1); p.destinationSpace, p.currentSpace = 0.0, 1.0; g.callbacks.PROJECTILE_PRE(p); g.callbacks.PROJECTILE_POST(p); return p end
    local early = surge(t); check("surge hits the target", early.dead, false); check("not the other", surge(o).dead, true)
    for _ = 1, 4000 do a:tick(); b:tick(); carry(a, b); carry(b, a); if a.env.FtlCoop.state.encounter.target ~= target then break end end
    settle(a, b)
    t.callbacks.PROJECTILE_PRE(early); check("shots under way still arrive", early.dead, false); check("new ones do not", surge(t).dead, true)
    local key = a.env.FtlCoop.state.encounter.key
    a:strike(function() a.ships.enemy:DamageHull(99) end); settle(a, b); check("both end the stage", b:hull(), 0)
    a.ships.enemy.bJumping, b.ships.enemy.bJumping = true, true; settle(a, b); a.ships.enemy, b.ships.enemy = nil, nil; settle(a, b)
    a:spawn("BOSS_2", 22); b:spawn("BOSS_2", 22); settle(a, b)
    check("next stage", a:hull() .. "/" .. b:hull(), "22.0/22.0"); check("is a new fight", a.env.FtlCoop.state.encounter.key ~= key, true); check("together", a.env.FtlCoop.state.peer.encounter, a.env.FtlCoop.state.encounter.key)
end

do -- the enemy opens on the stronger ship
    for _, weaker in ipairs{1, 2} do
        local a, b = started()
        local ships = {a, b}; ships[weaker].ships.player.ship.hullIntegrity.first = 20.0; settle(a, b)
        a:spawn("PIRATE", 12); b:spawn("PIRATE", 12); settle(a, b)
        check("first target", a.env.FtlCoop.state.encounter.target, 3 - weaker)
    end
end

do -- the enemy attacks one player at a time
    local a, b = fight()
    local games, hits, row, longest, last, both = {a, b}, {0, 0}, 0, 0, nil, 0
    for _ = 1, 12000 do
        local target = a.env.FtlCoop.state.encounter.target
        local firing = {}
        for i, g in ipairs(games) do
            for _, w in ipairs(g.weapons) do
                w.cooldown.first = w.cooldown.first + 1 / 16
                -- like the game: a full weapon is marked ready, and a ready one fires
                if w.chargeLevel >= 1 then w.cooldown.first, w.chargeLevel = 0.0, 0.0; hits[i] = hits[i] + 1; firing[i] = true
                elseif w.cooldown.first >= w.cooldown.second then w.chargeLevel = 1.0 end
            end
        end
        if firing[1] and firing[2] then both = both + 1 end
        if firing[1] or firing[2] then
            local now = firing[1] and 1 or 2
            row = now == last and row + 1 or 1; last, longest = now, math.max(longest, row)
        end
        a:tick(); b:tick(); carry(a, b); carry(b, a)
    end
    check("never both", both, 0); check("host attacked", hits[1] > 30, true); check("guest attacked", hits[2] > 30, true)
    check("as often as one enemy can", hits[1] + hits[2] <= 2 * 75 and hits[1] + hits[2] > 2 * 65, true)
    check("not more than two volleys in a row", longest <= 2, true)
    settle(a, b)
    local target = a.env.FtlCoop.state.encounter.target
    local t, o = games[target], games[3 - target]
    check("target told", t.texts["Targeting: You"], true); check("other told", o.texts["Targeting: ALLY"], true)
    check("teleporter locked there", o.ships.enemy.systems[9].iLockCount, 1); check("not here", t.ships.enemy.systems[9].iLockCount, 0)
    local shot = o:projectile(LASER, {x = 1.0, y = 1.0}, 1); shot.destinationSpace = 0.0; o.callbacks.DRONE_FIRE(shot); check("its drones hold fire", shot.dead, true)
    t.ships.enemy._targetable.hostile = false; settle(a, b)
    check("made peace: all on the other", o.texts["Targeting: ALLY"], nil); o.weapons[1].cooldown.first = 10.0; o:tick(); check("free to fire", o.weapons[1].cooldown.first, 10)
    check("unlocked", o.ships.enemy.systems[9].iLockCount, 0)
end

do -- a weapon that stores several shots fires them only at the player under attack
    local a, b = fight()
    local games, bursts, wrong, stored = {a, b}, {0, 0}, 0, 0
    for _, g in ipairs(games) do
        for _, w in ipairs(g.weapons) do w.blueprint = {chargeLevels = 3.0}; w.cooldown.second = 4.0 end
    end
    for _ = 1, 8000 do
        local target = a.env.FtlCoop.state.encounter.target
        for i, g in ipairs(games) do
            for _, w in ipairs(g.weapons) do
                -- like the game: a full charge stores a shot and starts over; all are fired at three
                w.cooldown.first = w.cooldown.first + 1 / 16
                if w.chargeLevel >= 3 then
                    w.chargeLevel = 0.0; bursts[i] = bursts[i] + 1
                    if target ~= 0 and target ~= i then wrong = wrong + 1 end
                elseif w.cooldown.first >= w.cooldown.second then w.cooldown.first, w.chargeLevel = 0.0, w.chargeLevel + 1 end
                if target ~= 0 and target ~= i and w.chargeLevel > 0 then stored = stored + 1 end
            end
        end
        a:tick(); b:tick(); carry(a, b); carry(b, a)
    end
    check("bursts only at the target", wrong, 0); check("none stored away from it", stored, 0)
    check("both attacked", bursts[1] > 5 and bursts[2] > 5, true)
    check("as often as one enemy can", bursts[1] + bursts[2] <= 2 * 8000 / 16 / 12 + 2, true)
end

do -- while only the ally fights, a support strike sends one missile into their fight
    local a, b = started()
    a:spawn("PIRATE", 12); settle(a, b)
    local function strikes(g) local n = 0; for _, p in ipairs(g.shown) do if p.weapon == "MISSILES_3" then n = n + 1 end end; return n end
    b.texts = {}; b.renderGui(); check("button", b.texts["SUPPORT STRIKE"], true)
    b.app.world.starMap.bOpen = true
    check("map input belongs to FTL", b:press(940, 350), CONTINUE)
    check("opening the map preserves the charged strike", b.env.FtlCoop.state.strikeCount, 0)
    b.app.world.starMap.bOpen = false
    check("click", b:press(940, 350), PREEMPT); settle(a, b)
    check("missile in the fight", strikes(a), 1); check("not here", strikes(b), 0); check("told", a.texts["ALLY sent a support strike"], true)
    b.texts = {}; b.renderGui(); check("recharging", b.texts["STRIKE READY IN 60s"], true)
    b:press(940, 350); settle(a, b); check("only once", strikes(a), 1)
    for _ = 1, 60 * 16 do b:tick() end; settle(a, b)
    b.texts = {}; b.renderGui(); check("ready again", b.texts["SUPPORT STRIKE"], true)
    b:spawn("PIRATE", 12); settle(a, b)
    b.texts = {}; b.renderGui(); check("not while fighting too", b.texts["SUPPORT STRIKE"], nil)
end

do -- gifts
    local a, b = started()
    local function give(g, label) -- finds the button by its text, as a player would
        local at
        local print_, env = g.env.Graphics.freetype.easy_print, g.env
        env.Graphics.freetype.easy_print = function(_, x, y, text) if text == label then at = {x, y} end end
        g.renderGui(); env.Graphics.freetype.easy_print = print_
        if not at then return "no button" end
        return g:press(at[1] + 2, at[2] + 2)
    end
    check("closed", give(a, "1 fuel"), "no button")
    a:press(1000, 200); b:press(1000, 200); check("open", a.env.FtlCoop.state.viewLarge, true)
    check("click", give(a, "1 fuel"), PREEMPT); give(a, "1 missile"); give(a, "1 drone part"); settle(a, b); settle(a, b)
    local pa, pb = a.ships.player, b.ships.player
    check("fuel", pa.fuel_count .. "/" .. pb.fuel_count, "9.0/11.0"); check("missiles", pa.missiles .. "/" .. pb.missiles, "7/9"); check("drones", pa.drones .. "/" .. pb.drones, "1/3")
    give(b, "Title BOMB_1"); check("asks first", #pb.cargo, 1); give(b, "Send Title BOMB_1?"); settle(a, b)
    check("cargo", #pa.cargo .. "/" .. #pb.cargo, "2/0"); check("told", a.texts["ALLY sent you Title BOMB_1 (in your cargo)"], true)
    pa.cargo = {"A", "B", "C", "D"}; table.insert(pb.cargo, "ION_1"); settle(a, b); give(b, "Title ION_1"); give(b, "Send Title ION_1?"); settle(a, b)
    check("full hold: over capacity", pa.overCapacity, "ION_1"); check("counted as cargo", #pa.cargo, 5); check("full hold: warned", a.texts["ALLY sent you Title ION_1. Cargo full: swap it in before you jump"], true)
    pa.cargo, pa.overCapacity = {"BOMB_1", "BOMB_1"}, nil
    check("the last one stays", give(a, "Jill"), "no button")
    pa.crew[2] = person("Max", "engi", 0, 0, 1); settle(a, b)
    give(a, "Max"); give(a, "Send Max?"); settle(a, b)
    check("left", a:find("Max"), nil); check("arrived", pb.crew[2].name .. pb.crew[2].species, "Maxengi"); check("skills", pb.crew[2].skills[0] .. "," .. pb.crew[2].skills[1], "20,3")
    a:spawn("PIRATE", 12); settle(a, b); check("no crew in a fight", give(b, "Max"), "no button"); check("supplies are fine", give(b, "1 fuel"), PREEMPT); settle(a, b)
    a.ships.enemy._targetable.hostile = false; settle(a, b); check("after making peace", give(b, "Max") ~= "no button", true); a.ships.enemy._targetable.hostile = true; settle(a, b)
    check("fuel back", pa.fuel_count, 10)
    a.ships.enemy = nil; settle(a, b)
    -- over a dead link: sent once, kept, delivered once
    give(a, "1 fuel"); a:tick(); for _ = 1, 5 do b:tick() end; check("on its way", pa.fuel_count + pb.fuel_count, 19)
    for _ = 1, 4 do settle(a, b) end; check("arrives once", pa.fuel_count + pb.fuel_count, 20)
    pa.missiles = 20; for _ = 1, 12 do give(a, "1 missile"); a:tick() end; check("no more than fit", pa.missiles, 14); settle(a, b); settle(a, b)
    check("nothing lost", pa.missiles + pb.missiles, 29)
    -- the receiver loads its save: old gifts do not come again, new ones do
    b:start(40, false); settle(a, b); settle(a, b); check("no repeats", b.ships.player.fuel_count, 10)
    a.env.FtlCoop.state.viewLarge = true; give(a, "1 fuel"); settle(a, b); check("new one", b.ships.player.fuel_count, 11)
end

-- The co-op difficulty: the host's bridge sets it, enemies met after a jump made together get it in both games
local SETTINGS = 2103

local function arrive(a, b, to)
    to = to or 1
    openMaps(a, b); a:beacon(to); b:beacon(to); travel(a, b)
    check("jumped together", a:at() % 100 == to and b:at() == a:at(), true)
end
local function meet(a, b, name, hull)
    for _, g in ipairs{a, b} do g:spawn(name, hull) end
    settle(a, b)
end

do -- The hangar compares both settings before Start, regardless of screen scale.
    local a, b = pair()
    a.scale, b.scale = 1.25, 1.5
    a.app.menu.shipBuilder.bOpen = true
    settle(a, b)
    check("wait for other hangar", a:press(1157, 38), PREEMPT)
    b.app.menu.shipBuilder.bOpen = true
    b.env.Hyperspace.Settings.bDlcEnabled = true
    settle(a, b)
    check("AE mismatch blocks start", a:press(1157, 38), PREEMPT)
    check("guest sees host AE", anyText(b, "ALLY NORMAL / AE OFF"), true)
    check("settings still clickable", b:press(990, 600), CONTINUE)
    a.env.Hyperspace.Settings.bDlcEnabled = true
    settle(a, b)
    check("host ready", a:press(1157, 38), CONTINUE)
    check("start host first", b:press(1157, 38), PREEMPT)
    a.app.menu.shipBuilder.bOpen = false
    a:start(30, true); settle(a, b)
    check("guest ready", b:press(1157, 38), CONTINUE)
    b.env.Hyperspace.Settings.difficulty = 2
    check("late setting change", b:press(1157, 38), PREEMPT)
    b.env.Hyperspace.Settings.difficulty = 1
    b.app.menu.shipBuilder.bOpen = false
    b:start(10, true); settle(a, b)
    check("matched start", a:scrap() + b:scrap(), 80)
end

do -- Even if input is bypassed or Continue has the same seed and save token.
    for _, fresh in ipairs{true, false} do
        for host = 0, 5 do
            for guest = 0, 5 do
                local a, b = pair()
                for g, value in pairs({[a]=host, [b]=guest}) do
                    g.env.Hyperspace.Settings.difficulty = value % 3
                    g.env.Hyperspace.Settings.bDlcEnabled = value >= 3
                end
                a:start(30, fresh); b:start(fresh and 10 or 30, fresh); settle(a, b)
                for _, g in ipairs{a,b} do
                    check("pair only on matching native settings", g.env.FtlCoop.state.linked, host == guest)
                    if host ~= guest then
                        check("mismatch pauses both", g.app.gui.bPaused, true)
                        check("show mismatch on both PCs", anyText(g, "Match settings"), true)
                        check("no co-op writes", g.env.Hyperspace.playerVariables.coop_gen, nil)
                    end
                end
                if host ~= guest then
                    check("no wallet merge", a:scrap(), 30)
                    check("guest keeps scrap", b:scrap(), fresh and 10 or 30)
                end
            end
        end
    end
    local a, b = pair()
    a.env.Hyperspace.Settings.bDlcEnabled = nil
    a:start(30,true); b:start(10,true); settle(a,b)
    check("missing AE is not OFF", a.env.FtlCoop.state.linked or b.env.FtlCoop.state.linked, false)
end

do -- no difficulty chosen: enemies as in the normal game
    local a, b = started(); arrive(a, b); meet(a, b, "PIRATE", 12)
    check("plain hull", a:hull() .. "/" .. b:hull(), "12.0/12.0")
end

do -- Normal
    local a, b = pair(); a.box[SETTINGS] = 256 | 2
    a:start(30, true); b:start(10, true); settle(a, b)
    check("host status", a.status, "CO-OP: linked, 0 ms, Normal co-op with veterans"); check("guest status", b.status, "CO-OP: linked, 0 ms, Normal co-op with veterans")
    meet(a, b, "PIRATE", 12)
    check("not after jumping alone", a:hull() .. "/" .. b:hull(), "12.0/12.0")
    arrive(a, b); meet(a, b, "PIRATE", 12)
    check("half again, both", a:hull() .. "/" .. b:hull(), "18.0/18.0")
    check("most too", a.ships.enemy.ship.hullIntegrity.second, 18.0)
    a:hit(5); settle(a, b); check("hits still add up", a:hull() .. "/" .. b:hull(), "13.0/13.0")
    b:hit(4); settle(a, b); check("from both", a:hull() .. "/" .. b:hull(), "9.0/9.0")
    check("shields faster", math.abs(a.ships.enemy.shieldSystem.chargeTime - 2 / 1.15) < 1e-6, true)
    check("shields faster, guest", math.abs(b.ships.enemy.shieldSystem.chargeTime - 2 / 1.15) < 1e-6, true)
    local cool = a.callbacks.WEAPON_COOLDOWN_MOD
    local function mod(owner, kind) local _, m = cool({iShipId = owner + 0.0, blueprint = {typeName = kind}}, 1.0, false); return m end
    check("enemy laser faster", math.abs(mod(1, "LASER") - 1 / 1.1) < 1e-6, true)
    check("enemy beam faster", math.abs(mod(1, "BEAM") - 1 / 1.1) < 1e-6, true)
    check("missiles as usual", mod(1, "MISSILES"), 1.0); check("bombs as usual", mod(1, "BOMB"), 1.0)
    check("own weapons as usual", mod(0, "LASER"), 1.0)
    -- the next beacon reached alone is the normal game again
    a:spawn("PIRATE", 12); a.callbacks.JUMP_LEAVE({iShipId = 0.0}); a:spawn("PIRATE", 12); a:tick()
    check("alone again", a:hull(), 12.0)
    -- the flagship has its own
    arrive(a, b, 2); meet(a, b, "BOSS_1", 20)
    check("flagship", a:hull() .. "/" .. b:hull(), "35.0/35.0")
    -- both on the same FTL difficulty, or they are told
    b.env.Hyperspace.Settings.difficulty = 2.0; settle(a, b)
    check("host told", anyText(a, "you NORMAL / AE OFF   ALLY HARD / AE OFF"), true)
    check("guest told", anyText(b, "you HARD / AE OFF   ALLY NORMAL / AE OFF"), true)
    b.env.Hyperspace.Settings.difficulty = 1.0; settle(a, b)
    check("no more", anyText(a, "Match settings"), false)
end

do -- the flagship keeps its ship between stages: its hull is not raised twice, and it gets no extras
    local a, b = pair(); a.box[SETTINGS] = 256 | 3
    a:start(30, true); b:start(10, true); settle(a, b)
    a.app.world.starMap.worldLevel, b.app.world.starMap.worldLevel = 7.0, 7.0; settle(a, b)
    arrive(a, b); meet(a, b, "BOSS_1", 20)
    check("flagship, hard", a:hull() .. "/" .. b:hull(), "40.0/40.0")
    check("no extra layer", a.ships.enemy.systems[0].healthState.second, 4.0); check("no extra crew", #a.ships.enemy.crew, 3)
    local ships = {}
    for _, g in ipairs{a, b} do ships[g] = g.ships.enemy; g.ships.enemy.bJumping = true end
    settle(a, b); for _, g in ipairs{a, b} do g.ships.enemy = nil end; settle(a, b)
    for _, g in ipairs{a, b} do local e = ships[g]; e.bJumping, e.myBlueprint.blueprintName = false, "BOSS_2"; e.ship.hullIntegrity.first = 40.0; g.ships.enemy = e end
    settle(a, b)
    check("same ship, next stage", a:hull() .. "/" .. b:hull(), "40.0/40.0")
    meet(a, b, "BOSS_3", 20)
    check("new ship, last stage", a:hull() .. "/" .. b:hull(), "40.0/40.0")
end

do -- a saved game: the enemy comes back as it was saved, and its faster charge with it
    local a, b = pair(); a.box[SETTINGS] = 256 | 2
    a:start(30, true); b:start(10, true); settle(a, b); arrive(a, b); meet(a, b, "PIRATE", 12)
    check("before saving", a:hull() .. "/" .. b:hull(), "18.0/18.0")
    a:start(30, false); b:start(30, false); settle(a, b); meet(a, b, "PIRATE", 18)
    check("loaded, not raised again", a:hull() .. "/" .. b:hull(), "18.0/18.0")
    check("charge restored", math.abs(a.ships.enemy.shieldSystem.chargeTime - 2 / 1.15) < 1e-6, true)
    check("known as restored", a.env.FtlCoop.state.encounter.boost.restored, true)
    a:hit(3); settle(a, b)
    a:start(30, false); b:start(30, false); settle(a, b); meet(a, b, "PIRATE", 12)
    for _, g in ipairs{a, b} do
        check("Continue with blueprint hull keeps damage", g:hull(), 15)
        check("Continue with blueprint hull keeps cap", g.ships.enemy.ship.hullIntegrity.second, 18)
    end
end

do -- Easy: hull only
    local a, b = pair(); a.box[SETTINGS] = 256 | 1
    a:start(30, true); b:start(10, true); settle(a, b); arrive(a, b); meet(a, b, "PIRATE", 10)
    check("easy hull", a:hull() .. "/" .. b:hull(), "13.0/13.0")
    local _, m = a.callbacks.WEAPON_COOLDOWN_MOD({iShipId = 1.0, blueprint = {typeName = "LASER"}}, 1.0, false)
    check("easy weapons as usual", m, 1.0); check("easy shields as usual", a.ships.enemy.shieldSystem.chargeTime, 2.0)
end

do -- Hard from sector 5: a shield layer more, one more boarder
    local a, b = pair(); a.box[SETTINGS] = 256 | 3
    a:start(30, true); b:start(10, true); settle(a, b)
    a.app.world.starMap.worldLevel, b.app.world.starMap.worldLevel = 4.0, 4.0
    settle(a, b)
    arrive(a, b); meet(a, b, "PIRATE", 10)
    check("hard hull", a:hull() .. "/" .. b:hull(), "18.0/18.0")
    check("shield system grew", a.ships.enemy.systems[0].healthState.second .. "/" .. b.ships.enemy.systems[0].healthState.second, "6.0/6.0")
    check("one more aboard", #a.ships.enemy.crew .. "/" .. #b.ships.enemy.crew, "4/4")
    check("their kind", a.ships.enemy.crew[4].species, "human")
end

do -- Support cannot be sent by a disabled ship or delivered to a replacement enemy.
    for _, reason in ipairs{"disabled", "escaping", "replaced"} do
        local a,b = started()
        b:spawn("PIRATE",12); settle(a,b)
        if reason == "disabled" then
            a.ships.player.ship.hullIntegrity.first = 0
            settle(a,b)
            check("ship disabled",a.env.FtlCoop.state.down,true)
            check("no strike button",a.texts["SUPPORT STRIKE"],nil)
        end
        local m = a.env.FtlCoop.more
        local x,y = m.strikeRect()
        m.clickStrike(x+5,y+5)
        check("outgoing strike "..reason,a.env.FtlCoop.state.strikeCount,reason=="disabled" and 0 or 1)
        if reason == "escaping" then b.ships.enemy.bJumping = true end
        if reason == "replaced" then b:spawn("PIRATE",12) end
        settle(a,b)
        check("no stray strike "..reason,#b.shown,0)
        if reason == "escaping" then check("no offer after escape",m.canStrike(),false) end
    end
end

do -- Compact ally panel, target label and visual projectiles.
    local a,b = started()
    a:spawn("PIRATE",12); b:spawn("PIRATE",12); settle(a,b)
    local s = a.env.FtlCoop.state
    local m,r = s.viewMap,s.peer.ship.ellipse
    local top,bottom = m.y+(r.y-r.h-m.cy)*m.scale,m.y+(r.y+r.h-m.cy)*m.scale
    check("ally shield stays inside compact panel",top>=594 and bottom<=712,true)
    check("target during combat",anyText(a,"Targeting: "),true)
    a:dialog("Stop","Continue"); settle(a,b)
    check("no target over a choice",anyText(a,"Targeting: "),false)
    a:dialog(nil); settle(a,b)
    a.ships.enemy.bJumping = true; settle(a,b)
    check("no target during escape",anyText(a,"Targeting: "),false)
end

do -- A new peer session can have a larger shot counter than the old one.
    local a,b = started()
    a:spawn("PIRATE",12); b:spawn("PIRATE",12); settle(a,b)
    local s = b.env.FtlCoop.state
    b.app.gui.bPaused = true
    a:fire(LASER,33,44); settle(a,b)
    check("queued while paused",#s.waiting,1)
    -- Simulate the last recorded session being different even though we
    -- never observed a disconnected tick.
    s.shotSession = s.peer.session + 1
    a:fire(LASER,35,44); a:tick(); carry(a,b); b:tick()
    check("old session queue dropped",#s.waiting,0)
    b.app.gui.bPaused = false; settle(a,b)
    check("no replay after session change",#b.shown,0)
    a:fire(LASER,37,44); settle(a,b)
    check("fresh shot after session change",#b.shown,1)
end

do -- Force every eligible roll to succeed to isolate the one-fight cooldown.
    local a,b = pair()
    a.box[SETTINGS] = 256 | 2
    a:start(30,true); b:start(10,true); settle(a,b); arrive(a,b)
    local function veteran(g)
        local boost = g.env.FtlCoop.state.encounter.boost
        return not not (boost and boost.vet)
    end
    for _,g in ipairs{a,b} do
        check("original veteran odds",g.env.FtlCoop.more.VETERAN_ONE_IN,5)
        g.env.FtlCoop.more.VETERAN_ONE_IN = 1
    end
    local function delayed(first,second,expected)
        first:spawn("PIRATE",12); settle(a,b)
        check("first player veteran",veteran(first),expected)
        second:spawn("PIRATE",12); settle(a,b)
        check("late player veteran",veteran(second),expected)
    end
    delayed(a,b,true)
    a:start(a:scrap(),false); b:start(b:scrap(),false); settle(a,b)
    arrive(a,b,2)
    delayed(b,a,false)
    delayed(a,b,true)
    delayed(b,a,false)
end

do -- The shared wallet still includes each player's own reward.
    local a,b = started()
    meet(a,b,"PIRATE",12)
    local before = a:scrap()
    for _,g in ipairs{a,b} do
        g.ships.enemy.bDestroyed = true
        g.ships.player.currentScrap = g:scrap()+20
    end
    settle(a,b)
    check("both rewards preserved",a:scrap()-before,40)
    check("shared reward balance",a:scrap(),b:scrap())
end

-- Difficulty alone decides eligibility, even with an old Easy + Veterans setting.
for _,word in ipairs{257,273,258,259} do
    local a,b=pair()
    a.box[SETTINGS]=word
    a:start(30,true); b:start(10,true); settle(a,b); arrive(a,b)
    for _,g in ipairs{a,b} do g.env.FtlCoop.more.VETERAN_ONE_IN=1 end
    meet(a,b,"PIRATE",12)
    for _,g in ipairs{a,b} do
        local boost=g.env.FtlCoop.state.encounter.boost
        check("Veterans follow level "..word,not not boost.vet,(word & 15)~=1)
    end
end

do -- veterans: the same ones in both games, labelled, and they pay a quarter more
    local a, b = pair(); a.box[SETTINGS] = 256 | 2
    a:start(30, true); b:start(10, true); settle(a, b); arrive(a, b)
    local veterans = 0
    for _ = 1, 30 do
        meet(a, b, "PIRATE", 12)
        local va, vb = a.env.FtlCoop.state.encounter.boost.vet, b.env.FtlCoop.state.encounter.boost.vet
        check("same veteran", tostring(va), tostring(vb))
        check("same hull", a.ships.enemy.ship.hullIntegrity.second, b.ships.enemy.ship.hullIntegrity.second)
        if va then
            veterans = veterans + 1
            check("labelled", a.texts["VETERAN"], true)
            if veterans == 1 then a:dialog("We will fight", "Fight"); a:tick(); check("not over the text", a.texts["VETERAN"], nil); a:dialog(nil); a:tick() end
            if veterans == 1 then
                local before = a:scrap()
                a.ships.enemy.bDestroyed = true; b.ships.enemy.bDestroyed = true
                a.ships.player.currentScrap = a.ships.player.currentScrap + 20; settle(a, b)
                check("a quarter more", a:scrap() - before, 25); check("shared", b:scrap(), a:scrap())
            end
        end
    end
    check("some veterans", veterans > 1 and veterans < 15, true)
end

do -- at the Last Stand each wait moves the flagship on, so nobody waits alone
    local a, b = started()
    a.app.world.starMap.worldLevel, b.app.world.starMap.worldLevel = 7.0, 7.0; settle(a, b); openMaps(a, b)
    check("last stand vote", a:click(860, 587), "blocked"); b:click(860, 587); travel(a, b)
    check("waited together", (a.waits or 0) .. "/" .. (b.waits or 0), "1/1")
    b:spawn("BOSS_1", 20); settle(a, b); openMaps(a, b)
    check("ally busy: not alone", a:click(860, 587), "blocked"); travel(a, b)
    check("nobody waited", (a.waits or 0) .. "/" .. (b.waits or 0), "1/1")
    check("told why", anyText(a, "ALLY cannot wait yet"), true)
    b.ships.enemy = nil; settle(a, b); openMaps(a, b)
    a:click(860, 587); b:click(860, 587); travel(a, b)
    check("together again", (a.waits or 0) .. "/" .. (b.waits or 0), "2/2")
    b.env.FtlCoop.more.mayGoDown = function() return false end
    b.ships.player.ship.hullIntegrity.first = 0.0; settle(a, b); openMaps(a, b)
    check("ally gone: alone", a:click(860, 587), "waited")
end

do -- the enemy's last crew are boarding the other player: said where they are, in the game that cannot see them
    local a, b = fight()
    b:teleport("Bo", 0); settle(a, b)
    check("others aboard: no note", anyText(a, "boarding ALLY"), false)
    a:find("Ann"):DirectModifyHealth(-500); a:find("Cy"):DirectModifyHealth(-500); long(a, b)
    check("host told", anyText(a, "The enemy's last crew are boarding ALLY"), true)
    check("guest sees them itself", anyText(b, "boarding ALLY"), false)
    b:find("Bo"):DirectModifyHealth(-500); long(a, b)
    check("gone with them", anyText(a, "boarding ALLY"), false)
end

do -- helping aboard: crew in the teleporter room go over while the other player has intruders
    local a, b = started()
    local sa, sb = a.env.FtlCoop.state, b.env.FtlCoop.state
    local tele = {roomId = 1.0, GetEffectivePower = function() return 1.0 end, Charged = function() return true end, chargeLevel = 1.0}
    local ship = a.ships.player
    local engines = ship:GetSystem(1)
    ship.HasSystem = function(_, id) return id == 9 end
    ship.GetSystem = function(_, id) return id == 9 and tele or id == 1 and engines or nil end
    ship.teleportSystem = tele
    local jill = ship.crew[1]
    jill.iRoomId = 1.0
    sa.viewLarge = true; settle(a, b)
    check("no intruders, no help", anyText(a, "CREW"), false)
    local intruder = person("Mantis", "mantis", 1, 0, 0)
    b.ships.player.crew[#b.ships.player.crew + 1] = intruder; settle(a, b)
    check("offered", anyText(a, "SEND 1 CREW"), true)
    check("sent", a:press(960, 107), PREEMPT); settle(a, b)
    check("gone from here", jill.x, -3000.0)
    check("cannot be commanded here", sa.lendSpecial[math.tointeger(jill.extend.selfId)] ~= nil, true)
    local helper = b.ships.player.crew[#b.ships.player.crew]
    check("there", helper.name, "ALLY-Jill"); check("same race", helper.species, "human")
    check("not theirs to command", sb.lendSpecial[math.tointeger(helper.extend.selfId)] ~= nil, true)
    local marked = 0
    for _, c in ipairs(sa.peer.ship.crew) do if c.lent == 0 then marked = marked + 1 end end
    check("shown in the view", marked, 1)
    check("call back offered", anyText(a, "CALL BACK"), true)
    helper.health.first = 40.0; settle(a, b)
    check("their health here", jill.health.first, 40.0)
    sa.lent[0].order = 1; settle(a, b)
    check("steered", helper.iRoomId, 1.0)
    local map, room = sa.viewMap, sa.peer.ship.rooms[1]
    local x, y = map.x + (room.x + 10 - map.cx) * map.scale, map.y + (room.y + 10 - map.cy) * map.scale
    local function release(px, py)
        a.env.Hyperspace.Mouse.position = {x = px, y = py}
        check("left release", a.callbacks.ON_MOUSE_L_BUTTON_UP(), PREEMPT)
    end
    local function order()
        a.env.Hyperspace.Mouse.position = {x = x, y = y}
        check("right press", a.callbacks.ON_MOUSE_R_BUTTON_DOWN(), PREEMPT)
        check("right release", a.callbacks.ON_MOUSE_R_BUTTON_UP(), PREEMPT)
    end
    check("room click", a:press(x, y), PREEMPT); release(x, y)
    check("left clears", sa.lent[0].selected, false); order()
    check("no selection no order", sa.lent[0].order, 1)
    a:press(250, 130); release(1025, 480)
    check("drag selects", sa.lent[0].selected, true)
    order()
    check("order", sa.lent[0].order, 0); settle(a, b); check("went", helper.iRoomId, 0.0)
    -- No intruders left: back home a little later
    intruder:DirectModifyHealth(-500); long(a, b); long(a, b)
    check("back", jill.x > -1000, true); check("in the teleporter room", jill.iRoomId, 1.0); check("health kept", jill.health.first, 40.0)
    check("stand-in gone", helper.bOutOfGame, true); check("free to command", next(sa.lendSpecial), nil)
    -- Again, and this time they die there
    b.ships.player.crew[#b.ships.player.crew + 1] = person("Mantis", "mantis", 1, 0, 0); settle(a, b)
    a:press(960, 107); settle(a, b)
    local helper2 = b.ships.player.crew[#b.ships.player.crew]
    check("second trip", helper2.name, "ALLY-Jill")
    helper2:DirectModifyHealth(-500); settle(a, b)
    check("died there, died here", jill.bDead, true)
    -- Called back
    local kim = ship:AddCrewMemberFromString("Kim", "engi", false, 1); settle(a, b)
    a:press(960, 107); settle(a, b); check("kim went", kim.x, -3000.0)
    b.ships.player.crew[#b.ships.player.crew].health.first = 37.0
    check("call back", a:press(960, 107), PREEMPT); settle(a, b); check("kim back", kim.x > -1000, true)
    check("recall applies final hit even before next frame", kim.health.first, 37.0)
    ship:AddCrewMemberFromString("Ari", "human", false, 1); settle(a, b)
    a:press(960, 107); settle(a, b)
    local pair = {}
    for i, c in ipairs(sa.peer.ship.crew) do
        if c.lent then
            local other = b.ships.player.crew[#b.ships.player.crew - 1 + c.lent]
            other.x = 80 + c.lent * 65
            pair[c.lent] = other
        end
    end
    long(a, b)
    check("two helpers", pair[0] ~= nil and pair[1] ~= nil, true)
    local px, py = map.x + (80 - map.cx) * map.scale, map.y + (100 - map.cy) * map.scale
    a:press(px, py); release(px, py); order()
    check("single click selects only the first", sa.lent[0].order, 0)
    check("other has no order", sa.lent[1].order, nil)
    a:press(px + 80, py + 22); release(px - 10, py - 10); order(); settle(a, b)
    check("reverse drag selects both", sa.lent[0].selected and sa.lent[1].selected, true)
    check("two orders reach the other player", pair[0].iRoomId + pair[1].iRoomId, 0)
    a:press(630, 104); check("close while helping", sa.viewLarge, false)
    check("own ship keeps right-click", a.callbacks.ON_MOUSE_R_BUTTON_DOWN(), CONTINUE)
end

do -- help with events: blue options also count what the other player's ship has
    local a, b = started()
    local bs, engines = b.ships.player, b.ships.player:GetSystem(1)
    bs.HasSystem = function(_, id) return id == 9 end
    bs.GetSystem = function(_, id) return id == 9 and {healthState = {first = 2.0, second = 2.0}} or id == 1 and engines or nil end
    b.ships.player.augments = {"SCRAP_COLLECTOR"}; settle(a, b)
    local has = a.callbacks.HAS_EQUIPMENT
    local function value(ship, name, own) local _, v = has(ship, name, own); return v end
    check("their augment", value(a.ships.player, "SCRAP_COLLECTOR", 0), 1)
    check("their crew", value(a.ships.player, "human", 0), 1)
    check("their system", value(a.ships.player, "system9", 0), 2)
    check("own better", value(a.ships.player, "system9", 3), 3)
    check("on a list", value(a.ships.player, "LIST_TEST", 0), 1)
    check("not theirs", value(a.ships.player, "mantis", 0), 0)
    check("not for the enemy", value({iShipId = 1.0}, "SCRAP_COLLECTOR", 0), 0)
    a.callbacks.PRE_CREATE_CHOICEBOX({modifyPursuit = 0.0}); value(a.ships.player, "SCRAP_COLLECTOR", 0)
    a:dialog("A trader", "Buy", "Use your collector"); a:tick()
    check("said whose", anyText(a, "ALLY's crew or ship opens"), true)
    a:dialog(nil); a.callbacks.PRE_CREATE_CHOICEBOX({modifyPursuit = 0.0}); a:dialog("Next", "Yes", "No"); a:tick()
    check("only then", anyText(a, "ALLY's crew or ship opens"), false); a:dialog(nil)
    a.env.FtlCoop.state.location = 99 -- as if at another beacon
    check("apart: nothing", value(a.ships.player, "SCRAP_COLLECTOR", 0), 0)
end

do -- the flagship fights on under AI control after losing its last crew
    for _, phase in ipairs{1, 2, 3} do
        local a, b = started()
        meet(a, b, "BOSS_" .. phase .. "_NORMAL", 20)
        for _, g in ipairs{a, b} do
            for _, rebel in ipairs(g.ships.enemy.crew) do rebel:DirectModifyHealth(-500) end
        end
        settle(a, b)
        for _, g in ipairs{a, b} do
            check("flagship AI still fighting", g.env.Hyperspace.playerVariables.coop_st_ships or 0, 0)
            check("no early win", g.env.FtlCoop.state.won, false)
            g.ships.enemy.ship.hullIntegrity.first = 0.0
            g.ships.enemy.bDestroyed = true
        end
        settle(a, b); settle(a, b)
        for _, g in ipairs{a, b} do
            check("count destroyed phase once", g.env.Hyperspace.playerVariables.coop_st_ships, 1)
            check("win only after final phase", g.env.FtlCoop.state.won, phase == 3)
        end
    end
end

do -- run stats: each counts its own, and the end shows both
    local a, b = started()
    local va = a.env.Hyperspace.playerVariables
    arrive(a, b, 1)
    check("a jump", va.coop_st_jumps, 1)
    a.ships.player.ship.hullIntegrity.first = 25.0; settle(a, b)
    check("hull taken", va.coop_st_taken, 5)
    local bo = person("Bo", "human", 0, 0, 0)
    a.ships.player.crew[#a.ships.player.crew + 1] = bo; settle(a, b)
    bo:DirectModifyHealth(-500); settle(a, b)
    check("crew lost", va.coop_st_lost, 1)
    a:spawn("PIRATE", 12); b:spawn("PIRATE", 12); settle(a, b)
    a.ships.enemy.ship.hullIntegrity.first, b.ships.enemy.ship.hullIntegrity.first = 0.0, 0.0 -- as in the game: hull gone, then destroyed
    a.ships.enemy.bDestroyed, b.ships.enemy.bDestroyed = true, true; settle(a, b)
    check("enemy beaten", va.coop_st_ships .. "/" .. b.env.Hyperspace.playerVariables.coop_st_ships, "1/1")
    local vb = b.env.Hyperspace.playerVariables
    local sa0, sb0 = va.coop_st_scrap or 0, vb.coop_st_scrap or 0
    a.ships.player.ModifyScrapCount(a.ships.player, 25, false); settle(a, b); settle(a, b)
    check("scrap counted alike", (va.coop_st_scrap - sa0) .. "/" .. (vb.coop_st_scrap - sb0), "25/25")
    settle(a, b); check("once", va.coop_st_ships, 1)
    check("not before the end", anyText(a, "CO-OP RUN"), false)
    a.env.FtlCoop.more.mayGoDown = function() return false end
    a.ships.player.ship.hullIntegrity.first = 0.0; settle(a, b)
    check("shown at the end", anyText(a, "CO-OP RUN"), true)
    check("ally's jumps too", a.env.FtlCoop.state.allyStats[1], 1)
    a:start(30, true); check("new run, new count", a.env.Hyperspace.playerVariables.coop_st_jumps, nil)
end

do -- second chance: disabled instead of destroyed while the other player flies on; revived at a store
    local a, b = fight()
    local sa, sb = a.env.FtlCoop.state, b.env.FtlCoop.state
    local hull = a.ships.player.ship.hullIntegrity
    hull.first = 0.0; settle(a, b)
    check("disabled", sa.down, true); check("not destroyed", hull.first, 3.0); check("run goes on", sa.lost, false)
    check("told", anyText(a, "Your ship is disabled"), true)
    long(a, b)
    check("enemy turns to the other", sa.encounter.target, 2); check("in both games", sb.encounter.target, 2)
    hull.first = 0.0; settle(a, b); check("stays afloat", hull.first, 3.0)
    -- the other player, away from a store
    a.ships.enemy, b.ships.enemy = nil, nil; settle(a, b)
    sb.viewLarge = true; settle(a, b)
    check("not at a store", anyText(b, "revive at a store, 50 scrap"), true)
    a.app.world.starMap.currentLoc.event, b.app.world.starMap.currentLoc.event = {store = true}, {store = true}
    a.ships.player.currentScrap, b.ships.player.currentScrap = 140.0, 40.0; settle(a, b)
    check("offered", anyText(b, "REVIVE ALLY: 50 SCRAP"), true)
    local before = b.ships.player.currentScrap
    b:press(1030, 107); settle(a, b); settle(a, b)
    check("going again", sa.down, false); check("revive to seven hull", hull.first, 7.0)
    check("at least 2 crew", #a.ships.player.crew >= 2, true)
    check("paid once", (before - a.ships.player.currentScrap) .. "/" .. (before - b.ships.player.currentScrap), "50.0/50.0")
    -- disabled, and then the other player is destroyed too: that is the end
    hull.first = 0.0; settle(a, b); check("disabled again", sa.down, true)
    check("dearer next time", anyText(b, "needs 100 scrap"), true)
    b.ships.player.ship.hullIntegrity.first = 0.0; settle(a, b); settle(a, b)
    check("no second chance for both", sb.lost, true)
    check("nobody left to come", sa.lost, true)
end

do -- additional store revives cost more but never provide extra repairs
    local a, b = started()
    local h = b.ships.player.ship.hullIntegrity
    a.app.world.starMap.currentLoc.event = {store = true}
    a.ships.player.currentScrap = 1000; settle(a, b)
    for i, price in ipairs{50, 100, 200} do
        h.first = 0; settle(a, b)
        if i == 3 then h.first = 11 end -- paid repairs while awaiting help
        local before = a:scrap()
        a:press(1090, 323); settle(a, b); settle(a, b)
        check("repeat price", before - a:scrap(), price)
        check("revival target and paid repairs", h.first, i == 3 and 11 or 7)
    end
end

do -- animation packets identify a cell on the sprite sheet without touching health
    local a, b = started()
    local look = b.ships.player.crew[1].crewAnim
    look.direction, look.status = 0, 0
    local info = {frameWidth = 35, frameHeight = 35, stripStartX = 35, stripStartY = 210, numFrames = 9}
    look.anims = list{list{{info = info, currentFrame = 3}}}
    settle(a, b)
    local shown = a.env.FtlCoop.state.peer.ship.crew[1]
    check("remote action", shown.cell, (1 << 16) | (6 << 8) | 4)
    check("remote health", shown.health, 50)
end

do -- simultaneous losses must not strand both players disabled
    local a, b = started()
    a.ships.player.crew[1]:DirectModifyHealth(-500); b.ships.player.crew[1]:DirectModifyHealth(-500)
    a.callbacks.SHIP_LOOP(a.ships.player); b.callbacks.SHIP_LOOP(b.ships.player)
    settle(a, b); settle(a, b)
    check("both dead", a.env.FtlCoop.state.lost and b.env.FtlCoop.state.lost, true)
end

local allJumps = 0
-- Random votes over a link that delays and loses frames: nobody is ever left behind
for _ = 1, 60 do
    local a, b = started()
    local lines = {{a, b, {}}, {b, a, {}}}
    local function step(random)
        for _, g in ipairs{a, b} do
            if random and math.random() < 0.2 then
                g.app.world.starMap.bOpen = math.random() < 0.8
                if g.app.world.starMap.bOpen and not g.env.FtlCoop.state.travel then
                    check("random: never jumps alone", g:beacon(math.random(0, 3)) == "jumped", false)
                end
            end
            g:tick()
        end
        for _, line in ipairs(lines) do
            local frame = {}
            for i = 0, FRAME - 1 do frame[i] = line[1].box[OUT + i] end
            if math.random() < 0.7 then table.insert(line[3], frame) end
            while #line[3] > 6 or (#line[3] > 0 and math.random() < 0.4) do
                frame = table.remove(line[3], 1)
                for i = 0, FRAME - 1 do line[2].box[PEER + i] = frame[i] end
            end
        end
    end
    for _ = 1, 300 do step(true) end
    for _ = 1, 80 do step(false) end
    check("random: same beacon", a:at(), b:at()); check("random: same jumps", a.jumps, b.jumps)
    -- Prove progress, not just agreement. Random input targets only 0..3.
    -- Finish every noisy trial with an explicit, stable vote for beacon 4.
    local before = a.jumps or 0
    openMaps(a,b); a:beacon(4); b:beacon(4)
    for _ = 1, 80 do step(false) end
    check("stable host vote after noise", a:at(), 4)
    check("stable guest vote after noise", b:at(), 4)
    check("one shared departure", a.jumps, before+1)
    check("one shared arrival", b.jumps, before+1)
    allJumps = allJumps + a.jumps
end
check("random: there were jumps", allJumps > 60, true)
print(allJumps .. " paired jumps across 60 lossy trials")

do -- In-game lobby and linked hangar
    do -- Unlinked helper menu. Only the local title screen issues actions.
        local a=newGame(0)
        local box=a.box
        a.app.menu.bOpen=true
        box[ROLE],box[CONNECTED]=0,0
        box[PEER],box[PEER+1],box[PEER+2]=0x434f4f50,2,258
        box[PEER+4],box[PEER+6]=73,1
        local function draw()
            a:tick()
            a.renderTitle()
        end
        local at=OUT+2077
        draw()
        a:press(135,82);draw()
        check("menu host button",a.texts["HOST GAME"],true)
        check("native difficulty guidance",a.texts["Set FTL difficulty in hangar"],true)
        check("shared enemy label",a.texts["SHARED ENEMY"],true)
        check("host shield preview",anyText(a,"shields +15%"),true)
        check("menu join LAN",a.texts["PASTE PRIVATE CODE AND JOIN"],true)
        local function command(x,y,id)
            a:press(x,y);draw()
            check("title command "..id,box[at+2],id)
            check("host row identity",box[at+3],73)
            local seq=box[at+1]
            a:press(425,418);draw()
            check("one outstanding command",box[at+1],seq)
            box[PEER+5]=seq
            draw()
            check("command acknowledged",box[at+2],0)
        end
        command(100,200,1)
        box[PEER+1]=3
        draw()
        check("how to invite before hosting",anyText(a,"HOST GAME to invite"),true)
        command(101,339,7)
        command(240,200,2)
        command(440,420,14)
        a:press(170,465);draw()
        check("shared enemy is fixed",box[at+2],0)
        box[PEER+2]=257;draw()
        check("Easy excludes Veterans",a.texts["No Veterans on Easy"],true)
        box[PEER+2]=258;draw()
        check("Normal includes Veterans",a.texts["Veterans: 20% when eligible"],true)
        box[PEER+2]=259;draw()
        a:press(375,465);draw()
        check("no veteran toggle",box[at+2],0)
        check("Hard includes Veterans",a.texts["Veterans: 20% when eligible"],true)
        check("Veteran details on hover",anyText(a,"No consecutive Veterans"),true)
        a:hover(777,16);draw()
        check("hard preview",anyText(a,"shields +30%"),true)
        command(404,207,3)
        box[PEER+1]=4
        draw()
        command(386,340,11)
        check("no Steam invite on LAN",a.texts["INVITE FRIEND"],nil)
        box[PEER+1],box[PEER+6]=7,0
        draw()
        check("empty invite list",a.texts["No friends in FTL"],true)
        check("friend must open mod",anyText(a,"open FTL Co-op"),true)
        a:press(270,335);draw()
        check("no invisible target",box[at+2],0)
        box[PEER+6],box[PEER+7],box[PEER+8]=2,1,0x78654c
        draw()
        check("host sees friend",a.texts["Lex"],true)
        check("host sees invite action",a.texts["INVITE FRIEND"],true)
        command(88,285,17)
        command(500,285,18)
        box[PEER+4]=74
        a:press(270,335);draw()
        check("friend changed after draw",box[at+2],0)
        box[PEER+4]=73
        draw()
        command(270,335,19)
        box[PEER+1]=7+512
        draw()
        a:press(270,335);draw()
        check("invite cooldown",box[at+2],0)
        a:press(350,555);draw()
        check("idle title before accepting",a.texts["CO-OP LOBBY"],nil)
        box[PEER+1]=3+128+1024
        draw()
        check("Steam accept opens lobby",a.texts["CO-OP LOBBY"],true)
        check("Steam accept joins directly",a.texts["JOINING..."],true)
        check("no duplicate confirm",a.texts["JOIN LOBBY"],nil)
        check("no auto ready while joining",box[at+2],0)
        box[PEER+1]=3+8+1024
        a:press(150,335);draw()
        check("transition click ignored",box[at+2],0)
        a:press(350,555);draw();draw()
        check("accepted lobby stays closed",a.texts["CO-OP LOBBY"],nil)
        box[PEER+1]=3+8+2048
        draw()
        check("fast accepted join opens lobby",a.texts["CO-OP LOBBY"],true)
        check("guest must still ready",a.texts["READY"],true)
        a:press(150,418);draw()
        check("guest cannot edit rules",box[at+2],0)
        check("guest sees lock",anyText(a,"LOCKED"),true)
        check("guest sees host setting",a.texts["Veterans: 20% when eligible"],true)
        check("guest seat",a.texts["GUEST"],true)
        check("host seat",a.texts["HOST"],true)
        a:press(150,335);draw()
        check("mismatch prevents ready",box[at+2],0)
        box[PEER+1]=3+8+64+2048
        command(150,335,8)
        box[PEER+1]=4+8+16+32+64
        draw()
        command(400,335,9)
        command(140,553,10)
        box[ROLE]=1
        draw()
        check("bridge takes over menu",a.texts["CO-OP LOBBY"],nil)
        check("no leaked command",box[at+2],0)
    end
    do -- Only an explicit helper handoff gets a New Game/Continue request.
        for _,saves in ipairs{0,1,2,3} do
            local a,b=pair()
            for i,g in ipairs{a,b} do
                g.app.menu.bOpen=true
                g.box[SETTINGS]=258|512|((saves>>(i-1)&1)*1024)
                g.deaf=true
            end
            settle(a,b); settle(a,b)
            if saves~=0 then
                check("save prompts before acting",a.box[CLICK],0)
                b:press(334,300); settle(a,b)
                check("guest cannot force new",a.box[CLICK],0)
                a:press(130,300)
                if saves~=3 then
                    settle(a,b)
                    check("missing partner save disables Continue",a.box[CLICK],0)
                    a:press(334,300)
                end
            end
            for i=1,3 do settle(a,b) end
            for _,g in ipairs{a,b} do
                check("request native hover",g.box[CLICK]<0,true)
                check("action not arbitrary pixel",g.box[CLICK+1],-1)
                check("same menu action",g.box[CLICK+2],saves==3 and 2 or 1)
                g.callbacks.ON_MOUSE_MOVE(900,500);g:hover(900,500);g:tick()
                check("no click outside native target",g.box[CLICK]<0,true)
                local y=saves==3 and 305 or 366
                g.callbacks.ON_MOUSE_MOVE(1078,y);g:hover(1078,y);g:tick()
                check("press allowed after hover",g.box[CLICK]>0,true)
                check("pass to FTL",g:press(1078,y),CONTINUE)
                check("request consumed",g.box[CLICK],0)
            end
        end
    end
    do -- Cancelling the shared save prompt frees both menus.
        local a,b=pair()
        for _,g in ipairs{a,b} do
            g.app.menu.bOpen=true
            g.box[SETTINGS]=258|512|1024
        end
        settle(a,b)
        check("guest cancels prompt",b.callbacks.ON_KEY_DOWN(27),PREEMPT)
        settle(a,b)
        check("host also returns to menu",a.callbacks.ON_KEY_DOWN(27),CONTINUE)
    end
    do -- The main menu advertises readiness, never launches or drives the other copy.
        local a,b=pair()
        local function menu(g)
            g.texts={}
            g.renderTitle()
            return g.texts
        end
        a.app.menu.bOpen,b.app.menu.bOpen=true,true
        a.box[SETTINGS],b.box[SETTINGS]=258,258
        settle(a,b)
        check("title button",menu(a)["CO-OP"],true)
        check("open lobby",a:press(135,82),PREEMPT)
        check("ordinary title inputs",a:press(1070,365),CONTINUE)
        check("co-op rules in lobby",menu(a)["Shared enemy + Veterans   /   NORMAL"],true)
        a:press(155,478); settle(a,b)
        check("guest sees host ready",menu(b)["ALLY READY"],true)
        b:press(135,82); b:press(155,478); settle(a,b)
        for _,g in ipairs{a,b} do
            menu(g)
            check("both lobby seats ready",anyText(g,"Both ready!"),true)
            check("no forced launch",g.app.world.bStartedGame,false)
        end
        b:press(155,478); settle(a,b); menu(a)
        check("guest unready",anyText(a,"Both ready!"),false)
        b:press(155,478); settle(a,b)
        a.box[CONNECTED]=0; a:tick()
        check("offline clears ready",menu(a)["UNREADY"],nil)
        a:press(155,478); a.box[CONNECTED]=1; settle(a,b); menu(a)
        check("connection does not auto ready",anyText(a,"Both ready!"),false)
        check("escape closes lobby",a.callbacks.ON_KEY_DOWN(27),PREEMPT)
        check("escape returns to normal",a.callbacks.ON_KEY_DOWN(27),CONTINUE)
        a:press(135,82); a:press(155,478)
        a.app.menu.shipBuilder.bOpen=true; settle(a,b)
        check("hangar suppresses lobby",menu(a)["CO-OP LOBBY"],nil)
        check("peer sees hangar",menu(b)["IN HANGAR"],true)
        a.app.menu.shipBuilder.bOpen=false; settle(a,b)
        check("hangar clears readiness",menu(a)["CO-OP"],true)
        b:press(390,480); settle(a,b)
        check("close clears lobby",menu(b)["CO-OP"],true)
    end
end
do -- A one-sided Veteran also protects the ally's next hostile encounter.
    for first = 1, 2 do
        local a,b = pair()
        a.box[SETTINGS] = 256 | 2
        a:start(30,true); b:start(10,true); settle(a,b)
        for _,g in ipairs{a,b} do g.env.FtlCoop.more.VETERAN_ONE_IN = 1 end
        local p,q = first == 1 and a or b, first == 1 and b or a
        local function veteran(g)
            local boost = g.env.FtlCoop.state.encounter.boost
            return not not (boost and boost.vet)
        end
        arrive(a,b,1)
        p:spawn("PIRATE",12); settle(a,b)
        check("solo Veteran",veteran(p),true)
        p.ships.enemy = nil; settle(a,b)
        arrive(a,b,2)
        for _,g in ipairs{a,b} do
            g:spawn("ENGI",12)
            g.ships.enemy._targetable.hostile = false
        end
        settle(a,b)
        for _,g in ipairs{a,b} do g.ships.enemy = nil end
        settle(a,b)
        arrive(a,b,3)
        q:spawn("PIRATE",12); settle(a,b)
        p:spawn("PIRATE",12); settle(a,b)
        check("peaceful encounter kept cooldown",veteran(q),false)
        check("late arrival kept cooldown",veteran(p),false)
        meet(a,b,"PIRATE",12)
        check("host eligible again",veteran(a),true)
        check("guest eligible again",veteran(b),true)
    end
end

print(passed .. " checks passed")
