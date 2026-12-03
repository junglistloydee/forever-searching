local _,NS=...
local F={}; NS.Farming=F
local function ID(n) return type(n)=="number" and n>0 and n<2147483648 and n%1==0 end
local function Name(s) return type(s)=="string" and #s<=48 and s:match("%S") and not s:find("[%c|]") and s end
local function Kind(k) return k=="mining" or k=="herbs" end
local function Point(p)
    return NS.ValidPosition(p) and ID(p.mapID) and Name(p.name) and (p.objectID==nil or ID(p.objectID)) and (p.itemID==nil or ID(p.itemID))
end
local function Key(p) return string.format("%d:%d:%d",p.mapID,math.floor(p.x*10000+.5),math.floor(p.y*10000+.5)) end
function F.Init() if type(NS.db.farmingRoutes)~="table" then NS.db.farmingRoutes={} end end
function F.Validate(route)
    if type(route)~="table" or not Name(route.name) or not Kind(route.kind) or type(route.points)~="table" or type(route.loop)~="boolean" then return nil,"Invalid route name, profession or points." end
    local result={name=route.name,kind=route.kind,loop=route.loop,points={}}
    local seen,map,count={},nil,0
    for key in pairs(route.points) do if not ID(key) or key>100 then return nil,"Routes support at most 100 ordered points." end; count=count+1 end
    if count~=#route.points then return nil,"Route points must be consecutive." end
    for _,p in ipairs(route.points) do
        if not Point(p) or p.phase then return nil,"Invalid or phased checkpoint." end
        if map and map~=p.mapID then return nil,"A farming loop must stay on one map." end
        map=p.mapID
        if not seen[Key(p)] then
            seen[Key(p)]=true
            result.points[#result.points+1]={mapID=p.mapID,x=p.x,y=p.y,name=p.name,objectID=p.objectID,itemID=p.itemID,
                source=({database=true,matched=true,manual=true,imported=true})[p.source] and p.source or "imported"}
        end
    end
    if #result.points==0 then return nil,"Add at least one checkpoint." end
    return result
