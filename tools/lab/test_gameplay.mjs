// Optional offline regression tests. Run from the repository root with
// luau-web installed in a separate workbench directory (see the lab guide).
import { readFileSync, readdirSync } from 'node:fs'
import { createRequire } from 'node:module'
import { resolve } from 'node:path'
import { pathToFileURL } from 'node:url'

const requireFrom = createRequire(resolve(process.argv[2] ?? 'build/luau-qa', 'package.json'))
const { LuauState } = await import(pathToFileURL(requireFrom.resolve('luau-web')))
const state = await LuauState.createAsync()
const get = p => readFileSync('src/scripts/' + p, 'utf8')
const files = readdirSync('src/scripts', { recursive: true }).filter(p => p.endsWith('.luau'))
for (const file of files) state.loadstring(get(file), file, true)
console.log(files.length, 'compiled')

// Extract production closures behind native stubs. Missing bounds fail the
// suite so a refactor cannot silently turn a test into an empty chunk.
function slice(file, first, last) {
    const source = get(file)
    const i = source.indexOf(first)
    const j = source.indexOf(last, i + first.length)
    if (i < 0 || j < 0) throw Error(file + ' missing ' + first + ' or ' + last)
    return source.slice(i, j)
}

async function snippet(title, body) {
    try {
        const result = await state.loadstring(body, title, true)()
        console.log('PASS', title, ...result)
    } catch (e) {
        console.error('FAIL', title, e.message)
        process.exitCode = 1
    }
}

