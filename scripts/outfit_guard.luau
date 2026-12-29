-- Outfit guard (WRITES GAME STATE: saved outfits, and the worn jacket).
-- The game has no way to save over an existing outfit, so an outfit that changes
-- was changed by the trunk bug: it is put back. New outfits are picked up and
-- deleted ones forgotten without any key press.
--
-- Body armor is never accepted into a trusted copy.
--
-- When the armor comes off, the piece it covered (the jacket) goes back on the
-- character, and only that piece. This changes what the character wears, not the
-- saved outfit. It works for both characters while they are together: the partner puts
-- armor on and off along with the player.

local CHARACTERS = { [0x072B3FF4] = "Jason", [0xD058819F] = "Lucia" }
-- Every body armor item: each color has its own hash. From the wardrobe catalog in VISE
-- (derived from ACDevkit/Kerosene, MIT License).
local ARMOR = {
    -- Jason
    [0x2A434C52] = true,
    [0x63EEBFA8] = true,
    [0xA51741F8] = true,
    [0xCF6B169F] = true,
    [0x3CB0712C] = true,
    [0x92501C6A] = true,
    [0x03FC7FC1] = true,
    [0xE11D3A03] = true,
    [0xC07229A3] = true,
    -- Lucia
    [0xAA9DECEF] = true,
    [0x4F08B5C2] = true,
    [0x5C535057] = true,
    [0x39FC8BAA] = true,
    [0x6EF3077F] = true,
}
-- The game's saved-outfit slots, shared by both characters. The game also keeps
-- scratch slots for the current look (0x9D26590D, 0x765D2DBE) and rewrites them
-- all the time: those must never be restored.
local SAVED_SLOTS = {
    ["0x563E915A"] = true, ["0x6D89BEDC"] = true, ["0x880274E1"] = true,
    ["0x9C0B9D3B"] = true, ["0x9DC7A0B3"] = true, ["0xB8A05664"] = true,
    ["0xCA6379EA"] = true, ["0xE251A9C6"] = true, ["0xFD375F91"] = true,
    ["0xFEFD631D"] = true,
}
local NONE = "0x0000000000000000"
-- Saved outfits hold only clothes (3 to 10 items so far). A slot with more holds a
-- whole look with body and hair, which must not be locked.
local MAX_ITEMS = 20
local SCAN_EVERY = 0.5
local RETRY_EVERY = 5

-- Set from PengVIn's Mods menu through the outfit_guard:config event.
local settings = { protect = true, jacket = true }
-- Nothing is written until the settings arrived, or this long after the script started.
local SETTINGS_WAIT = 5
local configured = false

local timer, clock = 0, 0
local trusted = nil -- trusted[who][outfit] = list of items, persisted
local gone = {} -- outfit title -> scans in a row it was missing while others were there
-- True until a character's outfits were first read after a game load.
local fresh = { Jason = true, Lucia = true }
local failed = {} -- outfit -> { state, at } for restores that did not take
local errors_seen = {}

local function log(text)
    vise.log("[guard] " .. string.sub(text, 1, 240))
end

local function call(name, sig, ...)
    return vise.native.call(name, sig, ...)
end

local function item_hash(item)
    return tonumber("0x" .. string.sub(item, 11))
end

local function items_of(collection)
    local out = {}
    for i = 0, 255 do
        local item = call("VISE::_GET_OUTFIT_COLLECTION_ITEM", "i32,i32->u64", collection, i)
        if item == NONE then
            break
        end
        table.insert(out, item)
    end
    return out
end

-- The handle belongs to the game: never release it.
local function outfit_handle(who_hash, outfit)
    local handle = call("PERSCHAR::_GET_HANDLE_OF_PERSCHAR_OUTFIT", "u32,u32->u32", who_hash, outfit)
    if type(handle) ~= "number" then
        return nil
    end
    return bit32.band(handle, 0xFFFFFFFF)
end

local function without_armor(items)
    local out = {}
    for _, item in items do
        if not ARMOR[item_hash(item)] then
            table.insert(out, item)
        end
    end
    return out
end

-- Items in a that are not in b.
local function missing_from(a, b)
    local out = {}
    for _, item in a do
        if not table.find(b, item) then
            table.insert(out, item)
        end
    end
    return out
end

