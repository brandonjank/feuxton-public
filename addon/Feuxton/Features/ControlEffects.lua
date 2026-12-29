-- HHX7: shared control, grouped mouseover and independent Freedom receipt.
-- All secret fields remain unknown; native cooldown/usability stays rendered.
local _,ns=...
local X={cache={}}
ns.features.ControlEffects=X
local checkControlUntil
-- Freedom has its own recipient receipt but shares the Paladin's GCD.
-- Both public cooldown reads and the native dial must include it.
X.freedom={key="paladin.freedom",name="Blessing of Freedom",support=true,offGlobalCooldown=false}
local wire=ns.wire.control
X.units=wire.units
-- Keep the original Purify slot stable for existing HHX7 recordings.
local purifySpec={key="paladin.purify",name="Purify",unit="player"}
local cleanseSpec={key="paladin.cleanse",name="Cleanse",unit="player",pinnedSpellID=4987}
X.mouseoverDispels={
 {key="paladin.mouseoverPurify",spellKey=purifySpec.key,name=purifySpec.name,managedName="Purify (mouseover)",pinnedSpellID=1152},
 {key="paladin.mouseoverCleanse",spellKey=cleanseSpec.key,name=cleanseSpec.name,managedName="Cleanse (mouseover)",pinnedSpellID=cleanseSpec.pinnedSpellID},
}
-- Verified Forever aura mechanics, independent of the player's learned rank.
-- Do not infer a mechanic from an icon, tooltip wording or a shared spell name.
-- Sources/rank limits: docs/control-aura-catalog-0.263.md.
X.controlAuraGroups={
 -- Root/snare IDs: decoded Forever 1.60.1.70888 categories, preserving prior verified ranks.
 {kind="root",name="Aqua Strike",ids={404275}},
 {kind="root",name="Battle Net",ids={10852}},
 {kind="root",name="Boar Charge",ids={25999}},
 {kind="root",name="Chains of Ice",ids={113,512,22744}},
 {kind="root",name="Chastise",ids={1277331,1277332,1277333,1277334,1277335}},
 {kind="root",name="Citizen's Arrest",ids={1231280}},
 {kind="root",name="Counterattack",ids={19306,20909,20910,1242634}},
 {kind="root",name="Crushing Brambles",ids={1271000}},
 {kind="root",name="Cursed Webbing",ids={1220845}},
 {kind="root",name="Devilsaur Glare",ids={1300493,1300496}},
 {kind="root",name="Drowning Grasp",ids={1306224}},
 {kind="root",name="Earthbound",ids={1238289}},
 {kind="root",name="Earthgrab",ids={8377,440574,1269433}},
 {kind="root",name="Electrified Net",ids={11820,441453}},
 {kind="root",name="Encasing Webs",ids={4962}},
 {kind="root",name="Entangle",ids={22994,1240688}},
 {kind="root",name="Entangling Roots",ids={339,1062,5195,5196,9852,9853,11922,12747,19970,19971,19972,19973,19974,19975,20654,20699,21331,22127,22415,22800,24648,26071,28858,435991,460690,1213253,1263640,1281781,1294112,1303308,1316480,1320095}},
 {kind="root",name="Entrapment",ids={19185,465230}},
 {kind="root",name="Enveloping Web",ids={15471}},
 {kind="root",name="Enveloping Webs",ids={24110}},
 {kind="root",name="Feral Charge",ids={19675}},
 {kind="root",name="Fox-Catching Net",ids={1280481}},
 {kind="root",name="Frost Hold",ids={10017}},
 {kind="root",name="Frost Nova",ids={122,865,6131,9915,10230,11831,12674,12748,14907,15063,15531,15532,22645,29849,30094,463448,1220855,1289447,1300716,1310354}},
 {kind="root",name="Frostbite",ids={12494}},
 {kind="root",name="Frozen",ids={1306620}},
 {kind="root",name="Grasping Vines",ids={8142,22924}},
 {kind="root",name="Headhunter's Barbed Spear",ids={446731}},
 {kind="root",name="Hooked Net",ids={13608,14030,15609}},
 {kind="root",name="Ice Blast",ids={11264,467370,467832}},
 {kind="root",name="Ice Nova",ids={22519}},
 {kind="root",name="Improved Hamstring",ids={23694}},
 {kind="root",name="Improved Wing Clip",ids={19229}},
 {kind="root",name="Infernal Lasso",ids={447590,1312052}},
 {kind="root",name="Miring Mud",ids={5567}},
 {kind="root",name="Mobility Malfunction",ids={8346}},
 {kind="root",name="Naraxis Web",ids={3542}},
 {kind="root",name="Net",ids={6533,12024,1283364,1303136}},
 {kind="root",name="Net-o-Matic",ids={13099,13119,13138,16566}},
 {kind="root",name="Nightmare Brambles",ids={368329}},
 {kind="root",name="Pet Submerge",ids={42598}},
 {kind="root",name="Rootbinder's Will",ids={1307520}},
 {kind="root",name="Silken Tomb",ids={1269767}},
 {kind="root",name="Spare Change",ids={446631,448156,450005}},
 {kind="root",name="Spider's Kiss",ids={17333}},
 {kind="root",name="Trap",ids={8312}},
 {kind="root",name="Web",ids={745,12023,28991,1265843,1265878,1265880,1265881,1265883}},
 {kind="root",name="Web Explosion",ids={15474,16469}},
 {kind="root",name="Web Spray",ids={12252}},
 {kind="root",name="Whipweed Roots",ids={24152}},
 {kind="snare",name="Aftermath",ids={18118}},
 {kind="snare",name="Avenger's Shield",ids={470265}},
 {kind="snare",name="Baron Rivendare's Soul Drain",ids={27640}},
 {kind="snare",name="Black Sludge",ids={7279}},
 {kind="snare",name="Blast Wave",ids={11113,13018,13019,13020,13021}},
 {kind="snare",name="Blizzard",ids={1271394,1291168}},
 {kind="snare",name="Buriza-Do Spike",ids={1309005}},
 {kind="snare",name="Caustic Slime",ids={468925}},
 {kind="snare",name="Chew Hamstring",ids={1231397}},
 {kind="snare",name="Chilled",ids={6136,7321,12484,16927,20005,1296223}},
 {kind="snare",name="Chilling Blade",ids={1294273}},
 {kind="snare",name="Chilling Touch",ids={12531}},
 {kind="snare",name="Cold Eye",ids={1139}},
 {kind="snare",name="Concussed",ids={1318163}},
 {kind="snare",name="Concussive Shot",ids={5116,17174,22914,27634,1236191}},
 {kind="snare",name="Cone of Cold",ids={120,8492,10159,10160,10161}},
 {kind="snare",name="Confession",ids={1231873}},
 {kind="snare",name="Copy of Frostbolt",ids={29163}},
 {kind="snare",name="Creeping Chill",ids={367740}},
 {kind="snare",name="Cripple",ids={89,11443,20812,29212,1238366,1239241,1250426}},
 {kind="snare",name="Crippling Poison",ids={3409,11201,25809}},
 {kind="snare",name="Curse of Exhaustion",ids={18223}},
 {kind="snare",name="Cursed Blade",ids={462228}},
 {kind="snare",name="Debug Frost Spell",ids={29607}},
 {kind="snare",name="Demolishing Smash",ids={437617}},
 {kind="snare",name="Desert Winds",ids={1320579,1320580}},
 {kind="snare",name="Devour",ids={438101}},
 {kind="snare",name="Discombobulate",ids={4060}},
 {kind="snare",name="Diseased Slime",ids={6907}},
 {kind="snare",name="Earthbind",ids={3600}},
 {kind="snare",name="Eskhandar's Rake",ids={22639}},
 {kind="snare",name="Exhaustion",ids={24225}},
 {kind="snare",name="Feral Charge",ids={414923}},
 {kind="snare",name="Freezing",ids={438720}},
 {kind="snare",name="Freezing Arrow",ids={407548}},
 {kind="snare",name="Frigid Depths",ids={1313978}},
 {kind="snare",name="Frost",ids={18977}},
 {kind="snare",name="Frost Breath",ids={31688}},
 {kind="snare",name="Frost Shock",ids={8056,8058,10472,10473,12548,15089,15499,19133,21030,21401,22582,23115,1248001}},
 {kind="snare",name="Frost Shot",ids={6984,6985,12551,18802}},
 {kind="snare",name="Frost Trap Aura",ids={13810}},
 {kind="snare",name="Frostbolt",ids={116,205,837,7322,8406,8407,8408,9672,10179,10180,10181,11538,12675,13322,13439,15043,15497,15530,16249,16799,17503,20297,20792,20806,20819,20822,21369,23102,24942,25304,28478,28479,350025,406680,420526,1213276,1220854,1244970,1248148,1283410,1283420,1293790,1298416,1300715,1303226,1310353}},
 {kind="snare",name="Frostbolt Volley",ids={8398,12737,22643,1220853,1266642,1289448}},
 {kind="snare",name="Frostbrand Attack",ids={8034,8037,10458,16352,16353}},
 {kind="snare",name="Frostfire Bolt",ids={401502,1237312,1237313}},
 {kind="snare",name="Frozen Orb",ids={440809}},
 {kind="snare",name="Geyser",ids={10987}},
 {kind="snare",name="Greater Frostbolt",ids={404316}},
 {kind="snare",name="Gunk",ids={438142}},
 {kind="snare",name="Hallow's End Fright",ids={25022}},
 {kind="snare",name="Hamstring",ids={1715,7372,7373,9080,26141,26211,27584,1236177}},
 {kind="snare",name="High-Yield Radiation Bomb",ids={443813}},
 {kind="snare",name="Hive'Zara Catalyst",ids={25187}},
 {kind="snare",name="Howling Blast",ids={1310514}},
 {kind="snare",name="Hurricane",ids={1289130}},
 {kind="snare",name="Hydra Strike",ids={1292739}},
 {kind="snare",name="Incapacitating Shout",ids={18328}},
 {kind="snare",name="Lacerate",ids={5422}},
 {kind="snare",name="Lag",ids={10855}},
 {kind="snare",name="Long Daze",ids={12705}},
 {kind="snare",name="Low Swipe",ids={8716}},
 {kind="snare",name="Magma Shackles",ids={19496}},
 {kind="snare",name="Melt Ore",ids={5159}},
 {kind="snare",name="Might of Vis'era",ids={1231541}},
 {kind="snare",name="Mind Flay",ids={15407,16568,17165,17311,17312,17313,17314,18807,22919,23953,26143,28310,29407,412526,474204,1215740}},
 {kind="snare",also="fear",name="Mind Flay (snare and fear)",ids={26044,474268}},
 {kind="snare",name="OLDFrost Trap Effect",ids={14207}},
 {kind="snare",name="Piercing Howl",ids={12323,23600}},
 {kind="snare",name="Piercing Shriek",ids={26379}},
 {kind="snare",name="Pinch",ids={1264735,1264736,1264739,1264741,1264742}},
 {kind="snare",name="Plague Nova",ids={1293327}},
 {kind="snare",name="Plagued Shot",ids={446573}},
 {kind="snare",name="Quick Draw",ids={398196}},
 {kind="snare",name="Riverglades Marsh Gas",ids={1295639}},
 {kind="snare",name="Rotted Strike",ids={1282519}},
 {kind="snare",name="Shadowy Chains",ids={425239,426495}},
 {kind="snare",name="Sliced Ankle",ids={1316346}},
 {kind="snare",name="Slow",ids={246,6146,11436,13747,18972,19137,22356,24415,1236220,1240686,1303350}},
 {kind="snare",name="Slow Poison",ids={1294208}},
 {kind="snare",name="Slowing Ooze",ids={16050}},
 {kind="snare",name="Slowing Poison",ids={7992,14897}},
 {kind="snare",name="Spellfrost Bolt",ids={412532}},
 {kind="snare",name="Stomp",ids={27993}},
 {kind="snare",name="Stygian Grasp",ids={29164,1219270,1220520}},
 {kind="snare",name="Stygian Grip",ids={1220533}},
 {kind="snare",name="Tendon Rip",ids={3604,1265038,1265039,1265040,1265041,1265042}},
 {kind="snare",name="Theka's Last Breath",ids={1294617,1294626}},
 {kind="snare",name="Thunderclap",ids={8078,8147,15548,15588,23931,1213464}},
 {kind="snare",name="Triple Bolt",ids={448573,448574}},
 {kind="snare",name="Unstable Fuel Cell",ids={1251362}},
 {kind="snare",name="Vekniss Catalyst",ids={26078}},
 {kind="snare",name="Waylay",ids={408699}},
 {kind="snare",name="Wing Clip",ids={2974,14267,14268,27633,1310180}},
 {kind="stun",name="Hammer of Justice",ids={853,5589,10308}},
 {kind="stun",name="Bash",ids={5211,8983}},
 {kind="stun",name="Cheap Shot",ids={1833}},
 {kind="stun",name="Kidney Shot",ids={408,8643}},
 {kind="stun",name="War Stomp",ids={20549}},
 {kind="stun",name="Concussion Blow",ids={12809}},
 {kind="stun",name="Pounce",ids={9005,9823,9827}},
 {kind="stun",name="Psychic Scream (stun variant)",ids={15398}},
 -- Charm/fear/sleep IDs: decoded Forever 1.60.1.70888 mechanic categories.
 {kind="charm",name="Cause Insanity",ids={24327}},
 {kind="charm",name="Charm",ids={1315557}},
 {kind="charm",name="Circle of Domination",ids={437987,1231845}},
 {kind="charm",name="Convert",ids={1280259}},
 {kind="charm",name="Dominate Mind",ids={7645,14515,15859,20604,20740,429687,429688}},
 {kind="charm",name="Domination",ids={17405,1222581}},
 {kind="charm",name="Dominion of Soul",ids={16053}},
 {kind="charm",name="Enthralled Sphere",ids={1300754}},
 {kind="charm",name="Gnomish Mind Control Cap",ids={13181,26740}},
 {kind="charm",name="Harvester Override Signalcaster",ids={1301683}},
 {kind="charm",name="Irresistible Scent",ids={1296664}},
 {kind="charm",name="Mind Control",ids={605,10911,10912,11446,1213332}},
 {kind="charm",name="Poison Mind",ids={19469}},
 {kind="charm",name="Seduction",ids={6358}},
 {kind="charm",name="Subjugate Demon",ids={1098,11725,11726,20882}},
 {kind="fear",name="Aura of Fear",ids={26641,28315,1294620}},
 {kind="fear",name="Bellowing Roar",ids={22686,445498,1214028}},
 {kind="fear",name="Combust",ids={1293228}},
 {kind="fear",name="Copy of Fear",ids={30001}},
 {kind="fear",name="Corrupted Fear",ids={21330}},
 {kind="fear",name="Cowering Roar",ids={16096}},
 {kind="fear",name="Demonbane",ids={1299440}},
 {kind="fear",name="Dreadful Fright",ids={23275}},
 {kind="fear",name="Dreadful Screech",ids={1269585}},
 {kind="fear",name="Extremely Loud Bark",ids={1264437}},
 {kind="fear",name="Fear",ids={5782,6213,6215,12096,12542,22678,26070,26580,27641,27990,29168,30002,411959,469521,469793,469879,1213452,1222563,1247087,1271593,1283934,1313471}},
 {kind="fear",name="Flash Bomb",ids={5134,29419}},
 {kind="fear",name="Fly Away!",ids={1257055}},
 {kind="fear",name="Foxtail Ward",ids={1297109}},
 {kind="fear",name="Frightening Howl",ids={1282071}},
 {kind="fear",name="Frightening Lore",ids={1221571}},
 {kind="fear",name="Frightening Shriek",ids={25815}},
 {kind="fear",name="Frightsome Howl",ids={443990}},
 {kind="fear",name="Gloom",ids={447579,460727}},
 {kind="fear",name="Ground Tremor",ids={469065}},
 {kind="fear",name="Howl of Terror",ids={5484,17928}},
 {kind="fear",name="Intimidating Roar",ids={16508,1242884}},
 {kind="fear",name="Intimidating Shout",ids={5246,19134,20511,29544,1213465,1270811}},
 {kind="fear",name="Intimidation",ids={7093}},
 {kind="fear",name="On Fire!!",ids={1234825}},
 {kind="fear",name="Panic",ids={19408,461125}},
 {kind="fear",name="Powerful Slam",ids={1290463}},
 {kind="fear",name="Presence of Death",ids={3109}},
 {kind="fear",name="Psychic Scream",ids={8122,8124,10888,10890,13704,22884,26042,27610,437928}},
 {kind="fear",name="Repulsive Gaze",ids={21869}},
 {kind="fear",name="Run Away!",ids={8225}},
 {kind="fear",name="Scare Beast",ids={1513,14326,14327}},
 {kind="fear",name="Scared",ids={425891,1249834}},
 {kind="fear",name="Screeching Fear",ids={437532,1231885}},
 {kind="fear",name="Self Fear",ids={31365}},
 {kind="fear",name="Spectral Shout",ids={460084,460086}},
 {kind="fear",name="Terrify",ids={7399}},
 {kind="fear",name="Terrifying Howl",ids={8715}},
 {kind="fear",name="Terrifying Roar",ids={14100,29685,1294313}},
 {kind="fear",name="Terrifying Screech",ids={6605}},
 {kind="fear",name="Threat of Arrest",ids={1230086}},
 {kind="fear",name="Threatening Roar",ids={444522}},
 {kind="fear",name="Warlock Terror",ids={21898}},
 {kind="fear",name="Wings of Despair",ids={25260}},
 {kind="sleep",name="Crystalline Slumber",ids={3636}},
 {kind="sleep",name="Deep Sleep",ids={469155}},
 {kind="sleep",name="Dream Fog",ids={367728,449879}},
 {kind="sleep",name="Druid's Slumber",ids={8040}},
 {kind="sleep",name="Enchanting Lullaby",ids={16798}},
 {kind="sleep",name="Essence Chained",ids={1300241}},
 {kind="sleep",name="Gas Bomb",ids={8901,8902}},
 {kind="sleep",name="Hibernate",ids={2637,18657,18658}},
 {kind="sleep",name="Naralex's Nightmare",ids={7967}},
 {kind="sleep",name="Sleep",ids={700,1090,8399,9159,12098,15970,20663,20669,20989,24004,24664,24778,448572,450662,460756,462577,468591,469146,1222578}},
 {kind="sleep",name="Soporific",ids={1231616}},
 {kind="sleep",name="Wake Up Dead",ids={446296,447890,448779}},
 {kind="sleep",name="Wyvern Sting",ids={24335,26180,1215753}},
}
local function freedomKind(kind)return kind=="root" or kind=="snare" end
local function forsakenKind(kind)return kind=="charm" or kind=="fear" or kind=="sleep" end
local controlByID,movementIDs,forsakenIDs={},{},{}
for _,group in ipairs(X.controlAuraGroups) do
 for _,id in ipairs(group.ids) do
  controlByID[id]=group
  if freedomKind(group.kind) or freedomKind(group.also) then movementIDs[id]=true end
  if forsakenKind(group.kind) or forsakenKind(group.also) then forsakenIDs[id]=true end
 end
