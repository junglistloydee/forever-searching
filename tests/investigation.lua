local NS,check,drain,setCombat=...
NS.OpenSearch(); drain()
local saved={npc=NS.SourceNPC,evidence=NS.GetEvidence,origin=NS.PlayerOrigin,map=C_Map,point=UiMapPoint,facing=GetPlayerFacing,
    visits=NS.db.investigationVisits,paths=NS.db.entrancePaths,stock=NS.db.vendorStock,journal=NS.db.journal,vendors=NS.vendorItems,db=LibQuestieDB}
NS.db.investigationVisits,NS.db.entrancePaths,NS.db.vendorStock,NS.db.journal={},{},{},{}
local npc={id=321,name="Cave vendor",source="QuestieDB",zone="Test",purpose="Vendor"}
NS.SourceNPC=function(id) return id==321 and npc or nil end
local px,py=0.2,0.2
NS.PlayerOrigin=function() return {mapID=1,x=px,y=py,width=1000,height=1000} end
local pin,writes,failPin=nil,0,false
local function vector(x,y) return {GetXY=function() return x,y end} end
C_Map={GetMapInfo=function(id) return {name="Map "..id} end,GetBestMapForUnit=function() return 1 end,
    CanSetUserWaypointOnMap=function(id) return id==1 end,
    SetUserWaypoint=function(p) if failPin then error("unavailable") end; writes=writes+1; pin={uiMapID=p.mapID,position=vector(p.x,p.y)} end,
    GetUserWaypoint=function() return pin end}
UiMapPoint={CreateFromCoordinates=function(map,x,y) return {mapID=map,x=x,y=y} end}
GetPlayerFacing=function() return 0 end
local reports={
    {kind="interaction",source="Interaction confirmed",seen=time()-10,mapID=1,x=0.2,y=0.2,navigable=true,label="Observed"},
    {kind="database",source="QuestieDB spawn",mapID=1,x=0.8,y=0.8,navigable=true,label="Database"},
    {kind="database",source="QuestieDB spawn",mapID=1,x=0.1,y=0.1,phase=2,navigable=false,label="Phased"}}