const pets='leonida_pets.luau',hotel='leonida_hotels.luau',casino='leonida_casino.luau'
const staff=slice("lib/leonida_npc_talk.luau","function Talk.release_adopted_npc","-- -------")
await snippet("hotel lifetimes",`
local npc_handles,npc_wait_t,npc_spawned,npc_adopted,clerk_request,adopted_peds = {},{},{},{},{},{}
local removed,queued,focus,live={},{},{},{}
local function exists(h) return h~=nil and live[h]==true end
local function ncall() end
local function local_ground_z() return 1 end
local function register_hotel_focus(h,p) focus["hotel_"..h.id]=p end
local Focus={unregister=function(k) focus[k]=nil end}
local Talk={setup_living_npc=function() end, maintain_living_npc=function() end,
 find_existing_venue_npc=function(id) adopted_peds["0000000000000004"]=id return "0000000000000004" end}
${staff}
local npc_cast={spawn_async=function(self,opts,callback) table.insert(queued,callback) end,
 delete=function(self,k) assert(not removed[k]) removed[k]=true end,
 untrack=function(self,k) removed[k]='stale' end}
local function stepHotel(id,d_desk)
 local step=3
 local h={id=id,desk={x=1,y=2,z=3,h=4},adopt_existing=id=="ambient"}
 ${slice(hotel,"if d_desk < 52.0 and not npc_spawned","-- Physical Walk-In Door Lock/Unlock")}
end
local function resolve(i,k) live[k]=true queued[i](k) end
stepHotel("a",2) stepHotel("b",2) resolve(1,"a1") resolve(2,"b1")
stepHotel("a",95) assert(removed.a1 and not removed.b1 and focus.hotel_b=="b1")
stepHotel("a",2) stepHotel("a",95) stepHotel("a",2)
resolve(4,"new") resolve(3,"old")
assert(removed.old and not removed.new and focus.hotel_a=="new")
stepHotel("ambient",2) stepHotel("ambient",123)
assert(not removed["0000000000000004"] and next(adopted_peds)==nil)
live.b1=false stepHotel("b",12) assert(removed.b1=="stale" and focus.hotel_b==nil)
stepHotel("b",2) resolve(5,"b2") assert(focus.hotel_b=="b2")
return 5
`)
await snippet("companion handles",`
local pet_spawn_job,pet_handle,adopt_cin_pending=nil,nil,nil
local req,release,models,status=0,0,0,2
local function ncall(kind,sig,h)
 if kind=="STREAMING::HAS_MODEL_LOADED" then return true
 elseif kind=="VISE::_CREATE_PED_TRACKED" then req+=1 return req
 elseif kind=="VISE::_CREATE_RELEASE" then assert(req==h) release+=1
 elseif kind=="STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED" then models+=1 end
end
local function exists(h) return h~=nil end
local vise={native={call=function(kind,sig,r) assert(r==req) return status, "dog"..r end}}
local function configure_loyal_pet(h) assert(h=="dog"..req) end
local function register_active_pet_focus() end
${slice(pets,'local function release_pet_request()', 'local function despawn_active_pet()')}
local function start() pet_handle=nil pet_spawn_job={rec={uid="p1"},spec={model=456},x=1,y=2,z=3,waited=0} end
local function tick(step)
${slice(pets,'-- 1. Handle active pet spawn job','-- 2. Passive Hunger Decay')}
end
start() tick(.1) tick(.1) assert(pet_handle=="dog1" and pet_spawn_job==nil)
start() tick(.1) release_pet_request() tick(.1) assert(pet_handle==nil)
start() status=3 tick(.1) tick(.1) assert(pet_handle==nil and pet_spawn_job==nil)
start() status=1 tick(.1) tick(6.5) assert(pet_handle==nil and pet_spawn_job==nil)
assert(release==4 and models==4)
return release
`)
await snippet("bar seating",`
local alarm_hot,active_session,pending_sit=false,nil,nil
local function ncall() return "player" end
local function exists(h) return h~=nil end
local function play_snd() end
local function dist2d(a,b,c,d) return math.sqrt((a-c)^2+(b-d)^2) end
local px=18.5
local function ncall3() return px,4.6,0 end
local Cat={local_to_world=function(x,y,z,h) return x,y,z,h end}
local prop_by_tag={m1='one',m2='two',m3='three'}
${slice(casino,'local function sit_at_barstool(','-- ====')}
local function try()
 pending_sit=nil
 sit_at_barstool({15.6,17.8,20,22.2},"m",5.35,6.6)
 return pending_sit and pending_sit.target_x
end
assert(try()==17.8) prop_by_tag.m2=nil assert(try()==20)
table.clear(prop_by_tag) assert(not try())
return 3
`)
await snippet("garage phone", `
local listeners,presses,replies = {},{},{}
local tick,unload,bye
local asks = 0
local vise = {
    log=function() end,
    on_tick=function(cb) tick=cb end,
    on_unload=function(cb) unload=cb end,
    events={
        on=function(kind,cb) listeners[kind]=cb end,
        emit=function(kind,body)
            if kind=="vicegarage.app.bye" then bye=body end
            if kind=="vicegarage.app.ask" then asks+=1 end
            if kind=="vicegarage.app.press" then table.insert(presses,body) end
            if kind=="rgvi_phone.reply" then table.insert(replies,body) end
        end,
    },
}
${get('leonida_vg_sunshine_bridge.luau')}
local section=listeners["vicegarage.app.section"]
local function call(fn,args)
    listeners["rgvi_phone.call"]({id=#replies+1,app=if fn:sub(1,3)=="ssr" then "sunshine" else "leonida-marine",fn=fn,args=args})
    tick(.017)
end
local function finish()
    for i=1,3 do tick(.017) end
    return replies[#replies]
end
section({v=1,mod="Cars",rows={{label="Parking",select="Go"}}})
section({v=1,mod="ViceGarageBoats",page=1,pages=true,rows={{label="Dock",note="Closed"},
        {label="Scale",change=true,slider=true},{label="Store",select="Enter",ask="Confirm storage?"}}})
call("marine.vg_boats")
local reply=finish()
assert(reply.ok and reply.v.count==1)
local rows=reply.v.sections[1].rows
assert(rows[1].key=="" and rows[2].index==1 and rows[3].key=="right" and rows[4].index==2)
call("marine.vg_press",{"Cars",0,"enter","","Parking",""})
assert(not finish().ok and #presses==0)
call("marine.vg_press",{"ViceGarageBoats",2,"enter","1","Store",""})
assert(not finish().ok and #presses==0)
call("marine.vg_press",{"ViceGarageBoats",2,"enter","1","Store","Confirm storage?"})
assert(#presses==1 and presses[1].row==2)
section({v=1,mod="ViceGarageBoats",page=2,pages=true,back=true,rows={{label="Stored"}}})
reply=finish()
assert(reply.ok and reply.v.count==1 and reply.v.sections[1].page=="2")
call("marine.vg_press",{"ViceGarageBoats",2,"enter","1","Store","Confirm storage?"})
assert(not finish().ok and #presses==1)
call("ssr.vg_state")
assert(finish().v.count==2)
local before=asks
call("ssr.vg_state",{"summary"})
assert(replies[#replies].v.count==2 and replies[#replies].v.sections==nil and asks==before)
listeners["vicegarage.app.gone"]({mod="ViceGarageBoats"})
call("marine.vg_press",{"ViceGarageBoats",0,"back","2"})
assert(not finish().ok and #presses==1)
call("marine.vg_boats")
assert(finish().v.count==0)
unload()
assert(bye and bye.script=="aaa_sunshine_vg_bridge")
return 12
`)
await snippet("casino saves and cooldowns", `
local econ,heists="vicefix_casino_v1","vicefix_casino_heist_v1"
local data={[econ]={chips=7000,heists_completed=2,heist_loot_total=12500}}
local writes={}
local function copy(t)
    if type(t)~="table" then return t end
    local out={}
    for k,v in pairs(t) do out[k]=copy(v) end
    return out
end
local vise={storage={
    get=function(k) return copy(data[k]) end,
    set=function(k,v) data[k]=copy(v) table.insert(writes,k) end
}}
local function reopen()
${get('lib/leonida_casino_state.luau')}
end

-- Buying chips before the first heist must not discard old combined saves.
local gaming = reopen()
gaming.add_chips(3000)
assert(data[econ].chips==10000 and data[econ].total_won==0 and data[econ].hands_played==0)
assert(#writes==1 and writes[1]==econ and data[heists]==nil)
local security = reopen()
assert(security.load().heists_completed==2 and security.load().heist_loot_total==12500,"lost legacy history")
security.record_heist_loot(2500,"safe")
assert(#writes==2 and writes[2]==heists and data[heists].heist_loot_total==15000 and data[heists].heists_completed==3)
gaming.add_chips(100,200,3)
gaming.set_rival_bankroll("rival",1234)
local saved=reopen().load()
assert(saved.chips==10100 and saved.total_won==100 and saved.hands_played==3 and saved.total_wagered==200)
assert(saved.rival_bankrolls.rival==1234 and saved.heists_completed==3 and saved.heist_loot_total==15000)
assert(security.cooldown_remaining("safe")==480 and security.cooldown_remaining("cage")==0)
security.disable_security(85)
assert(security.is_alarm_disabled() and security.is_cameras_disabled())
for i=1,85 do security.tick_clock(1) end
assert(not security.is_alarm_disabled() and not security.is_cameras_disabled())
assert(security.cooldown_remaining("safe")==395 and reopen().cooldown_remaining("safe")==0)
for i=1,396 do security.tick_clock(1) end
assert(security.cooldown_remaining("safe")==0)
security.record_heist_loot(30,"atm")
assert(data[econ].chips==10100 and data[heists].heists_completed==4 and data[heists].heist_loot_total==15030)
return 12
`)

