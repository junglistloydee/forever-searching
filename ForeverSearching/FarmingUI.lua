local _,NS=...
local F=NS.Farming
function NS.BuildFarmingTools(ui,Show,status,box)
    function NS.ShowFarmSaved()
        F.Init(); local entries={}
        for id,route in pairs(NS.db.farmingRoutes) do
            local valid=F.Validate(route)
            if valid then entries[#entries+1]={id=id,name=valid.name,detail=valid.kind.." - "..#valid.points.." points",route=valid} end
        end
        table.sort(entries,function(a,b) return a.name<b.name end)
        local deleting
        Show("Saved farming routes","Load a route to edit it. Following a route does not gather or move your character.",entries,{
            {name="Load draft",run=function(entry) if entry then NS.LoadFarmDraft(entry.route,entry.id); ui.plannerPanel:Hide() end end},
            {name="Start route",run=function(entry) if entry then local _,message=F.Start(entry.route); status:SetText(message) end end},
            {name="Export",run=function(entry) if entry then NS.ShowFarmExport(entry.route) end end},
            {name="Delete",run=function(entry)
                if not entry then return end
                if deleting~=entry.id then deleting=entry.id; status:SetText("Click Delete again for this selected route to confirm."); return end
                F.Delete(entry.id); NS.ShowFarmSaved()
            end}})
    end
    function NS.ShowFarmExport(route)
        local text,err=F.Export(route)
        if not text then NS.SetStatus(err); return end
        Show("Share farming route","Select and copy this FSF1 text. Recipients preview it before saving. Coordinates are not live availability.",{}, {},text)
        box:SetFocus(); box:HighlightText()
    end
    function NS.ShowFarmImport()
        local preview,original
        Show("Import farming route","Paste Forever Searching FSF1 data. Other addon formats are not supported. Imported points are unverified.",{}, {
            {name="Preview",run=function()
                local err; preview,err=F.Parse(box:GetText()); original=box:GetText()
                status:SetText(preview and (preview.name..": "..preview.kind..", "..#preview.points.." unique points on "..NS.MapName(preview.points[1].mapID)..". Review before saving.") or err)
            end},
            {name="Save import",run=function()
                if not preview or original~=box:GetText() then status:SetText("Preview the current text before saving."); return end
                local id,message=F.Save(preview)
                if id then NS.LoadFarmDraft(preview,id); ui.plannerPanel:Hide() end
                status:SetText(message)
            end}},"")
    end
end
function NS.BuildFarmingUI(ui,Text,Button,Panel)
    local panel=CreateFrame("Frame",nil,ui,"BackdropTemplate")
    ui.farmingPanel=panel; panel:SetPoint("TOP",ui,"TOP",0,-90); panel:SetSize(732,550); Panel(panel); panel:EnableMouse(true)
    local state={draft={name="New farming route",kind="mining",loop=true,points={}},nodes={},page=1,routePage=1}
    ui.farming=state
    Text(panel,"FARMING ROUTES","GameFontNormalLarge",18,-16,420)
    local status=Text(panel,"Find possible nodes, or add your position manually.","GameFontHighlightSmall",18,-498,690); status:SetHeight(40)
    state.status=status
    local function Edit(x,y,width,value)
        local edit=CreateFrame("EditBox",nil,panel,"InputBoxTemplate"); edit:SetSize(width,24); edit:SetPoint("TOPLEFT",x,y)
        edit:SetFontObject("GameFontHighlight"); edit:SetAutoFocus(false); edit:SetMaxLetters(48); edit:SetText(value or "")
        edit:SetScript("OnEscapePressed",function(self) self:ClearFocus() end); return edit
    end
    Text(panel,"Route name","GameFontHighlightSmall",18,-44,150)
    state.name=Edit(24,-62,330,state.draft.name)
    Text(panel,"Material name or item ID (blank = common materials)","GameFontHighlightSmall",378,-44,336)
    state.query=Edit(384,-62,324,"")
    local Cancel
    local function Action(label,x,y,width,callback)
        local b=Button(panel,label,width,26); b:SetPoint("TOPLEFT",x,y)
        b:SetScript("OnClick",function() if not InCombatLockdown() then if state.busy and Cancel then Cancel() end; callback() end end); return b
    end
    local Render
    local function Draft() state.draft.name=state.name:GetText(); return state.draft end
    local function Message(ok,message) status:SetText(message or (ok and "Done." or "Choose a point first.")); Render() end
    Cancel=function() NS.CancelWork("farming"); state.busy=false end
    state.name:SetScript("OnTextChanged",function() if state.busy then Cancel() end end)
    state.query:SetScript("OnTextChanged",function() if state.busy then Cancel() end end)
    state.kind=Action("Mining",18,-100,110,function()
        if #state.draft.points>0 then status:SetText("Start a new route to change profession without relabelling existing points."); return end
        Cancel(); state.nodes={}; state.page=1
        state.draft.kind=state.draft.kind=="mining" and "herbs" or "mining"
        state.kind.label:SetText(state.draft.kind=="mining" and "Mining" or "Herbs"); Render()
    end)
    Text(panel,"Map ID (blank = here)","GameFontHighlightSmall",140,-90,180)
    state.map=Edit(146,-106,100,""); state.map:SetMaxLetters(10)
    state.map:SetScript("OnTextChanged",function() if state.busy then Cancel() end end)
    state.find=Action("Find nodes",264,-100,90,function()
        Cancel(); NS.CancelSearchWork(); state.nodes={}; state.page=1; Render()
        local origin=NS.PlayerOrigin(); local raw=state.map:GetText()
        local mapID=raw=="" and origin and origin.mapID or tonumber(raw)
        local kind,query=state.draft.kind,state.query:GetText()
        state.busy=true; status:SetText("Finding locations...")
        NS.RunWork("farming",function()
            local nodes,message=F.FindNodes(kind,query,mapID); return {nodes=nodes,message=message}
        end,function(result)
            state.busy=false
            if ui:IsShown() and panel:IsShown() then state.nodes=result.nodes or {}; state.page=1; status:SetText(result.message); Render() end
        end,function() state.busy=false; status:SetText("Object data could not be read. You can still record or import a route.") end)
    end)
    state.query:SetScript("OnEnterPressed",function(self) self:ClearFocus(); state.find:GetScript("OnClick")() end)
    -- Fixed rows keep large node lists inexpensive to render.
    Text(panel,"Possible nodes - click to add","GameFontNormal",18,-140,336)
    Text(panel,"Draft checkpoints - click to select","GameFontNormal",378,-140,336)
    state.nodeRows,state.pointRows={},{}
    for i=1,5 do
        local node=Button(panel,"",336,43,"row"); node:SetPoint("TOPLEFT",18,-162-(i-1)*47)
        node.label:ClearAllPoints(); node.label:SetPoint("TOPLEFT",8,-5); node.label:SetWidth(320); node.label:SetMaxLines(1)
        node.detail=Text(node,"","GameFontHighlightSmall",8,-24,320); node.detail:SetMaxLines(1)
        node:SetScript("OnClick",function() if not InCombatLockdown() and node.point then Cancel(); Message(F.Add(state.draft,node.point)) end end)
        state.nodeRows[i]=node
        local point=Button(panel,"",336,43,"row"); point:SetPoint("TOPLEFT",378,-162-(i-1)*47)
        point.label:ClearAllPoints(); point.label:SetPoint("TOPLEFT",8,-5); point.label:SetWidth(320); point.label:SetMaxLines(1)
        point.detail=Text(point,"","GameFontHighlightSmall",8,-24,320); point.detail:SetMaxLines(1)
        point:SetScript("OnClick",function() if not InCombatLockdown() then state.selected=point.index; Render() end end)
        state.pointRows[i]=point
    end
    state.nodePages=Text(panel,"","GameFontHighlightSmall",120,-406,160)
    state.routePages=Text(panel,"","GameFontHighlightSmall",480,-406,160)
    Action("<",18,-398,32,function() state.page=state.page-1; Render() end)
    Action(">",322,-398,32,function() state.page=state.page+1; Render() end)
    Action("<",378,-398,32,function() state.routePage=state.routePage-1; Render() end)
    Action(">",682,-398,32,function() state.routePage=state.routePage+1; Render() end)
    state.addAll=Action("Add shown map",18,-434,160,function()
        local added=0; local message
        for _,p in ipairs(state.nodes) do
            if #state.draft.points>=100 then message="Route limit: 100 points."; break end
            local ok,err=F.Add(state.draft,p); if ok then added=added+1 else message=err end
        end
        Message(true,added.." points added. "..(message or ""))
    end)
    state.addHere=Action("Add my position",194,-434,160,function()
        local origin=NS.PlayerOrigin()
        if not origin then Message(nil,"Your map position is unavailable."); return end
        origin.name=state.query:GetText()~="" and state.query:GetText() or "Manual checkpoint"; origin.source="manual"
        Message(F.Add(state.draft,origin))
    end)
    local function Move(delta)
        local i=state.selected
        if i and state.draft.points[i] and state.draft.points[i+delta] then
            local points=state.draft.points; points[i],points[i+delta]=points[i+delta],points[i]; state.selected=i+delta
            state.routePage=math.ceil(state.selected/5); Render()
        end
    end
    Action("Up",378,-434,100,function() Move(-1) end)
    Action("Down",490,-434,100,function() Move(1) end)
    Action("Remove",602,-434,112,function() if state.selected and state.draft.points[state.selected] then table.remove(state.draft.points,state.selected); state.selected=nil; Render() end end)
    state.order=Action("Order nearby",18,-466,160,function()
        Cancel(); local draft,err=F.Validate(Draft()); if not draft then Message(nil,err); return end
        local origin=NS.PlayerOrigin(); state.busy=true
        NS.RunWork("farming",function() local r,e=F.Order(draft,origin); return {route=r,message=e} end,function(result)
            state.busy=false
            if result.route then state.draft=result.route; state.selected=nil end
            Message(result.route,result.message or "Ordered by map proximity; terrain and caves are not accounted for.")
        end,function() state.busy=false; Message(nil,"Route ordering failed; draft unchanged.") end)
    end)
    Action("Reverse",194,-466,160,function()
        local p=state.draft.points; for i=1,math.floor(#p/2) do p[i],p[#p-i+1]=p[#p-i+1],p[i] end; state.selected=nil; Render()
    end)
    state.save=Action("Save route",378,-466,160,function()
        local id,message=F.Save(Draft(),state.savedID); if id then state.savedID=id end; Message(id,message)
    end)
    state.start=Action("Start / restart",554,-466,160,function() Message(F.Start(Draft())) end)
    state.menu=Action("Routes / sharing",554,-12,160,function()
        NS.ChoiceMenu(ui,state.menu,{{id="new",name="New route"},{id="saved",name="Saved routes"},{id="import",name="Import route"},
            {id="export",name="Export draft"},{id="map",name="Preview draft on map"},{id="hideMap",name="Hide map overlay"},{id="loop",name="Toggle loop / one-way"},{id="stop",name="Stop navigation"}},function(entry)
            if entry.id=="new" then NS.LoadFarmDraft({name="New farming route",kind=state.draft.kind,loop=true,points={}})
            elseif entry.id=="saved" then NS.ShowFarmSaved()
            elseif entry.id=="import" then NS.ShowFarmImport()
            elseif entry.id=="export" then NS.ShowFarmExport(Draft())
            elseif entry.id=="map" then Message(NS.FarmingMap.Preview(Draft()))
            elseif entry.id=="hideMap" then Message(NS.FarmingMap.Hide())
            elseif entry.id=="loop" then state.draft.loop=not state.draft.loop; Render()
            elseif entry.id=="stop" then NS.StopNavigation(); status:SetText("Navigation stopped. The shared map pin is left unchanged.") end
        end)
    end)
    Render=function()
        local pages=math.max(1,math.ceil(#state.nodes/5)); state.page=math.max(1,math.min(state.page,pages))
        local routePages=math.max(1,math.ceil(#state.draft.points/5)); state.routePage=math.max(1,math.min(state.routePage,routePages))
        state.nodePages:SetText(state.page.." / "..pages.." - "..#state.nodes.." nodes")
        state.routePages:SetText(state.routePage.." / "..routePages.." - "..(state.draft.loop and "Loop" or "One-way"))
        for i,row in ipairs(state.nodeRows) do
            row.point=state.nodes[(state.page-1)*5+i]; row:SetShown(row.point~=nil)
            if row.point then
                local p=row.point; row.label:SetText(p.name)
                row.detail:SetText(string.format("%.1f, %.1f - %s",p.x*100,p.y*100,p.source=="database" and "DB link; type unverified" or "Name match; unverified"))
            end
        end
        for i,row in ipairs(state.pointRows) do
            row.index=(state.routePage-1)*5+i; local p=state.draft.points[row.index]; row:SetShown(p~=nil)
            if p then
                row.label:SetText(string.format("%s%d. %s",state.selected==row.index and "> " or "",row.index,p.name))
                row.detail:SetText(string.format("%.1f, %.1f - %s",p.x*100,p.y*100,p.source or "manual"))
            end
        end
    end
    function NS.LoadFarmDraft(route,id)
        Cancel(); local copy=F.Validate(route)
        if not copy then
            if type(route)=="table" and type(route.points)=="table" and #route.points==0 then copy={name="New farming route",kind=route.kind=="herbs" and "herbs" or "mining",loop=true,points={}} else return end
        end
        state.draft,state.savedID,state.selected,state.routePage=copy,id,nil,1
        state.name:SetText(copy.name); state.kind.label:SetText(copy.kind=="mining" and "Mining" or "Herbs"); Render()
    end
    local oldSearch,oldTransmog=NS.ShowSearchPage,NS.ShowTransmogPage
    local good,tab=pcall(CreateFrame,"CheckButton",nil,ui,"RightSideTabTemplate")
    if not good or not tab then tab=CreateFrame("CheckButton",nil,ui,"UICheckButtonTemplate") end
    ui.farmingTab=tab; tab:SetFrameLevel(ui:GetFrameLevel()+10)
    tab:SetSize(36,42); tab:SetPoint("TOPLEFT",ui,"TOPRIGHT",-1,-186)
    local icon=tab:CreateTexture(nil,"ARTWORK"); icon:SetSize(26,26); icon:SetPoint("CENTER"); icon:SetTexture("Interface\\Icons\\INV_Pick_02")
    function NS.ShowFarmingPage()
        if InCombatLockdown() then return end
        oldSearch(); NS.CancelSearchWork(); ui.searchPending,ui.waitingForData=false,false
        ui.search:ClearFocus(); ui.searchPage:Hide(); ui.transmogPanel:Hide(); ui.plannerPanel:Hide(); ui:SetSize(780,710)
        ui.transmog.searchTab:SetChecked(false); ui.transmog.transmogTab:SetChecked(false); tab:SetChecked(true); panel:Show(); Render()
    end
    NS.ShowSearchPage=function() if InCombatLockdown() then return end; panel:Hide(); tab:SetChecked(false); oldSearch() end
    NS.ShowTransmogPage=function() if InCombatLockdown() then return end; panel:Hide(); tab:SetChecked(false); oldTransmog() end
    ui.transmog.searchTab:SetScript("OnClick",NS.ShowSearchPage)
    ui.transmog.transmogTab:SetScript("OnClick",NS.ShowTransmogPage)
    tab:SetScript("OnClick",NS.ShowFarmingPage)
    tab:SetScript("OnEnter",function(self) GameTooltip:SetOwner(self,"ANCHOR_RIGHT"); GameTooltip:AddLine("Farming routes"); GameTooltip:Show() end)
    tab:SetScript("OnLeave",function() GameTooltip:Hide() end)
    panel:SetScript("OnHide",function() Cancel(); state.name:ClearFocus(); state.query:ClearFocus(); state.map:ClearFocus() end)
    panel:SetScript("OnUpdate",function(self,elapsed)
        if not state.busy then return end
        self.elapsed=(self.elapsed or 0)+elapsed; if self.elapsed<.1 then return end; self.elapsed=0
        local stage,checked,total=NS.SearchActivity()
        local text=stage or "Preparing gathering data..."
        if total and total>0 then text=string.format("%s: %d / %d (%d%%)",text,checked or 0,total,math.floor((checked or 0)/total*100)) end
        if status:GetText()~=text then status:SetText(text) end
    end)
    state.cancel=Cancel; panel:Hide()
end
