local NS,check,drain,setCombat=...
NS.OpenSearch(); drain()
local saved={shopping=NS.db.shopping,errands=NS.db.errands,journal=NS.db.journal,profiles=NS.db.transmogProfiles,
    source=NS.Transmog.Source,slots=NS.Transmog.Slots,sourceItem=NS.SourceItem}
NS.db.shopping,NS.db.errands,NS.db.journal,NS.db.transmogProfiles={},{},{},{}
local npc={id=901,name="Repair friend",purpose="Repair",zone="Test zone"}
check(NS.AddErrand(npc),"Specific NPCs can be saved as errands")
check(not NS.AddErrand({id=901,isGroup=true}),"Grouped sources cannot become ambiguous errands")
check(NS.SaveJournal(npc,"Upstairs, behind the inn."),"Personal notes save separately from database evidence")
check(NS.db.journal["npc:901"].note=="Upstairs, behind the inn.","Journal preserves plain text")
check(not NS.SaveJournal(npc,"|Hitem:1|h[spoof]|h"),"Notes reject active UI escape markup")
check(not NS.SaveJournal(npc,string.rep("x",501)),"Notes enforce their length limit")
check(NS.JournalText(npc):find("Personal note",1,true),"Journal reports are labelled as personal evidence")
local slots={[0]={sourceID=100,option=0},[1]={sourceID=101,option=1}}
local export=NS.ExportPlan("O","Test outfit",slots)
local parsed=NS.ParsePlan(export)
check(parsed and parsed.slots[0].sourceID==100 and parsed.slots[1].option==1,"Outfits round-trip source and option IDs including slot zero")
check(next(NS.db.transmogProfiles)==nil,"Parsing never saves a profile")
check(NS.ImportPlan(export),"Explicit import saves a new addon profile")
check(not NS.ImportPlan(export),"Duplicate profile names are refused without overwriting")
for _,text in ipairs({"return {}","FS2|O|41\nS:0:1:0","FS1|O|41\nS:0:1:0\nS:0:2:0",
    "FS1|O|41\nS:64:1:0","FS1|O|41\nS:0:0:0","FS1|O|41\nS:0:1:256",
    "FS1|P|41\nI:1:0","FS1|P|41\nI:1:10000","FS1|P|41\nI:1:1\nI:1:2",
    "FS1|P|41\nE:0","FS1|P|7c\nI:1:1",string.rep("x",16001)}) do
    check(NS.ParsePlan(text)==nil,"Reject malformed or oversized share data")
end
NS.db.shopping[55]={id=55,name="Bread",quantity=3}
local planText=NS.ExportPlan("P","Town trip")
check(not planText:find("Upstairs",1,true),"Shared plans omit private journal notes")
NS.db.shopping[55].quantity=5
check(NS.ImportPlan(planText) and NS.db.shopping[55].quantity==5,"Plan merging never reduces existing quantities")
local before=NS.db.shopping
for id=1,100 do NS.db.shopping[id]={id=id,name="Item",quantity=1} end
check(not NS.ImportPlan("FS1|P|41\nI:1000:1") and NS.db.shopping==before and not NS.db.shopping[1000],"Oversized merges fail atomically")
NS.db.shopping={}
NS.Transmog.Slots=function() return {{slot=0,name="Head"},{slot=1,name="Chest"},{slot=2,name="Feet"}} end
NS.Transmog.Source=function(id)
    if id==100 then return {name="Owned",itemID=55,collected=true,collectionKnown=true,usable=true} end
    if id==101 then return {name="Missing",itemID=56,collected=false,collectionKnown=true,usable=false,reason="Wrong class"} end
    return {name="Unknown",itemID=57,collected=false,collectionKnown=false}
end
NS.SourceItem=function(id) return {id=id,vendors={901},npcDrops={},questRewards={}} end
local checklist=NS.LookChecklist({[0]={sourceID=100},[1]={sourceID=101},[2]={sourceID=102}})
check(checklist[1].owned and checklist[2].missing and not checklist[3].missing,"Look checklist distinguishes owned, missing and unknown")
check(checklist[2].detail:find("Wrong class",1,true),"Checklist retains character restrictions")
check(NS.AddMissingLook(checklist)==1 and NS.db.shopping[56] and not NS.db.shopping[55] and not NS.db.shopping[57],"Only confirmed missing items enter Shopping")
check(NS.AddMissingLook(checklist)==0 and NS.db.shopping[56].quantity==1,"Repeated checklist actions do not duplicate quantities")
NS.Transmog.Source,NS.Transmog.Slots,NS.SourceItem=saved.source,saved.slots,saved.sourceItem

local oldAlternatives=NS.AlternativeSources
NS.AlternativeSources=function(id,preference)
    local r={id=901,npcID=901,itemID=id,contextType="item",displayName="Bread",displayPurpose="Vendor - Repair friend",name="Repair friend",zone="Test zone"}
    return preference=="quest" and {} or {r},{[NS.Key(r)]={rank=3}}
