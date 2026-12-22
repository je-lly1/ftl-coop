-- Regression cases for the beta.5 review.
-- lua5.3 tests/regression.lua bin/coop.lua 1
-- These are additional behavioral checks using the project's own mock, not tests of native FTL.
local file = assert(io.open("tests/sim.lua","rb"))
local sim = file:read("*a"):gsub("\r\n","\n")
file:close()
local function pos(mark, from) return assert(sim:find(mark,from or 1,true),mark) end
local function one(mark)
  local p=pos(mark)
  return sim:sub(p,pos("\n",p))
end
local i=pos("do -- helping aboard:")
local lending=sim:sub(i,pos("    local marked = 0",i)-1)
lending=lending:gsub("jill%.iRoomId = 1%.0","jill.iRoomId = 1.0; jill.health.first = 20.0",1)
local prelude=sim:sub(1,pos("do -- concurrent purchases")-1)..one("local function openMaps(")..one("local function travel(")..one("local function fight()")
local cases=[==[
local count,failed=0,0
local function expect(name,ok,detail)
  count=count+1
  if not ok then failed=failed+1 end
  print((ok and "PASS  " or "CHECK ")..name.."   "..detail)
end
do
 local a,b=started()
 local p=a.ships.player
 p.ship.hullIntegrity.first=2.0
 local d={iDamage=2}
 local chain,ev=a.callbacks.DAMAGE_AREA(p,nil,nil,d,MISS,false)
 expect("Miss leaves active ship flying",ev==MISS and not a.env.FtlCoop.state.down, "down="..tostring(a.env.FtlCoop.state.down))
end
do
 local a,b=started()
 local c=a.ships.player.crew[1]; c.name="ALLY-Bob"
 a.callbacks.JUMP_LEAVE(a.ships.player)
 expect("Real crew named ALLY-Bob survive a jump",not c.removed,"removed="..tostring(c.removed))
end
do
 local a,b=started()
 openMaps(a,b);a:beacon(1);b:beacon(1);b:tick();carry(b,a);b:beacon(1)
 assert(b.env.FtlCoop.state.vote==0,"withdrawal not registered")
 travel(a,b)
 expect("Guest withdrew before host processed vote",a:at()==0 and b:at()==0, a:at().."/"..b:at())
end
do
 local a,b=started()
 local c=a.ships.player.crew[1]
 table.remove(a.ships.player.crew);a:tick()
 table.insert(a.ships.player.crew,c)
 expect("One tick missing during simulated transfer",not a.env.FtlCoop.state.down and #a.ships.player.crew==1, "crew="..#a.ships.player.crew.." down="..tostring(a.env.FtlCoop.state.down))
end
do
 local a,b=started()
 assert(a:scrap()==40 and b:scrap()==40)
 a.app.world.bStartedGame=false; settle(a,b)
 expect("Guest safety pause when host returns to menu",b.app.gui.bPaused, "paused="..tostring(b.app.gui.bPaused))
 a:start(40,false);settle(a,b)
 expect("Host-only Continue preserves 40 or suspends sharing", a:scrap()==40 and b:scrap()==40,a:scrap().."/"..b:scrap())
end
do
 local a,b=started()
 b:start(40,false);settle(a,b)
 expect("Guest-only Continue preserves 40 or suspends sharing", a:scrap()==40 and b:scrap()==40,a:scrap().."/"..b:scrap())
end
do
 local a,b=started()
 local function event(g, amount, text)
   local map=g.app.world.starMap;map.pursuitDelay=map.pursuitDelay+amount
   g.callbacks.PRE_CREATE_CHOICEBOX({modifyPursuit=amount+0.0,text={GetText=function() return text end}})
 end
 event(a,-2,"You hide");event(b,-2,"Voce se esconde");travel(a,b)
 local h,g=a.app.world.starMap.pursuitDelay,b.app.world.starMap.pursuitDelay
 expect("Same translated fleet event delays two jumps once",h==-2 and g==-2,h.."/"..g)
end
do
 local a,b=fight()
 a:dialog("Pay?","Yes","No"); b:dialog("Pagar?","Sim","Nao");settle(a,b)
 a.callbacks.ON_KEY_DOWN(49);b.callbacks.ON_KEY_DOWN(50)
 for _=1,35 do settle(a,b) end
 local h,g=a.app.gui.choiceBox.selectedChoice,b.app.gui.choiceBox.selectedChoice
 expect("Translated shared decision blocks conflicting choices",h==g or h<0 or g<0,h.."/"..g)
end
do
 local a,b=fight()
 a:dialog("Free?","Yes","No");b:dialog("Free?","Yes","No");settle(a,b)
 a.callbacks.ON_KEY_DOWN(49);b.callbacks.ON_KEY_DOWN(49);settle(a,b)
 a:dialog(nil);b:dialog(nil);settle(a,b)
 assert(a:scrap()==40 and b:scrap()==40)
 b.ships.player.currentScrap=b:scrap()-5;settle(a,b)
 expect("Free answer then guest spends 5 from 40",a:scrap()==35 and b:scrap()==35,a:scrap().."/"..b:scrap())
end
do
 local a,b=started()
 local function give(g,label)
    local old,where=g.env.Graphics.freetype.easy_print
    g.env.Graphics.freetype.easy_print=function(_,x,y,text) if text==(label or "1 fuel") then where={x,y} end end
    g.renderGui();g.env.Graphics.freetype.easy_print=old
    assert(where);g:press(where[1]+2,where[2]+2)
 end
 a:press(1000,200);give(a);a:tick();carry(a,b);b:tick()
 local saved=b.ships.player.fuel_count
 assert(saved==11 and a.env.FtlCoop.state.giftBase==0)
 b:start(40,false);b.ships.player.fuel_count=saved;settle(a,b)
 local h,g=a.ships.player.fuel_count,b.ships.player.fuel_count
 expect("Receiver reload before ACK conserves 20 fuel",h+g==20,h.."/"..g)

 a,b=started()
 a:press(1000,200);give(a)
 local paid=a.ships.player.fuel_count
 a:start(40,false);a.ships.player.fuel_count=paid;settle(a,b);settle(a,b)
 h,g=a.ships.player.fuel_count,b.ships.player.fuel_count
 expect("Sender reload before first delivery",h==9 and g==11,h.."/"..g)

 a,b=started()
 a.ships.player.crew[2]=person("Sam","engi",0,0,1)
 settle(a,b);a:press(1000,200)
 local ship=b.ships.player
 local add=ship.AddCrewMemberFromString
 ship.AddCrewMemberFromString=function() return nil end
 give(a,"Sam");give(a,"Send Sam?");settle(a,b)
 local pending=a.env.FtlCoop.state.giftBase==0 and b.env.FtlCoop.state.giftSeen==0 and #ship.crew==1
 ship.AddCrewMemberFromString=add;settle(a,b);settle(a,b)
 expect("Crew delivery waits for insertion and retries once",pending and #ship.crew==2 and ship.crew[2].name=="Sam" and a.env.FtlCoop.state.giftBase==1,"crew="..#ship.crew)
end
do
 local a,b=started()
 local v=b.env.Hyperspace.playerVariables
 v.coop_gen=v.coop_gen+1
 b:start(40,false);settle(a,b)
 expect("Same seed and wallet with stale generation stays paused",not a.env.FtlCoop.state.linked and not b.env.FtlCoop.state.linked and a.app.gui.bPaused and b.app.gui.bPaused,"linked="..tostring(b.env.FtlCoop.state.linked))
end
do
 local a,b=started()
 local c=a.ships.player.crew[1]
 a.ships.player.ship.hullIntegrity.first=0; b.ships.player.ship.hullIntegrity.first=0
 settle(a,b);settle(a,b)
 expect("Control case for simultaneous lethal damage",a.env.FtlCoop.state.lost and b.env.FtlCoop.state.lost,"both lost="..tostring(a.env.FtlCoop.state.lost and b.env.FtlCoop.state.lost))
end
do
 local a,b=pair()
 a.box[2103]=256|2
 a:start(30,true);b:start(10,true);settle(a,b)
 openMaps(a,b);a:beacon(3);a.dx=120;b:beacon(3);travel(a,b)
 b:spawn("PIRATE",12)
 for _=1,60 do settle(a,b) end
 a.app.world.starMap.bOpen=true
 local sa,sb=a.env.FtlCoop.state,b.env.FtlCoop.state
 expect("Timeout cannot report success on both sides while split",a:at()==b:at() or sa.goDone~=sb.goDone, "beacons="..a:at().."/"..b:at().." done="..sa.goDone.."/"..sb.goDone)
 if a:at()~=b:at() then a:beacon(3) end
 a:spawn("PIRATE",12)
 for _=1,30 do settle(a,b) end
 expect("Enemy hull agrees after late manual follow",a:at()==b:at() and a:hull()==b:hull(),"beacons="..a:at().."/"..b:at().." hull="..a:hull().."/"..b:hull())
end
do
 local a,b=started()
 b.ships.player.ship.hullIntegrity.first=0; a.app.world.starMap.currentLoc.event={store=true}
 a.ships.player.currentScrap=140; a.env.FtlCoop.state.viewLarge=true;settle(a,b)
 a:press(1030,107);a:tick()
 local saved=a:scrap()
 a:start(saved,false);b:start(saved,false);b.ships.player.ship.hullIntegrity.first=3
 a.app.world.starMap.currentLoc.event={store=true}
 settle(a,b)
 local n=a.env.Hyperspace.playerVariables.coop_revives or 0
 expect("Interrupted revive either completes or rolls back",not b.env.FtlCoop.state.down or (n==0 and a:scrap()==140), "down="..tostring(b.env.FtlCoop.state.down).." scrap="..a:scrap().." charges="..n)
end
]==]
local tail=[==[
 expect("Helping aboard preserves starting 20 HP",jill.health.first==20 and helper.health.first==20,"home/away="..jill.health.first.."/"..helper.health.first)
end
print(count.." probes, "..failed.." observations to review")
return failed
]==]
local run=assert(load(prelude..cases..lending..tail,"@beta5-probes","t"))
if run()~=0 then os.exit(1) end
