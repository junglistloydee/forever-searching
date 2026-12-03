local NS,check,drain,setCombat,event=...
local F=NS.Farming
local oldDB,oldRoutes=LibQuestieDB,NS.db.farmingRoutes
local oldPin,oldCan,oldOrigin,oldWaypoint=NS.Pin,NS.CanNavigate,NS.PlayerOrigin,C_Map.GetUserWaypoint
local points={{mapID=1,x=.2,y=.2,name="Copper Vein",objectID=10,itemID=2770,source="database"},
    {mapID=1,x=.7,y=.7,name="Copper Vein",source="manual"}, {mapID=1,x=.4,y=.4,name="Copper Vein",source="imported"}}
local route={name="Copper loop",kind="mining",loop=true,points=points}
NS.db.farmingRoutes={}
local valid=F.Validate(route)
check(valid and #valid.points==3 and valid.points[1]~=points[1],"Route validation creates an independent snapshot")
local id=F.Save(route)
check(id and NS.db.farmingRoutes[id].name==route.name,"Saved farming routes use addon-local storage")
F.Init(); check(NS.db.farmingRoutes[id].name==route.name,"Reinitialization preserves saved routes")
check(not F.Save(route),"New saves do not overwrite a duplicate route name")
valid.name="Updated copper"; check(F.Save(valid,id)==id,"Explicit save updates the selected route")
check(not F.Validate({name="bad|Hlink",kind="mining",loop=true,points=points}),"Route names reject WoW link escapes")
local draft={name="Draft",kind="herbs",loop=true,points={}}
check(F.Add(draft,points[1]) and not F.Add(draft,points[1]),"Duplicate positions are not added twice")
check(not F.Add(draft,{mapID=2,x=.2,y=.2,name="Other map"}),"Routes cannot silently connect different maps")
check(not F.Add(draft,{mapID=1,x=0/0,y=.2,name="Bad"}),"NaN positions are rejected")
local sparse={name="Sparse",kind="mining",loop=true,points={[1]=points[1],[3]=points[2]}}
check(not F.Validate(sparse),"Sparse checkpoint lists cannot truncate a saved route")
local ordered=F.Order(route,{mapID=1,x=0,y=0})
check(ordered.points[1].x==.2 and ordered.points[2].x==.4 and points[2].x==.7,"Proximity ordering is nearest-next and preserves the original draft")
check(not F.Order(route,{mapID=2,x=0,y=0}),"Ordering requires a comparable map")
local exported=F.Export(route)
local imported=F.Parse(exported)
check(imported and #imported.points==3 and imported.points[1].source=="imported" and imported.points[1].objectID==10,"Export/import preserves points and IDs but labels imported evidence unverified")
check(F.Export(imported)==exported,"Farming routes round-trip as deterministic plain data")
for _,bad in ipairs({"return bad()",exported:gsub("FSF1","FSF9",1),exported.."\n/run bad",exported:gsub(":200000:",":1000001:",1),string.rep("x",16001),exported.."\n\n"}) do check(not F.Parse(bad),"Malformed or oversized farming imports are rejected") end
local one=exported:match("\n([^\n]+)")
local header=exported:match("^[^\n]+")
check(not F.Parse(header.."\n"..string.rep(one.."\n",101)),"Import count is bounded even when points are duplicates")
check(#F.Parse(header.."\n"..one.."\n"..one).points==1,"Import preview deduplicates positions")
local pins=0
NS.CanNavigate=function(p) return NS.ValidPosition(p) and p.mapID==1 end
NS.Pin=function(record,point,owner) pins=pins+1; check(owner==NS.farmingRoute,"Farming waypoint identifies its navigation owner"); return true end
check(F.Start(route) and pins==1 and NS.farmingRoute.index==1,"Starting pins only the first point")
local active=NS.farmingRoute
check(active.route.points[1]~=points[1],"Active navigation does not share mutable draft points")
F.Advance(); check(active.index==2 and pins==2,"Next advances only on an explicit action")
F.Advance(); F.Advance(); check(active.index==1,"Looping wraps on an explicit Next click")
setCombat(true)
check(not F.Advance() and not F.Save(route) and not F.Delete(id),"Combat blocks route advancement and saved-route writes")
setCombat(false)
NS.StopNavigation(); check(not NS.farmingRoute,"Stopping navigation clears farming ownership")
local once=F.Validate(route); once.loop=false
F.Start(once); F.Advance(); F.Advance(); F.Advance(); check(not NS.farmingRoute,"One-way routes finish after their final point")
NS.Pin=oldPin; NS.CanNavigate=oldCan
-- Exercise real waypoint ownership and arrow controls with native read/write stubs.
local mapCan,mapSet=C_Map.CanSetUserWaypointOnMap,C_Map.SetUserWaypoint
local activePin
C_Map.CanSetUserWaypointOnMap=function() return true end
C_Map.SetUserWaypoint=function(p) activePin=p end
C_Map.GetUserWaypoint=function() return activePin end
NS.CanNavigate=function(p) return NS.ValidPosition(p) end
check(F.Start(route) and NS.navigation and NS.farmingRoute,"Real pin integration retains the farming route owner")
NS.navigationFrame.nextStop.scripts.OnClick()
check(NS.farmingRoute.index==2 and NS.navigationFrame.heading:GetText():find("FARMING",1,true),"Arrow Next spot advances and displays farming progress")
local index=NS.farmingRoute.index
C_Map.SetUserWaypoint=function() error("Unavailable") end
check(not F.Advance() and NS.farmingRoute.index==index,"A failed waypoint does not consume a checkpoint")
C_Map.SetUserWaypoint=function(p) activePin=p end
NS.Pin({name="Other destination"},{mapID=1,x=.8,y=.8,label="Explicit waypoint"})
check(not NS.farmingRoute,"Another explicit destination ends farming ownership")
C_Map.CanSetUserWaypointOnMap,C_Map.SetUserWaypoint,C_Map.GetUserWaypoint=mapCan,mapSet,oldWaypoint
NS.CanNavigate=oldCan; NS.StopNavigation()
-- Query only the supported public item/object fields, never mutate providers.
local objectNames={[10]="Copper Vein",[11]="Copper Deposit",[12]="Peacebloom",[13]="Copper Chest"}
local spawns={[10]={[50]={{20,20},{20,20},{40,40,99},{0,0},{110,20}},[51]={{10,10}}},[11]={[50]={{30,30}}},[12]={[50]={{50,50}}},[13]={[50]={{60,60}}}}
LibQuestieDB={RequireContract=function(v) return v==4 end,flavor={expansion="Forever"},
    Support={Get=function() return {private={areaIdToUiMapId={[50]=1,[51]=2}}} end},
    Item={GetAll=function(item,fields)
        check(fields[1]=="name" and fields[2]=="objectDrops","Farming requests only names and object loot relationships")
        if item==2770 then return {"Copper Ore",{10}} elseif item==2447 then return {"Peacebloom"} end
    end},
    Object={GetAllIds=function() return {10,11,12,13} end,Get=function(id,field) return objectNames[id] end,
        GetAll=function(id,fields) return {objectNames[id],spawns[id]} end}}
local nodes,message=F.FindNodes("mining","Copper",1)
check(#nodes==2 and nodes[1].source=="database" and nodes[2].source=="matched","Database links and unverified name matches are clearly distinguished")
check(nodes[1].x==.2 and nodes[2].x==.3,"Object coordinates use Forever area maps and percentage conversion once")
check(message:find("3 phased/invalid",1,true),"Phased, sentinel and invalid coordinates are excluded")
check(#F.FindNodes("herbs","Peacebloom",1)==1,"Herb materials can find exact-name node candidates")
check(#F.FindNodes("mining","2770",2)==1,"Exact item lookup supports another explicitly selected map")
check(#F.FindNodes("mining","unknown",1)==0,"Unknown materials never invent locations")
check(not F.FindNodes("mining","-1",1),"Invalid numeric material IDs are rejected")
LibQuestieDB.flavor.expansion="Vanilla"; check(not F.FindNodes("mining","",1),"Non-Forever databases are refused")
LibQuestieDB.flavor.expansion="Forever"
NS.PlayerOrigin=function() return {mapID=1,x=.1,y=.1} end
NS.OpenSearch(); NS.ShowFarmingPage()
check(NS.ui.farmingPanel:IsShown() and not NS.ui.searchPage:IsShown() and not NS.ui.transmogPanel:IsShown(),"Farming is an exclusive third tab")
NS.LoadFarmDraft({name="New farming route",kind="mining",loop=true,points={}})
local ui=NS.ui.farming
ui.query:SetText("Copper"); ui.find.scripts.OnClick(); drain()
check(#ui.nodes==2 and not ui.busy,"Farming UI publishes a completed node search")
ui.nodeRows[1].scripts.OnClick(); check(#ui.draft.points==1,"Clicking a node adds it to the draft")
ui.addHere.scripts.OnClick(); check(#ui.draft.points==2,"Manual recording adds the player's position")
ui.name:SetText("UI route"); ui.save.scripts.OnClick(); check(ui.savedID and NS.db.farmingRoutes[ui.savedID].name=="UI route","UI saves the named draft")
NS.ShowFarmImport(); NS.ui.plannerBox:SetText(exported)
local before=0; for _ in pairs(NS.db.farmingRoutes) do before=before+1 end
NS.ui.plannerActions[2].scripts.OnClick()
local after=0; for _ in pairs(NS.db.farmingRoutes) do after=after+1 end
check(after==before,"Import cannot save before preview")
NS.ui.plannerActions[1].scripts.OnClick(); NS.ui.plannerBox:SetText(exported.."x"); NS.ui.plannerActions[2].scripts.OnClick()
check(NS.ui.plannerStatus:GetText():find("Preview",1,true),"Editing imported text invalidates its preview")
NS.ui.plannerBox:SetText(exported); NS.ui.plannerActions[1].scripts.OnClick(); NS.ui.plannerActions[2].scripts.OnClick()
check(ui.draft.name=="Copper loop" and ui.draft.points[1].source=="imported","Previewed import saves as a distinct route and loads its draft")
NS.ui.transmog.searchTab.scripts.OnClick(); check(not NS.ui.farmingPanel:IsShown() and NS.ui.searchPage:IsShown(),"Switching back to search hides farming")
NS.ShowFarmingPage(); NS.ui.transmog.transmogTab.scripts.OnClick(); check(not NS.ui.farmingPanel:IsShown() and NS.ui.transmogPanel:IsShown(),"Wardrobe and farming do not overlap")
NS.ShowFarmingPage()
local oldFind=F.FindNodes
F.FindNodes=function() coroutine.yield(); error("Closed farming job resumed") end
ui.find.scripts.OnClick(); NS.Close(); drain()
check(not ui.busy,"Closing cancels farming work without late publication")
NS.OpenSearch(); NS.ShowFarmingPage(); ui.find.scripts.OnClick()
setCombat(true); event("PLAYER_REGEN_DISABLED"); drain()
check(not NS.ui:IsShown() and not ui.busy,"Combat hides the farming screen and cancels its worker")
setCombat(false); event("PLAYER_REGEN_ENABLED")
check(not NS.ui:IsShown(),"Leaving combat does not reopen farming")
F.FindNodes=oldFind
LibQuestieDB,NS.db.farmingRoutes=oldDB,oldRoutes
NS.Pin,NS.CanNavigate,NS.PlayerOrigin,C_Map.GetUserWaypoint=oldPin,oldCan,oldOrigin,oldWaypoint
NS.StopNavigation(); NS.Close()
