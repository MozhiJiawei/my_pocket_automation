local M={}
local shared_targets={'heifeng','shuilu','chechi'}
local standard_claimed_key='jiuyoudungeonsstandardclaimed'

function M.automatic(ctx)
    return ctx.config.step=='daily' and ctx.config.automatic_dungeons==true and ctx.config.dungeons==nil
end

function M.claim_rewards(ctx,id)
    if not ctx.account or ctx.account.claim_dungeon_rewards~=true then return false end
    return id~='jiuyou' or ctx.account.claim_jiuyou_rewards==true
end

local function first_dungeon(ctx)
    return ctx.account.replace_wuji_with_jiuyou==true and 'jiuyou' or 'wuji'
end

local function completion_prefix(first)
    return first=='jiuyou' and 'jiuyoudungeons' or 'dungeons'
end

local function aggregate_key(ctx,first)
    local prefix=completion_prefix(first)
    if ctx.account.claim_dungeon_rewards~=true then return prefix..'cleared' end
    if first=='jiuyou' and not M.claim_rewards(ctx,first) then return standard_claimed_key end
    return prefix..'claimed'
end

local function read_aggregate(ctx,first)
    local completion=require('completion')
    local key=aggregate_key(ctx,first)
    local highest=completion_prefix(first)..'claimed'
    local record=completion.read(ctx,key)
    if record or key==highest then return record end
    if first=='jiuyou' and key~=standard_claimed_key then record=completion.read(ctx,standard_claimed_key) end
    return record or completion.read(ctx,highest)
end

function M.completed(ctx)
    if M.automatic(ctx) then return read_aggregate(ctx,first_dungeon(ctx)) end
end

function M.item_cleared(ctx,id)
    if ctx.account and not M.claim_rewards(ctx,id) then
        return require('completion').read(ctx,id..'cleared')
    end
end

function M.mark_item_cleared(ctx,id)
    if ctx.config.step=='daily' and not M.claim_rewards(ctx,id) then
        require('completion').write(ctx,id..'cleared','done','reward_intentionally_unclaimed')
    end
end

function M.rewards_scope_complete(ctx)
    if M.automatic(ctx) then return not not M.completed(ctx) end
    local completion=require('completion')
    for _,id in ipairs(ctx.config.dungeons or {'wuji','chechi'}) do
        if not completion.read(ctx,id) and not M.item_cleared(ctx,id) then return false end
    end
    return true
end

local function current_scope(ctx)
    local verified=ctx.dungeon_scope
    if verified and ctx.identity_verified and verified.account==ctx.account and
        verified.date==ctx.config.business_date and verified.date==os.date('%Y%m%d') and
        verified.key==aggregate_key(ctx,first_dungeon(ctx)) then return verified end
end

function M.prior_item_verified(ctx,id)
    local verified=M.automatic(ctx) and current_scope(ctx)
    if not verified or not verified.prior_shared_scope then return false end
    for _,target in ipairs(shared_targets) do
        if id==target then return true end
    end
    return id=='pingding' and not not (require('completion').read(ctx,id) or M.item_cleared(ctx,id))
end

function M.resolve(ctx)
    if not M.automatic(ctx) then return ctx.config.dungeons or {'wuji','chechi'} end
    if not ctx.identity_verified then return nil,'dungeon_scope_identity_not_verified' end
    local date=ctx.config.business_date
    if not date or date~=os.date('%Y%m%d') then return nil,'dungeon_scope_date_not_verified' end
    local verified=current_scope(ctx)
    if verified then return verified.targets end
    local first=first_dungeon(ctx)
    local key=aggregate_key(ctx,first)
    if first=='jiuyou' and (read_aggregate(ctx,'wuji') or
        (M.claim_rewards(ctx,first) and require('completion').read(ctx,standard_claimed_key))) then
        -- All other required dungeons already meet the current claim policy.
        local targets={'jiuyou'}
        ctx.dungeon_scope={account=ctx.account,date=date,key=key,targets=targets,prior_shared_scope=true}
        require('dfx.log').write(ctx,'dungeon_scope','shared_dungeons_verified=true selected=jiuyou')
        return targets
    end
    if not require('tasks.rewards.task').verify_task_completed(ctx,'zhuagui') then
        return nil,'zhuagui_not_verified_complete'
    end
    local count,reason=require('tasks.rewards.inventory').ghost_count(ctx)
    if count~=2 and count~=3 then return nil,reason or 'ghost_gourd_count_not_verified' end
    local targets={first}
    for _,target in ipairs(shared_targets) do targets[#targets+1]=target end
    if count==2 then targets[#targets+1]='pingding' end
    ctx.dungeon_scope={account=ctx.account,date=date,key=key,targets=targets}
    require('dfx.log').write(ctx,'dungeon_scope','ghost_gourds='..count..' selected='..table.concat(targets,','))
    return targets
end

function M.mark_complete(ctx)
    local verified=M.automatic(ctx) and current_scope(ctx)
    if verified then
        require('completion').write(ctx,verified.key,'done','selected_dungeons_verified')
    end
end

return M
