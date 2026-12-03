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
-- Persist only completed catalogue indexes in this addon's SavedVariables.
-- Current source text is always compared, including same-version DB changes.
local function Store(source)
    if not NS.db then return end
    local label=source==NS.records and "npc" or source==NS.items and "item" or source==NS.quests and "quest"
    if not label then return end
    local locale=type(GetLocale)=="function" and GetLocale() or "unknown"
    local build=type(GetBuildInfo)=="function" and select(2,GetBuildInfo()) or "unknown"
    local context=tostring(locale)..":"..tostring(build)
    local saved=NS.db.searchIndexCache
    if type(saved)~="table" or saved.schema~=1 or saved.context~=context or type(saved.entries)~="table" then
        saved={schema=1,context=context,entries={}}; NS.db.searchIndexCache=saved
    end
    return saved.entries,label
end
function NS.ClearSearchIndexCache()
    if InCombatLockdown() then return false end
    NS.CancelSearchWork()
    if NS.db then NS.db.searchIndexCache=nil end
    NS.InvalidateSearch()
    NS.indexCacheStats=nil
    if NS.ui then NS.ui.waitingForData,NS.ui.searchPending=false,false end
    return true
end
local function ValidSaved(index)
    if type(index)~="table" or index.complete~=true or type(index.texts)~="table"
        or type(index.postings)~="table" or type(index.edgeCount)~="number" then return false end
    local entries,edges=0,0
    for key,value in pairs(index.texts) do
        if type(key)~="number" or key<=0 or key%1~=0 or type(value)~="string" or #value>20000 then return false end
        entries=entries+1; if entries>200000 then return false end
        NS.WorkYield()
    end
    for token,posting in pairs(index.postings) do
        if type(token)~="string" or #token~=3 or type(posting)~="table" or type(posting.keys)~="table"
            or type(posting.count)~="number" then return false end
        local count=0
        for key,present in pairs(posting.keys) do
            if present~=true or not index.texts[key] then return false end
            count=count+1; if count%128==0 then NS.WorkYield() end
        end
        if count==0 or count~=posting.count then return false end
        edges=edges+count; NS.WorkYield()
    end
    return edges==index.edgeCount
end
local function Restore(source,text,kind)
    local entries,label=Store(source)
    if not entries then return end
    local index=entries[label]
    if not index then return end
    NS.SetWorkStage("Validating saved "..kind.." index")
    if not ValidSaved(index) then entries[label]=nil; return end
    index.dirty={}
    local checked=0
    local keys=NS.WorkKeys(source)
    for _,key in ipairs(keys) do
        local record=source[key]
        if not record or index.texts[key]~=string.lower(text(record)) then index.dirty[key]=true end
        checked=checked+1
        NS.SetWorkProgress(checked,#keys,"Checking saved "..kind.." index"); NS.WorkYield()
    end
    for key in pairs(index.texts) do if not source[key] then index.dirty[key]=true end; NS.WorkYield() end
    return index
end
local function Update(index,key,record,text)
    -- Old text is enough to remove postings; no duplicate per-record token maps
    -- need to be written to the SavedVariables file.
    index.complete=false
    local old=index.texts[key] or ""
    for offset=1,#old-2 do
        local token=old:sub(offset,offset+2)
        local posting=index.postings[token]
        if posting and posting.keys[key] then
            posting.keys[key]=nil; posting.count=posting.count-1; index.edgeCount=index.edgeCount-1
            if posting.count==0 then index.postings[token]=nil end
        end
        if offset%64==0 then NS.WorkYield() end
    end
    index.texts[key]=nil
    if not record then return end
    local value=string.lower(text(record))
    -- Set before yielding so cancellation can remove partial postings next time.
    index.texts[key]=value
    for offset=1,#value-2 do
        local token=value:sub(offset,offset+2)
        local posting=index.postings[token] or {keys={},count=0}
        index.postings[token]=posting
        if not posting.keys[key] then
            posting.keys[key]=true; posting.count=posting.count+1; index.edgeCount=index.edgeCount+1
        end
        if offset%64==0 then NS.WorkYield() end
    end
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
        local restored=false
        if not index then index=Restore(source,text,kind); restored=index~=nil end
        local rebuilt=0
        if not index then
            index={postings={},texts={},dirty={},edgeCount=0}
            local keys=NS.WorkKeys(source)
            for i,key in ipairs(keys) do
                Update(index,key,source[key],text); rebuilt=rebuilt+1
                NS.SetWorkProgress(i,#keys,"Indexing "..kind); NS.WorkYield()
            end
        else
            -- Keep dirty markers until the whole batch completes. Cancellation
            -- can resume by rebuilding these entries without losing updates.
            local dirty=NS.WorkKeys(index.dirty)
            for _,key in ipairs(dirty) do Update(index,key,source[key],text); rebuilt=rebuilt+1; NS.WorkYield() end
        end
        if stamp==(versions[source] or 0) and generation==resetGeneration then
            index.dirty={}; index.complete=true; indexes[source]=index
            local entries,label=Store(source)
            if entries then
                entries[label]=index
                NS.indexCacheStats=NS.indexCacheStats or {}
                NS.indexCacheStats[label]={restored=restored,rebuilt=rebuilt}
            end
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
