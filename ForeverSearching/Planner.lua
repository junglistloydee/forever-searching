local _,NS=...
local function ValidID(n) return type(n)=="number" and n>0 and n<2147483648 and n%1==0 end
local function Count(t) local n=0; for _ in pairs(t) do n=n+1 end; return n end
local function Clean(text,limit)
    if type(text)~="string" or #text>(limit or 500) or text:find("[%z\1-\8\11-\31|]") then return end
    return text
end
function NS.InitPlanner()
    for _,key in ipairs({"journal","errands","investigationVisits","entrancePaths"}) do if type(NS.db[key])~="table" then NS.db[key]={} end end
end

local filterFields={"factionOnly","sameZone","knownOnly","sourceFilter"}
function NS.ActiveFilters()
    local s=NS.db.settings; local rows={}
    if s.factionOnly then rows[#rows+1]={name="My faction + neutral",field="factionOnly",value=false} end
    if s.sameZone then rows[#rows+1]={name="This zone",field="sameZone",value=false} end
    if s.knownOnly then rows[#rows+1]={name="Known location",field="knownOnly",value=false} end
    if s.sourceFilter~="all" then rows[#rows+1]={name=NS.sourceFilterLabels[s.sourceFilter],field="sourceFilter",value="all"} end
    return rows
end
function NS.ClearSearchFilters()
    if InCombatLockdown() then return end
    for _,key in ipairs(filterFields) do NS.db.settings[key]=key=="sourceFilter" and "all" or false end
    NS.selected=nil; NS.ui.page=1; NS.RefreshSettings(); NS.Refresh()
end
function NS.SaveSearchView()
    if not NS.ui or not NS.ui:IsShown() or NS.restoringView then return end
    local view={query=NS.ui.search:GetText(),mode=NS.db.settings.searchMode,page=NS.ui.page,
        selected=NS.selected and NS.Key(NS.selected),expanded={},filters={}}
    for key,value in pairs(NS.ui.expanded or {}) do view.expanded[key]=value end
    for _,key in ipairs(filterFields) do view.filters[key]=NS.db.settings[key] end
    NS.searchHistory=NS.searchHistory or {}; table.insert(NS.searchHistory,view)
    while #NS.searchHistory>20 do table.remove(NS.searchHistory,1) end
end
function NS.BackSearch()
    if InCombatLockdown() or not NS.searchHistory or #NS.searchHistory==0 then return end
    local view=table.remove(NS.searchHistory); NS.restoringView=true
    for key,value in pairs(view.filters) do NS.db.settings[key]=value end
    NS.OpenSavedSearch(view.mode,view.query)
    NS.ui.page,NS.ui.expanded,NS.ui.restoreSelection=view.page,view.expanded,view.selected
    NS.restoringView=false; NS.Refresh(true)
end

function NS.SaveJournal(record,note)
    if InCombatLockdown() then return nil,"Save notes after combat." end
    local key=NS.FavouriteKey(record)
    note=Clean(note)
    if not key or not note then return nil,"Use plain text, up to 500 characters." end
    if note=="" then NS.db.journal[key]=nil; return true end
    if not NS.db.journal[key] and Count(NS.db.journal)>=200 then return nil,"Journal is full (200 entries)." end
    NS.db.journal[key]={note=note,updated=time(),name=NS.EntityInfo(record).name}
    return true
end
function NS.JournalText(record)
    local entry=NS.db.journal[NS.FavouriteKey(record)]
    local npc=record and (record.locationRecord or record)
    local stock=npc and NS.db.vendorStock[npc.id]
    return (entry and ("Personal note ("..date("%d %b %Y",entry.updated).."):\n"..entry.note) or "No personal note yet.")
        ..(stock and ("\n\nVendor inventory last observed: "..date("%d %b %Y %H:%M",stock.seen)..". Stock may have changed.") or "")
end
function NS.AddErrand(record,purpose)
    if InCombatLockdown() then return nil,"Add errands after combat." end
    local npc=record and (record.locationRecord or record)
    local id=npc and (npc.npcID or npc.id)
    if not ValidID(id) or record.isGroup then return nil,"Choose a specific NPC source first." end
    if not NS.db.errands[id] and Count(NS.db.errands)>=50 then return nil,"Errands are full (50)." end
    NS.db.errands[id]={id=id,name=npc.name or ("NPC "..id),purpose=Clean(purpose or npc.purpose,100) or "Visit NPC",done=false}
    NS.ShoppingListChanged(); return true,"Added to your errand route."
end
function NS.RequirementReport(record)
    if not record then return "Choose a result first." end
    local lines={"Known requirements and restrictions"}
    local npc=record.locationRecord or record
    lines[#lines+1]="Faction: "..(npc.friendlyToFaction=="A" and "Alliance" or npc.friendlyToFaction=="H" and "Horde" or "neutral or unclassified")
    if record.questID then lines[#lines+1]=NS.QuestRequirements(record.questID) end
    if record.itemID then
        local item=NS.SourceItem(record.itemID)
        for _,id in ipairs(item and item.questRewards or {}) do
            lines[#lines+1]="\nReward quest:\n"..NS.QuestRequirements(id); NS.WorkYield()
        end
        lines[#lines+1]="Item level, reputation, profession, stock and purchase restrictions: not fully verified. Check the vendor or item tooltip."
    end
    lines[#lines+1]="Phase, event and other availability conditions may be unknown. A recorded source is not a guarantee of availability."
    return table.concat(lines,"\n\n")
end

function NS.AlternativeSources(id,preference)
    local rows,metrics=NS.FindSources(tostring(id),"item",{origin=NS.PlayerOrigin()})
    local result={}
    for _,row in ipairs(rows) do
        if preference~="purchase" and preference~="quest" or preference=="purchase" and row.sourceKind=="vendors"
            or preference=="quest" and (row.sourceKind=="rewards" or row.sourceKind=="givers" or row.questID) then
            result[#result+1]=row
        end
    end
    return NS.SortResults(result,function(a,b)
        local am,bm=metrics[NS.Key(a)] or {},metrics[NS.Key(b)] or {}
        local ad,bd=am.distance or math.huge,bm.distance or math.huge
        return ad==bd and NS.Key(a)<NS.Key(b) or ad<bd
    end),metrics
end

function NS.LookChecklist(slots)
    local names={}; for _,slot in ipairs(NS.Transmog.Slots()) do names[slot.slot]=slot end
    local rows={}
    for slot,choice in pairs(slots or {}) do
        local source=NS.Transmog.Source(choice.sourceID)
        local owned=source and source.collected
        local slotInfo=names[slot]
        if source and not owned and source.visualID and slotInfo then
            local variants=NS.Transmog.Read(C_TransmogCollection and C_TransmogCollection.GetAppearanceSources,source.visualID,source.category,slotInfo.location)
            for _,variant in ipairs(type(variants)=="table" and variants or {}) do
                if NS.Readable(variant.isCollected) and variant.isCollected==true then owned=true end
            end
        end
        local entry={slot=slot,choice=choice,itemID=source and source.itemID,source=source,
            name=(slotInfo and slotInfo.name or ("Slot "..slot))..": "..(source and source.name or ("Source "..choice.sourceID)),
            owned=owned,missing=source~=nil and source.collectionKnown~=false and not owned}
        entry.detail=(not source or source.collectionKnown==false) and not owned and "Ownership unavailable; refresh at the vendor" or owned and "Appearance collected" or "Missing appearance"
        if source and source.usable~=true then entry.detail=entry.detail.."; "..(source.reason or "usability unknown") end
        if entry.itemID then
            local item=NS.SourceItem(entry.itemID)
            entry.detail=entry.detail..string.format("; %d vendors, %d drops, %d reward quests",#(item and item.vendors or {}),#(item and item.npcDrops or {}),#(item and item.questRewards or {}))
        end
        rows[#rows+1]=entry; NS.WorkYield()
    end
    table.sort(rows,function(a,b) return a.slot<b.slot end); return rows
end
function NS.AddMissingLook(rows)
    if InCombatLockdown() then return 0 end
    local added=0
    for _,row in ipairs(rows) do
        if row.missing and row.itemID and not NS.db.shopping[row.itemID] then
            if NS.AddShopping({itemID=row.itemID,contextType="item",displayName=row.source.name}) then added=added+1 end
        end
    end
    return added
end

local function Hex(text) return (text:gsub(".",function(c) return string.format("%02x",c:byte()) end)) end
local function Unhex(text)
    if #text%2~=0 or text:find("[^%x]") or #text>120 then return end
    return (text:gsub("%x%x",function(c) return string.char(tonumber(c,16)) end))
end
function NS.ExportPlan(kind,name,slots)
    if kind~="O" and kind~="P" then return nil,"Unknown share type." end
    name=NS.CleanName(name or "My plan")
    if not name or #name>60 then return nil,"Use a name of 1-60 characters." end
    local lines={"FS1|"..kind.."|"..Hex(name)}
    if kind=="O" then
        for slot,choice in pairs(slots or {}) do
            if type(slot)~="number" or slot<0 or slot>63 or slot%1~=0 or type(choice)~="table" or not ValidID(choice.sourceID)
                or type(choice.option)~="number" or choice.option<0 or choice.option>255 or choice.option%1~=0 or #lines>32 then return nil,"This set contains invalid appearance data." end
            lines[#lines+1]=string.format("S:%d:%d:%d",slot,choice.sourceID,choice.option)
        end
    elseif kind=="P" then
        for id,item in pairs(NS.db.shopping) do
            if type(item)~="table" or not ValidID(id) or not ValidID(item.quantity) or item.quantity>9999 then return nil,"Invalid shopping entry." end
            if not item.done then lines[#lines+1]=string.format("I:%d:%d",id,item.quantity) end
        end
        for id,item in pairs(NS.db.errands) do
            if type(item)~="table" or not ValidID(id) then return nil,"Invalid errand entry." end
            if not item.done then lines[#lines+1]="E:"..id end
        end
    end
    table.sort(lines,function(a,b) if a==b then return false elseif a:sub(1,3)=="FS1" then return true elseif b:sub(1,3)=="FS1" then return false else return a<b end end)
    local result=table.concat(lines,"\n")
    if not NS.ParsePlan(result) then return nil,"This plan exceeds the sharing limits." end
    return result
end
function NS.ParsePlan(text)
    if type(text)~="string" or #text>16000 then return nil,"Share text is too long." end
    text=text:gsub("\r","")
    local header,body=text:match("^([^\n]+)\n?(.*)$")
    local kind,encoded
    if header then kind,encoded=header:match("^FS1|([OP])|(%x+)$") end
    local name=encoded and Unhex(encoded)
    if not name or not NS.CleanName(name) then return nil,"Invalid or unsupported share header." end
    local plan={kind=kind,name=name,slots={},items={},errands={}}; local n=0
    for line in (body or ""):gmatch("[^\n]+") do
        n=n+1; if n>150 then return nil,"Too many entries." end
        local a,b,c=line:match("^S:(%d+):(%d+):(%d+)$")
        if a and kind=="O" then
            a,b,c=tonumber(a),tonumber(b),tonumber(c)
            if a>63 or not ValidID(b) or c>255 or plan.slots[a] or n>32 then return nil,"Invalid or duplicate appearance." end
            plan.slots[a]={sourceID=b,option=c}
        else
            a,b=line:match("^I:(%d+):(%d+)$")
            c=line:match("^E:(%d+)$")
            if kind~="P" then return nil,"Unexpected outfit entry." end
            if a then
                a,b=tonumber(a),tonumber(b)
                if not ValidID(a) or b<1 or b>9999 or plan.items[a] or Count(plan.items)>=100 then return nil,"Invalid or duplicate item." end
                plan.items[a]=b
            elseif c then
                c=tonumber(c)
                if not ValidID(c) or plan.errands[c] or Count(plan.errands)>=50 then return nil,"Invalid or duplicate errand." end
                plan.errands[c]=true
            else return nil,"Unexpected share entry." end
        end
    end
    return plan
end
function NS.ImportPlan(text,name)
    if InCombatLockdown() then return nil,"Import after combat." end
    local plan,err=NS.ParsePlan(text); if not plan then return nil,err end
    if plan.kind=="O" then
        local id,errorText=NS.Transmog.Save(nil,name or plan.name,plan.slots)
        return id~=nil,errorText or "Imported as a new saved set. Review collection restrictions before use."
    end
    local items,errands=Count(NS.db.shopping),Count(NS.db.errands)
    for id in pairs(plan.items) do if not NS.db.shopping[id] then items=items+1 end end
    for id in pairs(plan.errands) do if not NS.db.errands[id] then errands=errands+1 end end
    if items>100 or errands>50 then return nil,"Import would exceed list limits; nothing changed." end
    for id,quantity in pairs(plan.items) do
        local existing=NS.db.shopping[id]
        local item=NS.items[id]
        NS.db.shopping[id]={id=id,name=existing and existing.name or item and item.name or ("Item "..id),quantity=math.max(quantity,existing and existing.quantity or 0),done=false}
    end
    for id in pairs(plan.errands) do
        if not NS.db.errands[id] then NS.db.errands[id]={id=id,name="NPC "..id,purpose="Shared errand",done=false} end
    end
    NS.ShoppingListChanged(); return true,"Merged into Shopping and Errands. Existing quantities were not reduced."
end