end
-- These specific records use other control mechanics. Their effect type or
-- movement-speed text alone must not activate Freedom or Will of the Forsaken.
-- Preserve intentionally consumed Dreamless Sleep recovery as well.
X.controlAuraExclusions={[6789]="horror",[2094]="disorient",[1776]="incapacitate",[6770]="sap",[20066]="incapacitate",[118]="polymorph",[1604]="daze",[15822]="recovery",[24360]="recovery"}
local function controlKind(id)
 if type(id)=="number" and id>0 and id<=2147483647 and id==math.floor(id) then
  return controlByID[id],X.controlAuraExclusions[id]~=nil
 end
end
local function applyControl(result,group)
 if freedomKind(group.kind) or freedomKind(group.also) then result.movement=true end
 if group.kind=="stun" then result.stun=true end
 if forsakenKind(group.kind) or forsakenKind(group.also) then result.forsaken=true end
end
local movementNames={['Frostbolt']=true,['Frost Shock']=true,['Hamstring']=true,['Wing Clip']=true,['Concussive Shot']=true,['Crippling Poison']=true,['Entangling Roots']=true,['Frost Nova']=true,['Frost Trap Aura']=true,['Ensnare']=true,['Net']=true,['Web']=true,['Tendon Rip']=true}
-- Exact known stun names supplement clients whose unit LoC API omits allies.
-- Unknown names and secret aura fields never acquire a guessed mechanic.
local stunNames={['Hammer of Justice']=true,['Bash']=true,['War Stomp']=true,['Intimidation']=true,['Cheap Shot']=true,['Kidney Shot']=true,['Concussion Blow']=true,['Pounce']=true}
local function flag(v)return v==true and 2 or v==false and 1 or 0 end
local function value(fn,...)return ns.state.readableCall(fn,...) end
local function learned(spell)
 local observation=spell and spell.learned
 if type(observation)=="table" and observation.status=="observed" and not ns.state.isSecret(observation.value) and type(observation.value)=="boolean" then return observation.value end
 return nil