local function restore(title, handle, good, current)
    local extra = missing_from(current, good)
    local lost = missing_from(good, current)
    if #extra == 0 and #lost == 0 then
        failed[title] = nil
        return
    end

    local state = table.concat(current, " ")
    local last = failed[title]
    if last and last.state == state and clock - last.at < RETRY_EVERY then
        return
    end
    local first_try = not last or last.state ~= state

    if first_try then
        log(title .. " was changed. extra: " .. table.concat(extra, " "))
        log(title .. " lost: " .. table.concat(lost, " "))
    end
    for _, item in extra do
        call("MISC::_REMOVE_OUTFIT_COLLECTION_ITEM", "i32,u32->b", handle, item_hash(item))
    end
    for _, item in lost do
        call("MISC::_INSERT_OUTFIT_COLLECTION_ITEM", "i32,u64->b", handle, item)
    end

    local after = items_of(handle)
    if #missing_from(after, good) == 0 and #missing_from(good, after) == 0 then
        failed[title] = nil
        log("restored " .. title)
    else
        if first_try then
            log("restore FAILED " .. title)
            log(title .. " now: " .. table.concat(after, " "))
        end
        failed[title] = { state = table.concat(after, " "), at = clock }
    end
end

-- After loading: the trunk bug adds armor and nothing else, and may hide a piece or two.
-- Any other difference means this save simply has another outfit in that slot.
local function is_ours(good, current)
    local clothes = without_armor(current)
    local lost = #missing_from(good, current)
    local armored = #clothes < #current
    return #missing_from(clothes, good) == 0 and (lost == 0 or armored and lost <= 2)
end

