local _,NS=...
local function ID(n) return type(n)=="number" and n>0 and n<2147483648 and n%1==0 end
local function Count(t) local n=0; for _ in pairs(t) do n=n+1 end; return n end
local function Note(s)
    return type(s)=="string" and #s<=160 and not s:find("[%c|]") and s:match("%S") and s
end
function NS.InvestigationNPC(record)
    if not record or record.isGroup or record.isSection then return end
    local base=record.locationRecord or record
    local id=record.npcID or (not record.contextType and base.id)
    if not ID(id) then return end
    return NS.SourceNPC(id) or {id=id,name=base.name or ("NPC "..id),source=base.source}
end
local function Store(key,id)
    local data=NS.db[key]
    if not data[id] and Count(data)>=200 then return nil,"This notebook is full (200 NPCs)." end
    data[id]=data[id] or {}; return data[id]
end
local function Position()
    local origin=NS.PlayerOrigin()
    if not NS.ValidPosition(origin) or not ID(origin.mapID) then return nil,"Your map position is unavailable here." end
    return {mapID=origin.mapID,x=origin.x,y=origin.y}
end
local function Nearby(a,b)
    return NS.ValidPosition(a) and NS.ValidPosition(b) and a.mapID==b.mapID
        and math.abs(a.x-b.x)<=0.01 and math.abs(a.y-b.y)<=0.01
end
function NS.RecordInvestigationVisit(record)
    if InCombatLockdown() then return nil,"Record visits after combat." end
    local npc=NS.InvestigationNPC(record); if not npc then return nil,"Choose a specific NPC." end
    local point,err=Position(); if not point then return nil,err end
    local visits,message=Store("investigationVisits",npc.id); if not visits then return nil,message end
    point.seen=time(); table.insert(visits,1,point)
    while #visits>20 do table.remove(visits) end
    return true,"Recorded: you checked near your current position. This does not prove the NPC is absent."
end
function NS.DetectiveCase(record)
    local npc=NS.InvestigationNPC(record); if not npc then return {error="Choose a specific NPC source."} end
    local reports,err=NS.GetEvidence(npc)
    local rows,visits={},NS.db.investigationVisits[npc.id] or {}
    local origin=NS.PlayerOrigin()
    for _,report in ipairs(reports) do
        local checked
        for _,visit in ipairs(visits) do if Nearby(report,visit) and (not checked or visit.seen>checked) then checked=visit.seen end end
        -- A newer positive observation supersedes an older manual check.
        local fresh=report.seen and (not checked or report.seen>checked)
        rows[#rows+1]={report=report,checked=checked,distance=NS.DistanceTo(report,origin),
            rank=not report.navigable and 4 or checked and not fresh and 3 or report.kind=="interaction" and 0 or report.kind=="sighting" and 1 or 2}
        NS.WorkYield()
    end
    rows=NS.SortResults(rows,function(a,b)
        if a.rank~=b.rank then return a.rank<b.rank end
        if (a.report.seen or 0)~=(b.report.seen or 0) then return (a.report.seen or 0)>(b.report.seen or 0) end
        return (a.distance or math.huge)<(b.distance or math.huge)
    end)
    local suggestion
    for _,row in ipairs(rows) do if row.report.navigable and row.rank<3 then suggestion=row; break end end
    return {npc=npc,rows=rows,visits=visits,suggestion=suggestion,error=err}
end
function NS.ClearInvestigationVisits(record)
    if InCombatLockdown() then return end
    local npc=NS.InvestigationNPC(record)
    if npc then NS.db.investigationVisits[npc.id]=nil end