end
local debuffTypes={Poison=1,Disease=2,Curse=4,Magic=8,Bleed=16}
local nameplateUnits={}
for i=1,40 do nameplateUnits[i]="nameplate"..i end
local engagementTargets={"player","pet","party1","party2","party3","party4"}
-- Hunters use Attack here. Raptor Strike can be queueable outside swing range,
-- and choosing it would skip Attack's swing, spellbook and action-bar checks.
local probeNames={PALADIN={"Holy Strike"},SHAMAN={"Primal Strike","Stormstrike"},WARRIOR={"Rend"},ROGUE={"Sinister Strike"},DRUID={"Claw"}}
local noProbeNames={}
local inRangeColor,outOfRangeColor,unknownRangeColor={0,1,0,1},{1,0,0,1},{1,.65,0,1}
local protectionPackRangeColor={0,1,1,1}
local meleeItem=8149
-- A lower bound from available nameplate units, never a complete world count.
-- Public eligibility is required before a secret range value can be rendered.
function X.nearbyProbe()
 local S=ns.state;local now=value(GetTime)
 if X.probeCache and type(now)=="number" and now-X.probeAt>=0 and now-X.probeAt<1 then return unpack(X.probeCache) end
 local class=ns.features.GroupContext.player("class").value
 local id,reach=0,0
 for _,name in ipairs(probeNames[class] or noProbeNames) do
  local info=value(S.spellAPI.GetSpellInfo,name);local spell=S.safeField(info,"spellID");local maximum=S.safeField(info,"maxRange");local minimum=S.safeField(info,"minRange")
  -- Combat-range melee spells may report zero numeric range. This catalog
  -- definition supplies reach, never a unit's in-range observation.
  -- Forever Holy Strike: https://www.wowhead.com/forever/spell=1866/holy-strike
  if maximum==0 and minimum==0 and (class=="PALADIN" and name=="Holy Strike" or class=="WARRIOR" and name=="Rend"
   or class=="ROGUE" and name=="Sinister Strike") then maximum=5 end
  if type(spell)=="number" and spell>0 and value(S.bookAPI.IsSpellKnown or IsSpellKnown,spell)==true and type(maximum)=="number" and maximum>0 and maximum<=8 and minimum==0 then id=spell;reach=math.ceil(maximum);break end
 end
 -- Every class can expose the learned melee Attack check. The native API must
 -- still return an actual range result; nil/secret failures are never a hit.
 if id==0 and value(S.bookAPI.IsSpellKnown or IsSpellKnown,6603)==true then id=6603;reach=5 end
 if type(now)=="number" then X.probeCache={id,reach};X.probeAt=now end
 return id,reach
end
function X.engaged(unit)
 local threat=value(UnitThreatSituation,"player",unit)
 if type(threat)=="number" and threat>=0 and threat<=3 then return true end
 local target=unit.."target"
 for _,friend in ipairs(engagementTargets) do if value(UnitIsUnit,target,friend)==true then return true end end
 return nil -- another fight or unavailable threat/target data is not our pack
end
local function hasRangeResult(ok,result)
 return ok and (ns.state.isSecret(result) or type(result)=="boolean")
end
local function attackAction(slot)
 if type(slot)~="number" or slot<1 or slot>240 or slot~=math.floor(slot) or type(GetActionInfo)~="function" then return false end
 local ok,kind,id=pcall(GetActionInfo,slot);local S=ns.state
 return ok and not S.isSecret(kind) and not S.isSecret(id) and kind=="spell" and id==6603