local function scan()
    local who_hash = call("PLAYER::_GET_PLAYER_CHARACTER_HASH", "i32->u32", 0)
    who_hash = type(who_hash) == "number" and bit32.band(who_hash, 0xFFFFFFFF) or 0
    if who_hash == 0 then
        fresh = { Jason = true, Lucia = true } -- loading
        return
    end
    local who = CHARACTERS[who_hash]
    if not who then
        return
    end

    -- Read every slot first. All of them empty means the save is not loaded yet.
    local slots, any = {}, false
    for key in SAVED_SLOTS do
        local handle = outfit_handle(who_hash, tonumber(key))
        local items = handle and items_of(handle) or {}
        slots[key] = { handle = handle, items = items }
        any = any or #items > 0
    end
    if not any then
        fresh = { Jason = true, Lucia = true }
        return
    end

    if trusted == nil then
        trusted = vise.storage.get("trusted") or {}
    end
    local mine = trusted[who] or {}
    trusted[who] = mine
    local dirty = false

    for key, slot in slots do
        local title = who .. " " .. key
        local good = mine[key]
        if #slot.items > MAX_ITEMS then
            gone[title] = nil
            if good then
                mine[key] = nil
                dirty = true
                log("whole look, not protecting " .. title .. " (" .. #slot.items .. " items)")
            end
        elseif #slot.items == 0 then
            if good then
                gone[title] = (gone[title] or 0) + 1
                if gone[title] >= 2 then
                    mine[key] = nil
                    gone[title] = nil
                    failed[title] = nil
                    dirty = true
                    log("deleted, no longer protecting " .. title)
                end
            end
        else
            gone[title] = nil
            if good and fresh[who] and not is_ours(good, slot.items) then
                log("this save has another outfit in " .. title)
                good = nil
            end
            if not good then
                good = without_armor(slot.items)
                if #good > 0 then
                    mine[key] = good
                    dirty = true
                    log("now protecting " .. title .. " (" .. #good .. " items)")
                end
            end
            if settings.protect and #good > 0 then
                restore(title, slot.handle, good, slot.items)
            end
        end
    end
    fresh[who] = false

    if dirty and not vise.storage.set("trusted", trusted) then
        log("could not save the trusted copies")
    end
end

-- Putting the covered jacket back after the armor comes off.
local SETTLE = 0.6 -- time for the game to put it back by itself first
local GIVE_UP = 5
local COVER_WINDOW = 1.5 -- after armor or an outfit goes on, how long to look for what is covered
local MAX_OTHER = 2 -- more other pieces missing means the character changed clothes
local FORGET_AFTER = 10 -- a character not seen for this long may have changed in the meantime

-- before: what was worn just before the armor. key: the saved outfit under it, or nil and
-- under: the whole look from before the armor.
-- covered: the pieces of that outfit the armor hides.
local function no_vest()
    return { on = false, before = nil, under = nil, key = nil, since = 0, covered = {}, removed_at = nil, seen = clock }
end
local vests = {} -- name -> see no_vest
local jobs = {} -- name -> { collection, owned, request, ped, at }

local function release_job(who)
    local job = jobs[who]
    if job and job.owned then
        pcall(call, "MISC::_RELEASE_OUTFIT_COLLECTION", "i32->", job.collection)
    end
    jobs[who] = nil
end

local function exists(ped)
    return type(ped) == "string" and call("ENTITY::DOES_ENTITY_EXIST", "h->b", ped) == true
end

-- The other character, if they are in the world.
local function partner_ped(hash)
    if bit32.band(call("PLAYER::_GET_PARTNER_PLAYER_CHARACTER_HASH", "->u32"), 0xFFFFFFFF) ~= hash then
        return nil
    end
    local ped = call("PLAYER::_GET_PARTNER_PED", "->h")
    return exists(ped) and ped or nil
end

-- A temporary copy of what the ped wears. The caller releases it.
local function copy_worn(ped)
    local c = call("MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
    if type(c) ~= "number" or c % 65536 == 65535 then
        return nil
    end
    local ok, copied = pcall(call, "MISC::_COPY_PED_OUTFIT_TO_COLLECTION", "h,i32->b", ped, c)
    if ok and copied then
        return c
    end
    call("MISC::_RELEASE_OUTFIT_COLLECTION", "i32->", c)
    return nil
end

local function has_hash(items, hash)
    for _, item in items do
        if item_hash(item) == hash then
            return true
        end
    end
    return false
end

-- Called while the armor is on.
local function note_covered(vest, who_hash, who, worn, just_put_on)
    local active = call("PERSCHAR::_GET_ACTIVE_PERSCHAR_OUTFIT_HASH", "u32,b->u32", who_hash, false)
    local key = string.format("0x%08X", bit32.band(active, 0xFFFFFFFF))
    local good = trusted and trusted[who] and trusted[who][key]
    if good and fresh[who] and not vest.before then
        return -- the trusted copy may belong to another save
    end
    if not good and just_put_on then
        vest.key = nil
        vest.under = vest.before
        vest.since = clock
    end
    if not good or not vest.key then
        -- Not a saved outfit: what vanished as the armor went on is what it covers.
        if not vest.key and vest.before and clock - vest.since <= COVER_WINDOW then
            local lost = {}
            for _, item in vest.before do
                if not has_hash(worn, item_hash(item)) then
                    table.insert(lost, item)
                end
            end
            vest.covered = #lost <= MAX_OTHER and lost or {}
        end
        if not good then
            return
        end
    end
    if just_put_on or key ~= vest.key then
        if not just_put_on then
            vest.before = nil -- another outfit was picked over the armor
        end
        vest.key = key
        vest.since = clock
    end
    if clock - vest.since > COVER_WINDOW then
        return -- what goes missing later was taken off by the player
    end
    vest.covered = {}
    for _, item in good do
        local hash = item_hash(item)
        if not has_hash(worn, hash) and (not vest.before or has_hash(vest.before, hash)) then
            table.insert(vest.covered, item)
        end
    end
end

local function start_dressing(vest, ped, who_hash, who, collection, worn)
    local missing = {}
    for _, item in vest.covered do
        if not has_hash(worn, item_hash(item)) then
            table.insert(missing, item)
        end
    end
    if #missing == 0 then
        log(who .. ", armor off: nothing to put back")
        return false
    end

    local good = vest.key and trusted and trusted[who] and trusted[who][vest.key] or vest.under or {}
    local other = 0
    for _, item in good do
        if not has_hash(worn, item_hash(item)) and not table.find(missing, item) then
            other = other + 1
        end
    end
    if other > MAX_OTHER then
        log(who .. ", armor off: changed clothes since, leaving them alone")
        return false
    end
    log(who .. ", armor off: putting back " .. table.concat(missing, " "))

    local inserted = true
    for _, item in missing do
        inserted = call("MISC::_INSERT_OUTFIT_COLLECTION_ITEM", "i32,u64->b", collection, item) and inserted
    end
    local target, owned = collection, true
    if not inserted then
        if other > 0 or not vest.key then
            log("piece not loaded, leaving your clothes alone")
            return false
        end
        -- Nothing else differs, so wearing the whole stored outfit adds only this piece.
        log("piece not loaded, applying the stored outfit")
        target, owned = outfit_handle(who_hash, tonumber(vest.key)), false
    end
    if not target or not call("VISE::_LOAD_OUTFIT_COLLECTION", "i32->b", target) then
        log("could not put the jacket back")
        return false
    end
    jobs[who] = { collection = target, owned = owned, ped = ped, at = clock }
    -- Our temporary copy stays alive only if the job owns it.
    return owned
end

local function poll_job(who)
    local job = jobs[who]
    if not job.request then
        job.request = call("MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION", "i32->h", job.collection)
    end
    if not exists(job.ped) then
        release_job(who)
    elseif call("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", job.request) then
        call("INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED", "h,h,b->b", job.ped, job.request, false)
        log(who .. ": put back on")
        release_job(who)
    elseif clock - job.at > GIVE_UP then
        log(who .. ": the clothes did not load in time")
        release_job(who)
    end
end

local function watch_ped(ped, who_hash, who)
    local vest = vests[who]
    if not vest or clock - vest.seen > FORGET_AFTER then
        vest = no_vest()
        vests[who] = vest
    end

    local collection = copy_worn(ped)
    if not collection then
        return
    end
    local keep = false
    local ok, err = pcall(function()
        local worn = items_of(collection)
        if #worn == 0 then
            return
        end
        vest.seen = clock
        local on = #without_armor(worn) < #worn
        if on then
            vest.removed_at = nil
            note_covered(vest, who_hash, who, worn, not vest.on and vest.before ~= nil)
        else
            if vest.on then
                vest.removed_at = clock
            end
            vest.before = worn
        end
        if on ~= vest.on then
            log(who .. (on and ": armor on" or ": armor off"))
        end
        vest.on = on
        if vest.removed_at and clock - vest.removed_at >= SETTLE and not jobs[who] then
            vest.removed_at = nil
            keep = start_dressing(vest, ped, who_hash, who, collection, worn)
        end
    end)
    if not keep then
        call("MISC::_RELEASE_OUTFIT_COLLECTION", "i32->", collection)
    end
    if not ok then
        error(err)
    end
end

local function watch_player()
    local hash = bit32.band(call("PLAYER::_GET_PLAYER_CHARACTER_HASH", "i32->u32", 0), 0xFFFFFFFF)
    if hash == 0 then
        vests = {} -- loading
    elseif CHARACTERS[hash] then
        watch_ped(call("PLAYER::PLAYER_PED_ID", "->h"), hash, CHARACTERS[hash])
    end
end

local function watch_partner()
    local current = bit32.band(call("PLAYER::_GET_PLAYER_CHARACTER_HASH", "i32->u32", 0), 0xFFFFFFFF)
    if not CHARACTERS[current] then
        return
    end
    for hash, who in CHARACTERS do
        local ped = hash ~= current and partner_ped(hash)
        if ped then
            watch_ped(ped, hash, who)
        end
    end
end

vise.on_unload(function(reason)
    if reason ~= "shutdown" then
        for _, who in CHARACTERS do
            release_job(who)
        end
    end
end)

local function guard(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok and not errors_seen[tostring(err)] then
        errors_seen[tostring(err)] = true
        log("ERROR " .. tostring(err))
    end
end

vise.on_tick(function(dt)
    if not vise.native.available() then
        return
    end
    clock = clock + dt
    timer = timer + dt

    for _, who in CHARACTERS do
        if jobs[who] then
            guard(poll_job, who)
        end
    end

    if timer >= SCAN_EVERY and (configured or clock >= SETTINGS_WAIT) then
        timer = 0
        guard(scan)
        if settings.jacket then
            guard(watch_player)
            guard(watch_partner)
        else
            vests = {}
        end
    end
end)

pcall(vise.events.on, "outfit_guard:config", function(data)
    if type(data) ~= "table" then
        return
    end
    if not configured then
        configured = true
        log("settings received from the menu")
    end
    for _, key in { "protect", "jacket" } do
        if type(data[key]) == "boolean" and data[key] ~= settings[key] then
            settings[key] = data[key]
            log("setting " .. key .. " = " .. tostring(data[key]))
        end
    end
end)

log("loaded")