await snippet("cashier and table settlement", `
local BUCKME,WALLET=1,2
local cash={600,400}
local saved={chips=500,heists_completed=3}
local writes,fail_read,fail_write=0,false,false
local blocked,cap=nil,nil
local result
local vise={
    storage={
        get=function(k)
            if fail_read then error("read") end
            if k=="vicefix_casino_v1" then return table.clone(saved) end
        end,
        set=function(k,v)
            assert(k=="vicefix_casino_v1")
            if fail_write then return false end
            writes+=1
            saved=table.clone(v)
        end
    },
    log=function() end,
    events={on=function(name,fn) result=fn end},
}
local function ncall(name,sig,bucket,amount)
    if amount~=0 and bucket==blocked then return nil end
    cash[bucket]+=if cap and amount>0 then math.min(amount,cap) else amount
    return cash[bucket]
end
local function reopen()
${get('lib/leonida_casino_state.luau')}
end
local State=reopen()
${slice(casino,'local function get_balance(', 'local function point_rot(')}
assert(not buy_chips(1001) and writes==0)
blocked=WALLET
assert(not buy_chips(800) and cash[BUCKME]==600 and cash[WALLET]==400)
blocked=nil
fail_write=true
assert(not buy_chips(800) and cash[BUCKME]==600 and cash[WALLET]==400 and saved.chips==500)
assert(cash_out_chips()==nil and cash[BUCKME]==600 and saved.chips==500)
fail_write=false
fail_read=true
assert(not buy_chips(300) and cash[BUCKME]==600 and saved.chips==500)
fail_read=false
assert(buy_chips(800)==1300 and cash[BUCKME]==0 and cash[WALLET]==200 and writes==1)
blocked=BUCKME
assert(cash_out_chips()==nil and saved.chips==1300 and saved.total_won==0)
blocked=nil
cap=70
assert(cash_out_chips()==nil and cash[BUCKME]==0 and saved.chips==1300)
cap=nil
assert(cash_out_chips()==1300 and cash[BUCKME]==1300 and saved.chips==0)
assert(cash_out_chips()==0 and cash[BUCKME]==1300 and saved.chips==0)
local before=writes
State.settle(2500,800,3,2,false,nil)
assert(writes==before+1 and saved.chips==2500 and saved.hands_played==3 and saved.poker_hands_won==2)
State.settle(-100,100,0,0,false,1250400)
assert(writes==before+2 and saved.chips==2400 and saved.jackpot_pool==1250400)
State.settle(350,250,0,0,true,nil)
assert(writes==before+3 and saved.pool_matches_won==1 and saved.jackpot_pool==1250410)

local active_session=nil
local result_table,result_game="slot_1","slots"
local released=false
local function end_table_session() released=true end
local function exists() return false end
${slice(casino,'vise.events.on("vicefix:casino_result"', 'vise.events.on("vicefix:casino_npc_event"')}
local receipt={session_closed=true,table_id="slot_8",game="slots",chip_delta=100,total_wagered=100,jackpot_pool=1250435}
result(receipt)
assert(writes==before+3 and result_table=="slot_1")
receipt.table_id="slot_1"
result(receipt)
assert(writes==before+4 and saved.chips==2850 and not released)
result(receipt)
assert(writes==before+4 and saved.chips==2850 and saved.heists_completed==3)
return 16
`)

