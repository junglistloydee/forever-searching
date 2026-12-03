local _, NS = ...
local jobs, threads = {}, {}
local order, scheduled, pumping = {}, false, false
local sharedDeadline, sharedSteps
local Clock, Pump
function NS.InWork() return threads[coroutine.running()]~=nil end
function NS.SetWorkStage(label)
    local job = threads[coroutine.running()]
    if job then job.stage, job.checked, job.total = label, nil, nil end
end

function NS.SetWorkProgress(checked, total, label)
    local job = threads[coroutine.running()]
    if job then
        job.checked, job.total = checked, total
        if label then job.stage = label end
    end
end

function NS.WorkKeys(source)
    local keys = {}
    for key in pairs(source) do keys[#keys+1]=key; NS.WorkYield() end
    return keys
end

function NS.CancelSearchWork()
    NS.CancelWork("search")
    NS.PauseWork("catalogue")
    if NS.catalogueLoading then NS.catalogueStarted=nil; NS.catalogueLoading=false end
    for _, kind in ipairs({"item","quest"}) do
        NS.PauseWork(kind .. "Index")
        if NS[kind .. "Loading"] then
            NS[kind .. "Loading"]=false
            NS[kind .. "Status"]=nil
        end
    end
end

local searchJobs={{"catalogue", "Loading NPCs"}, {"itemIndex", "Loading items"},
    {"questIndex", "Loading quests"}, {"search", "Finding closest sources"}, {"farming", "Finding gathering locations"}}
function NS.HasSearchWork()
    for _,entry in ipairs(searchJobs) do
        local job=jobs[entry[1]]
        if job and not job.paused then return true end
    end
    return false
end
function NS.SearchActivity()
    for _, entry in ipairs(searchJobs) do
        local job = jobs[entry[1]]
        if job and not job.paused then return job.stage or entry[2], job.checked, job.total, entry[1] end
    end
end
Clock = function()
    return debugprofilestop and debugprofilestop() or os.clock() * 1000
end

function NS.WorkYield()
    local job = threads[coroutine.running()]
    if not job then return end
    job.steps = job.steps + 1
    sharedSteps = (sharedSteps or 0) + 1
    if job.steps >= 128 or sharedSteps >= 128 or Clock() >= job.deadline then coroutine.yield() end
end

local function Schedule()
    if scheduled then return end
    for _,job in pairs(jobs) do
        if not job.paused then
            scheduled=true
            C_Timer.After(InCombatLockdown() and 0.2 or 0.01,function() scheduled=false; Pump(true) end)
            return
        end
    end
end

function NS.CancelWork(key)
    local job = jobs[key]
    if job then threads[job.thread], jobs[key] = nil, nil end
end

function NS.PauseWork(key)
    if jobs[key] then jobs[key].paused=true end
end
function NS.WorkPaused(key) return jobs[key] and jobs[key].paused == true end
function NS.ResumeWork(key)
    if not NS.WorkPaused(key) then return false end
    jobs[key].paused=false; Schedule(); return true
end

Pump = function(reset)
    if pumping then return end
    if InCombatLockdown() then Schedule(); return end
    if reset or not sharedDeadline then sharedDeadline,sharedSteps=Clock()+3,0 end
    pumping=true
    local visits=#order
    while visits>0 and sharedSteps<128 and Clock()<sharedDeadline do
        visits=visits-1
        local job=table.remove(order,1)
        if jobs[job.key]==job then
            if not job.paused then
                job.deadline,job.steps=sharedDeadline,0
                local ok,result=coroutine.resume(job.thread)
                if not ok or coroutine.status(job.thread)=="dead" then
                    jobs[job.key],threads[job.thread]=nil,nil
                    if ok then job.complete(result) elseif job.failed then job.failed(result) end
                end
            end
            if jobs[job.key]==job then order[#order+1]=job end
        end
    end
    pumping=false; Schedule()
end

function NS.RunWork(key, work, complete, failed)
    NS.CancelWork(key)
    local job={key=key,thread=coroutine.create(work),complete=complete,failed=failed}
    jobs[key],threads[job.thread]=job,job
    order[#order+1]=job
    if scheduled or pumping then Schedule() else Pump(false) end
end

function NS.SortResults(items, less)
    -- Native table.sort cannot yield. Merge sort keeps large result lists inside
    -- the same cooperative frame budget as location indexing and filtering.
    local size, width, buffer = #items, 1, {}
    local passes, span = 0, 1
    while span < size do passes=passes+1; span=span*2 end
    local checked=0
    NS.SetWorkProgress(0,size*passes,"Sorting results")
    while width < size do
        for start = 1, size, width * 2 do
            local middle, finish = math.min(start + width - 1, size), math.min(start + width * 2 - 1, size)
            local left, right = start, middle + 1
            for index = start, finish do
                if left <= middle and (right > finish or not less(items[right], items[left])) then
                    buffer[index], left = items[left], left + 1
                else buffer[index], right = items[right], right + 1 end
                checked=checked+1; NS.SetWorkProgress(checked,size*passes)
                if index % 64 == 0 then NS.WorkYield() end
            end
        end
        items, buffer, width = buffer, items, width * 2
    end
    return items
end
