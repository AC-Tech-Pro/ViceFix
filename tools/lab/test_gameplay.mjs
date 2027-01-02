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

state.destroy()