NS.GetEvidence=function() return reports end
check(NS.InvestigationNPC({contextType="item",npcID=321,locationRecord=npc}).id==321,"Item source resolves to its NPC for investigation")
check(not NS.InvestigationNPC({id=321,isGroup=true}),"Ambiguous grouped results cannot be investigated as NPCs")
local case=NS.DetectiveCase(npc)
check(case.suggestion.report.kind=="interaction","Detective prioritises positive interaction evidence")
local sightings=NS.db.sightings
check(NS.RecordInvestigationVisit(npc),"Manual nearby checks are recorded")
check(NS.db.sightings==sightings and not NS.db.sightings[321],"Manual checks never become positive sighting evidence")
case=NS.DetectiveCase(npc)
check(case.suggestion.report.x==0.8,"An unchecked usable location is suggested after checking the old interaction location")
reports[1].seen=time()+1
check(NS.DetectiveCase(npc).suggestion.report.kind=="interaction","New positive evidence supersedes an older failed visit")
reports[1].seen=time()-10
for _=1,25 do NS.RecordInvestigationVisit(npc) end
check(#NS.db.investigationVisits[321]==20,"Investigation history stays bounded")
local origin=NS.PlayerOrigin; NS.PlayerOrigin=function() return nil end
check(not NS.RecordInvestigationVisit(npc) and not NS.AddEntranceCheckpoint(npc,"Entrance"),"Unavailable positions cannot create visits or checkpoints")
NS.PlayerOrigin=origin
check(NS.AddEntranceCheckpoint(npc,"Enter the cave"),"Checkpoint records the player's current position")
px,py=0.3,0.3
check(NS.AddEntranceCheckpoint(npc,"Turn left, then upstairs"),"Approach stores ordered human instructions")
check(not NS.AddEntranceCheckpoint(npc,"|Hitem:1|h[bad]|h") and not NS.AddEntranceCheckpoint(npc,string.rep("x",161)),"Checkpoint instructions reject UI markup and oversized text")
check(NS.EditEntranceCheckpoint(npc,2,"Take the stairs") and NS.db.entrancePaths[321][2].x==0.3,"Editing instructions preserves recorded coordinates")
check(NS.EditEntranceCheckpoint(npc,2,nil,-1) and NS.db.entrancePaths[321][1].note=="Take the stairs","Checkpoints can be reordered")
NS.EditEntranceCheckpoint(npc,1,nil,1)
check(not NS.EditEntranceCheckpoint(npc,1,nil,-1),"Reordering cannot move outside the path")
local text=NS.ExportEntrance(npc)
local parsed=NS.ParseEntrance(text,321)
check(parsed and #parsed==2 and parsed[1].note=="Enter the cave" and parsed[2].x==0.3,"Approaches round-trip coordinates and instructions")
check(not NS.ImportEntrance(npc,text),"Imports do not overwrite existing approaches")
for _,bad in ipairs({"return {}","FSG1:322\n1:1:1:41","FSG1:321\n0:1:1:41","FSG1:321\n1:1000001:1:41",
    "FSG1:321\n1:1:1:7c","FSG1:321\n1:1:1:0a","FSG1:321\n1:1:1:1","FSG1:321\n"..string.rep("1:1:1:41\n",13),string.rep("x",6001)}) do
    check(not NS.ParseEntrance(bad,321),"Malformed, wrong-NPC and oversized approaches are rejected")
end
NS.db.entrancePaths[321]=nil
check(NS.ImportEntrance(npc,text) and NS.db.entrancePaths[321][1].origin=="imported","Valid imports remain labelled as unverified guidance")
local before=writes
check(NS.StartEntranceGuidance(npc) and writes==before+1 and NS.entranceGuidance.index==1,"Starting guidance places only the first checkpoint")
NS.UpdateNavigation()
check(NS.navigationFrame.nextStop.label:GetText()=="Next checkpoint","Arrow exposes a manual Next checkpoint action")
NS.UpdateNavigation(); NS.UpdateNavigation()
check(writes==before+1 and NS.entranceGuidance.index==1,"Arrival and updates never advance checkpoints automatically")
NS.db.entrancePaths[321][2].note="Changed after start"
NS.navigationFrame.nextStop.scripts.OnClick()
check(NS.entranceGuidance.index==2 and NS.navigation.name=="Take the stairs","Active guidance uses a stable snapshot of instructions")
NS.navigationFrame.nextStop.scripts.OnClick()
check(not NS.entranceGuidance and not NS.navigation,"Final manual Next finishes guidance")
NS.StartEntranceGuidance(npc)
NS.Pin(npc,{mapID=1,x=0.6,y=0.6,label="Different target"})
check(not NS.entranceGuidance,"A different waypoint cancels entrance guidance ownership")
NS.db.entrancePaths[321][2].mapID=2; before=writes
check(not NS.StartEntranceGuidance(npc) and writes==before,"Unusable checkpoints are rejected before any waypoint changes")
NS.db.entrancePaths[321][2].mapID=1
failPin=true; check(not NS.StartEntranceGuidance(npc) and not NS.entranceGuidance,"Failed waypoint placement does not leave active guidance"); failPin=false

NS.db.vendorStock[321]={seen=time(),actor="PRIVATE_PLAYER",items={[7]={},[8]={}}}
NS.db.journal["npc:321"]={note="PRIVATE_NOTE",updated=time(),name=npc.name}
NS.vendorItems={[321]={[7]=true,[8]=true,[9]=true}}
LibQuestieDB={Item={GetAll=function(id) return {{id==8 and 999 or 321}} end}}
local report=NS.DiscrepancyReport(npc)
check(report:find("outside recorded spawn areas",1,true),"Report identifies a location difference without claiming database error")
check(report:find("Item #8: observed; not listed",1,true),"Vendor report compares observations with database vendor relationships")
check(report:find("Item #9: listed by database; not in",1,true),"Missing snapshot items are labelled without claiming removal")
check(report:find("not absence evidence",1,true) and report:find("not proof",1,true),"Discrepancy report retains uncertainty and evidence distinctions")
check(not report:find("PRIVATE_PLAYER",1,true) and not report:find("PRIVATE_NOTE",1,true),"Exportable reports exclude player names and private journal notes")
LibQuestieDB=nil
check(NS.DiscrepancyReport(npc):find("comparison unavailable",1,true),"Reports distinguish unavailable database data from discrepancies")

NS.ShowDetective(npc); drain()
check(NS.ui.plannerRows[1].entry.report and NS.ui.plannerActions[2].label:GetText()=="I checked here","Detective UI exposes evidence and manual checks")
NS.ui.plannerActions[4].scripts.OnClick(); drain()
check(not NS.db.investigationVisits[321],"Clearing checks only removes the manual visit history")
NS.ShowEntranceEditor(npc,1); NS.ui.plannerBox:SetText("Use the left door"); NS.ui.plannerActions[1].scripts.OnClick()
check(NS.db.entrancePaths[321][1].note=="Use the left door","Checkpoint editor saves plain-text instructions")
NS.db.entrancePaths[321]=nil
NS.ShowEntranceTransfer(npc,true); NS.ui.plannerBox:SetText(text); NS.ui.plannerActions[2].scripts.OnClick()
check(not NS.db.entrancePaths[321],"UI approach import requires preview")
NS.ui.plannerActions[1].scripts.OnClick(); NS.ui.plannerBox:SetText(text.."\n1:1:1:41"); NS.ui.plannerActions[2].scripts.OnClick()
check(not NS.db.entrancePaths[321],"Changed import text invalidates the prior approach preview")
NS.ui.plannerActions[1].scripts.OnClick(); NS.ui.plannerActions[2].scripts.OnClick()
check(#NS.db.entrancePaths[321]==3,"Explicitly reviewed approach import saves to addon data")
NS.ShowDiscrepancy(npc); drain()
check(NS.ui.plannerBox:GetText():find("discrepancy review",1,true),"Review UI presents editable report text for manual copying")
setCombat(true); before=writes
check(not NS.RecordInvestigationVisit(npc) and not NS.AddEntranceCheckpoint(npc,"test") and not NS.ImportEntrance(npc,text) and not NS.StartEntranceGuidance(npc),"All new writes and navigation actions are blocked in combat")
check(writes==before,"Combat actions cannot change a waypoint")
setCombat(false)
NS.StopNavigation(); NS.Close()
NS.SourceNPC,NS.GetEvidence,NS.PlayerOrigin,C_Map,UiMapPoint,GetPlayerFacing=saved.npc,saved.evidence,saved.origin,saved.map,saved.point,saved.facing
NS.db.investigationVisits,NS.db.entrancePaths,NS.db.vendorStock,NS.db.journal,NS.vendorItems,LibQuestieDB=saved.visits,saved.paths,saved.stock,saved.journal,saved.vendors,saved.db