end
function F.Add(route,point)
    if InCombatLockdown() then return nil,"Edit routes after combat." end
    if type(route)~="table" or type(route.points)~="table" then return nil,"Create a route first." end
    if not Point(point) or point.phase then return nil,"This location cannot be added." end
    if #route.points>=100 then return nil,"Route limit: 100 points." end
    if route.points[1] and route.points[1].mapID~=point.mapID then return nil,"Use a separate route for each map." end
    for _,p in ipairs(route.points) do if Key(p)==Key(point) then return nil,"That location is already in the route." end end
    route.points[#route.points+1]={mapID=point.mapID,x=point.x,y=point.y,name=point.name,objectID=point.objectID,itemID=point.itemID,source=point.source or "manual"}
    return true,"Checkpoint added."
end
function F.Save(route,id)
    if InCombatLockdown() then return nil,"Save after combat." end
    local copy,err=F.Validate(route); if not copy then return nil,err end
    F.Init(); local count=0
    for key,r in pairs(NS.db.farmingRoutes) do
        count=count+1
        if key~=id and type(r)=="table" and r.name==copy.name then return nil,"A route with that name exists. Rename this draft first." end
    end
    if id and (not ID(id) or not NS.db.farmingRoutes[id]) then return nil,"Saved route no longer exists." end
    if not id then
        if count>=30 then return nil,"Saved route limit: 30." end
        id=1; while NS.db.farmingRoutes[id] do id=id+1 end
    end
    NS.db.farmingRoutes[id]=copy
    return id,"Route saved."
end
function F.Delete(id)
    if InCombatLockdown() or not ID(id) then return false end
    F.Init(); NS.db.farmingRoutes[id]=nil; return true
end
function F.Order(route,origin)
    local copy,err=F.Validate(route); if not copy then return nil,err end
    if not origin or origin.mapID~=copy.points[1].mapID then return nil,"Stand on the route's map to order from your position." end
    local pending=copy.points; copy.points={}; local current=origin
    local width,height=origin.width or 1,origin.height or 1
    while #pending>0 do
        local best,bestDistance
        for i,p in ipairs(pending) do
            local distance=((p.x-current.x)*width)^2+((p.y-current.y)*height)^2
            if not bestDistance or distance<bestDistance then best,bestDistance=i,distance end
            NS.WorkYield()
        end
        current=table.remove(pending,best); copy.points[#copy.points+1]=current
        NS.SetWorkProgress(#copy.points,#route.points,"Ordering farming route"); NS.WorkYield()
    end
    return copy
end
function F.Advance(restart)
    if InCombatLockdown() then return nil,"Continue after combat." end
    local active=NS.farmingRoute; if not active then return nil,"No farming route is active." end
    local nextIndex=restart and 1 or active.index+1
    if nextIndex>#active.route.points then
        if active.route.loop then nextIndex=1 else NS.StopNavigation(); return true,"Route complete." end
    end
    local p=active.route.points[nextIndex]
    if not NS.CanNavigate(p) then return nil,"This checkpoint cannot be mapped. Route position is unchanged." end
    local oldIndex=active.index; active.index=nextIndex
    if not NS.Pin({name=p.name},p,active) then active.index=oldIndex; return nil,"Could not place the route waypoint." end
    return true,"Follow the arrow; gather manually, then click Next spot."
end
function F.Start(route)
    if InCombatLockdown() then return nil,"Start after combat." end
    local copy,err=F.Validate(route); if not copy then return nil,err end
    for _,p in ipairs(copy.points) do if not NS.CanNavigate(p) then return nil,"A checkpoint cannot be mapped. Nothing was started." end end
    NS.StopNavigation(); NS.farmingRoute={route=copy,index=0}
    local ok,message=F.Advance()
    if not ok then NS.farmingRoute=nil
    elseif NS.FarmingMap then NS.FarmingMap.Started() end
    return ok,message
end
local function Hex(s) return (s:gsub(".",function(c) return string.format("%02x",c:byte()) end)) end
local function Unhex(s)
    if #s>96 or #s%2~=0 then return end
    return Name((s:gsub("%x%x",function(c) return string.char(tonumber(c,16)) end)))
end
function F.Export(route)
    local r,err=F.Validate(route); if not r then return nil,err end
    local lines={"FSF1:"..r.kind..":"..(r.loop and "1" or "0")..":"..Hex(r.name)}
    for _,p in ipairs(r.points) do lines[#lines+1]=string.format("%d:%d:%d:%d:%d:%s",p.mapID,math.floor(p.x*1000000+.5),math.floor(p.y*1000000+.5),p.objectID or 0,p.itemID or 0,Hex(p.name)) end
    local text=table.concat(lines,"\n"); if #text>16000 then return nil,"Route export exceeds 16,000 characters." end
    return text
end
function F.Parse(text)
    if type(text)~="string" or #text>16000 then return nil,"Import limit: 16,000 characters." end
    text=text:gsub("\r",""):gsub("\n$","")
    local header,body=text:match("^([^\n]+)\n(.+)$")
    local kind,loop,hex=(header or ""):match("^FSF1:(%a+):([01]):(%x+)$")
    local name=hex and Unhex(hex)
    if not Kind(kind) or not name then return nil,"Invalid Forever farming route header." end
    local route={name=name,kind=kind,loop=loop=="1",points={}}
    for line in (body.."\n"):gmatch("([^\n]*)\n") do
        local map,x,y,object,item,label=line:match("^(%d+):(%d+):(%d+):(%d+):(%d+):(%x+)$")
        map,x,y,object,item=tonumber(map),tonumber(x),tonumber(y),tonumber(object),tonumber(item)
        if not label or not ID(map) or not x or x>1000000 or not y or y>1000000 or not (object==0 or ID(object)) or not (item==0 or ID(item)) then return nil,"Invalid checkpoint data." end
        route.points[#route.points+1]={mapID=map,x=x/1000000,y=y/1000000,objectID=object~=0 and object or nil,itemID=item~=0 and item or nil,name=Unhex(label),source="imported"}
        if #route.points>100 then return nil,"Import limit: 100 points." end
    end
    return F.Validate(route)
end
-- Material IDs are identifiers, not a bundled node database. Names/locations
-- always come from the user's separately installed Forever QuestieDB.
local materials={mining={2770,2771,2772,2775,2776,3858,7911,10620},
    herbs={765,2447,2449,785,2450,2452,2453,3355,3356,3357,3358,3369,3818,3819,3820,3821,8831,8836,8838,8839,8845,8846,13463,13464,13465,13466,13467,13468}}
function F.FindNodes(kind,query,mapID)
    if not Kind(kind) or not ID(mapID) then return nil,"Choose a profession and a readable map ID." end
    local db=LibQuestieDB
    if not db or type(db.RequireContract)~="function" or not db.RequireContract(4) or not db.flavor or string.lower(tostring(db.flavor.expansion))~="forever"
        or not db.Object or not db.Item then return nil,"Enable a Forever QuestieDB with object data, or record/import a route manually." end
    local zone=db.Support and db.Support.Get("ZoneDB")
    local maps=NS.DecodeMap(zone and zone.private and zone.private.areaIdToUiMapId)
    query=string.lower((query or ""):match("^%s*(.-)%s*$"))
    local exact=tonumber(query)
    if exact and not ID(exact) then return nil,"Enter a positive whole item ID." end
    local ids=exact and {exact} or materials[kind]
    local objects,names={},{}
    for _,id in ipairs(ids) do
        local v=db.Item.GetAll(id,{"name","objectDrops"})
        local name=v and NS.CleanName(v[1])
        if name and (exact or query=="" or name:lower():find(query,1,true)) then
            names[#names+1]={name=name,id=id}
            for _,objectID in ipairs(type(v[2])=="table" and v[2] or {}) do if ID(objectID) then objects[objectID]={itemID=id,source="database"} end end
        end
        NS.WorkYield()
    end
    -- Optional name fallback covers nodes absent from quest-oriented item loot
    -- links. These are explicitly unverified candidates, never confirmed yields.
    local objectIDs=db.Object.GetAllIds()
    for i,id in ipairs(objectIDs) do
        if not objects[id] then
            local name=db.Object.Get(id,"name")
            if type(name)=="string" then
                local lower=name:lower()
                for _,material in ipairs(names) do
                    local needle=material.name:lower():gsub(" ore$","")
                    local matched=kind=="herbs" and lower==material.name:lower() or kind=="mining" and lower:find(needle,1,true)
                        and (lower:find("vein",1,true) or lower:find("deposit",1,true) or lower:find("lode",1,true))
                    if matched then objects[id]={itemID=material.id,source="matched"}; break end
                end
            end
        end
        NS.SetWorkProgress(i,#objectIDs,"Finding gathering nodes"); NS.WorkYield()
    end
    local result,seen,skipped={}, {},0
    local keys=NS.WorkKeys(objects); table.sort(keys)
    for _,id in ipairs(keys) do
        local v=db.Object.GetAll(id,{"name","spawns"})
        local name=v and NS.CleanName(v[1])
        if name then
            if #name>48 then name="Object "..id end
            for area,spots in pairs(type(v[2])=="table" and v[2] or {}) do
                if maps[area]==mapID and type(spots)=="table" then
                    for _,xy in ipairs(spots) do
                        if type(xy)=="table" and type(xy[1])=="number" and type(xy[2])=="number" then
                            local p={name=name,mapID=mapID,x=xy[1]/100,y=xy[2]/100,objectID=id,itemID=objects[id].itemID,source=objects[id].source}
                            if Point(p) and not xy[3] and (p.x~=0 or p.y~=0) then
                                if not seen[Key(p)] then seen[Key(p)]=true; result[#result+1]=p end
                            else skipped=skipped+1 end
                        end
                        if #result>=1000 then return result,"First 1,000 locations shown; narrow the material search." end
                        NS.WorkYield()
                    end
                end
            end
        end
        NS.WorkYield()
    end
    return result,string.format("%d possible locations; %d phased/invalid points skipped. These are not live nodes. Exact item IDs support additional materials.",#result,skipped)
end