await snippet("craps throws and landing faces", `
${slice(casino,'local DIE_FACE_ROT:', '-- Park the puck')}
-- Face normals in vf_cas_die, in mesh order by pip count.
local normals = {{0,0,1},{0,1,0},{1,0,0},{-1,0,0},{0,-1,0},{0,0,-1}}
local function up(face, pitch, roll)
    local n = normals[face]
    return -n[1]*math.sin(roll) + math.cos(roll)*(n[2]*math.sin(pitch)+n[3]*math.cos(pitch))
end
local count = 0
for i=1,2 do
    for side=-1,1,2 do
        for a=1,6 do
            for b=1,6 do
                local ox,oy,oz = dice_pose(i,-side,a,a,1.15)
                for frame=0,138 do
                    local x,y,z,p,r,h = dice_pose(i,side,a,b,frame/120)
                    assert(math.abs(x)<1.228 and math.abs(y)>.03 and math.abs(y)<.11)
                    assert(math.abs(x-ox)<.04 and math.abs(y-oy)<.003 and math.abs(z-oz)<.03)
                    local support = math.abs(up(1,p,r))+math.abs(up(2,p,r))+math.abs(up(3,p,r))
                    assert(z>=.8+.016*support-.000001 and z<1.19)
                    if frame==0 or frame==138 then
                        assert(up(if frame==0 then a else b,p,r)>.99999 and math.abs(z-.816)<.000001)
                        assert(math.abs(math.sin(h)-math.sin(if i==1 then .32 else -.32))<.00001)
                    end
                    ox,oy,oz = x,y,z
                end
                count+=1
            end
        end
    end
end
return count
`)