end
local function attackSlots()
 local S=ns.state;local now=value(GetTime)
 if X.attackSlotCache and type(now)=="number" and now-X.attackSlotAt>=0 and now-X.attackSlotAt<1 then return X.attackSlotCache end
 local result={actions={}};local book=type(C_SpellBook)=="table" and C_SpellBook or {}
 if type(book.FindSpellBookSlotForSpell)=="function" then
  local ok,slot,bank=pcall(book.FindSpellBookSlotForSpell,6603,false,false,false,false)
  if ok and not S.isSecret(slot) and not S.isSecret(bank) and type(slot)=="number" and slot>=1 and slot<=4096 and slot==math.floor(slot)
   and type(bank)=="number" and bank>=0 and bank<=2 and bank==math.floor(bank) then result.bookSlot=slot;result.bookBank=bank end
 end
 local action=type(C_ActionBar)=="table" and C_ActionBar or {}
 local slots=type(action.FindSpellActionButtons)=="function" and S.readableCall(action.FindSpellActionButtons,6603) or nil
 if type(slots)=="table" and not S.isSecret(slots) and #slots<=32 then
  for _,slot in ipairs(slots) do if not S.isSecret(slot) and attackAction(slot) then result.actions[#result.actions+1]=slot end end
 end
 if type(now)=="number" then X.attackSlotCache=result;X.attackSlotAt=now end
 return result
end
-- C_SwingTimer is explicitly current-target-only. Spellbook/action checks
-- accept a unit token and are the only Attack fallbacks used for nameplates.
-- These are independent range APIs; an invalid/nil result is not false.
function X.readMeleeRange(unit,id)
 local S=ns.state;local R=ns.features.RangeTracking
 if id==6603 then
  local swing=type(C_SwingTimer)=="table" and C_SwingTimer or {}
  if unit=="target" and type(swing.IsTargetWithinSwingRange)=="function" then
   if not X.swingRangeEnabled and type(swing.EnableRangeCheck)=="function" then X.swingRangeEnabled=pcall(swing.EnableRangeCheck,0,true) end
   local ok,result=pcall(swing.IsTargetWithinSwingRange,0)
   if hasRangeResult(ok,result) then return true,result,"swing" end
  end
  local slots=attackSlots();local book=type(C_SpellBook)=="table" and C_SpellBook or {}
  if slots.bookSlot and type(book.IsSpellBookItemInRange)=="function" and type(book.GetSpellBookItemInfo)=="function" then
   local item=S.readableCall(book.GetSpellBookItemInfo,slots.bookSlot,slots.bookBank)
   if S.safeField(item,"spellID")==6603 then
    local ok,result=pcall(book.IsSpellBookItemInRange,slots.bookSlot,slots.bookBank,unit)
    if hasRangeResult(ok,result) then return true,result,"spellbook" end
   end
  end
  local action=type(C_ActionBar)=="table" and C_ActionBar or {}
  if type(action.IsActionInRange)=="function" then for _,slot in ipairs(slots.actions) do
   if attackAction(slot) then
    local ok,result=pcall(action.IsActionInRange,slot,unit)
    if hasRangeResult(ok,result) then return true,result,"action" end
   end
  end end
 end
 local ok,result=R.range(S.spellAPI.IsSpellInRange or IsSpellInRange,id,unit)
 return ok,result,"spell"
end
local function protectionPull(playerCombat,id,reach)
 local S=ns.state
 return S.paladinProtectionActive==true and id>0 and reach>0 and reach<=8
  and playerCombat~=false and value(IsPlayerMoving)~=true
  and value(UnitExists,"target")==true and value(UnitIsDeadOrGhost,"target")==false
  and value(UnitCanAttack,"player","target")==true and value(UnitIsEnemy,"target","player")==true
  and value(UnitPlayerControlled,"target")==false
  and value(UnitAffectingCombat,"target")==true and X.engaged("target")==true
end
function X.nearby(aggro,sample,playerCombat)
 local S=ns.state;local id,reach=X.nearbyProbe();local near="";local packed=0
 local includeProtectionPack=X.nearbyDots and protectionPull(playerCombat,id,reach)
 -- Fixed unique tokens also work after /reload without waiting for ADD events.
 -- Forty is a bounded sample; omitted/off-screen enemies are not assumed absent.
 for i,unit in ipairs(nameplateUnits) do
  local range,additionalRange;local exists=value(UnitExists,unit)
  local additional=false
  if sample and exists~=true then aggro.enemy(sample,unit,exists) end
  if exists==false then range=false
  elseif exists==true and (id>0 or sample) then
   local dead=value(UnitIsDeadOrGhost,unit);local hostile=value(UnitCanAttack,"player",unit);local combat=value(UnitAffectingCombat,unit)
   if sample then aggro.enemy(sample,unit,exists,dead,hostile,combat) end
   if id>0 then
    if dead==true or hostile==false or combat==false then range=false end
    if dead==false and hostile==true then
     if combat==true and X.engaged(unit)==true then
      local ok,result=X.readMeleeRange(unit,id);if ok then range=result end
     elseif includeProtectionPack and value(UnitIsEnemy,unit,"player")==true and value(UnitPlayerControlled,unit)==false then
      local ok,result=X.readMeleeRange(unit,id)
      if hasRangeResult(ok,result) then additionalRange=result;additional=true end
     end
    end
   end
  end
  packed=packed+(S.isSecret(range) and 0 or flag(range))*4^((i-1)%4)
  if i%4==0 then near=near..S.bytes(packed,1);packed=0 end
  local dot=X.nearbyDots and X.nearbyDots[i]
  if dot then
   -- Cyan is a separate Protection-only witness on an existing pixel. The
   -- shared range bits and green engaged dot keep their previous meaning.
   local nativeRange,yes,no=range,inRangeColor,outOfRangeColor
   if additional then nativeRange,yes,no=additionalRange,protectionPackRangeColor,range==false and outOfRangeColor or unknownRangeColor end
   local ok,painted=pcall(ns.features.RangeTracking.paintBoolean,dot,nativeRange,yes,no)
   if not ok or painted~=true then ns.features.RangeTracking.paintColor(dot,1,.65,0,1) end
  end
 end
 local info=value(S.spellAPI.GetSpellInfo,"Consecration");local costID=S.safeField(info,"spellID");local cost=255
 if type(costID)~="number" or value(S.bookAPI.IsSpellKnown or IsSpellKnown,costID)~=true then costID=0
 else cost=ns.features.CastTracking.manaFraction(costID,true) end
 return S.bytes(id,4)..S.bytes(reach,1)..S.bytes(costID,4)..S.bytes(cost,1)..near,id,reach
end
-- The same proven short-range probe can observe the selected target. Public
-- unit eligibility guards the query; only native colors receive secret range.
-- Voodoo Charm supplies a five-yard hostile NPC check on Forever. Use its
-- affirmative result only when Attack could not measure the selected target.
function X.targetMeleeRange(id,reach,class)
 if id>0 and reach>0 and reach<=8 and value(UnitExists,"target")==true
  and value(UnitIsDeadOrGhost,"target")==false and value(UnitCanAttack,"player","target")==true then
  local ok,result=X.readMeleeRange("target",id)
  if hasRangeResult(ok,result) then return result end
  if (class=="WARRIOR" or class=="ROGUE") and id~=6603 and reach==5 and value(ns.state.bookAPI.IsSpellKnown or IsSpellKnown,6603)==true then
   ok,result=X.readMeleeRange("target",6603)
   if hasRangeResult(ok,result) then return result end
  end
  if (class=="HUNTER" and id==6603 or class=="WARRIOR") and reach==5 and value(UnitPlayerControlled,"target")==false
   and value(C_Item and C_Item.IsItemInRange,meleeItem,"target")==true then return true end
 end
 return nil
end
function X.targetMelee(id,reach,class)
 local range=X.targetMeleeRange(id,reach,class)
 local ok,painted=pcall(ns.features.RangeTracking.paintBoolean,X.meleeDot,range,inRangeColor,outOfRangeColor)
 if not ok or painted~=true then ns.features.RangeTracking.paintColor(X.meleeDot,1,.65,0,1) end
end
-- Anara Chillwind (Priestess of the Eclipse). Only Cleanse removes Magic.
-- A restricted Magic reading is not a spell ID. In this encounter we
-- withhold the individual recipient's delivery when Fire cannot be ruled out.
local eclipse,encounter
local function instance() return select(8,GetInstanceInfo()) end
-- A group or map on its own cannot identify Valthalak. On a mid-pull
-- reload require the exact, living enemy in combat in Blackrock Spire.
function X.valthalak()
 if encounter and encounter~=3070 or value(instance)~=229 then return false end
 if encounter==3070 then return true end
 for _,unit in ipairs({"boss1","target"}) do
  local id=value(UnitCreatureID,unit)
  local guid=value(UnitGUID,unit)
  if guid~=nil then
   local match=type(guid)=="string" and guid:match("^Creature%-%d+%-%d+%-229%-%d+%-(%d+)%-%x+$")
   if not match or id~=nil and id~=0 and id~=tonumber(match) then id=nil else id=tonumber(match) end
  end
  if id==16042 and value(UnitIsDeadOrGhost,unit)==false and value(UnitAffectingCombat,unit)==true
    and value(UnitCanAttack,"player",unit)==true then return true end
 end
 return false
end
local function eclipseNow()
 if encounter then return encounter==3341 end
 -- Reloading during an encounter can miss ENCOUNTER_START. Never use
 -- the character's cached zone, current target, or a boss cast as an aura.
 if value(IsInRaid)~=true or value(instance)~=2981 then return false end
 local guid=value(UnitGUID,"boss1")
 local id=type(guid)=="string" and guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
 if id then return id=="249787" end
 return value(IsEncounterInProgress)==true
end
local function position(unit)
 if type(UnitPosition)~="function" then return end
 local ok,x,y,_,map=pcall(UnitPosition,unit)
 local secret=ns.state.isSecret
 if not ok or secret(x) or secret(y) or secret(map) or map~=2981 or
    type(x)~="number" or type(y)~="number" or not (math.abs(x)<100000 and math.abs(y)<100000)
    or (x==0 and y==0) then return end
 return x,y
end
local function playerID(unit)
 local id=value(UnitGUID,unit)
 if type(id)=="string" and id:match("^Player%-%d+%-%x+$") then return id end
end
-- No extrapolation, last known locations or range guesses. UnitPosition
-- normally returns no coordinates in a raid. Fail closed in that case.
local function isolated(unit)
 local x,y=position(unit)
 if not x then return false end
 local count=value(GetNumGroupMembers)
 if value(IsInRaid)~=true or type(count)~="number" or count<2 or count>40 or count~=math.floor(count) then return false end
 local target,player=playerID(unit),playerID("player")
 if not target or not player then return false end
 local seen={}
 for i=1,count do
  local token="raid"..i
  local id=playerID(token)
  if not id or seen[id] or value(UnitIsConnected,token)~=true or value(UnitIsVisible,token)~=true then return false end
  seen[id]=true
  local a,b=position(token)
  if not a then return false end
  if id==target then
   if x~=a or y~=b then return false end
  elseif (x-a)^2+(y-b)^2<=100 then return false end
  if playerID(token)~=id then return false end
 end
 local endX,endY=position(unit)
 return x==endX and y==endY and seen[target] and seen[player] and playerID(unit)==target and playerID("player")==player
    and value(IsInRaid)==true and value(GetNumGroupMembers)==count
end
function X.holdAnaraFire(unit,effects)
 if not effects.anaraFire and (not eclipse or effects.harmfulIDsKnown) then return false end
 return not isolated(unit)
end
function X.effects(unit,dispelOnly)
 local S=ns.state;local G=ns.features.GroupContext;local result={debuffs={}};local complete=false;local idsComplete=true
 if value(UnitExists,unit)~=true then return result end
 local seenIDs={}
 local api=type(C_LossOfControl)=="table" and C_LossOfControl or {}
 local count
 if not dispelOnly then
  if unit=="player" then count=value(api.GetActiveLossOfControlDataCount) else count=value(api.GetActiveLossOfControlDataCountByUnit,unit) end
 end
 if type(count)=="number" and count>=0 and count<=64 and count==math.floor(count) then
  complete=true
  for i=1,count do
   local event
   if unit=="player" then event=value(api.GetActiveLossOfControlData,i) else event=value(api.GetActiveLossOfControlDataByUnit,unit,i) end
   local kind=S.safeField(event,"locType")
   local id=S.safeField(event,"spellID") or S.safeField(event,"spellId")
   if unit=="player" and id==1245154 then result.thunderRoar=true end
   local auraKind,excluded=controlKind(id)
   if type(kind)~="string" then complete=false end
   if auraKind then applyControl(result,auraKind)
   elseif excluded then -- known different mechanic; do not infer from a generic LoC type
   elseif kind=="ROOT" or kind=="SNARE" then result.movement=true
   elseif kind=="CHARM" or kind=="FEAR" or kind=="FEAR_MECHANIC" or kind=="SLEEP" then result.forsaken=true
   elseif kind=="STUN" or kind=="STUN_MECHANIC" then result.stun=true end
  end
 end
 if complete then result.forsaken=result.forsaken or false;result.stun=result.stun or false end
 local auraAPI=type(C_UnitAuras)=="table" and C_UnitAuras or {};local scanned=false;local unclassified=false;local classified=true;local dispelClassified=true
 local harmfulIDsKnown=true
 for i=1,80 do
  if type(auraAPI.GetAuraDataByIndex)~="function" then break end
  local ok,aura=pcall(auraAPI.GetAuraDataByIndex,unit,i,"HARMFUL")
  if not ok or S.isSecret(aura) then break end
  if aura==nil then scanned=true;break end
  local name=S.safeField(aura,"name");local dispel=S.safeField(aura,"dispelName")
  local id=S.safeField(aura,"spellId") or S.safeField(aura,"spellID")
  if unit=="player" and id==1245154 then result.thunderRoar=true end
  if id==1270650 or id==1270651 then result.anaraFire=true end
  if type(id)~="number" or id<=0 or id>2147483647 or id~=math.floor(id) then harmfulIDsKnown=false end
  local kind=debuffTypes[dispel]
  if kind then
   if type(id)~="number" or id<=0 or id>2147483647 or id~=math.floor(id) then idsComplete=false
   elseif seenIDs[id] then
    local old=seenIDs[id];if math.floor(old.types/kind)%2==0 then old.types=old.types+kind end
   elseif #result.debuffs<16 then local entry={id=id,types=kind};result.debuffs[#result.debuffs+1]=entry;seenIDs[id]=entry
   else idsComplete=false end
  end
  local secretDispel=S.isSecret(aura.dispelName)
  if type(name)~="string" or secretDispel then classified=false end
  if secretDispel then dispelClassified=false end
  local impairment=S.safeField(aura,"isMovementImpairing")
  local auraKind,excluded=controlKind(id)
  if auraKind then applyControl(result,auraKind) end
  if not auraKind and not excluded then
   -- Retain exact-name movement/stun support for older NPC effects. Unlisted
   -- charm/fear/sleep requires a positive typed LossOfControl observation.
   if movementNames[name] or impairment==true then result.movement=true elseif impairment~=false then unclassified=true end
   if stunNames[name] then result.stun=true end
  end
  if dispel=="Curse" then result.curse=true end
  if dispel=="Poison" or dispel=="Disease" or dispel=="Bleed" then result.stoneform=true end
  if dispel=="Poison" then result.poison=true end
  if dispel=="Disease" then result.disease=true end
  if dispel=="Magic" then result.magic=true end
 end
 if scanned and classified then result.curse=result.curse or false;result.stoneform=result.stoneform or false end
 if scanned and dispelClassified then result.poison=result.poison or false;result.disease=result.disease or false;result.magic=result.magic or false end
 result.harmfulIDsKnown=scanned and harmfulIDsKnown
 result.debuffsComplete=scanned and dispelClassified and idsComplete
 -- LoC commonly omits slows. Never certify their absence from an empty LoC list.
 if scanned and complete and not unclassified then result.movement=result.movement or false end
 return result
end
local racialAuras={["Skysight"]="Elemental Blessing",["Read Ley Line"]="Energized"}
local function active(name,unit,cache)
 local S=ns.state;local api=type(C_UnitAuras)=="table" and C_UnitAuras or {}
 if type(api.GetAuraDataByIndex)~="function" then return nil end
 unit=unit or "player"
 local scan=cache[unit]
 if not scan then scan={names={},next=1};cache[unit]=scan end
 if scan.names[name] or scan.names[racialAuras[name]] then return true end
 if scan.done then if scan.complete then return false end;return nil end
 for i=scan.next,80 do
  local ok,a=pcall(api.GetAuraDataByIndex,unit,i,"HELPFUL")
  if not ok or S.isSecret(a) then scan.done=true;return nil end
  if a==nil then scan.done=true;scan.complete=true;return false end
  local n=S.safeField(a,"name");if type(n)~="string" then scan.done=true;return nil end
  scan.names[n]=true;scan.next=i+1
  if n==name or n==racialAuras[name] then return true end
 end
 scan.done=true
end
-- Optional HHX7 rows precede the original Cleanse suffix. Use a reserved
-- flag byte so the existing zero-to-seven Cleanse flags remain unambiguous.
local function economyRank(S,id)
 local entry=S.managedSpells.delivery("PALADIN","Consecration:"..id)
 if not entry or entry.id~=id or not S.bindingsValid then return end
 local code=S.compactBindingCode(entry.key)
 if not code or code==0 or value(S.bookAPI.IsSpellKnown or IsSpellKnown,id)~=true then return end
 local cost=ns.features.CastTracking.manaFraction(id,true)
 if cost<=0 or cost>200 then return end
 local usable,mana=ns.features.RangeTracking.readUsability(S.spellAPI.IsSpellUsable or IsUsableSpell,id)
 if usable.value~=true or mana.value~=false then return end
 return S.bytes(code,2)..S.bytes(cost,1)
end
local function optionalSupport(S,paladin,combat)
 if combat==false and ns.features.MineralTracking then
  local code=ns.features.MineralTracking.offer()
  if code and code>0 then return S.bytes(241,1)..S.bytes(code,2) end
 elseif combat==true and paladin then
  local first=economyRank(S,26573)
  local second=economyRank(S,20116)
  if first or second then return S.bytes(240+(first and 2 or 0)+(second and 4 or 0),1)..(first or "")..(second or "") end
 end
 return ""
end
function X.tracking()
 local S=ns.state;local api=type(C_Minimap)=="table" and C_Minimap or {}
 local count=value(api.GetNumTrackingTypes or GetNumTrackingTypes)
 if type(count)~="number" or count<0 or count>64 then return nil end
 local complete=true;local other=false
 for i=1,count do
  local name,on
  if type(api.GetTrackingInfo)=="function" then local info=value(api.GetTrackingInfo,i);name=S.safeField(info,"name");on=S.safeField(info,"active")
  elseif type(GetTrackingInfo)=="function" then local ok,n,_,a=pcall(GetTrackingInfo,i);if ok and not S.isSecret(n) and not S.isSecret(a) then name=n;on=a==true or a==1 end end
  if type(name)~="string" or type(on)~="boolean" then complete=false
  elseif on and name=="Find Treasure" then return true
  elseif on then other=true end
 end
 if complete and not other then return false end -- do not replace another tracking choice
end
X.nativeControl={
 selfMovement={x=316,unit="player",ids=movementIDs},
 selfForsaken={x=322,unit="player",ids=forsakenIDs},
 hoverMovement={x=328,unit="mouseover",ids=movementIDs},
}
local function narrowNativeSupport(S)
 return S.currentBridgeProfile and S.currentBridgeProfile.narrowSpellPanel
end
local function paladinNativeSupport(S)
 return S.currentBridgeProfile and S.currentBridgeProfile.narrowPaladin
end
local function hunterNativeSupport(S)
 return S.currentBridgeProfile and S.currentBridgeProfile.narrowHunter
end
local controlParents={}
local function positionControlParent(S,parent,top)
 local geometry=ns.paladinTopGeometry
 if geometry and geometry.point then geometry.point(parent,S.hud,0,top)
 else parent:ClearAllPoints();parent:SetPoint("TOPLEFT",S.hud,"TOPLEFT",0,-top) end
end
function X.configureNativeGeometry()
 local S=ns.state
 if not paladinNativeSupport(S) then return end
 for top,parent in pairs(controlParents)do positionControlParent(S,parent,top) end
 if ns.features.PaladinPolymorph then pcall(ns.features.PaladinPolymorph.position) end
end
local function controlParent(S,y)
 if not paladinNativeSupport(S) then return S.hud,y end
 -- Moving only the two roots keeps the native aura filters and cooldown
 -- frames intact when the player changes the HUD mode outside combat.
 local top=y<28 and 0 or 98
 local parent=controlParents[top]
 if not parent then
  parent=CreateFrame("Frame",nil,S.hud);parent:SetSize(500,top==0 and 28 or 37);parent:EnableMouse(false)
  controlParents[top]=parent;positionControlParent(S,parent,top)
 end
 return parent,y-top
end
local function createControlSlot(S,key,witness,parent,x,relativeY,filters,group)
 witness.ready=false;witness.error=nil
 -- The native aura engine owns filtering and protected visibility. No aura
 -- field, secret numeric argument or visibility result is read by Lua.
 local base=parent:CreateTexture(nil,"OVERLAY");base:SetSize(4,4);base:SetPoint("TOPLEFT",x,-relativeY)
 if group then base:SetColorTexture(0,0,1,1) else base:SetColorTexture(1,.65,0,1) end
 local native
 local ok,err=pcall(function()
  native=CreateFrame("AuraContainer",nil,parent,"CustomAuraContainerTemplate")
  native:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-relativeY);native:SetSize(4,4)
  native:AddAuraSlot(key,witness.filterString or "HARMFUL",{candidateFilters=filters,initializeFrame=function(button)
   local rendered,why=pcall(function()
    button:SetSize(4,4);button:SetPoint("TOPLEFT",native,"TOPLEFT",0,0);button:EnableMouse(false)
    local dot=button:CreateTexture(nil,"OVERLAY");dot:SetAllPoints(button)
    if group then dot:SetColorTexture(witness.r,witness.g,witness.b,1) else dot:SetColorTexture(0,1,0,1) end
   end)
   if not rendered then
    witness.ready=false;witness.error=S.describe(why)
    if group and group.marker then group.marker:Hide() end
   end
  end})
  native:SetUnit(witness.unit);native:SetEnabled(true)
 end)
 witness.ready=ok and witness.error==nil
 if not ok then witness.error=S.describe(err);if native then pcall(native.Hide,native)end end
 return base
