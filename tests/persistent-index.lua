local live,check,drain,root=...
local function Copy(value)
    if type(value)~="table" then return value end
    local result={}; for key,entry in pairs(value) do result[key]=Copy(entry) end; return result
end
local data={}
for id=1,1000 do data[id]={name="Common vendor "..id.." sells materials and supplies for adventurers"} end
data[1000].name="Rare zephyr vendor"
local function Session(saved,records)
    local ns={db={searchIndexCache=Copy(saved)},records=Copy(records or data)}
    assert(loadfile(root.."Work.lua"))("ForeverSearching",ns)
    assert(loadfile(root.."SearchIndex.lua"))("ForeverSearching",ns)
    local function Search(query)
        local result
        ns.RunWork("search",function()
            result=ns.MatchKeys("NPCs",ns.records,query,function(r) return r.name end,
                function(r) return r.name:lower():find(query,1,true) end)
        end,function() end)
        drain(); return result
    end
    return ns,Search
end
local cold,find=Session()
local started=os.clock()
check(#find("zephyr")==1 and cold.indexCacheStats.npc.rebuilt==1000,"First session builds and saves the catalogue index")
local coldTime=os.clock()-started
local snapshot=Copy(cold.db.searchIndexCache)
check(snapshot.entries.npc.complete and snapshot.entries.npc.edgeCount>0,"Only complete indexes are marked reusable")
local warm,search=Session(snapshot)
started=os.clock()
check(#search("zephyr")==1 and warm.indexCacheStats.npc.restored and warm.indexCacheStats.npc.rebuilt==0,"Fresh session restores the saved index without rebuilding any records")
local warmTime=os.clock()-started
local changed=Copy(data)
changed[1000].name="Renamed vendor"; changed[1]=nil; changed[1001]={name="New zephyr merchant"}
local updated,lookup=Session(snapshot,changed)
check(#lookup("zephyr")==1 and updated.indexCacheStats.npc.restored and updated.indexCacheStats.npc.rebuilt==3,"Same-version additions, changes and deletions rebuild only three records")
check(lookup("zephyr")[1]==1001 and #lookup("renamed")==1,"Restored index never returns removed or renamed old matches")
local corrupt=Copy(snapshot); corrupt.entries.npc.postings[next(corrupt.entries.npc.postings)]=nil
local repaired,repair=Session(corrupt)
check(#repair("zephyr")==1 and not repaired.indexCacheStats.npc.restored,"Damaged saved postings fall back to a clean rebuild")
corrupt=Copy(snapshot); corrupt.schema=999
local migrated,migrate=Session(corrupt)
check(#migrate("zephyr")==1 and not migrated.indexCacheStats.npc.restored,"Incompatible cache schemas rebuild safely")
corrupt=Copy(snapshot); corrupt.context="different-client-or-locale"
local localized,localFind=Session(corrupt)
check(#localFind("zephyr")==1 and not localized.indexCacheStats.npc.restored,"Changed client or locale invalidates the saved index")
corrupt=Copy(snapshot); corrupt.entries.npc.complete=false
local interrupted,resume=Session(corrupt)
check(#resume("zephyr")==1 and not interrupted.indexCacheStats.npc.restored,"Interrupted saved updates are never trusted")
local cancelled,cancelSearch=Session(snapshot)
cancelled.RunWork("search",function()
    cancelled.MatchKeys("NPCs",cancelled.records,"vendor",function(r) return r.name end,function() return true end)
end,function() error("Closed search must not publish") end)
cancelled.CancelSearchWork(); drain()
check(cancelled.db.searchIndexCache.entries.npc.complete,"Cancelling cache validation preserves the last complete saved index")
check(#cancelSearch("zephyr")==1,"Searching after cancellation can restore the saved index")
local settings,sets=live.db.settings,live.db.transmog
live.db.searchIndexCache=Copy(snapshot)
live.ui.clearSearchCache.scripts.OnClick()
check(live.db.searchIndexCache==nil and live.db.settings==settings and live.db.transmog==sets,"Clear cache removes only the addon's search cache")
print(string.format("Saved-index benchmark: cold rebuilt=1000, next session rebuilt=0, changed rebuilt=3; Lua CPU cold=%.3fs warm=%.3fs (excludes file loading)",coldTime,warmTime))