await snippet("baccarat card paths and third-card positions", `
${slice(casino,'local function baccarat_card_pose(', '-- Decode ')}
local count = 0
for p=2,3 do
    for b=2,3 do
        for frame=0,360 do
            local t = frame / 120
            local visible = {0,0}
            for side=1,2 do
                local bank = side==2
                local centre = if bank then .364 else -.342
                local n = if bank then b else p
                local previous = nil
                for i=1,n do
                    local x,y,z,r,h = baccarat_card_pose(bank,i,n,p,t)
                    local floor = z-.043*math.abs(math.sin(r))-.0025*math.max(0,-math.cos(r))
                    assert(floor>=.837999 and z<.93)
                    assert(((math.abs(x)+.08)/1.1)^2+((math.abs(y)+.08)/.56)^2<1)
                    if math.cos(r)>0 then visible[side]+=1 end
                    if frame==360 then
                        local hw = if i==3 then .060 else .043
                        assert(math.abs(r)<.0001 and math.abs(x-centre)+hw<=.219)
                        assert(y-.06>=-.128 and y+.06<=.063)
                        if previous then assert(math.abs(previous-x)>.043+hw) end
                        previous = x
                        count+=1
                    end
                end
            end
            assert(visible[1]>=math.min(visible[2],p))
            assert(visible[1]<=visible[2]+1)
        end
    end
end
return count
`)

const robbery = "leonida_casino_heist.luau"
await snippet("cash stacks, interrupted work and failed credits", `
local WALLET, dollars, cap, calls = 7, 100, 500, 0
local Cat={ANCHOR={oz=2}}
local player,x,dead,car,shoot="jason",0,false,false,false
local cleared,done,unlocks=0,0,0
local loot_bundles={}
local function ncall(name,sig,a,b)
    if name=="VISE::_ADD_CASH" then
        if a~=WALLET then return 987 end
        if b>0 then calls+=1 end
        dollars=math.min(dollars+b,cap)
        return dollars
    elseif name=="PLAYER::PLAYER_PED_ID" then return player
    elseif name=="ENTITY::IS_ENTITY_DEAD" then return dead
    elseif name=="PED::IS_PED_IN_ANY_VEHICLE" then return car
    elseif name=="PED::IS_PED_SHOOTING" then return shoot
    elseif name=="TASK::CLEAR_PED_TASKS" then cleared+=1 end
end
local function ncall3() return x,0,2 end
local function dist2d(u,v,s,t) return math.sqrt((u-s)^2+(v-t)^2) end
local function exists(h) return h~=nil end
local function play_snd() end
local function despawn_loot_bundle(b) b.handle=nil end
local history,fail=nil,""
local vise={native={call=function() end}, events={emit=function() unlocks+=1 end},
    storage={get=function(k)
        if fail=="read" then error("read") end
        if k=="vicefix_casino_heist_v1" then return history end
    end, set=function(k,v)
        if fail=="write" then error("write") end
        if fail=="reject" then return false end
        history=table.clone(v)
    end}}
local function reopen()
${get("lib/leonida_casino_state.luau")}
end
local State=reopen()
${slice(robbery,"local function wallet(","local function ped_has_weapon_drawn(")}
${slice(robbery,"type PhysicalWork =","local function spawn_loot_bundle(")}
local function crack() start_physical_work("safe",2,1,0,function() done+=1 end) end
for _,reason in ipairs({"walk","car","death","shoot","switch"}) do
    crack()
    assert(active_work~=nil)
    if reason=="walk" then x=3 elseif reason=="car" then car=true elseif reason=="death" then dead=true
    elseif reason=="shoot" then shoot=true else player="lucia" end
    advance_physical_work(1,player)
    player,x,dead,car,shoot="jason",0,false,false,false
    advance_physical_work(1,player)
    assert(active_work==nil and done==0 and cleared==0, reason)
end
x=9
crack()
assert(active_work==nil)
x=0
crack()
advance_physical_work(1,player)
assert(done==0)
advance_physical_work(1,player)
assert(done==1 and cleared==1)
for i=1,3 do
    loot_bundles[i]={id=i, category="safe", amount=40+i, x=1, y=0,z=2,handle="obj"}
end
local b=loot_bundles[2]
grab_loot_bundle(table.clone(b))
x=5
grab_loot_bundle(b)
assert(calls==0)
x=0
cap=119
grab_loot_bundle(b)
advance_pickup(.2)
assert(not b.looted and dollars==100 and history==nil)
cap=500
for _,failure in ipairs({"read","write","reject"}) do
    fail=failure
    grab_loot_bundle(b)
    advance_pickup(.2)
    assert(not b.looted and dollars==100 and history==nil and State.cooldown_remaining("safe")==0)
end
fail=""
grab_loot_bundle(b)
grab_loot_bundle(b)
advance_pickup(.2)
assert(b.paid and dollars==142 and history.heists_completed==1)
State.tick_clock(1)
grab_loot_bundle(loot_bundles[3])
advance_pickup(.2)
grab_loot_bundle(loot_bundles[1])
advance_pickup(.2)
assert(dollars==226 and history.heist_loot_total==126 and history.heists_completed==1)
assert(State.cooldown_remaining("safe")==479 and unlocks==1)
dollars,cap=0,500000
local atm={id=4,category="atm",amount=32456,x=0,y=0,z=2,handle="obj"}
loot_bundles[4]=atm
grab_loot_bundle(atm)
assert(dollars==32456 and not atm.paid)
dollars=20000
advance_pickup(.2)
assert(dollars==32456 and not atm.paid)
advance_pickup(.2)
assert(atm.paid and history.heist_loot_total==32582 and history.heists_completed==2 and unlocks==2)
return 19
`)

