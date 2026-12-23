-- The local helper owns the connection until LINK GAMES hands it to the bridge.
more.MENU_AT = 2077
do
local function installLobby()
local MENU, VIEWING, READY = 0x434f00, 0x434f01, 0x434f02
local open,ready,partner=false,false,nil
local serial,pending,token=0,nil,0
local acceptedSerial=0
function more.menuHelper()
    return box[ROLE]==0 and box[CONNECTED]==0 and box[PEER]==0x434f4f50
end
function more.menuStatus()
    if open then return "" end
    if box[PEER+1]&12~=0 then return "CO-OP: return to the lobby to link games" end
    return ""
end
local cyan={0.55,0.93,0.96}
local function title()
    local app=Hyperspace.App
    return app.menu.bOpen and not app.menu.shipBuilder.bOpen and not app.world.bStartedGame
end
local function other()
    local p=state.peer
    if not p or p.inRun or p.hangar==1 then return end
    local code=p.words[more.MENU_AT]
    if code==MENU or code==VIEWING or code==READY then return code end
end

-- Only the explicit LINK GAMES path sets the launch bits. The two local
-- helpers each report whether their own co-op Continue file exists.
local launch,used,cancelled
local START = 0x484e4700
local function finishLaunch()
    if launch and launch.request then box[CLICK]=0 end
    launch=nil
end
local function onButton(action)
    local m=Hyperspace.Mouse.position
    return math.abs(m.x-1078)<=65 and math.abs(m.y-(action==1 and 366 or 305))<=12
end
local function handoff(words)
    local flags=math.tointeger(box[more.SETTINGS]) or 0
    local p=state.peer
    if flags&512==0 or box[CONNECTED]~=1 or not p then finishLaunch(); return end
    local at=more.MENU_AT+4
    if cancelled==p.offer then
        words[at],words[at+1],words[at+2]=START,3,p.offer
        return
    end
    if not launch and not used then
        launch={save=flags&1024~=0,age=0,peer=p.offer}
        used=true
    end
    local t=launch
    if not t then return end
    local host=box[ROLE]==HOST
    local mark,action,echo=p.words[at],p.words[at+1],p.words[at+2]
    t.age=t.age+1
    if t.peer~=p.offer then finishLaunch(); return end
    if mark==START or mark==START+1 then
        t.other=mark==START+1
        if echo==state.offer then
            if action==3 then finishLaunch(); return end
            if not t.action then
                if host and not t.save and not t.other then t.action=1 end
                if not host and (action==1 or action==2 and t.save and t.other) then t.action=action end
            end
            if t.action and (not host or action==t.action) then t.agreed=true end
        end
    elseif t.action and (p.hangar==1 or p.inRun) then
        t.agreed=true
    elseif not t.agreed and t.age>240 then finishLaunch(); return end
    words[at],words[at+1],words[at+2]=START+(t.save and 1 or 0),t.action or 0,t.peer
    if not t.agreed then return end
    -- Leave time for the host to see the guest's acknowledgement.
    t.wait=(t.wait or 0)+1
    if t.wait==12 then
        state.clicks=state.clicks+1
        t.request=state.clicks
        box[CLICK+1],box[CLICK+2],box[CLICK]=-1,t.action,-t.request
    elseif t.request and box[CLICK]==-t.request and t.moved and onButton(t.action) then
        box[CLICK]=t.request
    elseif t.wait>150 then finishLaunch() end
end

function more.menuMoved()
    if launch and launch.request and box[CLICK]==-launch.request then launch.moved=true end
end

function more.publishLobby(words,inRun)
    if inRun or not title() then
        finishLaunch()
        open,ready,partner,pending=false,false,nil,nil
        return
    end
    if more.menuHelper() then
        finishLaunch()
        used,cancelled=false,nil
        partner="helper"
        -- Steam acceptance opens the lobby once, even if the connection
        -- completes before the next frame. Closing it stays effective.
        local accepted=box[PEER+1]>>10
        if accepted~=acceptedSerial then
            acceptedSerial=accepted
            if accepted~=0 then open,ready,pending=true,false,nil end
        end
        if pending and box[PEER+5]==serial then pending=nil end
        local at=more.MENU_AT
        words[at]=open and VIEWING or MENU
        if open and pending then words[at+1],words[at+2],words[at+3]=serial,pending,token end
        return
    elseif partner=="helper" then
        open,ready,partner,pending=false,false,nil,nil
    end
    local p=state.peer
    if not other() or p.offer~=partner then ready=false end
    partner=p and p.offer
    words[more.MENU_AT]=open and (ready and READY or VIEWING) or MENU
    handoff(words)
