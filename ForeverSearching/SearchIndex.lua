local _,NS=...
local indexes=setmetatable({},{__mode="k"})
local cache={}
NS.searchGeneration=0
function NS.InvalidateSearch()
    NS.searchGeneration=NS.searchGeneration+1; cache={}; indexes=setmetatable({},{__mode="k"})
end
function NS.MatchKeys(kind,source,query,text,match)
    local id=tonumber(query)
    if id and query:match("^%d+$") then return source[id] and {id} or {} end
    if not NS.InWork() then
        local keys={}; for key,entry in pairs(source) do if match(entry,key) then keys[#keys+1]=key end end; return keys
    end
    local stamp=NS.searchGeneration
    for i,entry in ipairs(cache) do
        if entry.kind==kind and entry.source==source and entry.query==query then
            table.remove(cache,i); table.insert(cache,1,entry); return entry.keys
        end
    end
    NS.SetWorkStage("Preparing "..kind.." search")
    local candidates
    if kind~="item" and #query>=3 then
        local index=indexes[source]
        if not index then
            local built={}
            for key,record in pairs(source) do
                local value=string.lower(text(record)); local seen={}
                for offset=1,#value-2 do
                    local token=value:sub(offset,offset+2)
                    if not seen[token] then
                        seen[token]=true; built[token]=built[token] or {}; built[token][#built[token]+1]=key
                    end
                    if offset%64==0 then NS.WorkYield() end
                end
                NS.WorkYield()
            end
            index=built
            if stamp==NS.searchGeneration then indexes[source]=index end
        end
        candidates=index[query:sub(1,3)] or {}
    else candidates=NS.WorkKeys(source) end
    local keys={}
    NS.SetWorkProgress(0,#candidates,"Checking "..kind)
    for i,key in ipairs(candidates) do
        if source[key] and match(source[key],key) then keys[#keys+1]=key end
        NS.SetWorkProgress(i,#candidates); NS.WorkYield()
    end
    if stamp==NS.searchGeneration then
        table.insert(cache,1,{kind=kind,source=source,query=query,keys=keys})
        while #cache>12 do table.remove(cache) end
    end
    return keys
end
