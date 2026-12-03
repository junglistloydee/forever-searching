local NS,check,drain,event=...
local source,other={}, {[1]={name="Unrelated quest"}}
for id=1,1000 do source[id]={name="Common vendor "..id} end
source[1000].name="Common vendor zephyr"
local reads,checks=0,0
local function Match(kind,records,query)
    local result
    NS.RunWork("indexTest",function()
        result=NS.MatchKeys(kind,records,query,function(r)
            reads=reads+1
            return kind=="item" and NS.ItemSearchText(r) or r.name
        end,function(r)
            checks=checks+1
            return kind=="item" and NS.ItemMatches(r,query) or kind~="item" and r.name:lower():find(query,1,true)
        end)
    end,function() end)
    drain(); return result
end
NS.InvalidateSearch()
check(#Match("npc",source,"common vendor zephyr")==1 and checks==1,"Rarest fragment checks one candidate rather than 1000 common prefixes")
local before=reads
Match("npc",source,"vendor zephyr")
check(reads==before,"Different queries reuse the same text index")
Match("quest",other,"unrelated")
local beforeChecks=checks
source[1000].name="Common vendor renamed"; NS.InvalidateSearch(source,1000)
check(#Match("quest",other,"unrelated")==1 and checks==beforeChecks,"NPC edits preserve unrelated cached quest matches")
before=reads
check(#Match("npc",source,"zephyr")==0 and reads==before+1,"One renamed record updates only one index entry and removes old tokens")
check(#Match("npc",source,"renamed")==1,"Updated record remains searchable")
source[1000]=nil; NS.InvalidateSearch(source,1000)
check(#Match("npc",source,"renamed")==0,"Deleted records leave no searchable postings")
source[1001]={name="Common vendor zephyr"}; NS.InvalidateSearch(source,1001)
check(#Match("npc",source,"zephyr")==1,"New records join the existing index")
check(#Match("npc",source,"co")==1000,"Short queries retain full matching semantics")
local items={[1]={id=1,name="Red potion",typeText="consumable",tooltipText="restores health"},
    [2]={id=2,name="Blue potion",typeText="consumable",tooltipText="restores mana"},
    [3]={id=3,name="Which Sword",typeText="weapon",tooltipText=""}}
check(#Match("item",items,"potion that restores health")==1,"Item index respects meaningful words and ignored stop words")
check(#Match("item",items,"which")==1,"Stop-word-only queries still match literal names")
check(#Match("item",items,"2")==1,"Item ID lookup bypasses description indexing")
items[1].tooltipText="restores energy"; NS.InvalidateSearch(items,1)
check(#Match("item",items,"restores health")==0 and #Match("item",items,"restores energy")==1,"Changed descriptions remove old matches and add new ones")
local generation=NS.searchGeneration
event("GET_ITEM_INFO_RECEIVED",999999999)
check(NS.searchGeneration==generation,"Unrelated item-data events leave all search caches intact")
NS.InvalidateSearch(source)
NS.RunWork("indexTest",function() NS.MatchKeys("npc",source,"common",function(r) return r.name end,function() return true end) end,function() error("Cancelled index published") end)
NS.CancelWork("indexTest"); drain()
check(#Match("npc",source,"common")==1000,"Cancelled index construction cannot publish an incomplete index")
-- Incremental rebuild cancellation must not leave partial postings behind.
source[1001].name=string.rep("replaced ",200).."replacement"
NS.InvalidateSearch(source,1001)
NS.RunWork("indexTest",function() NS.MatchKeys("npc",source,"replacement",function(r) return r.name end,function(r) return r.name:find("replacement",1,true) end) end,function() end)
NS.CancelWork("indexTest"); drain()
check(#Match("npc",source,"replacement")==1 and #Match("npc",source,"zephyr")==0,"Cancelled incremental updates recover complete postings")
-- A real item-data event refreshes just the changed description.
local savedItems,savedItemAPI,savedTooltip=NS.items,C_Item,C_TooltipInfo
NS.items=items
C_Item={IsItemDataCachedByID=function() return true end,GetItemInfoInstant=function() return nil,"consumable","potion" end}
C_TooltipInfo={GetItemByID=function() return {lines={{leftText="restores stamina"}}} end}
event("GET_ITEM_INFO_RECEIVED",2)
check(#Match("item",items,"restores stamina")==1 and #Match("item",items,"restores mana")==0,"Item-data arrival refreshes indexed descriptions without stale matches")
local cachedReads=reads
Match("item",items,"stamina")
check(reads==cachedReads,"New item queries reuse the description index")
NS.items,C_Item,C_TooltipInfo=savedItems,savedItemAPI,savedTooltip
NS.OpenSearch(); drain()
NS.UpdateSearchProgress(0.1)
local oldUpdate,calls=NS.UpdateSearchProgress,0
NS.UpdateSearchProgress=function(...) calls=calls+1; return oldUpdate(...) end
for i=1,30 do NS.ui.scripts.OnUpdate(NS.ui,0.1) end
check(calls==0,"Idle UI skips progress polling and redraw work")
NS.UpdateSearchProgress=oldUpdate
NS.RunWork("search",function() NS.SetWorkProgress(10,100,"Checking items"); coroutine.yield() end,function() end)
NS.UpdateSearchProgress(0.1)
local label=NS.ui.searchProgress.label
local originalSet,writes=label.SetText,0
label.SetText=function(self,value) writes=writes+1; return originalSet(self,value) end
for i=1,5 do NS.UpdateSearchProgress(0.1) end
check(writes==0,"Unchanged progress does not rewrite label text")
label.SetText=originalSet
NS.CancelWork("search"); NS.UpdateSearchProgress(0.1); NS.Close()
print("Index benchmark: rare-fragment candidates=1 / 1000; single-record rebuild=1; idle progress calls=0 / 30 ticks")
NS.InvalidateSearch()