await snippet("consumed and replaced Focus targets", `
local pressed,labels,count=nil,{},0
local vise={events={on=function(k,fn) pressed=fn end,emit=function(k,p)
    if k=="leonida_focus:reg" then labels[p.id]=p.actions[1].label
    elseif k=="leonida_focus:unreg" then labels[p.id]=nil end
end}}
local function init()
${get("lib/leonida_npc_focus.luau")}
end
local Focus=init()
local function bind(label,fn)
    Focus.register({id="item",pos={x=1,y=1,z=1},actions=function() return {{label=label,on_press=fn}} end})
end
local press={id="item",slot=1}
bind("take",function() count+=1 Focus.unregister("item") end)
pressed(press)
pressed(press)
assert(labels.item==nil and count==1)
bind("open",function() bind("close",function() end) end)
pressed(press)
assert(labels.item=="close")
return 2
`)

await snippet("bartender handoff and cancellations", `
local alarm_hot,casino_streamed=false,true
local actor,available,tipple,px,charges="player",80,0,0,0
local staff_handles={bartender_main="staff"}
local Cat={local_to_world=function(x,y,z) return x,y,z end,
    BAR={main={lx=0,ly=0},vip={lx=10,ly=0},
    drinks={{id="vice_sunset",name="Sunset",desc="",price=35,heal=12,drunk_add=.14}}}}
local function exists(h) return h~=nil end
local function ncall(k)
    if k=="PLAYER::PLAYER_PED_ID" then return actor end
end
local function ncall3(_,_,h) return if h=="staff" then 0 else px,0,1 end
local function dist2d(x,y,a,b) return math.sqrt((x-a)^2+(y-b)^2) end
local function total_player_funds() return available end
local function charge_funds(n)
    if available<n then return false end
    charges+=1 available-=n return true
end
local function play_scripted_anim() end
local function play_snd() end
local function casino_speak() end
local Talk={get_protagonist=function() return "lucia" end}
local G={start_bar_refill=function(amount) tipple+=amount end}
local State={fmt_money=tostring}
local bar_order=nil
${slice(casino,'local function bar_staff_ready(','local function open_bar_drinks_menu(')}
local function order() order_bar_drink("bartender_main",1) end
local function wait(n) for i=1,n do tick_bar_order(.1) end end
order_bar_drink("bartender_vip",1)
assert(not bar_order)
order() wait(9) px=12 wait(30)
assert(not bar_order and charges==0)
px=0 order() actor="other" wait(35)
assert(not bar_order and charges==0)
actor="player" order() staff_handles.bartender_main="substitute" wait(35)
assert(not bar_order and charges==0)
staff_handles.bartender_main="staff" order() alarm_hot=true wait(35)
assert(not bar_order and charges==0)
alarm_hot=false order() available=20 wait(35)
assert(not bar_order and charges==0 and tipple==0)
available=80 order() wait(10) order() wait(20)
assert(charges==0 and tipple==0 and not bar_staff_ready("bartender_main"))
wait(4) order() wait(18)
assert(charges==1 and tipple==12 and available==45)
wait(30)
assert(bar_staff_ready("bartender_main") and charges==1)
return 9
`)

state.destroy()
