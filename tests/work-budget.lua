-- Shared frame budget and paused coroutine regression, without client mocks.
local NS,queue,clock={},{},0
local steps={a=0,b=0}; local completed=0
function debugprofilestop() return clock end
function InCombatLockdown() return false end
C_Timer={After=function(_,callback) queue[#queue+1]=callback end}
assert(loadfile("ForeverSearching/Work.lua"))("ForeverSearching",NS)
local function work(key)
    return function()
        for _=1,100 do steps[key]=steps[key]+1; clock=clock+0.2; NS.WorkYield() end
    end
end
NS.RunWork("a",work("a"),function() completed=completed+1 end)
NS.RunWork("b",work("b"),function() completed=completed+1 end)
assert(clock<=3.21,"Initial jobs share one budget")
local maximum=clock
while #queue>0 do
    local before=clock; table.remove(queue,1)(); maximum=math.max(maximum,clock-before)
end
assert(completed==2 and steps.a==100 and steps.b==100,"Both jobs complete without starvation")
assert(maximum<=3.21,"Scheduled frames share one budget")
local reads,done=0,false
NS.RunWork("itemIndex",function()
    for _=1,100 do reads=reads+1; clock=clock+0.2; NS.WorkYield() end
end,function() done=true end)
-- Allow a slice if the last frame's shared budget was exhausted.
if reads==0 then table.remove(queue,1)() end
local pausedAt=reads; assert(pausedAt>0 and pausedAt<100)
NS.PauseWork("itemIndex")
while #queue>0 do table.remove(queue,1)() end
assert(reads==pausedAt and not done,"Paused loading performs no hidden work")
assert(NS.ResumeWork("itemIndex"))
while #queue>0 do table.remove(queue,1)() end
assert(reads==100 and done,"Resumed loading never rereads completed entries")
local published=false
NS.RunWork("search",function() coroutine.yield(); return true end,function() published=true end)
NS.CancelWork("search")
while #queue>0 do table.remove(queue,1)() end
assert(not published,"Cancelled searches cannot publish")
print(string.format("PASS: shared work budget %.2fms, fair completion, paused loading resumes exactly",maximum))
