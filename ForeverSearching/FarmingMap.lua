local _,NS=...
local M={}; NS.FarmingMap=M
local function Number(n) return NS.Readable(n) and type(n)=="number" and n==n and math.abs(n)<math.huge end
local function Read(object,method,...)
    if not object or type(object[method])~="function" then return end
    local ok,value=pcall(object[method],object,...)
    if ok and NS.Readable(value) then return value end
end
function M.Geometry(route,mapID,width,height,index)
    if type(route)~="table" or type(route.points)~="table" or #route.points<1 or #route.points>100
        or not Number(width) or not Number(height) or width<=0 or height<=0 then return end
    local nodes,segments={},{}
    for i,p in ipairs(route.points) do
        if not NS.ValidPosition(p) or p.mapID~=mapID then return end
        nodes[i]={x=p.x*width,y=-p.y*height,number=i,active=i==index}
        if i>1 then segments[#segments+1]={from=i-1,to=i,active=i==index} end
    end
    if route.loop and #nodes>2 then segments[#segments+1]={from=#nodes,to=1,active=index==1,closing=true} end
    return {nodes=nodes,segments=segments}
end
local function HideLayer()
    if M.layer and M.layer:IsShown() then M.layer:Hide() end
    M.last=nil
end
local function Ensure()
    local map=WorldMapFrame
    local canvas=Read(map,"GetCanvas")
    if not map or not canvas or not NS.ui or not NS.ui.combatHider then return end
    if M.canvas==canvas and M.map==map then return true end
    if M.controller then M.controller:Hide() end
    HideLayer()
    -- Everything created here belongs to this addon. Native map scripts,
    -- providers, pin pools, current map and zoom are never replaced or changed.
    local layer=CreateFrame("Frame",nil,canvas)
    if type(layer.CreateLine)~="function" then return end
    layer:SetAllPoints(canvas); layer:EnableMouse(false)
    layer:SetFrameLevel((Read(canvas,"GetFrameLevel") or 1)+10)
    layer.lines,layer.nodes={},{}
    local controller=CreateFrame("Frame",nil,map)
    controller:SetSize(1,1); controller:SetPoint("TOPLEFT"); controller:EnableMouse(false)
    controller:SetScript("OnUpdate",function(self,elapsed)
        self.elapsed=(self.elapsed or 0)+elapsed
        if self.elapsed<.1 then return end; self.elapsed=0
        M.Refresh()
    end)
    M.layer,M.controller,M.canvas,M.map=layer,controller,canvas,map
    NS.ui.combatHider:SetFrameRef("farmingMap",layer)
    layer:Hide()
    return true
end
local function Watch()
    if M.events then return end
    local events=CreateFrame("Frame")
    M.events=events
    events:RegisterEvent("ADDON_LOADED"); events:RegisterEvent("PLAYER_REGEN_ENABLED")
    events:SetScript("OnEvent",function() M.Refresh(true) end)
end
function M.Refresh(force)
    if InCombatLockdown() then return end
    local active=NS.farmingRoute
    local route=active and active.route or M.preview
    if M.hidden or not route then
        HideLayer(); if M.controller then M.controller:Hide() end
        return
    end
    Watch()
    if not Ensure() then return end
    if not M.controller:IsShown() then M.controller:Show() end
    local mapID=Read(M.map,"GetMapID")
    local width,height=Read(M.canvas,"GetWidth"),Read(M.canvas,"GetHeight")
    if not Read(M.map,"IsShown") or not Number(width) or not Number(height) or width<=0 or height<=0
        or not route.points[1] or route.points[1].mapID~=mapID then HideLayer(); return end
    local zoom=Read(M.map,"GetCanvasScale") or Read(M.canvas,"GetScale") or 1
    if not Number(zoom) or zoom<=0 then HideLayer(); return end
    local index=active and active.index or 0
    local old=M.last
    if not force and old and old.route==route and old.mapID==mapID and old.width==width and old.height==height and old.zoom==zoom and old.index==index and M.layer:IsShown() then return end
    local geometry=M.Geometry(route,mapID,width,height,index)
    if not geometry then HideLayer(); return end
    local layer=M.layer; local size=1/zoom
    for i,segment in ipairs(geometry.segments) do
        local pair=layer.lines[i]
        if not pair then pair={outline=layer:CreateLine(nil,"BACKGROUND"),line=layer:CreateLine(nil,"ARTWORK")}; layer.lines[i]=pair end
        local a,b=geometry.nodes[segment.from],geometry.nodes[segment.to]
        for _,line in ipairs({pair.outline,pair.line}) do
            line:SetStartPoint("TOPLEFT",layer,a.x,a.y); line:SetEndPoint("TOPLEFT",layer,b.x,b.y); line:Show()
        end
        pair.outline:SetThickness(4*size); pair.outline:SetColorTexture(0,0,0,.65)
        pair.line:SetThickness(2*size)
        if segment.active then pair.line:SetColorTexture(.2,1,.35,.95) else pair.line:SetColorTexture(1,.82,.2,.8) end
    end
    for i=#geometry.segments+1,#layer.lines do layer.lines[i].outline:Hide(); layer.lines[i].line:Hide() end
    for i,node in ipairs(geometry.nodes) do
        local pin=layer.nodes[i]
        if not pin then
            pin=CreateFrame("Frame",nil,layer,"BackdropTemplate"); pin:EnableMouse(false)
            pin:SetSize(22,18)
            pin:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",edgeSize=6,insets={left=2,right=2,top=2,bottom=2}})
            pin.label=pin:CreateFontString(nil,"OVERLAY","GameFontNormalSmall"); pin.label:SetPoint("CENTER"); pin.label:SetText(tostring(i))
            layer.nodes[i]=pin
        end
        pin:SetScale(size); pin:ClearAllPoints()
        -- Same scale-adjusted anchor convention as the native map canvas pins.
        pin:SetPoint("CENTER",layer,"TOPLEFT",node.x/size,node.y/size)
        pin:SetBackdropColor(.04,.03,.01,.95)
        if node.active then pin:SetBackdropBorderColor(.2,1,.35,1); pin.label:SetTextColor(.2,1,.35)
        elseif i==1 then pin:SetBackdropBorderColor(.3,.75,1,1); pin.label:SetTextColor(.3,.75,1)
        else pin:SetBackdropBorderColor(1,.82,.2,1); pin.label:SetTextColor(1,.82,.2) end
        pin:Show()
    end
    for i=#geometry.nodes+1,#layer.nodes do layer.nodes[i]:Hide() end
    M.last={route=route,mapID=mapID,width=width,height=height,zoom=zoom,index=index}
    M.drawCount=(M.drawCount or 0)+1
    layer:Show()
end
function M.Preview(route)
    if InCombatLockdown() then return nil,"Preview the map after combat." end
    local copy,message=NS.Farming.Validate(route)
    if not copy then return nil,message end
    M.preview=copy; M.hidden=false; M.Refresh(true)
    local shown=NS.farmingRoute and NS.farmingRoute.route or copy
    return true,"Open the world map for "..NS.MapName(shown.points[1].mapID)..". "..(NS.farmingRoute and "The active route takes priority over the draft preview." or "Draft preview only; no waypoint or navigation was changed.")
end
function M.Hide()
    if InCombatLockdown() then return nil,"Hide the map overlay after combat." end
    M.hidden=true; M.preview=nil; M.Refresh(true)
    return true,"Farming map overlay hidden; arrow navigation is unchanged."
end
function M.Started()
    if InCombatLockdown() then return end
    M.preview=nil; M.hidden=false; M.Refresh()
end