end
local function prepareNativeControl(key)
 local witness=X.nativeControl[key]
 if witness.attempted or not ns.state.hud or value(InCombatLockdown)~=false then return end
 witness.attempted=true
 local S=ns.state
 local narrow=narrowNativeSupport(S)
 local paladin=paladinNativeSupport(S)
 local hunter=hunterNativeSupport(S)
 local x=paladin and witness.x-264 or narrow and witness.x-310 or hunter and witness.x-312 or witness.x
 local y=(paladin or hunter) and 8 or narrow and 134 or 2
 local parent,relativeY=controlParent(S,y)
 createControlSlot(S,key,witness,parent,x,relativeY,{includeSpellIDs=witness.ids})
end
-- Optional Paladin header at (128,18). Each type gets an independent
-- container, so simultaneous types cannot consume one another's slots.
-- The magenta marker certifies configuration only. Blue is never evidence
-- of absence, and no category implies a spell ID or a complete scan.
local function prepareSelfDispels(S)
 if X.selfDispels or value(InCombatLockdown)~=false then return end
 local dispel={
  {kind="Magic",unit="player",r=0,g=1,b=1},
  {kind="Disease",unit="player",r=1,g=1,b=0},
  {kind="Poison",unit="player",r=0,g=1,b=0},
 }
 X.selfDispels=dispel
 -- The client may keep its evaluator in the secure UI. When public, first
 -- check it on synthetic positive and negative examples without live auras.
 local passes=type(AuraContainerUtil)=="table" and AuraContainerUtil.DoesAuraPassCandidateFilters
 for _,slot in ipairs(dispel) do
  slot.filters={includeDispelTypes={[slot.kind]=true}}
  if type(passes)=="function" then
   for _,kind in ipairs({"Magic","Disease","Poison","Curse",false}) do
    local sample={isHarmful=true,dispelName=kind or nil}
    if value(passes,"player",sample,slot.filters)~=(kind==slot.kind) then return end
   end
  end
 end
 local parent,y=controlParent(S,18)
 for i,slot in ipairs(dispel) do
  createControlSlot(S,"self"..slot.kind,slot,parent,128+4*i,y,slot.filters,dispel)
  if not slot.ready then return end
 end
 -- Always include a live negative control. An ignored type filter would
 -- also match this deliberately nonexistent type, turning the marker red
 -- and invalidating the entire group in the same frame.
 local guard={unit="player",r=1,g=0,b=0}
 local marker=createControlSlot(S,"selfDispelGuard",guard,parent,128,y,
  {includeDispelTypes={FeuxtonNoDispel=true}},dispel)
 if not guard.ready then return end
 for _,slot in ipairs(dispel) do if not slot.ready then return end end
 marker:SetColorTexture(1,0,1,1)
 dispel.marker=marker
end
-- Divine Intervention received from a different Paladin is the helpful
-- aura 19753, distinct from the caster spell 19752. Its stop-only signal
-- has an independent negative control so it also works without dispels.
local function prepareGuardedAura(S,field,key,filter,id,x,row,unit)
 if value(InCombatLockdown)~=false then return end
 local group={}
 X[field]=group
 local parent,y=controlParent(S,row or 18)
 local aura={unit=unit or "player",filterString=filter,r=1,g=1,b=1}
 local ids=type(id)=="table" and id or {[id]=true}
 createControlSlot(S,key,aura,parent,x,y,{includeSpellIDs=ids},group)
 if not aura.ready then return end
 local guard={unit=aura.unit,filterString=filter,r=1,g=0,b=0}
 local marker=createControlSlot(S,field.."Guard",guard,parent,x+4,y,
  {includeSpellIDs={[2147483647]=true}},group)
 if not guard.ready or not aura.ready then return end
 marker:SetColorTexture(1,0,1,1)
 group.marker=marker
end
local function undead(race)return race=="Scourge" or race=="Undead" end
local function makeCleanseTile(S,x,y,dotWidth)
 local parent,top=controlParent(S,y)
 local tile={};tile.dial=parent:CreateTexture(nil,"BACKGROUND");tile.dial:SetSize(8,8);tile.dial:SetPoint("TOPLEFT",x,-top)
 tile.cooldown=CreateFrame("Cooldown",nil,parent,"CooldownFrameTemplate");tile.cooldown:SetAllPoints(tile.dial);tile.cooldown:SetDrawEdge(false);tile.cooldown:SetDrawSwipe(true);tile.cooldown:SetSwipeColor(0,0,0,1);tile.cooldown:SetHideCountdownNumbers(true)
 tile.signals={}
 for j=1,4 do
  local dot=parent:CreateTexture(nil,"OVERLAY");dot:SetSize(dotWidth,4);dot:SetPoint("TOPLEFT",x+10+(j-1)%2*5,-top-math.floor((j-1)/2)*5)
  ns.features.RangeTracking.initialize(dot,1,.65,0,1);tile.signals[j]=dot
 end
 return tile
