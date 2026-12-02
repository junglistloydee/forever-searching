local _,NS=...
function NS.BuildInvestigationTools(ui,Show,Async,status,box)
    local function NPC(record)
        local npc=NS.InvestigationNPC(record)
        if not npc then status:SetText("Choose a specific NPC source first.") end
        return npc
    end
    function NS.ShowDetective(record)
        local npc=NPC(record); if not npc then return end
        Async("NPC detective: "..npc.name,"Comparing database locations, dated observations and your manual checks.",function() return NS.DetectiveCase(npc) end,function(case)
            local list={}
            for _,row in ipairs(case.rows) do
                local p=row.report
                list[#list+1]={name=(row==case.suggestion and "Suggested: " or "")..p.source,
                    detail=NS.EvidenceText(p):gsub("\n"," - ")..(row.checked and ("; checked nearby "..date("%d %b %H:%M",row.checked)) or "; not manually checked"),report=p}
            end
            Show("NPC detective: "..npc.name,"Checks cover nearby map coordinates, not floors or exact NPC positions. A failed visit is not absence evidence.",list,{
                {name="Guide to selected",run=function(entry) if entry then NS.Pin(npc,entry.report) end end},
                {name="I checked here",run=function() local ok,message=NS.RecordInvestigationVisit(npc); if ok then NS.ShowDetective(npc) end; status:SetText(message) end},
                {name="Suggested location",run=function() if case.suggestion then NS.Pin(npc,case.suggestion.report) else status:SetText("No unchecked navigable suggestion remains. Review the evidence; waiting or prerequisites may matter.") end end},
                {name="Clear my checks",run=function() NS.ClearInvestigationVisits(npc); NS.ShowDetective(npc) end}})
            status:SetText(case.error or (case.suggestion and "Suggestion prioritises positive personal evidence, then unchecked database locations; distance breaks ties. Nothing is tracked live."
                or "No unchecked navigable suggestion. Compare older evidence or record an approach; no spawn timing is inferred."))
        end)
    end
    function NS.ShowEntranceEditor(record,index)
        local npc=NPC(record); if not npc then return end
        local point=index and (NS.db.entrancePaths[npc.id] or {})[index]
        Show(point and "Edit checkpoint instruction" or "Record a checkpoint here",
            point and "Editing text keeps the recorded position. Maximum 160 characters." or "Stand at the entrance or landmark. Describe the next step, e.g. Enter the cave, then turn left.",{},
            {{name="Save checkpoint",run=function()
                local ok,message
                if point then ok,message=NS.EditEntranceCheckpoint(npc,index,box:GetText()) else ok,message=NS.AddEntranceCheckpoint(npc,box:GetText()) end
                if ok then NS.ShowEntrance(npc) end; status:SetText(message)
            end}},point and point.note or "")
        box:SetFocus()
    end
    function NS.ShowEntranceTransfer(record,importing)
        local npc=NPC(record); if not npc then return end
        local preview
        if importing then
            Show("Import approach for "..npc.name,"Paste FSG1 text. Preview first; existing checkpoints are never overwritten.",{}, {
                {name="Preview",run=function()
                    local points,err=NS.ParseEntrance(box:GetText(),npc.id); preview=nil
                    if not points then status:SetText(err); return end
                    preview=box:GetText(); status:SetText(#points.." checkpoints for NPC #"..npc.id..". Imported instructions are unverified; save to inspect and edit them.")
                end},
                {name="Save import",run=function()
                    if not preview or preview~=box:GetText() then status:SetText("Preview the current text first."); return end
                    local ok,message=NS.ImportEntrance(npc,preview); if ok then NS.ShowEntrance(npc) end; status:SetText(message)
                end}},""); box:SetFocus()
        else
            local text,err=NS.ExportEntrance(npc)
            Show("Share approach for "..npc.name,"Includes NPC ID, checkpoint coordinates and instructions. Review before sharing; nothing is sent automatically.",{},
                {{name="Select text",run=function() box:SetFocus(); box:HighlightText() end}},text or "")
            status:SetText(err or "Use Ctrl+C to copy. Recipients preview and save the approach manually.")
        end
    end
    function NS.ShowEntrance(record)
        local npc=NPC(record); if not npc then return end
        local list={}
        for i,point in ipairs(NS.db.entrancePaths[npc.id] or {}) do list[#list+1]={name=i..". "..point.note,index=i,
            detail=string.format("%s %.1f, %.1f - %s",NS.MapName(point.mapID),point.x*100,point.y*100,point.origin=="imported" and "Imported, unverified" or "Personally recorded")} end
        Show("Entrance guidance: "..npc.name,"Record entrance, turns and destination in order. Follow the instructions and use Next manually; the arrow cannot identify walls or floors.",list,{
            {name="Start approach",run=function() local ok,message=NS.StartEntranceGuidance(npc); status:SetText(ok and "Follow the arrow and instructions. Next advances one checkpoint; Stop dismisses guidance." or message or "Could not place checkpoint.") end},
            {name="Add checkpoint here",run=function() NS.ShowEntranceEditor(npc) end},
            {name="Edit selected",run=function(entry) if entry then NS.ShowEntranceEditor(npc,entry.index) else status:SetText("Select a checkpoint.") end end},
            {name="More / Share",run=function(entry)
                local index=entry and entry.index
                Show("Approach actions","Changes affect the saved approach. An active journey uses its starting snapshot.",{
                    {name="Share approach",run=function() NS.ShowEntranceTransfer(npc,false) end},
                    {name="Import approach",run=function() NS.ShowEntranceTransfer(npc,true) end},
                    {name="Move selected earlier",run=function() local ok,msg=NS.EditEntranceCheckpoint(npc,index,nil,-1); if ok then NS.ShowEntrance(npc) end; status:SetText(msg) end},
                    {name="Move selected later",run=function() local ok,msg=NS.EditEntranceCheckpoint(npc,index,nil,1); if ok then NS.ShowEntrance(npc) end; status:SetText(msg) end},
                    {name="Remove selected checkpoint",run=function() NS.RemoveEntranceCheckpoint(npc,index); NS.ShowEntrance(npc) end},
                    {name="Stop current guidance",run=function() NS.StopEntranceGuidance(); status:SetText("Guidance stopped.") end}}, {})
            end}})
        if #list==0 then status:SetText("No approach recorded. Stand at the entrance and add the first checkpoint, or import a shared approach.") end
    end
    function NS.ShowDiscrepancy(record)
        local npc=NPC(record); if not npc then return end
        Async("Building discrepancy review","Reading location evidence and available vendor relationships.",function() return NS.DiscrepancyReport(npc) end,function(text)
            Show("Discrepancy review: "..npc.name,"Review and edit before copying. Contains NPC/item IDs, dates and coordinates; excludes player names and private journal notes.",{},
                {{name="Select report",run=function() box:SetFocus(); box:HighlightText() end},
                {name="Refresh report",run=function() NS.ShowDiscrepancy(npc) end}},text)
            status:SetText("Copy manually with Ctrl+C. Observations can differ because of patrols, phases, requirements or stock; no report is submitted automatically.")
        end)
    end
end
