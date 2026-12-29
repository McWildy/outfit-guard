bit32={band=function(a,b) return a & b end}
table.find=function(t,v) for i,x in ipairs(t) do if x==v then return i end end end
local src=io.open(arg[1]):read('a')
src=src:gsub('for ([%w_, ]+) in ([^\n]-) do\n',function(v,e) if e:match('^i?pairs%(') then return end return 'for '..v..' in pairs('..e..') do\n' end)
local J,L=0x072B3FF4,0xD058819F
local function it(h) return string.format('0x44E21C90%08X',h) end
local VEST,HAT,GHAT=it(0x63EEBFA8),it(0xAA01),it(0xAA02)
local function outfit(n,hat) local t={it(n+1),it(n+2),it(n+3),it(n+9)}; if hat then t[#t+1]=HAT end return t end
local A,B='9C0B9D3B','E251A9C6'
local W -- world
local P={who=J,partner=nil} -- who is played, and what the partner wears
local function has(t,x) for i,v in ipairs(t) do if v==x then return i end end end
local function hash(x) return tonumber('0x'..x:sub(11)) end
local store, tick, logs={}, nil, {}
local cols, nextc={},100
local N={
 ['PLAYER::_GET_PLAYER_CHARACTER_HASH']=function() return P.who end,
 ['PLAYER::_GET_PARTNER_PLAYER_CHARACTER_HASH']=function() return P.partner and (P.who==J and L or J) or 0 end,
 ['PLAYER::_GET_PARTNER_PED']=function() return P.who==J and 'pedL' or 'pedJ' end,
 ['ENTITY::DOES_ENTITY_EXIST']=function(p) return p=='pedJ' or P.partner~=nil end,
 ['PLAYER::PLAYER_PED_ID']=function() return P.who==J and 'pedJ' or 'pedL' end,
 ['PERSCHAR::_GET_ACTIVE_PERSCHAR_OUTFIT_HASH']=function(h) return h==J and tonumber('0x'..W.active) or P.active or 0 end,
 ['PERSCHAR::_GET_HANDLE_OF_PERSCHAR_OUTFIT']=function(_,o) return o end,
 ['VISE::_GET_OUTFIT_COLLECTION_ITEM']=function(c,i) local t=cols[c] or W.slots[string.format('%08X',c)] or {}; return t[i+1] or '0x0000000000000000' end,
 ['MISC::_REQUEST_OUTFIT_COLLECTION']=function() nextc=nextc+1; cols[nextc]={}; return nextc end,
 ['MISC::_COPY_PED_OUTFIT_TO_COLLECTION']=function(p,c) cols[c]={table.unpack(p=='pedJ' and W.worn or P.partner)}; return true end,
 ['MISC::_RELEASE_OUTFIT_COLLECTION']=function(c) assert(cols[c],'double release'); cols[c]=nil end,
 ['MISC::_INSERT_OUTFIT_COLLECTION_ITEM']=function(c,x) local t=cols[c] or W.slots[string.format('%08X',c)]; t[#t+1]=x; return true end,
 ['MISC::_REMOVE_OUTFIT_COLLECTION_ITEM']=function(c,h) local t=cols[c] or W.slots[string.format('%08X',c)]; for i,v in ipairs(t) do if hash(v)==h then table.remove(t,i) return true end end return false end,
 ['VISE::_LOAD_OUTFIT_COLLECTION']=function() return true end,
 ['MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION']=function(c) return c end,
 ['MISC::_HAS_OUTFIT_REQUEST_LOADED']=function() return true end,
 ['INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED']=function(p,c) local n={table.unpack(cols[c] or W.slots[string.format('%08X',c)])}; if p=='pedJ' then W.worn=n else P.partner=n end end,
}
vise={log=function(t) logs[#logs+1]=t end,on_tick=function(f) tick=f end,on_unload=function() end,
 storage={get=function(k) return store[k] end,set=function(k,v) store[k]=v return true end},
 native={available=function() return true end,call=function(n,s,...) return assert(N[n],n)(...) end}}
-- Starts the script with the settings at the top of the file changed.
local function start(protect,jacket)
  local text,n1=src:gsub('(local PROTECT_SAVED_OUTFITS = )true','%1'..tostring(protect))
  local n2; text,n2=text:gsub('(local RESTORE_JACKET_AFTER_ARMOR = )true','%1'..tostring(jacket))
  assert(n1==1 and n2==1,'settings not found'); assert(load(text))()
end
local function run(sec) for _=1,sec*20 do tick(0.05) end end
local function take(x) local i=has(W.worn,x); if i then table.remove(W.worn,i) end end
local function jacket(k) return it(k==A and 0x1009 or 0x2009) end
local function armor_on() take(jacket(W.active)); W.worn[#W.worn+1]=VEST end
local function armor_off() take(VEST) end
local function pick(k) local v=has(W.worn,VEST); W.active=k; W.worn={table.unpack(W.slots[k])}
  if v then W.slots[k][#W.slots[k]+1]=VEST; take(jacket(k)); W.worn[#W.worn+1]=VEST end end
local fails=0
local function test(name,fn,want,jacket_off)
  store={}; logs={}; cols={}
  W={active=A,slots={[A]=outfit(0x1000,true),[B]=outfit(0x2000,true)}}; W.worn={table.unpack(W.slots[A])}
  start(true,not jacket_off); run(1); fn(); run(3)
  local ok=true; for x,v in pairs(want) do if (has(W.worn,x)~=nil)~=v then ok=false end end
  for k,s in pairs(W.slots) do if has(s,VEST) or not has(s,jacket(k)) then ok=false end end
  for _ in pairs(cols) do ok=false; name=name..' LEAK' end
  for _,l in ipairs(logs) do if l:find('ERROR') then ok=false end end
  if not ok then fails=fails+1; for _,l in ipairs(logs) do print('   ',l) end end
  print(ok and 'PASS' or 'FAIL',name)
end
local JA,JB=jacket(A),jacket(B)
test('armor on, pick B, armor off: B jacket back',function() armor_on() run(3) pick(B) run(3) armor_off() end,{[JB]=true,[HAT]=true,[JA]=false})
test('same outfit, game forgets jacket: jacket back',function() armor_on() run(3) armor_off() end,{[JA]=true,[HAT]=true})
test('hat taken off before armor stays off',function() take(HAT) run(1) armor_on() run(3) armor_off() end,{[JA]=true,[HAT]=false})
test('hat taken off during armor stays off',function() armor_on() run(3) take(HAT) run(1) armor_off() end,{[JA]=true,[HAT]=false})
test('ground hat replaces hat during armor after switch',function() armor_on() run(2) pick(B) run(3) take(HAT) W.worn[#W.worn+1]=GHAT run(1) armor_off() end,{[JB]=true,[HAT]=false,[GHAT]=true})
test('jacket removed before armor stays off',function() take(JA) run(1) W.worn[#W.worn+1]=VEST run(3) armor_off() end,{[JA]=false})
test('all other clothes changed: left alone',function() armor_on() run(3) W.worn={VEST,it(0x7001)} run(1) armor_off() end,{[JA]=false})
test('two outfit switches',function() armor_on() run(2) pick(B) run(1) pick(A) run(2) armor_off() end,{[JA]=true,[JB]=false})
test('jacket setting off',function() armor_on() run(2) pick(B) run(2) armor_off() end,{[JB]=false},true)

-- loading a save: same script storage, other slots
local function load_test(name,slotA,want,cfg,quiet)
  store={}; logs={}; cols={}
  W={active=A,slots={[A]=outfit(0x1000,true),[B]=outfit(0x2000,true)}}; W.worn={table.unpack(W.slots[A])}
  start(true,true); run(8)
  W.slots[A]=slotA; logs={}
  start(cfg.protect,cfg.jacket); run(8)
  local got=table.concat(W.slots[A],' '); local ok=#W.slots[A]==#want
  for _,x in ipairs(want) do ok=ok and has(W.slots[A],x)~=nil end
  for _,l in ipairs(logs) do if quiet and l:find('Jason') then ok=false end end
  if not ok then fails=fails+1; for _,l in ipairs(logs) do print('   ',l) end end
  print(ok and 'PASS' or 'FAIL',name)
end
local full=outfit(0x1000,true)
local function with(...) local t={table.unpack(full)}; for _,x in ipairs({...}) do t[#t+1]=x end return t end
local other={it(0x1001),it(0x1002),it(0x1003),it(0x5009),GHAT}
load_test('load: unchanged outfits are recognized',{table.unpack(full)},full,{protect=true,jacket=true},true)
load_test('load: armor in outfit is removed',with(VEST),full,{protect=true,jacket=true})
load_test('load: armor and jacket lost is repaired',{it(0x1001),it(0x1002),it(0x1003),HAT,VEST},full,{protect=true,jacket=true})
load_test('load: similar outfit of another save is kept',{table.unpack(other)},other,{protect=true,jacket=true})
load_test('load: outfit with a piece less is kept',{it(0x1001),it(0x1002),it(0x1003),it(0x1009)},{it(0x1001),it(0x1002),it(0x1003),it(0x1009)},{protect=true,jacket=true})
load_test('protection setting off: nothing touched',with(VEST),with(VEST),{protect=false,jacket=true})
load_test('jacket setting off: outfits still protected',with(VEST),full,{protect=true,jacket=false})

-- Lucia next to Jason. P.partner is what she wears.
local LV,LJ=it(0x4F08B5C2),it(0x3009)
local function lucia() return {it(0x3001),it(0x3002),it(0x3003),LJ} end
local function l_on() table.remove(P.partner,has(P.partner,LJ)); P.partner[#P.partner+1]=LV end
local function l_off() table.remove(P.partner,has(P.partner,LV)) end
local function pair_test(name,fn,want,jason)
  P.who=J; P.partner=lucia(); P.active=nil
  test(name,fn,jason or {[JA]=true})
  local ok=(P.partner and has(P.partner,LJ)~=nil or false)==want and not (P.partner and has(P.partner,LV))
  if not ok then fails=fails+1; for _,l in ipairs(logs) do print('   ',l) end end
  print(ok and 'PASS' or 'FAIL','  ... Lucia')
  P.who=J; P.partner=nil; P.active=nil
end
local other={it(0x4001),it(0x4002),it(0x4003)}
pair_test('both armor on and off together',function() armor_on() l_on() run(5) armor_off() l_off() end,true)
pair_test('partner armor a moment later',function() armor_on() run(0.7) l_on() run(5) armor_off() run(1) l_off() end,true)
pair_test('only the partner wears armor',function() l_on() run(5) l_off() end,true)
pair_test('partner jacket vanishes after the armor appears',function() P.partner[#P.partner+1]=LV run(0.6) table.remove(P.partner,has(P.partner,LJ)) run(5) l_off() end,true)
pair_test('partner had no jacket on: none added',function() table.remove(P.partner,has(P.partner,LJ)) run(1) P.partner[#P.partner+1]=LV run(4) l_off() end,false)
pair_test('partner changes clothes under armor: left alone',function() l_on() run(3) P.partner={LV,it(0x4001),it(0x4002),it(0x4003)} run(3) l_off() end,false)
pair_test('player takes the jacket off, partner armor does not matter',function() take(JA) run(1) l_on() run(3) l_off() end,true,{[JA]=false})
-- Playing Lucia, Jason is the partner: switch while both wear armor.
P.partner=lucia(); test('switch to Lucia with armor on, then off: Jason jacket back',function() armor_on() l_on() run(3) P.who=L run(3) armor_off() l_off() end,{[JA]=true,[HAT]=true})
local ok=has(P.partner,LJ)~=nil; if not ok then fails=fails+1 end print(ok and 'PASS' or 'FAIL','  ... Lucia'); P.who=J; P.partner=nil
P.partner=lucia(); test('partner leaves while armored and returns later without: left alone',function() l_on() run(3) local keep=P.partner; P.partner=nil run(20) P.partner=keep l_off() run(3) assert(not has(P.partner,LJ)) end,{[JA]=true}); P.partner=nil
-- Swapping between armor colors, and the armor written into the outfit meanwhile.
local V={it(0x4F08B5C2),it(0x5C535057),it(0xAA9DECEF)}
test('armor color swapped twice, then off: jacket back',function()
  take(JA) W.worn[#W.worn+1]=V[1] run(0.6) take(V[1]) W.worn[#W.worn+1]=V[2] run(6) take(V[2]) W.worn[#W.worn+1]=V[3] run(60)
  W.slots[A][#W.slots[A]+1]=V[3] run(2) assert(not has(W.slots[A],V[3])) take(V[3]) end,{[JA]=true,[HAT]=true})
pair_test('partner swaps armor colors: jacket back',function() l_on() run(3) P.partner[has(P.partner,LV)]=V[2] run(6) P.partner[has(P.partner,V[2])]=LV run(3) l_off() end,true)
print(fails==0 and 'ALL PASS' or fails..' FAILED')
