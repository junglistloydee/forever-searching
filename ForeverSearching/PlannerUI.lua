local _,NS=...
function NS.BuildPlannerUI(ui,Text,Button,Panel)
    local panel=CreateFrame("Frame",nil,ui,"BackdropTemplate")
    ui.plannerPanel=panel
    panel:SetSize(732,550); panel:SetPoint("TOP",ui,"TOP",0,-90)
    panel:SetFrameLevel(ui:GetFrameLevel()+90); panel:EnableMouse(true); Panel(panel)
    local title=Text(panel,"","GameFontNormalLarge",18,-18,600)
    title:SetMaxLines(1)
    local hint=Text(panel,"","GameFontHighlightSmall",18,-50,690); hint:SetHeight(32)
    local status=Text(panel,"","GameFontHighlightSmall",18,-474,690); status:SetHeight(60)
    local close=Button(panel,"Back",76,26); close:SetPoint("TOPRIGHT",-14,-12)
    close:SetScript("OnClick",function() if not InCombatLockdown() then panel:Hide() end end)
    local scroll=CreateFrame("ScrollFrame",nil,panel,"UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT",18,-86); scroll:SetSize(670,286)
    local box=CreateFrame("EditBox",nil,scroll); box:SetSize(660,286); box:SetMultiLine(true)
    box:SetFontObject("GameFontHighlight"); box:SetAutoFocus(false); box:SetMaxLetters(16000); scroll:SetScrollChild(box)
    box:SetScript("OnEscapePressed",function() if not InCombatLockdown() then panel:Hide() end end)
    local rows,buttons={},{}
    local measure=Text(panel,"","GameFontHighlight",0,0,660); measure:Hide()
    local entries,actions,page,selected={}, {},1,nil
    local previewText,previewPlan
    box:SetScript("OnTextChanged",function()
        previewText,previewPlan=nil,nil
        measure:SetText(box:GetText())
        box:SetHeight(math.max(286,(measure:GetStringHeight() or 286)+16))
    end)
    local pages=Text(panel,"","GameFontHighlightSmall",330,-394,130)
    local prev,nextPage=Button(panel,"<",32,25),Button(panel,">",32,25)
    prev:SetPoint("TOPLEFT",18,-384); nextPage:SetPoint("TOPRIGHT",-18,-384)
    local Render,Show
    for i=1,5 do
        local row=Button(panel,"",696,53,"row"); row:SetPoint("TOPLEFT",18,-86-(i-1)*57)
        row.label:ClearAllPoints(); row.label:SetPoint("TOPLEFT",8,-7); row.label:SetWidth(676)
        row.detail=Text(row,"","GameFontHighlightSmall",8,-28,676); row.detail:SetMaxLines(1)
        row:SetScript("OnClick",function()
            if InCombatLockdown() or not row.entry then return end
            selected=row.entry
            if selected.run then selected.run() else status:SetText(selected.detail or ""); Render() end
        end)
        rows[i]=row
    end
    for i=1,4 do
        local b=Button(panel,"",166,30); b:SetPoint("TOPLEFT",18+(i-1)*176,-430)
        b:SetScript("OnClick",function() if not InCombatLockdown() and actions[i] then actions[i].run(selected) end end)
        buttons[i]=b
    end
    Render=function()
        local textMode=scroll:IsShown()
        local count=math.max(1,math.ceil(#entries/5)); page=math.max(1,math.min(page,count))
        pages:SetText(page.." / "..count); pages:SetShown(not textMode)
        prev:SetShown(not textMode); nextPage:SetShown(not textMode)
        for i,row in ipairs(rows) do
            row.entry=entries[(page-1)*5+i]; row:SetShown(not textMode and row.entry~=nil)
            if row.entry then row.label:SetText((selected==row.entry and "> " or "")..row.entry.name); row.detail:SetText(row.entry.detail or "") end
        end
        for i,b in ipairs(buttons) do b:SetShown(actions[i]~=nil); if actions[i] then b.label:SetText(actions[i].name) end end
    end
    Show=function(name,description,list,commands,text)
        if InCombatLockdown() then return end
        NS.CancelWork("planner"); ui.search:ClearFocus()
        if ui.transmog then ui.transmog.nameBox:ClearFocus(); ui.transmog.query:ClearFocus() end
        entries,actions,page,selected=list or {},commands or {},1,nil
        title:SetText(name); hint:SetText(description or ""); status:SetText("")
        scroll:SetShown(text~=nil); box:SetText(text or ""); box:ClearFocus(); scroll:SetVerticalScroll(0)
        panel:Show(); Render()
    end
    local function Async(name,description,work,finished)
        Show(name,description,{},{}); status:SetText("Loading...")
        NS.RunWork("planner",work,function(result)
            if panel:IsShown() and ui:IsShown() then finished(result) end
        end,function() if panel:IsShown() then status:SetText("Data could not be read. Nothing was changed.") end end)
    end
    prev:SetScript("OnClick",function() if not InCombatLockdown() then page=page-1; Render() end end)
    nextPage:SetScript("OnClick",function() if not InCombatLockdown() then page=page+1; Render() end end)
    panel:SetScript("OnHide",function() NS.CancelWork("planner"); box:ClearFocus() end)

    function NS.ShowFilters()
        local list=NS.ActiveFilters()
        for _,entry in ipairs(list) do
            local field,value=entry.field,entry.value
            entry.detail="Click to remove this filter"
            entry.run=function() NS.db.settings[field]=value; ui.page=1; NS.selected=nil; NS.RefreshSettings(); NS.Refresh(); NS.ShowFilters() end
        end
        Show("Active search filters","Remove a filter here, or clear all to broaden the search.",list,
            {{name="Clear all filters",run=function() NS.ClearSearchFilters(); NS.ShowFilters() end}})
        if #list==0 then status:SetText("No restrictive filters are active.") end
    end
    function NS.ShowJournal(record)
        if not record then status:SetText("Choose a result first."); return end
        local entity=NS.EntityInfo(record); if not entity then return end
        local note=NS.db.journal[NS.FavouriteKey(record)]
        Show("Field journal: "..entity.name,"Personal notes only. Maximum 500 characters. Empty text removes the note.",{},
            {{name="Save note",run=function()
                local ok,message=NS.SaveJournal(record,box:GetText()); status:SetText(ok and "Note saved in Forever Searching." or message)
            end}},note and note.note or "")
        status:SetText(NS.JournalText(record)); box:SetFocus()
    end
    function NS.ShowRequirements(record)
        Async("Why can't I get this?","Recorded requirements; unknown restrictions are labelled explicitly.",
            function() return NS.RequirementReport(record) end,
            function(text) Show("Known requirements","Scroll to review. No native filters or settings are changed.",{}, {},text) end)
    end
    function NS.ShowAlternatives(id,preference)
        preference=preference or "nearest"
        Async("Alternative sources","Comparing recorded sources using current faction and zone filters.",function()
            local found,metrics=NS.AlternativeSources(id,preference); local list={}
            for _,record in ipairs(found) do
                list[#list+1]={name=record.displayPurpose,detail=NS.ResultLocation(record,metrics[NS.Key(record)]),record=record}
            end
            return list
        end,function(list)
            Show("Alternative sources: "..preference,"Distances are direct bearings, not travel times. Stock and availability may differ.",list,{
                {name="Nearest sources",run=function() NS.ShowAlternatives(id,"nearest") end},
                {name="Purchase only",run=function() NS.ShowAlternatives(id,"purchase") end},
                {name="Quest sources",run=function() NS.ShowAlternatives(id,"quest") end},
                {name="Open source",run=function(entry)
                    if entry then panel:Hide(); local r=entry.record
                        NS.OpenSavedSearch(r.npcID and "npc" or r.questID and "quest" or "item",r.npcID or r.questID or id)
                    end
                end}})
            if #list==0 then status:SetText("No sources match these filters in the available data.") end
        end)
    end
    function NS.ShowLookPlan(slots)
        local snapshot=NS.Transmog.CopySlots(slots)
        Async("Complete this look","Checking collected appearances and known item sources.",function() return NS.LookChecklist(snapshot) end,function(list)
            Show("Complete this look","Imported sets can contain missing appearances. Collected does not always mean usable by this character.",list,{
                {name="Add missing items",run=function() status:SetText("Added "..NS.AddMissingLook(list).." new items to Shopping. Only vendor sources can be routed.") end},
                {name="Find sources",run=function(entry) if entry and entry.itemID then NS.ShowAlternatives(entry.itemID) end end},
                {name="Known restrictions",run=function(entry) if entry and entry.itemID then NS.ShowRequirements({itemID=entry.itemID}) end end},
                {name="Shopping",run=function() panel:Hide(); NS.ShowSearchPage(); NS.ShowTools("shopping") end}})
            if #list==0 then status:SetText("Choose appearances or import a saved outfit first.") end
        end)
    end
    function NS.ShowErrands()
        local list={}
        for _,entry in pairs(NS.db.errands) do list[#list+1]={name=(entry.done and "[Done] " or "")..entry.name,detail=entry.purpose,entry=entry} end
        table.sort(list,function(a,b) return a.name<b.name end)
        Show("Errands","Select NPCs from search to add repair, trainer, innkeeper or quest stops. Nearby stops share shopping tasks.",list,{
            {name="Done / undo",run=function(row) if row then row.entry.done=not row.entry.done; NS.ShoppingListChanged(); NS.ShowErrands() end end},
            {name="Remove",run=function(row) if row then NS.db.errands[row.entry.id]=nil; NS.ShoppingListChanged(); NS.ShowErrands() end end},
            {name="Plan combined route",run=function() panel:Hide(); NS.ShowSearchPage(); NS.PlanShoppingRoute() end},
            {name="Find services",run=function()
                local services={}
                for _,service in ipairs({"Repair","Innkeeper","Trainer","Quest turn-in"}) do
                    local query=service
                    services[#services+1]={name=service,detail="Find a nearby NPC, then use More > Add NPC to errands",run=function() panel:Hide(); NS.OpenSavedSearch("npc",query) end}
                end
                Show("Choose an errand","Services use recorded NPC purposes; availability is not guaranteed.",services,{})
            end}})
    end
    function NS.ShowShare(kind,name,slots)
        local export,err=NS.ExportPlan(kind or "P",name or "My errands",slots)
        Show("Share a plan or outfit","Copy this text manually. Journal notes, player names and locations are not included.",{},
            {{name="Select text",run=function() box:SetFocus(); box:HighlightText() end},
            {name="Import text",run=function() NS.ShowImport() end}},export or "")
        status:SetText(err or "Use Ctrl+C to copy the selected text. This does not register a keybinding.")
    end
    function NS.ShowImport()
        Show("Import plan or outfit","Paste an FS1 export, then preview it. Nothing is saved until you choose Save import.",{}, {
            {name="Preview import",run=function()
                local text=box:GetText(); local plan,err=NS.ParsePlan(text)
                if not plan then status:SetText(err); return end
                previewText,previewPlan=text,plan
                local count=0; for _ in pairs(plan.kind=="O" and plan.slots or plan.items) do count=count+1 end
                status:SetText(plan.name..": "..count..(plan.kind=="O" and " appearance slots. Save as a new set, or inspect the look." or " shopping items, plus recorded NPC errands. Save merges lists without reducing quantities."))
            end},
            {name="Inspect outfit",run=function()
                if previewPlan and previewText==box:GetText() and previewPlan.kind=="O" then
                    local ok,message=NS.LoadOutfitDraft(previewPlan)
                    if ok then panel:Hide() else status:SetText(message) end
                else status:SetText("Preview an outfit export first.") end
            end},
            {name="Save import",run=function()
                if not previewPlan or previewText~=box:GetText() then status:SetText("Preview the current text first."); return end
                local ok,message=NS.ImportPlan(previewText)
                status:SetText(message); if ok then previewText,previewPlan=nil,nil end
            end}},"")
        box:SetFocus()
    end
    function NS.ShowEntityTools(record)
        if not record then NS.ShowPlanner(); return end
        local list={
            {name="Why can't I get this?",detail="Known requirements and unknown restrictions",run=function() NS.ShowRequirements(record) end},
            {name="Personal field journal",detail="Notes and observation dates",run=function() NS.ShowJournal(record) end},
            {name="Add NPC to errands",detail="Travel stays manual; choose a specific NPC source",run=function() local _,message=NS.AddErrand(record); status:SetText(message) end}}
        if record.itemID then list[#list+1]={name="Compare item sources",run=function() NS.ShowAlternatives(record.itemID) end} end
        if NS.InvestigationNPC(record) then
            table.insert(list,1,{name="NPC detective",detail="Compare evidence and record where you checked",run=function() NS.ShowDetective(record) end})
            table.insert(list,2,{name="Entrance guidance",detail="Record or follow entrance-to-NPC checkpoints",run=function() NS.ShowEntrance(record) end})
            table.insert(list,3,{name="Discrepancy review report",detail="Compare observations with database claims; copy manually",run=function() NS.ShowDiscrepancy(record) end})
        end
        for _,pair in ipairs({{"item",record.itemID},{"quest",record.questID},{"npc",record.npcID or not record.contextType and record.id}}) do
            local kind,id=pair[1],pair[2]
            if id then list[#list+1]={name="Open related "..kind.." #"..id,run=function() panel:Hide(); NS.OpenSavedSearch(kind,id) end} end
        end
        Show("Result tools","Follow related records, compare sources or plan a visit. Back restores your previous search.",list,{})
    end
    function NS.ShowPlanner()
        Show("Explorer tools","Search, wardrobe and errands in one place.",{
            {name="Active filters",detail=#NS.ActiveFilters().." active; click to review or remove",run=NS.ShowFilters},
            {name="Errands and shopping route",detail="Combine services, quest NPCs and vendor purchases",run=NS.ShowErrands},
            {name="Selected result tools",detail="Related records, requirements, journal and alternative sources",run=function() if NS.selected then NS.ShowEntityTools(NS.selected) else status:SetText("Select a search result first.") end end},
            {name="Share shopping and errands",detail="Copy a portable plan",run=function() NS.ShowShare("P") end},
            {name="Import plan or outfit",detail="Preview and validate before saving",run=NS.ShowImport},
            {name="Field journal",detail="Browse saved personal notes",run=function()
                local list={}
                for key,note in pairs(NS.db.journal) do
                    local kind,id=key:match("^(%a+):(%d+)$")
                    if kind and id then local record={entityType=kind,entityID=tonumber(id),name=note.name}
                        list[#list+1]={name=note.name,detail=note.note,run=function() NS.ShowJournal(record) end}
                    end
                end
                table.sort(list,function(a,b) return a.name<b.name end); Show("Field journal","Your notes are separate from database evidence.",list,{})
            end}}, {})
    end
    ui.plannerBox,ui.plannerRows,ui.plannerActions,ui.plannerStatus=box,rows,buttons,status
    NS.BuildInvestigationTools(ui,Show,Async,status,box)
    NS.BuildFarmingTools(ui,Show,status,box)
    panel:Hide()
end