end
function X.native(class,race)
 local S=ns.state
 if not S.hud then return end
 -- A requested Paladin strip chooses its band geometry at login. Keep the
 -- existing bootstrap for ordinary layouts and other classes.
 if class=="PALADIN" and not S.currentBridgeProfile and type(FeuxtonDB)=="table" and
    not S.isSecret(FeuxtonDB.paladinTopStrip) and FeuxtonDB.paladinTopStrip==true then return end
 local narrow=narrowNativeSupport(S)
 local paladin=paladinNativeSupport(S)
 local hunter=hunterNativeSupport(S)
 local dialY=paladin and 122 or narrow and 133 or 1
 local stampY=(paladin or hunter) and 8 or narrow and 134 or 2
 prepareNativeControl("selfMovement")
 if class=="PALADIN" then
  prepareNativeControl("hoverMovement")
  if paladin and not X.selfIntervention then prepareGuardedAura(S,"selfIntervention","selfDivineIntervention","HELPFUL",19753,144) end
  -- 1295490 is the player's debuff. The source aura and cast event cannot
  -- tell us when the player steps out of the effect.
  if paladin and not X.selfPutrescent then prepareGuardedAura(S,"selfPutrescent","selfPutrescentAura","HARMFUL",1295490,168) end
  -- Header row 22, between the two poison banks. A boss cast does not
  -- establish that the player was stunned, or that a totem is protected.
  if paladin and not X.selfThunderRoar then prepareGuardedAura(S,"selfThunderRoar","playerThunderRoar","HARMFUL",1245154,156,22) end
  if paladin and not X.targetProfane then prepareGuardedAura(S,"targetProfane","targetProfaneProtection","HELPFUL",1247237,164,22,"target") end
  -- Between the end of the unit strip and the cleanse cooldowns.
  -- A generic Magic marker cannot identify a routine Cripple.
  if paladin and not X.selfCripple then prepareGuardedAura(S,"selfCripple","playerCripple","HARMFUL",11443,154,118) end
  if paladin and not X.selfSpireStun then prepareGuardedAura(S,"selfSpireStun","playerSpireStun","HARMFUL",{[16497]=true,[15618]=true},162,118) end
  -- Separate from Snap Kick recovery. Only a current player debuff can
  -- pause Protection or Ret. Never infer a stun from an enemy's cast.
  if paladin and not X.selfProtectionStun then
   prepareGuardedAura(S,"selfProtectionStun","playerProtectionStun","HARMFUL",{
    [15655]=true,[13005]=true,[11428]=true,[16790]=true, -- Shield Slam, Hammer of Justice, both Knockdowns
    [18763]=true,[17286]=true,[18144]=true,[16869]=true, -- Freeze, Crusader's Hammer, Swoop, Ice Tomb
    [27177]=true,[6253]=true, -- Spectral Assassin's Defile and Blackhand Elite's Backhand
   },162,122)
  end
  if paladin and not X.selfDispels then prepareSelfDispels(S) end
  if not X.cleanseTile then X.cleanseTile=makeCleanseTile(S,paladin and 110 or narrow and 24 or 332,dialY,3) end
 end
 if undead(race) then prepareNativeControl("selfForsaken") end
 if X.tiles then return end
 if (class=="HUNTER" or class=="WARRIOR") and C_Item and type(C_Item.RequestLoadItemDataByID)=="function" then
  pcall(C_Item.RequestLoadItemDataByID,meleeItem)
 end
 X.tiles={};X.stamp={};X.ranges={};X.nearbyDots={}
 local stamps,stampTop=controlParent(S,stampY)
 local nearby,nearbyTop=controlParent(S,hunter and 28 or narrow and 146 or 2)
 local dials,dialTop=controlParent(S,dialY)
 X.meleeDot=stamps:CreateTexture(nil,"OVERLAY");X.meleeDot:SetSize(4,4);X.meleeDot:SetPoint("TOPLEFT",paladin and 142 or narrow and 244 or hunter and 388 or 572,-stampTop);ns.features.RangeTracking.initialize(X.meleeDot,1,.65,0,1)
 for i=1,40 do local p=nearby:CreateTexture(nil,"OVERLAY");p:SetSize(2,2);p:SetPoint("TOPLEFT",(paladin and 52 or narrow and 256 or hunter and 408 or 580)+(i-1)*2,-nearbyTop);ns.features.RangeTracking.initialize(p,1,.65,0,1);X.nearbyDots[i]=p end
 for i=1,4 do
  local x=paladin and 6+(i-1)*26 or narrow and 48+(i-1)*26 or 350+(i-1)*38
  if hunter then x=i==4 and 396 or 54+(i-1)*26 end
  local tile={}
  -- Hunter places shared cooldowns on the same frame as its black header.
  tile.dial=dials:CreateTexture(nil,hunter and "BORDER" or "BACKGROUND");tile.dial:SetSize(12,12);tile.dial:SetPoint("TOPLEFT",x,-dialTop)
  tile.cooldown=CreateFrame("Cooldown",nil,dials,"CooldownFrameTemplate");tile.cooldown:SetAllPoints(tile.dial);tile.cooldown:SetDrawEdge(false);tile.cooldown:SetDrawSwipe(true);tile.cooldown:SetSwipeColor(0,0,0,1);tile.cooldown:SetHideCountdownNumbers(true)
  tile.signals={}
  for j=1,4 do local dot=dials:CreateTexture(nil,"OVERLAY");dot:SetSize(4,4);dot:SetPoint("TOPLEFT",x+14+(j-1)%2*5,-dialTop-math.floor((j-1)/2)*5);ns.features.RangeTracking.initialize(dot,1,.65,0,1);tile.signals[j]=dot end
  X.tiles[i]=tile
 end
 for i=1,#X.units do local p=stamps:CreateTexture(nil,"OVERLAY");p:SetSize(4,4);p:SetPoint("TOPLEFT",(paladin and 72 or narrow and 176 or hunter and 320 or 510)+(i-1)*6,-stampTop);ns.features.RangeTracking.initialize(p,1,.65,0,1);X.ranges[i]=p end
 if not hunter then X.purifyTile=makeCleanseTile(S,paladin and 134 or narrow and 152 or 490,dialY,4) end
 for i=1,4 do local p=stamps:CreateTexture(nil,"OVERLAY");p:SetSize(4,4);p:SetPoint("TOPLEFT",(paladin and 116 or narrow and 220 or hunter and 364 or 550)+(i-1)*6,-stampTop);X.stamp[i]=p end
end
local function selfCleanseReading(S,G,F,spec,class,tile)
 if not spec then return {id=0},0,0,0,false end
 local spell,rangeOK,rangeRaw,usableOK,usableRaw,manaRaw,rangeSource,usableSource=F.spell(spec,"player")
 local delivery=S.managedSpells.delivery(class,spec.name)
 local valid=delivery and S.bindingsValid and delivery.unit=="player" and not delivery.friendly and delivery.id==spell.id
 local code=valid and S.compactBindingCode(delivery.key) or 0
 local flags=G.code(spell.learned)+G.code(spell.usable)*4+G.code(spell.mana)*16+G.code(spell.ready)*64
 if tile then
  tile.spellID=(spell.id or 0)>0 and spell.id or nil;tile.known=learned(spell);S.renderCooldown(tile)
  ns.features.RangeTracking.render(tile.signals,spell.id or 0,"player",rangeOK,rangeRaw,usableOK,usableRaw,manaRaw,rangeSource,usableSource)
  if tile.spellID and tile.useKey~=spec.key then S.attachSpellUse(S.hud,tile.dial,spec.key);tile.useKey=spec.key end
 end
 return spell,code,S.spellUseCode(spec.key),flags,code~=0 and delivery.playerContextSelf==true
end
local function invalidateSupportStamp()
 if X.stamp and X.stamp[1]then X.stamp[1]:SetColorTexture(1,0,1,1)end
end
local function groupedMouseover()
 if value(UnitIsPlayer,"mouseover")~=true or value(UnitCanAssist,"player","mouseover")~=true then return false end
 if value(UnitInParty,"mouseover")==true then return true end
 local raidIndex=value(UnitInRaid,"mouseover")
 return type(raidIndex)=="number" and raidIndex>=1 and raidIndex<=40 and raidIndex==math.floor(raidIndex)
end
local function hoverWitness(identity,now)
 if identity~=X.hoverIdentity then
  X.hoverIdentity=identity
  X.hoverSettlesAt=type(now)=="number" and now+.2 or nil
 end
 return X.nativeControl.hoverMovement.ready and identity and type(now)=="number" and X.hoverSettlesAt and now>=X.hoverSettlesAt
end
local function friendlyDispelHover()
 if value(UnitExists,"mouseover")~=true or value(UnitIsPlayer,"mouseover")~=true
  or value(UnitCanAssist,"player","mouseover")~=true or value(UnitIsUnit,"mouseover","player")~=false
  or value(UnitIsDeadOrGhost,"mouseover")~=false or value(UnitIsConnected,"mouseover")~=true
  or value(UnitIsVisible,"mouseover")~=true then return end
 local guid=value(UnitGUID,"mouseover")
 if type(guid)=="string" and #guid<=40 and guid:match("^[A-Za-z0-9%-]+$") then return guid end
end
local function mouseoverDispelBinding(S,spec)
 if S.spellUseCode(spec.spellKey)==1 then return 0 end
 local delivery=S.managedSpells.delivery("PALADIN",spec.managedName)
 if not delivery or not delivery.mouseoverDispel or delivery.id~=spec.pinnedSpellID
  or value(S.bookAPI.IsSpellKnown or IsSpellKnown,delivery.id)~=true then return 0 end
 local byID=S.spellAPI.IsSpellInRange
 local inRange=value(byID or IsSpellInRange,byID and delivery.id or delivery.name,"mouseover")
 return (inRange==true or inRange==1) and S.compactBindingCode(delivery.key) or 0
