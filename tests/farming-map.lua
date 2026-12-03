local NS,check,drain,setCombat,event=...
local M=NS.FarmingMap
local route={name="Map loop",kind="mining",loop=true,points={
    {mapID=1453,x=.1,y=.2,name="First"}, {mapID=1453,x=.6,y=.3,name="Second"}, {mapID=1453,x=.8,y=.9,name="Third"}}}
local geometry=M.Geometry(route,1453,1000,500,2)
check(#geometry.nodes==3 and #geometry.segments==3 and geometry.segments[3].closing,"Loop overlay draws every checkpoint and closes the route")
check(geometry.nodes[1].x==100 and geometry.nodes[1].y==-100,"Map coordinates convert correctly from normalized top-left positions")
check(geometry.nodes[2].active and geometry.segments[1].active and not geometry.segments[2].active,"Current destination and incoming leg are highlighted")
route.loop=false
check(#M.Geometry(route,1453,1000,500,1).segments==2,"One-way routes do not draw a closing segment")
check(not M.Geometry(route,999,1000,500,1),"Routes never project onto an unrelated map")
check(not M.Geometry(route,1453,0,500,1) and not M.Geometry(route,1453,0/0,500,1),"Unready or invalid canvas sizes suppress drawing")
local single={name="Single",kind="herbs",loop=true,points={route.points[1]}}
check(#M.Geometry(single,1453,1000,500,1).segments==0,"One-point routes draw a node without a degenerate line")
local pair={name="Pair",kind="mining",loop=true,points={route.points[1],route.points[2]}}
check(#M.Geometry(pair,1453,1000,500,1).segments==1,"Two-point loops do not stack duplicate return lines")
local oldMap,oldPin=WorldMapFrame,NS.Pin
WorldMapFrame=nil
check(M.Preview(route),"A draft preview can wait for the world map to load")
check(M.events and not M.layer,"Lazy map loading creates no overlay on an unknown parent")
local map=CreateFrame("Frame",nil,UIParent)
local canvas=CreateFrame("Frame",nil,map)
local width,height,zoom,mapID=1000,500,1,1453
map.shown=true
map.GetCanvas=function() return canvas end
map.GetMapID=function() return mapID end
map.GetCanvasScale=function() return zoom end
canvas.GetWidth=function() return width end
canvas.GetHeight=function() return height end
local nativeWrites=0
local function Forbidden() nativeWrites=nativeWrites+1; error("Native map was modified") end
for _,method in ipairs({"SetScript","HookScript","SetMapID","SetScale","SetSize","SetParent","SetPoint","ResetZoom","PanTo","AddDataProvider","RemoveDataProvider","RemoveAllPinsByTemplate"}) do map[method]=Forbidden; canvas[method]=Forbidden end
WorldMapFrame=map
M.events.scripts.OnEvent(M.events,"ADDON_LOADED","Blizzard_WorldMap")
local layer=M.layer
check(layer and layer.parent==canvas and layer:IsShown(),"Overlay attaches only addon-owned graphics to the native map canvas")
check(#layer.nodes==3 and #layer.lines==2,"Renderer allocates the expected node and line pools")
check(layer.lines[1].line.startX==100 and layer.lines[1].line.endX==600 and layer.lines[1].line.endY==-150,"Rendered line endpoints follow the route")
local count=M.drawCount
for i=1,30 do M.controller.scripts.OnUpdate(M.controller,.1) end
check(M.drawCount==count,"Idle visible maps reuse the rendered route without redraws")
zoom=2; width=1200
M.Refresh()
check(M.drawCount==count+1 and layer.lines[1].line.startX==120 and layer.nodes[1].point[4]==240,"Zoom and resizing redraw geometry with scale-adjusted marker anchors")
mapID=999; M.Refresh(); check(not layer:IsShown(),"Changing zones hides the route instead of displaying wrong coordinates")
mapID=1453; M.Refresh(); check(layer:IsShown(),"Returning to the route map restores its overlay")
map.shown=false; M.Refresh(); check(not layer:IsShown(),"Closing the world map hides the overlay")
map.shown=true; M.Refresh(); check(layer:IsShown(),"Reopening the map restores the route")
check(NS.ui.combatHider.frameRefs.farmingMap==layer,"The addon combat controller owns the overlay hide reference")
setCombat(true); event("PLAYER_REGEN_DISABLED")
check(not layer:IsShown(),"Secure combat entry hides the map overlay without ordinary protected writes")
M.Refresh(true)
check(not layer:IsShown() and not M.Preview(route) and not M.Hide(),"Overlay updates and actions are blocked during combat")
setCombat(false); event("PLAYER_REGEN_ENABLED"); M.events.scripts.OnEvent(M.events,"PLAYER_REGEN_ENABLED")
check(layer:IsShown(),"After combat the overlay rechecks and restores the displayed map")
local pins=0
NS.Pin=function() pins=pins+1; return true end
local oldCan=NS.CanNavigate; NS.CanNavigate=function() return true end
check(NS.Farming.Start(route) and M.preview==nil and NS.farmingRoute,"Starting a route draws its navigation snapshot and clears draft preview")
NS.Farming.Advance(); M.Refresh()
check(M.last.index==2 and pins==2,"Map highlight follows manual arrow advancement")
local active=NS.farmingRoute
M.Preview(single)
check(M.last.route==active.route,"An active route takes precedence over a draft preview")
M.Hide(); check(not layer:IsShown() and NS.farmingRoute==active and pins==2,"Hiding the map overlay leaves navigation and the map pin untouched")
M.Preview(route); check(layer:IsShown() and pins==2,"Map preview does not create additional waypoints")
NS.ui:Hide(); check(layer:IsShown(),"Closing the search window does not remove route graphics from the open map")
M.preview=nil; NS.StopNavigation()
check(not layer:IsShown() and not M.controller:IsShown(),"Stopping the active route removes its overlay and idle polling")
M.Preview(single)
check(layer.nodes[1]:IsShown() and not layer.nodes[2]:IsShown() and not layer.lines[1].line:IsShown(),"Shorter previews hide unused pooled graphics")
local maximum={name="Maximum loop",kind="herbs",loop=true,points={}}
for i=1,100 do maximum.points[i]={name="Point "..i,mapID=1453,x=i/101,y=.5} end
M.Preview(maximum)
check(#layer.nodes==100 and #layer.lines==100,"Maximum route uses bounded pools for 100 nodes and 100 segments")
local sameNodes,sameLines=layer.nodes[100],layer.lines[100]
M.Refresh(true)
check(layer.nodes[100]==sameNodes and layer.lines[100]==sameLines,"Redrawing reuses existing map graphics")
check(nativeWrites==0,"Map overlay never changes native map scripts, zoom, dimensions, providers or existing pins")
M.Hide(); NS.Pin,NS.CanNavigate,WorldMapFrame=oldPin,oldCan,oldMap
NS.StopNavigation()
