local _,NS=...
local indexes=setmetatable({},{__mode="k"})
local versions=setmetatable({},{__mode="k"})
local cache={}
local resetGeneration=0
NS.searchGeneration=0
-- A source is one catalogue (or personal sightings), never a game setting.
function NS.InvalidateSearch(source,key)
    NS.searchGeneration=NS.searchGeneration+1
    if not source then
        resetGeneration=resetGeneration+1
        cache={}; indexes=setmetatable({},{__mode="k"}); versions=setmetatable({},{__mode="k"})
        return
    end
    versions[source]=(versions[source] or 0)+1
    for i=#cache,1,-1 do if cache[i].source==source then table.remove(cache,i) end end
    local index=indexes[source]
    if key and index then index.dirty[key]=true else indexes[source]=nil end
end
local function Update(index,key,record,text)
    -- Remove old postings before adding renamed or newly cached descriptions.
    for token in pairs(index.tokens[key] or {}) do
        local posting=index.postings[token]
        if posting and posting.keys[key] then
            posting.keys[key]=nil; posting.count=posting.count-1
            if posting.count==0 then index.postings[token]=nil end
        end
        NS.WorkYield()
    end
    index.tokens[key]=nil
    if not record then return end
    local value=string.lower(text(record)); local seen={}
    index.tokens[key]=seen
    for offset=1,#value-2 do
        local token=value:sub(offset,offset+2)
        if not seen[token] then
            seen[token]=true
            local posting=index.postings[token] or {keys={},count=0}
            index.postings[token]=posting
            if not posting.keys[key] then posting.keys[key]=true; posting.count=posting.count+1 end
        end
        if offset%64==0 then NS.WorkYield() end
    end
    index.tokens[key]=seen
end
function NS.MatchKeys(kind,source,query,text,match)
    local id=tonumber(query)
    if id and query:match("^%d+$") then return source[id] and {id} or {} end
    if not NS.InWork() then
        local keys={}; for key,entry in pairs(source) do if match(entry,key) then keys[#keys+1]=key end end; return keys
    end
    local stamp=versions[source] or 0
    local generation=resetGeneration
    for i,entry in ipairs(cache) do
        if entry.kind==kind and entry.source==source and entry.query==query then
            table.remove(cache,i); table.insert(cache,1,entry); return entry.keys
        end
    end
    NS.SetWorkStage("Preparing "..kind.." search")
    -- Every meaningful item word is mandatory, but stop words are not.
    local terms=kind=="item" and NS.PrepareItemQuery(query) or {query}
    if #terms==0 then terms={query} end
    local hasToken=false
    for _,term in ipairs(terms) do if #term>=3 then hasToken=true end end
    local candidates
    if hasToken then
        local index=indexes[source]
        if not index then
            index={postings={},tokens={},dirty={}}
            local keys=NS.WorkKeys(source)
            for i,key in ipairs(keys) do
                Update(index,key,source[key],text)
                NS.SetWorkProgress(i,#keys,"Indexing "..kind); NS.WorkYield()
            end
        else
            -- Keep dirty markers until the whole batch completes. Cancellation
            -- can resume by rebuilding these entries without losing updates.
            local dirty=NS.WorkKeys(index.dirty)
            for _,key in ipairs(dirty) do Update(index,key,source[key],text); NS.WorkYield() end
        end
        if stamp==(versions[source] or 0) and generation==resetGeneration then
            index.dirty={}; indexes[source]=index
        else
            -- Data changed while yielding: use a full match pass for this request.
            indexes[source]=nil
            candidates=NS.WorkKeys(source)
        end
        if not candidates then
            local smallest
            for _,term in ipairs(terms) do
                for offset=1,#term-2 do
                    local posting=index.postings[term:sub(offset,offset+2)]
                    if not posting then smallest={keys={},count=0}; break end
                    if not smallest or posting.count<smallest.count then smallest=posting end
                end
                if smallest and smallest.count==0 then break end
            end
            candidates=smallest and NS.WorkKeys(smallest.keys) or NS.WorkKeys(source)
        end
    else candidates=NS.WorkKeys(source) end
    local keys={}
    NS.SetWorkProgress(0,#candidates,"Checking "..kind)
    for i,key in ipairs(candidates) do
        if source[key] and match(source[key],key) then keys[#keys+1]=key end
        NS.SetWorkProgress(i,#candidates); NS.WorkYield()
    end
    if stamp==(versions[source] or 0) and generation==resetGeneration then
        table.insert(cache,1,{kind=kind,source=source,query=query,keys=keys})
        while #cache>12 do table.remove(cache) end
    end
    return keys
end