end
NS.ShowAlternatives(55); drain()
check(NS.ui.plannerPanel:IsShown() and NS.ui.plannerRows[1].entry.record.itemID==55,"Alternative-source comparison renders selectable sources")
NS.ui.plannerActions[3].scripts.OnClick(); drain()
check(not NS.ui.plannerRows[1]:IsShown() and NS.ui.plannerStatus:GetText():find("No sources",1,true),"An empty source preference explains the missing matches")
NS.AlternativeSources=oldAlternatives
NS.ShowRequirements(npc); drain()
check(NS.ui.plannerBox:GetText():find("availability",1,true),"Requirements panel labels unverified availability")
NS.ShowLookPlan(slots); drain()
check(NS.ui.plannerRows[1].entry and NS.ui.plannerActions[1]:IsShown(),"Complete-this-look exposes checklist actions")
NS.ShowShare("P"); check(NS.ParsePlan(NS.ui.plannerBox:GetText())~=nil,"Share UI produces a valid portable plan")
NS.ShowImport(); NS.ui.plannerBox:SetText(NS.ExportPlan("O","Draft new look",slots))
NS.ui.plannerActions[1].scripts.OnClick()
NS.ui.transmog.dirty=true
NS.ui.plannerActions[2].scripts.OnClick()
check(NS.ui.plannerPanel:IsShown() and NS.ui.plannerStatus:GetText():find("revert",1,true),"Outfit preview cannot replace an unsaved wardrobe draft")
NS.ui.transmog.dirty=false
NS.ui.plannerActions[2].scripts.OnClick(); drain()
check(not NS.ui.plannerPanel:IsShown() and NS.ui.transmogPanel:IsShown() and NS.ui.transmog.draft[0].sourceID==100 and NS.ui.transmog.dirty,"Outfit inspection creates an unsaved private wardrobe preview")
NS.OpenSearch(); drain()