end
function X.mouseoverDispelPacket(tick,groupedHover)
 local S=ns.state;local G=ns.features.GroupContext;local schema=ns.wire.schemas.paladinMouseoverDispel
 if not schema or not S.bindingsValid or not S.managedSpells or G.player("class").value~="PALADIN" then return end
 local session,generation=S.setupSession,S.auraGeneration
 local identity=friendlyDispelHover();if not identity then return end
 -- Reuse a grouped mouseover scan only inside this same publication.
 local sameScan=groupedHover and groupedHover.session==session and groupedHover.tick==tick
  and groupedHover.generation==generation and groupedHover.identity==identity
 local effects=sameScan and groupedHover.effects or X.effects("mouseover")
 if not effects.debuffsComplete or #effects.debuffs==0 then return end
 local poisonDisease=effects.poison==true or effects.disease==true
 local purify=poisonDisease and mouseoverDispelBinding(S,X.mouseoverDispels[1]) or 0
 local cleanse=(poisonDisease or effects.magic==true) and not X.holdAnaraFire("mouseover",effects)
  and mouseoverDispelBinding(S,X.mouseoverDispels[2]) or 0
 if (purify==0 and cleanse==0) or S.setupSession~=session or S.auraGeneration~=generation
  or value(UnitGUID,"mouseover")~=identity then return end
 local debuffs={unpack(effects.debuffs)}
 table.sort(debuffs,function(a,b)return a.id<b.id end)
 local packet=schema..S.bytes(session,4)..S.bytes(tick,4)..S.bytes(generation,1)..S.bytes(#identity,1)..identity
  ..S.bytes(purify,2)..S.bytes(cleanse,2)..S.bytes(#debuffs,1)
 for _,aura in ipairs(debuffs)do packet=packet..S.bytes(aura.id,4)..S.bytes(aura.types,1) end
 return packet..S.bytes(S.adler32(packet),4)
end
-- Fixed raid-unit filters. Never move a protected slot or rewrite a spell
-- button in combat. The selected enemy and the player's mouseover are unused.
local raidSpells={
 PALADIN={{key="paladin.purify",name="Purify",pinnedSpellID=1152},cleanseSpec},
 DRUID={{key="druid.raidPoison",name="Cure Poison",pinnedSpellID=8946},
        {key="druid.raidPoison",name="Abolish Poison",pinnedSpellID=2893}},
 SHAMAN={{key="shaman.raidPoison",name="Cure Poison",pinnedSpellID=526}},
}
local raid={banks={},ranges={},cursor=1}
local function preparePoison(S,class,now,count,party)
 if not now or raid.refresh and now<raid.refresh or value(InCombatLockdown)~=false then return end
 raid.refresh=now+1
 local T=ns.features.RecipientTargeting
 if not T or not T.preparePoison then return end
 local spec
 if count>0 and S.bindingsValid then
  for _,candidate in ipairs(raidSpells[class]) do
   if S.spellUseCode(candidate.key)~=1 and value(S.bookAPI.IsSpellKnown or IsSpellKnown,candidate.pinnedSpellID)==true
    and S.safeField(value(S.spellAPI.GetSpellInfo,candidate.pinnedSpellID),"name")==candidate.name then spec=candidate;break end
  end
 end
 T.preparePoison(spec and count or 0,spec and spec.pinnedSpellID,party)
 raid.spec=spec
 if raid.party~=party or not spec then
  if raid.parent then raid.parent:Hide() end
  raid.party=party;raid.cursor=1
 end
 if not spec then return end
 local root=controlParent(S,18)
 -- Party and raid buttons keep immutable units. Only the prepared bank
 -- can draw in these cells, including when party units exist in a raid.
 local bank=raid.banks[party]
 if not bank then
  local layer=CreateFrame("Frame",nil,root);layer:SetAllPoints(root);layer:EnableMouse(false)
  bank={parent=layer,slots={}};raid.banks[party]=bank
 end
 raid.slots=bank.slots;raid.parent=bank.parent;raid.parent:Show()
 local parent=bank.parent
 for i=#raid.slots+1,count do
  local group={}
  raid.slots[i]=group
  local x=i<=34 and 176+((i-1)%17)*8 or 108+(i-35)*8
  local y=i<=17 and 18 or 22
  local aura={unit=T.poisonUnit(i,party),r=0,g=1,b=0}
  local guard={unit=aura.unit,r=1,g=0,b=0}
  createControlSlot(S,"raidPoison"..i,aura,parent,x,y,{includeDispelTypes={Poison=true}},group)
  local marker=createControlSlot(S,"raidGuard"..i,guard,parent,x+4,y,{includeDispelTypes={FeuxtonNoDispel=true}},group)
  if guard.ready and aura.ready then marker:SetColorTexture(1,0,1,1);group.marker=marker end
 end
 for i=#raid.ranges+1,8 do
  local dot=root:CreateTexture(nil,"OVERLAY");dot:SetSize(4,4);dot:SetPoint("TOPLEFT",120+(i-1)*4,-14)
  ns.features.RangeTracking.initialize(dot,1,.65,0,1);raid.ranges[i]=dot
 end
end
local function groupSize()
 local isRaid=value(IsInRaid)
 if type(isRaid)~="boolean" then return 0 end
 local count=value(GetNumGroupMembers)
 if type(count)~="number" or count<2 or count>(isRaid and 40 or 5) or math.floor(count)~=count then return 0 end
 return count,not isRaid
end
X.createControlSlot=createControlSlot
X.groupSize=groupSize
local function prepareRaidSpell(S,G,F,class,combat,now,tick)
 raid.tick=nil
 if not raidSpells[class] or not narrowNativeSupport(S) and not paladinNativeSupport(S) then return end
 if combat==false then
  if raid.spec or value(IsInGroup)==true or value(IsInRaid)==true then preparePoison(S,class,now,groupSize()) end
  return
 end
 local spec=raid.spec
 if combat~=true or not spec or not S.bindingsValid or S.spellUseCode(spec.key)==1 then return end
 local count,party=groupSize()
 if count==0 or party~=raid.party then return end
 -- Paladins already draw both dispel dials. Other classes have a spare
 -- self-dispel tile at the same location as the narrow Purify dial.
 local spell,_,use,flags=selfCleanseReading(S,G,F,spec,class,class~="PALADIN" and X.purifyTile or nil)
 if spell.id~=spec.pinnedSpellID or not learned(spell) then return end
 raid.tick=tick;raid.flags=flags;raid.use=use;raid.class=class
end
local function raidEntry(S,i,offset,budget)
 local T=ns.features.RecipientTargeting
 local unit=T.poisonUnit(i,raid.party)
 local key=T.poisonCode(i,raid.spec.pinnedSpellID,raid.party)
 if not key or key==0 or value(UnitExists,unit)~=true or value(UnitIsPlayer,unit)~=true or
    value(UnitCanAssist,"player",unit)~=true or value(UnitIsDeadOrGhost,unit)~=false or
    value(UnitIsConnected,unit)~=true or value(UnitIsVisible,unit)~=true then return end
 local guid=value(UnitGUID,unit)
 if type(guid)~="string" or #guid>40 or not guid:match("^Player%-%d+%-%x+$") then return end
 local me=value(UnitIsUnit,unit,"player")
 if type(me)~="boolean" or me and raid.class=="PALADIN" then return end
 local effects=X.effects(unit,true)
 if effects.poison==false then return end
 if raid.spec.pinnedSpellID==4987 and X.holdAnaraFire(unit,effects) then return end
 if effects.poison~=true and not (raid.slots[i] and raid.slots[i].marker) then return end
 local api=S.spellAPI.IsSpellInRange
 local R=ns.features.RangeTracking
 local range,ok,raw=R.observeRange(api or IsSpellInRange,api and raid.spec.pinnedSpellID or raid.spec.name,unit)
 if not ok or range.value==false or range.value==0 then return end
 local flags=(effects.poison==true and 1 or 0)+(me and 2 or 0)
 local role=value(UnitGroupRolesAssigned,unit)
 flags=flags+(role=="HEALER" and 4 or role=="TANK" and 8 or 0)
 -- Complete, bounded IDs are needed only for checking configured exclusions.
 local ids=""
 if effects.debuffsComplete and effects.poison==true then
  for _,a in ipairs(effects.debuffs) do ids=ids..S.bytes(a.id,4)..S.bytes(a.types,1) end
 end
 local entry=string.char(raid.party and 40+i or i,flags)..S.bytes(key,2)..string.char(#guid)..guid..string.char(#ids/5)..ids
 if #entry>budget then return nil,true end
 local dot=raid.ranges[offset]
 if not dot or not R.paintBoolean(dot,raw,inRangeColor,outOfRangeColor) or value(UnitGUID,unit)~=guid then return end
 return entry
end
function X.raidPoisonPacket(tick,budget)
 if raid.tick~=tick or budget<36 then return end
 local S=ns.state;local count,party=groupSize()
 if count==0 or party~=raid.party then return end
 local entries={};local left=budget-18 -- source tag, flags, tick and checksum
 for n=1,math.min(count,8) do
  local i=raid.cursor<=count and raid.cursor or 1
  local entry,full=raidEntry(S,i,#entries+1,left)
  if full and #entries>0 then break end
  raid.cursor=i%count+1
  if entry then entries[#entries+1]=entry;left=left-#entry end
 end
 if #entries==0 then return end
 local data=ns.wire.schemas.raidPoison..S.bytes(S.setupSession,4)..S.bytes(tick,4)..S.bytes(raid.spec.pinnedSpellID,2)
  ..string.char(raid.flags,raid.use,#entries)..table.concat(entries)
 return data..S.bytes(S.adler32(data),4)
end
function X.packet(tick)
 local S=ns.state;local G=ns.features.GroupContext;local F=ns.features.Healing
 -- Reuse only within this synchronous packet assembly. No value survives to
 -- another tick, event or publication; partial scans retain unknown absence.
 local helpful={}
 local class=G.player("class").value
 eclipse=class=="PALADIN" and eclipseNow()
 local polymorph=class=="PALADIN" and ns.features.PaladinPolymorph
 if polymorph and not pcall(polymorph.invalidate) then polymorph=nil end
 local polyUse
 local race=value(function()local _,r=UnitRace("player");return r end) or ""
 X.native(class,race)
 -- Invalidate the old native witness before repainting any current values.
 -- A capture during assembly cannot join a new root cell to an old packet.
 invalidateSupportStamp()
 if #race>32 then race="" end
 local roster=S.transportPackets[ns.wire.ids.rosterFirst];local rosterTick=roster and string.byte(roster.packet,9) and 0 or nil
 if roster then for i=0,3 do rosterTick=rosterTick+string.byte(roster.packet,9+i)*256^i end end
 local revision=F.revision or 0
 local packet=ns.wire.schemas.sharedSupport..S.bytes(S.setupSession,4)..S.bytes(tick,4)..S.bytes(rosterTick or 0,4)..S.bytes(revision,4)..S.bytes(#race,1)..race
 local contexts={value(IsFalling),value(IsStealthed),value(UnitIsPlayer,"target"),value(UnitIsDeadOrGhost,"target"),G.player("combat").value}
 local corpseType=value(UnitCreatureType,"target")
 contexts[6]=(corpseType=="Humanoid" or corpseType=="Undead") and true or type(corpseType)=="string" and false or nil
 local now=value(GetTime)
 contexts[7]=type(now)=="number" and X.herbAt and now-X.herbAt>=0 and now-X.herbAt<=1 or false
 contexts[8]=X.tracking()
 local flags=0;for i=1,8 do flags=flags+flag(contexts[i])*4^(i-1) end
 local power=value(UnitPowerType,"player");local mana=type(power)=="number" and power==0 or nil
 if type(power)=="number" and power~=0 then mana=false end
 packet=packet..S.bytes(flags,2)..S.bytes(flag(mana),1)
 local list=ns.features.Racials.learned();packet=packet..S.bytes(#list,1)
 for i,spec in ipairs(list) do
  local spell,rangeOK,rangeRaw,usableOK,usableRaw,manaRaw,rangeSource,usableSource=F.spell(spec,"player")
  local entry=S.managedSpells.delivery(class,spec.name)
  local code=entry and entry.id==spec.id and S.compactBindingCode(entry.key) or 0
  local presence
  if spec.name=="Find Treasure" then presence=X.tracking() else presence=active(spec.name,nil,helpful) end
  local sf=G.code(spell.usable)+G.code(spell.mana)*4+G.code(spell.ready)*16+flag(presence)*64
  local range=ns.features.RangeTracking.readRange(S.spellAPI.IsSpellInRange,spec.id,"target")
  sf=sf+G.code(range)*256
  packet=packet..S.bytes(spec.index,1)..S.bytes(spec.id,4)..S.bytes(code,2)..S.bytes(sf,2)..S.bytes(S.spellUseCode(spec.key),1)
  if i<=3 and X.tiles then local tile=X.tiles[i];tile.spellID=spec.id;tile.known=learned(spell);tile.offGlobalCooldown=spec.offGlobalCooldown==true;S.renderCooldown(tile);local same=spell.id==spec.id;ns.features.RangeTracking.render(tile.signals,spec.id,"player",same and rangeOK or nil,rangeRaw,same and usableOK or nil,usableRaw,manaRaw,rangeSource,usableSource);if tile.useKey~=spec.key then S.attachSpellUse(S.hud,tile.dial,spec.key);tile.useKey=spec.key end end
 end
 local freedom,freedomRangeOK,freedomRangeRaw,freedomUsableOK,freedomUsableRaw,freedomManaRaw,freedomRangeSource,freedomUsableSource
 if class=="PALADIN" then freedom,freedomRangeOK,freedomRangeRaw,freedomUsableOK,freedomUsableRaw,freedomManaRaw,freedomRangeSource,freedomUsableSource=F.spell(X.freedom,"player") else freedom={id=0} end
 local entry=class=="PALADIN" and F.delivery(X.freedom) or nil
 packet=packet..S.bytes(freedom.id or 0,4)..S.bytes(entry and S.compactBindingCode(entry.key) or 0,2)..S.bytes(S.spellUseCode(X.freedom.key),1)
 if X.tiles then local tile=X.tiles[4];tile.spellID=(freedom.id or 0)>0 and freedom.id or nil;tile.known=learned(freedom);tile.offGlobalCooldown=X.freedom.offGlobalCooldown==true;S.renderCooldown(tile);ns.features.RangeTracking.render(tile.signals,freedom.id or 0,"player",freedomRangeOK,freedomRangeRaw,freedomUsableOK,freedomUsableRaw,freedomManaRaw,freedomRangeSource,freedomUsableSource);if class=="PALADIN" and (freedom.id or 0)>0 and not tile.useKey then S.attachSpellUse(S.hud,tile.dial,X.freedom.key);tile.useKey=X.freedom.key end end
 local selfIdentity,hoverIdentity,playerEffects,hoverEffects
 local hoverSession,hoverGeneration=S.setupSession,S.auraGeneration
 for index,unit in ipairs(X.units) do
  -- Direct ally Freedom is scoped to a friendly player currently in our
  -- party or raid. The app also joins the exact same-tick HHB3 identity.
  local grouped=unit=="mouseover" and class=="PALADIN" and groupedMouseover()
  local covered=index<=5 or grouped
  local identity=covered and G.text(G.read(UnitGUID,1,unit),wire.identityLimit) or ""
  if index==1 then selfIdentity=identity end
  if grouped and (identity=="" or identity==selfIdentity) then grouped=false;covered=false;identity="" end
  local effects=covered and X.effects(unit) or {};local ef=0
  if unit=="player" then
   playerEffects=effects
   -- Stop only. Never turn this into evidence that an escape is usable.
   if effects.thunderRoar then ef=wire.effectsThunderRoar end
   if class=="PALADIN" and checkControlUntil and GetTime()<checkControlUntil then ef=ef+wire.effectsCheckControl end
  end
  if grouped then
   hoverIdentity=identity;ef=wire.effectsGroupedMouseover
   if value(UnitGUID,unit)==identity then hoverEffects=effects end
  end
  ef=ef+wire.packEffects(flag,effects)
  local spell,rangeOK,rangeRaw
  -- Party observations still protect an active Freedom from blessing upkeep.
  -- Current app delivery limits casts to self and a verified grouped hover.
  if class=="PALADIN" and covered then
   if unit=="player" then spell,rangeOK,rangeRaw=freedom,freedomRangeOK,freedomRangeRaw else spell,rangeOK,rangeRaw=F.spell(X.freedom,unit) end
  else spell={id=0} end
  local sf=wire.packFreedom(G.code,spell)
  local presence
  if class=="PALADIN" and covered then presence=active(X.freedom.name,unit,helpful) end
  packet=packet..S.bytes(#identity,1)..identity..S.bytes(ef,wire.effectsBytes)..S.bytes(sf,wire.freedomBytes)..S.bytes(flag(presence),1)
  if X.ranges and (freedom.id or 0)>0 then
   local painted,result=pcall(ns.features.RangeTracking.paintBoolean,X.ranges[index],rangeRaw,inRangeColor,outOfRangeColor)
   if not rangeOK or not painted or result~=true then ns.features.RangeTracking.paintColor(X.ranges[index],1,.65,0,1) end
  end
 end
 -- Freedom can happen during a heal. Its click/result must not replace the
 -- ordinary managed healing attempt or consume its eventual terminal event.
 local receipt=F.supportAttempt
 -- A binding refresh does not make an older click/result current. Retire its
 -- receipt without touching the independent heal attempt or losing the rest
 -- of this support packet after a spell/binding revision changes.
 if receipt and (receipt.revision~=revision or receipt.id~=(freedom.id or 0)) then
  F.supportAttempt=nil;receipt=nil
 end
 local identity=receipt and receipt.identity or "";local now=value(GetTime)
 local age=receipt and type(now)=="number" and math.floor(math.max(0,now-(receipt.eventAt or receipt.at))*1000) or 65535
 packet=packet..S.bytes(receipt and receipt.sequence or 0,4)..S.bytes(receipt and receipt.revision or 0,4)..S.bytes(receipt and receipt.id or 0,4)..S.bytes(receipt and receipt.kind or 0,1)..S.bytes(math.min(65535,age),2)..S.bytes(#identity,1)..identity
 local aggro=ns.features.TankAggro
 local threatSample=aggro and aggro.begin(now,tick)
 if threatSample then aggro.selected(threatSample) end
 local nearby,probe,reach=X.nearby(aggro,threatSample,contexts[5]);packet=packet..nearby
 local paladin=class=="PALADIN"
 local purify,purifyKey,purifyUse,purifyFlags=selfCleanseReading(S,G,F,paladin and purifySpec,class,X.purifyTile)
 local effects=playerEffects
 local nativeFlags=(X.nativeControl.selfMovement.ready and wire.nativeSelfMovement or 0)
  +(undead(race) and X.nativeControl.selfForsaken.ready and wire.nativeSelfForsaken or 0)
  +(hoverWitness(hoverIdentity,now) and wire.nativeMouseoverMovement or 0)
 packet=packet..S.bytes(paladin and 1 or 0,1)..S.bytes(purify.id or 0,4)..S.bytes(purifyKey,2)..S.bytes(purifyUse,1)..S.bytes(purifyFlags,1)..S.bytes(wire.packNative(flag,effects)+nativeFlags,wire.nativeBytes)
 packet=packet..S.bytes(flag(effects.debuffsComplete),1)..S.bytes(#effects.debuffs,1)
 for _,aura in ipairs(effects.debuffs) do packet=packet..S.bytes(aura.id,4)..S.bytes(aura.types,1) end
 packet=packet..optionalSupport(S,paladin,contexts[5])
 if paladin then
  local cleanse,key,use,flags,conditional=selfCleanseReading(S,G,F,cleanseSpec,class,X.cleanseTile)
  if cleanse.id==cleanseSpec.pinnedSpellID and learned(cleanse) then
   polyUse=use
   -- HHX7 accepts a learned spell without a player shortcut. Its cooldown
   -- and the independent keys for safe allies remain usable on old readers.
   if key~=0 and X.holdAnaraFire("player",effects) then key=0;conditional=false end
   local cost=ns.features.CastTracking.manaFraction
   packet=packet..S.bytes(flag(effects.magic)+(conditional and 4 or 0),1)
    ..S.bytes(cost(purify.id,purify.id==1152 and learned(purify)),1)..S.bytes(cost(cleanse.id,true),1)
    ..S.bytes(flags,1)..S.bytes(key,2)..S.bytes(use,1)..S.bytes(cleanse.id,4)
  end
 end
 -- Paint this final native witness beside the matching support stamp only
 -- after all packet assembly succeeds. A failed producer retains no new pair.
 -- A fresh login in a party has no previously prepared raid spell.
 if raidSpells[class] and (raid.spec or value(IsInGroup)==true or value(IsInRaid)==true) then
  local raidOK=pcall(prepareRaidSpell,S,G,F,class,contexts[5],now,tick)
  if not raidOK then raid.tick=nil end
 else raid.tick=nil end
 X.targetMelee(probe,reach,class)
 if threatSample then aggro.finish(threatSample) end
 local checksum=S.adler32(packet)
 if polymorph then pcall(polymorph.observe,tick,contexts[5],polyUse,checksum,now) end
 for i,p in ipairs(X.stamp or {}) do local c=math.floor(checksum/256^(i-1))%256/255;p:SetColorTexture(c,c,c,1) end
 local groupedHover=hoverEffects and {session=hoverSession,tick=tick,generation=hoverGeneration,identity=hoverIdentity,effects=hoverEffects}
 return packet..S.bytes(checksum,4),groupedHover
end
local events=CreateFrame("Frame")
-- Some clients report an empty LoC list while the stock Stunned banner
-- counts down. An event asks the reader to look, never to infer a stun.
pcall(events.RegisterEvent,events,"LOSS_OF_CONTROL_ADDED")
events:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED");events:RegisterEvent("UNIT_SPELLCAST_FAILED");events:RegisterEvent("LOOT_CLOSED");events:RegisterEvent("SPELLS_CHANGED");events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("UPDATE_MOUSEOVER_UNIT");events:RegisterEvent("GROUP_ROSTER_UPDATE")
for _,event in ipairs({"ENCOUNTER_START","ENCOUNTER_END","PLAYER_LEAVING_WORLD","ZONE_CHANGED_NEW_AREA","PLAYER_REGEN_ENABLED"}) do
 pcall(events.RegisterEvent,events,event)
end
events:SetScript("OnEvent",function(_,event,unit,cast,id)
 if event=="PLAYER_REGEN_ENABLED" then
  if encounter==3070 then encounter=nil end
  return
 end
 if event=="ENCOUNTER_START" then
  encounter=not ns.state.isSecret(unit) and type(unit)=="number" and unit>0 and unit or nil
  eclipse=encounter==3341;invalidateSupportStamp();return
 end
 if event=="ENCOUNTER_END" or event=="PLAYER_LEAVING_WORLD" or event=="ZONE_CHANGED_NEW_AREA" or event=="PLAYER_ENTERING_WORLD" then
  encounter=nil;eclipse=nil
  if event~="PLAYER_ENTERING_WORLD" then invalidateSupportStamp();return end
 end
 if event=="LOSS_OF_CONTROL_ADDED" then checkControlUntil=GetTime()+1.25;return end
 if event=="PLAYER_ENTERING_WORLD" then checkControlUntil=nil end
 if event=="UPDATE_MOUSEOVER_UNIT" or event=="GROUP_ROSTER_UPDATE" or event=="PLAYER_ENTERING_WORLD" then
  X.hoverIdentity=nil;X.hoverSettlesAt=nil;invalidateSupportStamp()
 end
 if event=="UPDATE_MOUSEOVER_UNIT" or event=="GROUP_ROSTER_UPDATE" then return end
 if event=="SPELLS_CHANGED" or event=="PLAYER_ENTERING_WORLD" then X.probeCache=nil;X.attackSlotCache=nil;return end
 if event=="LOOT_CLOSED" then X.herbAt=nil;return end
 local S=ns.state;if S.isSecret(unit) or unit~="player" or S.isSecret(id) then return end
 local name=value(S.spellAPI.GetSpellName,id)
 if name=="Cultivation" then X.herbAt=nil
 elseif event=="UNIT_SPELLCAST_SUCCEEDED" and (name=="Herb Gathering" or name=="Herbalism") then X.herbAt=value(GetTime) end
end)