end

local function over(x,y,w,h)
    local m=Hyperspace.Mouse.position
    return m.x>=x and m.x<x+w and m.y>=y and m.y<y+h
end
-- Leave the native frame and its honeycomb texture visible around the controls.
local navy,slate,muted={0.055,0.095,0.13},{0.15,0.23,0.275},{0.66,0.74,0.76}
local edge={0.34,0.49,0.52}
local function surround(x,y,w,h)
    ui.window(x,y,w,h)
    ui.rect(x+6,y+15,w-12,h-30,navy,0.84)
    ui.rect(x+15,y+6,w-30,9,navy,0.84)
    ui.rect(x+15,y+h-15,w-30,9,navy,0.84)
    ui.rect(x+24,y+56,w-48,1,edge)
end

local function fit(font,text,w)
    if ui.width(font,text)<=w then return text end
    -- The helper supplies printable ASCII. Preserve the Steam ID suffix.
    local tag=text:match(" #%d%d%d%d$") or ""
    text=text:sub(1,#text-#tag)
    repeat text=text:sub(1,-2) until #text==0 or ui.width(font,text.."..."..tag)<=w
    return text.."..."..tag
end

local function right(font,x,y,text,color)
    ui.print(font,x-ui.width(font,text),y,text,color)
end

local function control(x,y,w,h,name,on,locked,primary)
    local hot=not locked and over(x,y,w,h)
    if hot or on or (primary and not locked) then
        ui.tab(x,y,w,h,ui.TEXT,name,hot and ui.YELLOW or on and (locked and muted or ui.YELLOW) or cyan)
    else
        ui.rect(x+2,y,w-4,h,locked and navy or edge)
        ui.rect(x,y+2,w,h-4,locked and navy or edge)
        ui.rect(x+2,y+2,w-4,h-4,locked and ui.BACK or slate)
        ui.print(ui.TEXT,x+(w-ui.width(ui.TEXT,name))//2,y+h//2-7,name,locked and muted or ui.WHITE)
    end
end

-- Two ships in formation beside the main menu entry.
local function ship(x,y,c)
    ui.rect(x,y+4,16,6,c)
    ui.rect(x+4,y+2,5,10,c)
    ui.rect(x+1,y,6,2,c)
    ui.rect(x+1,y+12,6,2,c)
    ui.rect(x+11,y+5,3,4,navy)
end

local function seat(x,y,w,h,host,name,status,color)
    local tint=host and cyan or ui.YELLOW
    ui.rect(x,y,w,h,navy,0.86)
    ui.rect(x,y,3,h,tint)
    ui.print(ui.SMALL,x+14,y+9,host and "HOST" or "GUEST",tint)
    right(ui.TEXT,x+w-12,y+7,fit(ui.TEXT,name,w-86),ui.WHITE)
    ui.rect(x+15,y+h-21,7,7,color)
    ui.print(ui.TEXT,x+30,y+h-25,status,color)
end

local function linkedSeat(x,host,localSeat,code)
    local p=state.peer
    local status=code==READY and "READY" or code==VIEWING and "IN LOBBY" or code==MENU and "MAIN MENU"
        or not p and "WAITING" or p.inRun and "IN GAME" or p.hangar==1 and "IN HANGAR" or "CONNECTED"
    seat(x,237,202,88,host,localSeat and "YOU" or "ALLY",status,
        code==READY and ui.GREEN or code==VIEWING and ui.YELLOW or muted)
end

-- Before play, the local helper owns the unused incoming frame. It
-- stops writing here before either game bridge can send network frames.
local shownToken,shownState
local function panel(click)
    local flags,rules=box[PEER+1],box[PEER+2]
    local steam,hosting,linked=flags&1~=0,flags&4~=0,flags&8~=0
    local mine,theirs,allowed,busy=flags&16~=0,flags&32~=0,flags&64~=0,flags&128~=0
    local waiting=pending and box[PEER+5]~=serial
    local canEdit=(hosting or not linked) and not mine and not theirs and not busy
    local rows=box[PEER+6]
    local screen=flags&141
    if not click then
        shownToken,shownState=box[PEER+4],screen
    elseif shownState~=screen or shownToken~=box[PEER+4] then
        return over(52,115,506,484)
    end
    local function label(x,y,text,color,font)
        if not click then ui.print(font or ui.TEXT,x,y,text,color or ui.WHITE) end
    end
    local function button(x,y,w,name,id,on,disabled)
        local locked=disabled or waiting or (id>=12 and id<=14 and not canEdit)
        if click then
            if not locked and over(x,y,w,35) then
                serial=serial%1000000+1
                pending,token=id,shownToken
            end
        else
            local primary=id==3 or id==7 or id==8 or id==9 or id==11 or id==19 or id==20
            control(x,y,w,35,name,on,locked,primary)
        end
    end
    local function selector(y,prev,nextId,name)
        button(76,y,42,"<",prev,false,busy or rows<2)
        button(491,y,42,">",nextId,false,busy or rows<2)
        if click then return end
        ui.rect(124,y,361,35,navy)
        name=fit(ui.TEXT,name,343)
        ui.print(ui.TEXT,304-ui.width(ui.TEXT,name)//2,y+10,name,rows==0 and muted or ui.WHITE)
    end
    if not click then
        surround(52,115,506,484)
        local status=busy and "JOINING" or linked and "2 / 2" or hosting and "1 / 2" or "2 PLAYERS"
        right(ui.TEXT,533,141,status,linked and ui.GREEN or cyan)
    end
    label(76,135,"CO-OP LOBBY",ui.WHITE,63)
    if steam and hosting and not linked then
        label(76,193,"STEAM  /  HOST",cyan)
        label(76,231,"FRIENDS IN FTL")
        if not click and rows>0 then right(ui.TEXT,533,231,int(box[PEER+7]).." / "..int(rows),cyan) end
        selector(265,17,18,rows>0 and unpackText(box,PEER+8,10) or "No friends in FTL")
        button(76,321,457,flags&512~=0 and "INVITE COOLDOWN" or "INVITE FRIEND",19,false,rows==0 or flags&512~=0)
    elseif not hosting and not linked then
        button(76,187,139,"STEAM",1,steam,flags&2==0 or busy)
        button(224,187,139,"LAN",2,not steam,busy)
        button(372,187,161,"HOST GAME",3,false,busy)
        label(76,241,steam and "STEAM FRIENDS" or "LAN HOSTS",cyan)
        if not click and rows>0 then right(ui.TEXT,388,241,int(box[PEER+7]).." / "..int(rows),muted) end
        button(403,231,130,"REFRESH",4,false,busy)
        selector(273,5,6,rows==0 and (steam and "No friends found" or "No hosts found") or unpackText(box,PEER+8,10))
        button(76,321,457,busy and "JOINING..." or steam and "JOIN FRIEND" or "PASTE PRIVATE CODE AND JOIN",7,false,busy or rows==0)
    else
        label(76,193,steam and "STEAM" or "LAN",cyan)
        if not click then
            local ping=int(box[PEER+3])
            if linked and ping>=0 then right(ui.TEXT,533,193,ping.." ms",ping<100 and ui.GREEN or ping<200 and ui.YELLOW or ui.ORANGE) end
            local function player(x,host)
                local own=host==hosting
                local name=own and "YOU" or linked and unpackText(box,PEER+8,5) or ""
                local ok=own and mine or not own and theirs
                local missing=not own and not linked
                seat(x,224,224,80,host,name,missing and "WAITING" or ok and "READY" or "NOT READY",ok and ui.GREEN or muted)
            end
            player(76,true)
            player(309,false)
        end
        button(76,321,220,mine and "UNREADY" or "READY",8,mine,not linked or not allowed or rules==0)
        if hosting and not steam and not linked then button(305,321,228,"COPY PRIVATE CODE",11)
        else button(305,321,228,hosting and "LINK GAMES" or "HOST LINKS GAMES",9,false,not (hosting and linked and allowed and mine and theirs)) end
    end
    if not click then
        ui.rect(76,368,457,1,edge)
        right(ui.SMALL,533,381,"Set FTL difficulty in hangar",muted)
    end
    label(76,379,not canEdit and "CO-OP DIFFICULTY  /  LOCKED" or "CO-OP DIFFICULTY",cyan)
    for i,name in ipairs{"EASY","NORMAL","HARD"} do
        local active=rules&15==i
        button(76+(i-1)*155,404,147,name,11+i,active,not canEdit and not active)
    end
    label(76,458,"SHARED ENEMY",muted)
    local selected=more.LEVELS[rules&15]
    if not click and selected then
        right(ui.SMALL,533,460,selected.veterans and "Veterans: 20% when eligible" or "No Veterans on Easy",muted)
    end
    local note=unpackText(box,PEER+18,13)
    local hint
    if rules~=0 then
        local level=rules&15
        if over(76,404,457,35) then level=math.min(3,(Hyperspace.Mouse.position.x-76)//155+1) end
        hint=({"Shared enemy +30% hull. Flagship +50%.",
            "Hull +50%, guns +10%, shields +15%. Flagship +75% hull.",
            "Hull +75%, guns +20%, shields +30%. Flagship x2 hull."})[level]
        if selected and selected.veterans and over(305,448,228,35) then
            hint="20% when eligible. No consecutive Veterans. +25% scrap."
        end
    end
    if note=="" then
        if busy then note="Connecting to the host..."
        elseif linked then
            if not allowed or rules==0 then note="Checking both game versions..."
            elseif mine and theirs then note=hosting and "Link games to open both hangars or resume." or "Waiting for the host to link games."
            elseif mine then note="Waiting for your ally to ready up."
            elseif theirs then note="Your ally is ready. Press READY when you're set."
            else note="Both players press READY, then the host links the games." end
        elseif hosting and steam then
            note=rows==0 and "Ask your friend to open FTL Co-op and go online in Steam."
                or "Select a friend above, then press INVITE FRIEND."
        elseif hosting then note="Share the private code with your ally."
        elseif steam then note="Press HOST GAME to invite a friend, or join a host."
        else note="Host a game or select a lobby to join." end
    end
    label(76,494,fit(ui.SMALL,waiting and "Working..." or note,455),ui.WHITE,ui.SMALL)
    if hint then label(76,512,fit(ui.SMALL,hint,455),cyan,ui.SMALL) end
    if hosting or linked or busy then button(76,539,220,busy and "CANCEL" or "LEAVE",10) end
    if click then
        if over(305,539,228,35) then open,pending=false,nil end
        return over(52,115,506,484)
    end
    control(305,539,228,35,"CLOSE")
end

local function drawLaunch()
    local t=launch
    local host=box[ROLE]==HOST
    local both=t.save and t.other
    surround(52,147,498,226)
    ui.print(ui.TITLE,80,171,"CO-OP   /   LINKED",ui.GREEN)
    local line=t.action and (t.action==2 and "Loading saved campaign..." or "Opening both hangars...")
        or t.other==nil and "Checking co-op saves..."
        or both and "Both players have a co-op save."
        or "Only one player has a co-op save."
    ui.print(ui.TEXT,80,222,line)
    if not t.action and t.other~=nil then
        ui.print(ui.SMALL,80,250,not host and "Waiting for the host to choose." or both and
            "Continue together or open both hangars." or "Restore the missing save before continuing.",ui.WHITE)
        if host then
            control(80,280,182,37,"CONTINUE",false,not both,true)
            control(278,280,182,37,"NEW GAME")
        end
    end
    ui.print(ui.SMALL,80,338,"ESC   /   Use the main menu instead",muted)
end

local function draw()
    if not title() then return end
    if launch then return drawLaunch() end
    if not open then
        local hot=over(52,58,190,52)
        ui.panel(52,58,190,52,hot and ui.YELLOW or cyan)
        ship(65,72,hot and ui.WHITE or cyan)
        ship(78,84,ui.YELLOW)
        local x=102+(134-ui.width(63,"CO-OP"))//2
        ui.print(63,x,72,"CO-OP",hot and ui.YELLOW or ui.WHITE)
        local code=other()
        if code==READY or code==VIEWING then
            local hint=code==READY and "ALLY READY" or "ALLY IN LOBBY"
            ui.print(ui.SMALL,147-ui.width(ui.SMALL,hint)//2,114,hint,code==READY and ui.GREEN or cyan)
        end
        return
    end
    if more.menuHelper() then return panel(false) end
    local code=other()
    local host=box[ROLE]==HOST
    local p=state.peer
    surround(52,147,466,385)
    ui.print(63,79,167,"CO-OP LOBBY",ui.WHITE)
    local ping=p and clamp(box[PING],0,9999) or 0
    local link=p and (ping>0 and ping.." ms" or "LINKED") or "OFFLINE"
    ui.print(ui.TEXT,489-ui.width(ui.TEXT,link),175,link,p and ui.GREEN or ui.GREY)
    local mine=ready and READY or VIEWING
    if box[ROLE]==0 then
        linkedSeat(78,true,false,nil)
        linkedSeat(288,false,false,nil)
    else
        linkedSeat(78,true,host,host and mine or code)
        linkedSeat(288,false,not host,not host and mine or code)
    end
    local rules=math.tointeger(box[more.SETTINGS]) or 0
    local level=rules&0x100~=0 and more.LEVELS[rules&15]
    local mode="Shared enemy"..(level and level.veterans and " + Veterans" or "")
    ui.print(ui.TEXT,79,345,level and mode.."   /   "..level.name or "Waiting for host settings",cyan)
    local line1,line2
    if not p then
        line1,line2="Waiting for a connection.","Host or join through the co-op launcher."
    elseif p.inRun or p.hangar==1 then
        line1,line2=p.inRun and "Your ally has started." or "Your ally is in the hangar.","Use New Game or Continue to join them."
    elseif not code then
        line1,line2="Connected outside the lobby.","Check that both players have the same build."
    elseif ready and code==READY then
        line1,line2="Both ready! Choose New Game or Continue.","For a new run, the host presses Start first."
    elseif ready then
        line1,line2="Waiting for your ally to ready up.","Both players can open CO-OP on the main menu."
    else
        line1,line2="Ready up when you want to fly.","Match FTL difficulty and Advanced Edition."
    end
    ui.print(ui.TEXT,79,386,line1,ready and code==READY and ui.GREEN or ui.WHITE)
    ui.print(ui.SMALL,79,413,line2,ui.WHITE)
    control(78,459,248,43,ready and "UNREADY" or "READY",ready,not code,true)
    control(340,459,150,43,"CLOSE")
end

function more.lobbyClick()
    if not title() then return false end
    if launch then
        local t=launch
        if t.request and box[CLICK]==t.request and onButton(t.action) then finishLaunch(); return false end
        if box[ROLE]==HOST and not t.action and t.other~=nil then
            if t.save and t.other and over(80,280,182,37) then t.action=2 end
            if over(278,280,182,37) then t.action=1 end
        end
        return true
    end
    if not open then
        open=over(52,58,190,52)
        return open
    end
    if more.menuHelper() then
        if panel(true) then return true end
        -- Avoid entering a solo run while a lobby is pairing or waiting for launch.
        return box[PEER+1]&140~=0 and over(920,273,340,120)
    end
    if over(340,459,150,43) then open,ready=false,false
    elseif over(78,459,248,43) and other() then ready=not ready end
    return over(52,147,466,385)
end
function more.closeLobby()
    if launch then
        cancelled=launch.peer
        finishLaunch()
        return true
    end
    if not title() or not open then return false end
    open,ready,pending=false,false,nil
    return true
end
script.on_render_event(Defines.RenderEvents.MAIN_MENU,function() end,draw)
end
installLobby()
end