NS.ShowPlanner()
check(NS.ui.plannerPanel:IsShown() and NS.ui.plannerRows[1].entry.name=="Active filters","Tools menu exposes connected features")
NS.db.settings.factionOnly,NS.db.settings.sameZone,NS.db.settings.knownOnly,NS.db.settings.sourceFilter=true,true,true,"vendors"
NS.ShowFilters(); check(#NS.ActiveFilters()==4,"Every restrictive search filter is exposed")
NS.ui.plannerRows[1].scripts.OnClick(); drain()
check(not NS.db.settings.factionOnly and #NS.ActiveFilters()==3,"Clicking a filter removes only that filter")
NS.ui.plannerActions[1].scripts.OnClick(); drain()
check(#NS.ActiveFilters()==0,"Clear filters removes all restrictions")
NS.ShowImport(); NS.ui.plannerBox:SetText("FS1|P|41\nI:81:2")
NS.ui.plannerActions[3].scripts.OnClick()
check(not NS.db.shopping[81],"UI import cannot save before preview")
NS.ui.plannerActions[1].scripts.OnClick(); NS.ui.plannerBox:SetText("FS1|P|41\nI:82:2")
NS.ui.plannerActions[3].scripts.OnClick()
check(not NS.db.shopping[82],"Editing import text invalidates the previous preview")
NS.ui.plannerActions[1].scripts.OnClick(); NS.ui.plannerActions[3].scripts.OnClick()
check(NS.db.shopping[82] and NS.db.shopping[82].quantity==2,"Validated UI preview can be explicitly saved")
NS.ShowJournal(npc); NS.ui.plannerBox:SetText("Basement")
NS.ui.plannerActions[1].scripts.OnClick()
check(NS.db.journal["npc:901"].note=="Basement","Journal editor connects to addon-only persistence")
NS.ShowErrands(); check(NS.ui.plannerRows[1].entry.entry.id==901,"Errands UI lists saved NPC stops")
NS.ui.plannerRows[1].scripts.OnClick()
NS.ui.plannerActions[1].scripts.OnClick()
check(NS.db.errands[901].done,"Errands require a manual completion action")

NS.ui.plannerPanel:Hide(); NS.searchHistory={}
NS.Refresh(); drain()
local hoverCompleted=false
NS.ui.searchPending=true; NS.ui.pendingSearchKey=NS.ui.completedSearchKey
NS.RunWork("search",function() coroutine.yield() end,function() hoverCompleted=true; NS.ui.searchPending=false end)
NS.HoldResultOrder(); drain()
check(hoverCompleted and not NS.ui.searchPending,"Hovering does not cancel an explicitly requested search")
local hoverRefresh=NS.Refresh
local hoverCalls=0
NS.Refresh=function() hoverCalls=hoverCalls+1 end
local hoverTooltip=GameTooltip
GameTooltip={Hide=function() end}
NS.ui.refreshWhenUnhover=true; NS.ui.rows[1].scripts.OnLeave()
GameTooltip=hoverTooltip
check(hoverCalls==0,"Leaving results never starts another search")
NS.Refresh=hoverRefresh
NS.ui.resultsHovered=false; NS.ui.refreshWhenUnhover=false
NS.OpenSavedSearch("npc","first-query"); drain()
NS.ui.page=2; NS.ui.expanded={example=true}; NS.db.settings.sourceFilter="vendors"
NS.OpenSavedSearch("item","second-query"); drain(); NS.BackSearch(); drain()
check(NS.ui.search:GetText()=="first-query" and NS.db.settings.searchMode=="npc" and NS.db.settings.sourceFilter=="vendors" and NS.ui.expanded.example,"Back restores query, mode, filters and expanded groups")
local source={[1]={name="Meat Vendor"},[2]={name="Armor Vendor"},[3]={name="Innkeeper"}}
local checks=0
local function Match(query)
    local result
    NS.RunWork("testIndex",function()
        result=NS.MatchKeys("npc",source,query,function(r) return r.name end,function(r) checks=checks+1; return r.name:lower():find(query,1,true) end)
    end,function() end); drain(); return result
end
NS.InvalidateSearch()
check(#Match("vendor")==2,"Name and service index preserves substring matches")
local count=checks; check(#Match("vendor")==2 and checks==count,"Repeated matching reuses the bounded cache")
check(#Match("1")==1 and checks==count,"ID lookup bypasses text scanning")
source[4]={name="Food vendor"}; NS.InvalidateSearch()
check(#Match("vendor")==3,"Data invalidation prevents stale cached matches")
source[1].name="Changed"; NS.InvalidateSearch()
check(#Match("meat")==0,"Updated names rebuild search indexes")

local originalDB,originalItems,originalReady=LibQuestieDB,NS.items,NS.itemReady
local lookups,scans=0,0
LibQuestieDB={Item={GetAllIds=function() scans=scans+1; return {} end,GetAll=function(id,fields)
    lookups=lookups+1; local values={}; for i,field in ipairs(fields) do
        values[i]=field=="name" and "Exact item" or {}
        if field=="startQuest" then values[i]=nil end
    end; return values
end}}
NS.items,NS.itemReady={},false
local exact=NS.FindSources("987654","item",{origin=NS.PlayerOrigin()})
check(#exact>0 and exact[1].itemID==987654 and scans==0 and lookups==1,"Exact item IDs fetch directly before the full catalogue is ready")
LibQuestieDB,NS.items,NS.itemReady=originalDB,originalItems,originalReady

local oldNPC,oldVendors,oldOrigin,oldEvidence,oldWorld,oldDistance,oldCan=NS.SourceNPC,NS.ShoppingVendors,NS.PlayerOrigin,NS.GetEvidence,NS.WorldPosition,NS.DistanceTo,NS.CanNavigate
NS.SourceNPC=function() return npc end
NS.ShoppingVendors=function() return {npc} end
NS.PlayerOrigin=function() return {mapID=1,x=0,y=0} end
NS.GetEvidence=function() return {{mapID=1,x=0.1,y=0.1}} end
NS.WorldPosition=function() return {} end
NS.DistanceTo=function() return 10 end
NS.CanNavigate=function() return true end
NS.db.shopping={[55]={id=55,name="Bread",quantity=1}}
NS.db.errands={[901]={id=901,name="Repair friend",purpose="Repair",done=false}}
local route=NS.ComputeShoppingRoute()
check(#route.stops==1 and #route.stops[1].items==2,"A combined stop satisfies both a shopping item and an errand")
NS.shoppingRoute={plan=route,index=1}; NS.NextShoppingStop(true)
check(NS.db.shopping[55].done and NS.db.errands[901].done,"Manual stop completion marks shopping and errands together")
NS.SourceNPC,NS.ShoppingVendors,NS.PlayerOrigin,NS.GetEvidence,NS.WorldPosition,NS.DistanceTo,NS.CanNavigate=oldNPC,oldVendors,oldOrigin,oldEvidence,oldWorld,oldDistance,oldCan

setCombat(true)
check(not NS.SaveJournal(npc,"combat") and not NS.AddErrand(npc) and not NS.ImportPlan(planText),"Planner writes and imports are blocked during combat")
setCombat(false)
NS.db.shopping,NS.db.errands,NS.db.journal,NS.db.transmogProfiles=saved.shopping,saved.errands,saved.journal,saved.profiles
NS.shoppingPlan,NS.shoppingRoute=nil,nil
NS.db.settings.sourceFilter,NS.db.settings.factionOnly,NS.db.settings.sameZone,NS.db.settings.knownOnly="all",true,false,false
NS.Close(); NS.InvalidateSearch()