end
function NS.AddEntranceCheckpoint(record,note)
    if InCombatLockdown() then return nil,"Edit guidance after combat." end
    local npc=NS.InvestigationNPC(record); if not npc then return nil,"Choose a specific NPC." end
    if not Note(note) then return nil,"Enter a plain-text instruction of 1-160 characters." end
    local point,err=Position(); if not point then return nil,err end
    local path,message=Store("entrancePaths",npc.id); if not path then return nil,message end
    if #path>=12 then return nil,"This approach already has 12 checkpoints." end
    point.note,point.seen,point.origin=note,time(),"personal"
    path[#path+1]=point
    return true,"Saved checkpoint "..#path.." at your current position."
end
function NS.RemoveEntranceCheckpoint(record,index)
    if InCombatLockdown() then return end
    local npc=NS.InvestigationNPC(record)
    local path=npc and NS.db.entrancePaths[npc.id]
    if path and type(index)=="number" and index%1==0 and index>=1 and index<=#path then
        table.remove(path,index); if #path==0 then NS.db.entrancePaths[npc.id]=nil end
    end
end
function NS.StopEntranceGuidance()
    if InCombatLockdown() then return end
    if NS.entranceGuidance then NS.StopNavigation() end
    NS.entranceGuidance=nil
end
function NS.EditEntranceCheckpoint(record,index,note,move)
    if InCombatLockdown() then return nil,"Edit guidance after combat." end
    local npc=NS.InvestigationNPC(record); local path=npc and NS.db.entrancePaths[npc.id]
    if not path or type(index)~="number" or index%1~=0 or not path[index] then return nil,"Select a checkpoint." end
    if move then
        local target=index+move
        if (move~=-1 and move~=1) or not path[target] then return nil,"Cannot move beyond the ends of the approach." end
        path[index],path[target]=path[target],path[index]
    else
        if not Note(note) then return nil,"Enter a plain-text instruction of 1-160 characters." end
        path[index].note=note
    end
    return true,"Checkpoint updated. Restart guidance to use changes."
end
function NS.NextEntranceCheckpoint()
    if InCombatLockdown() or not NS.entranceGuidance then return false end
    local route=NS.entranceGuidance
    local point=route.points[route.index]
    if not point then NS.StopEntranceGuidance(); NS.SetStatus("Approach finished. Check nearby for the NPC; its presence is not verified."); return true end
    if not NS.Pin({id=route.npc.id,name=point.note},point,route) then NS.StopEntranceGuidance(); return false end
    NS.UpdateNavigation(); return true
end
function NS.AdvanceEntranceCheckpoint()
    if InCombatLockdown() or not NS.entranceGuidance then return false end
    NS.entranceGuidance.index=NS.entranceGuidance.index+1
    return NS.NextEntranceCheckpoint()
end
function NS.StartEntranceGuidance(record)
    if InCombatLockdown() then return nil,"Start guidance after combat." end
    local npc=NS.InvestigationNPC(record)
    local path=npc and NS.db.entrancePaths[npc.id]
    if not path or #path==0 then return nil,"Record or import an approach first." end
    local points={}
    for _,point in ipairs(path) do
        if not NS.CanNavigate(point) or not Note(point.note) then return nil,"A checkpoint cannot be mapped or has invalid instructions. Nothing was started." end
        points[#points+1]={mapID=point.mapID,x=point.x,y=point.y,note=point.note,label="Approach checkpoint"}
    end
    NS.StopNavigation()
    NS.entranceGuidance={npc=npc,points=points,index=1}
    return NS.NextEntranceCheckpoint()
end
local function Hex(text) return (text:gsub(".",function(c) return string.format("%02x",c:byte()) end)) end
function NS.ExportEntrance(record)
    local npc=NS.InvestigationNPC(record); local path=npc and NS.db.entrancePaths[npc.id]
    if not path or #path==0 then return nil,"No checkpoints to share." end
    local lines={"FSG1:"..npc.id}
    for _,p in ipairs(path) do lines[#lines+1]=string.format("%d:%d:%d:%s",p.mapID,math.floor(p.x*1000000+0.5),math.floor(p.y*1000000+0.5),Hex(p.note)) end
    return table.concat(lines,"\n")
end
function NS.ParseEntrance(text,expectedID)
    if type(text)~="string" or #text>6000 then return nil,"Guidance text is too long." end
    text=text:gsub("\r","")
    local id,body=text:match("^FSG1:(%d+)\n(.+)$"); id=tonumber(id)
    if not ID(id) or id~=expectedID then return nil,"This approach is for a different NPC or has an invalid header." end
    local points={}
    for line in body:gmatch("[^\n]+") do
        local map,x,y,hex=line:match("^(%d+):(%d+):(%d+):(%x+)$")
        if not hex or #hex>320 or #hex%2~=0 then return nil,"Invalid checkpoint instruction." end
        local note=hex:gsub("%x%x",function(c) return string.char(tonumber(c,16)) end)
        map,x,y=tonumber(map),tonumber(x),tonumber(y)
        if not ID(map) or x>1000000 or y>1000000 or not Note(note) then return nil,"Invalid checkpoint coordinates or text." end
        points[#points+1]={mapID=map,x=x/1000000,y=y/1000000,note=note,origin="imported",seen=time()}
        if #points>12 then return nil,"At most 12 checkpoints are supported." end
    end
    if #points==0 then return nil,"No checkpoints supplied." end
    return points
end
function NS.ImportEntrance(record,text)
    if InCombatLockdown() then return nil,"Import after combat." end
    local npc=NS.InvestigationNPC(record); if not npc then return nil,"Choose a specific NPC." end
    local points,err=NS.ParseEntrance(text,npc.id); if not points then return nil,err end
    if NS.db.entrancePaths[npc.id] and #NS.db.entrancePaths[npc.id]>0 then return nil,"Remove existing checkpoints first; imports never overwrite an approach." end
    local path,message=Store("entrancePaths",npc.id); if not path then return nil,message end
    NS.db.entrancePaths[npc.id]=points
    return true,"Imported as unverified player-authored guidance."
end
function NS.DiscrepancyReport(record)
    local npc=NS.InvestigationNPC(record); if not npc then return "Select a specific NPC." end
    local case=NS.DetectiveCase(npc)
    local lines={"Forever Searching - discrepancy review","NPC: "..npc.name.." (#"..npc.id..")",
        "Generated: "..date("%Y-%m-%d %H:%M"),"These are observations, not proof of incorrect data.","","LOCATION EVIDENCE"}
    local database={}
    for _,row in ipairs(case.rows) do if row.report.kind=="database" then database[#database+1]=row.report end end
    for i,row in ipairs(case.rows) do
        if i>60 then lines[#lines+1]="Additional location evidence omitted."; break end
        lines[#lines+1]=NS.EvidenceText(row.report)
        if row.report.kind~="database" and NS.ValidPosition(row.report) then
            local matched=false
            for _,point in ipairs(database) do if Nearby(row.report,point) then matched=true; break end end
            if #database>0 and not matched then lines[#lines+1]="Review: observation is outside recorded spawn areas (1% coordinate tolerance). Player position may differ from NPC position." end
        end
        NS.WorkYield()
    end
    if case.error then lines[#lines+1]=case.error end
    if #case.rows==0 then lines[#lines+1]="No comparable location data." end
    lines[#lines+1]="\nMANUAL CHECKS - not absence evidence"
    for _,visit in ipairs(case.visits) do lines[#lines+1]=string.format("%s: map %d, %.1f %.1f; player reported checking nearby",date("%Y-%m-%d %H:%M",visit.seen),visit.mapID,visit.x*100,visit.y*100) end
    lines[#lines+1]="\nVENDOR INVENTORY"
    local stock=NS.db.vendorStock[npc.id]
    if stock then
        lines[#lines+1]="Observed: "..date("%Y-%m-%d %H:%M",stock.seen).."; stock may have changed."
        local ids={}; for id in pairs(stock.items or {}) do ids[id]=true end
        for id in pairs(NS.vendorItems[npc.id] or {}) do ids[id]=true end
        local ordered=NS.WorkKeys(ids); table.sort(ordered)
        local db=LibQuestieDB and LibQuestieDB.Item
        for i,id in ipairs(ordered) do
            if i>100 then lines[#lines+1]="Additional items omitted."; break end
            local vendors
            if db and type(db.GetAll)=="function" then local ok,v=pcall(db.GetAll,id,{"vendors"}); if ok and type(v)=="table" and type(v[1])=="table" then vendors=v[1] end end
            local listed=false; for _,vendor in ipairs(vendors or {}) do if vendor==npc.id then listed=true end end
            local observed=stock.items[id]~=nil
            if observed then lines[#lines+1]="Item #"..id..": observed; "..(not vendors and "database comparison unavailable" or listed and "listed by database" or "not listed for this vendor - review")
            elseif listed then lines[#lines+1]="Item #"..id..": listed by database; not in this observed snapshot (not proof of removal)" end
            NS.WorkYield()
        end
        lines[#lines+1]="Comparison covers observed/indexed item IDs only; database coverage may be incomplete."
    else lines[#lines+1]="No personal vendor snapshot; stock comparison unavailable." end
    lines[#lines+1]="\nRespawns, patrols, phases, requirements and limited stock can explain differences. Review before sharing; nothing is submitted automatically."
    local bounded,size={},0
    for _,line in ipairs(lines) do
        if size+#line>14500 then bounded[#bounded+1]="Report truncated to fit the copy window."; break end
        bounded[#bounded+1]=line; size=size+#line+2
    end
    return table.concat(bounded,"\n\n")
end
