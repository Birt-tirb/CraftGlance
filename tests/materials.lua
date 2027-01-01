local addon, frames = {}, {}
local player = {guid = "Player-A", name = "Ari", realm = "Normal", faction = "Alliance", realmID = 1}
local normalizedRealm
local clock, bankVisible, flags = 1000, false, nil
local containers = {[0] = {{itemID = 2589, stackCount = 7}}, [5] = {{itemID = 2592, stackCount = 3}},
    [6] = {{itemID = 2589, stackCount = 2}}, [15] = {{itemID = 2589, stackCount = 100}}}
local unavailable, purchased, infoLoading = nil, {6}, false
Enum = {CraftingReagentType = {Basic = 0, Optional = 1}, BankType = {Character = 0, Account = 2}, BagIndex = {ReagentBag = 5}}
NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5
function issecretvalue() return false end
function GetServerTime() return clock end
function GetCurrentRegion() return 3 end
function GetRealmID() return player.realmID end
function GetRealmName() return player.realm end
function GetNormalizedRealmName() return normalizedRealm end
function UnitName() return player.name end
function UnitGUID() return player.guid end
function UnitFactionGroup() return player.faction end
function CreateFrame()
    local frame = {events = {}}
    function frame:RegisterEvent(event) self.events[event] = true end
    function frame:SetScript(_, fn) self.handler = fn end
    frames[#frames + 1] = frame
    return frame
end
C_Container = {
    GetContainerNumSlots = function(id)
        if unavailable == id then error("inaccessible") end
        return math.max(id == 0 and 1 or 0, #(containers[id] or {}))
    end,
    GetContainerItemInfo = function(id, slot)
        if infoLoading and id == 6 then return nil end
        return containers[id] and containers[id][slot]
    end,
    GetContainerItemID = function(id, slot)
        local item = containers[id] and containers[id][slot]
        return item and item.itemID
    end,
    GetBagName = function(id) return "Container " .. id end,
}
local itemMetadata = {
    [2589] = {name = "Linen Cloth", reagent = true},
    [2592] = {name = "Wool Cloth", reagent = true},
    [1251] = {name = "Linen Bandage", reagent = false},
    [9001] = {name = "Linen Armor", reagent = false},
    [9002] = {name = "Unclassified item"},
    [9003] = {},
}
local loadRequests = {}
C_Item = {
    GetItemInfo = function(id)
        local metadata = itemMetadata[id] or {}
        local info = {[1] = metadata.name, [17] = metadata.reagent}
        return unpack(info, 1, 17)
    end,
    RequestLoadItemDataByID = function(id) loadRequests[id] = (loadRequests[id] or 0) + 1 end,
    GetItemCount = function(id, bank, uses, reagent, account)
        flags = {bank, uses, reagent, account}
        local result = 0
        for bag = 0, 5 do
            for _, item in ipairs(containers[bag] or {}) do
                if item.itemID == id then result = result + item.stackCount end
            end
        end
        return result
    end,
}
C_Bank = {
    CanViewBank = function(kind) return bankVisible and kind == Enum.BankType.Character end,
    FetchPurchasedBankTabIDs = function(kind)
        assert(kind == Enum.BankType.Character, "Never duplicate a shared account bank on characters")
        return purchased
    end,
    FetchPurchasedBankTabData = function() return {{ID = 6, name = "Crafting"}} end,
    FetchNumPurchasedBankTabs = function() return 1 end,
}
local function event(name, ...)
    for _, frame in ipairs(frames) do if frame.events[name] then frame.handler(frame, name, ...) end end
end
local function loadModules()
    addon, frames = {}, {}
    assert(loadfile("CraftGlance/Inventory.lua"))("CraftGlance", addon)
    assert(loadfile("CraftGlance/Materials.lua"))("CraftGlance", addon)
    event("ADDON_LOADED", "CraftGlance")
    event("PLAYER_LOGIN")
end
local function item(id, count)
    return {reagentType = 0, quantityRequired = count, reagents = {{itemID = id}}}
end
local function character(guid, name, bagCount, bankCount, scope)
    CraftGlanceDB.characters[guid] = {
        guid = guid, name = name, realm = scope or "Normal", ruleset = scope and "3:2" or "3:1", faction = "Alliance",
        bags = {scanned = true, updatedAt = 900, items = {[2589] = bagCount}},
        bank = {scanned = true, updatedAt = 800, items = {[2589] = bankCount}},
    }
end
local function findSource(guid, location)
    for _, source in ipairs(addon.GetSources(2589)) do
        if source.guid == guid and source.location == location then return source end
    end
    error("Missing source " .. guid .. " " .. location)
end
-- Interrupted scans, including conflicting tab lists with matching lengths.
do
    local db, timer, bag = CraftGlanceDB, C_Timer, containers[0]
    local callbacks = {}
    C_Timer = {After = function(_, f) callbacks[#callbacks + 1] = f end}
    CraftGlanceDB, containers[0] = nil, {}
    loadModules()
    containers[0], unavailable = bag, 5
    event("BAG_UPDATE_DELAYED")
    assert(#callbacks == 1)
    unavailable = nil
    table.remove(callbacks, 1)()
    assert(#addon.GetMaterialList("linen") == 1)
    unavailable = 5
    event("BAG_UPDATE_DELAYED")
    table.remove(callbacks, 1)()
    assert(#callbacks == 0, "Persistent errors must not loop")
    unavailable, bankVisible = nil, true
    event("BANKFRAME_OPENED")
    table.remove(callbacks, 1)()
    purchased = {15}
    assert(not addon.ScanBank())
    local bank = findSource(player.guid, "bank")
    assert(bank.stale and bank.count == 2)
    assert(addon.BuildRecipePlan({item(2589, 1)}).craftWithKnownStock == 7)
    purchased = {6}
    for _, count in ipairs({0, 1.5}) do
        containers[6][1].stackCount = count
        assert(not addon.ScanBank() and findSource(player.guid, "bank").count == 2)
    end
    containers[6][1].stackCount = 2
    local reads, slots = 0, C_Container.GetContainerNumSlots
    C_Container.GetContainerNumSlots = function(id)
        if id == 0 then reads = reads + 1 end
        return slots(id)
    end
    for i = 1, 50 do event("PLAYERBANKSLOTS_CHANGED") end
    assert(#callbacks == 1 and reads == 0)
    table.remove(callbacks, 1)()
    assert(reads == 1 and not findSource(player.guid, "bank").stale)
    C_Container.GetContainerNumSlots = slots
    bankVisible, CraftGlanceDB, C_Timer = false, db, timer
end

local function expectStaleBank()
    local source = findSource(player.guid, "bank")
    assert(source.scanned and source.count == 2 and source.updatedAt == 1000 and source.stale and not source.live,
        "A failed bank scan retains the last observation and age, explicitly stale rather than live")
    local stalePlan = addon.BuildRecipePlan({item(2589, 1)})
    assert(stalePlan.craftNow == 7 and stalePlan.ingredients[1].knownTotal == 7
        and stalePlan.craftWithKnownStock == 7 and stalePlan.stockUnknown,
        "Retained stale bank stock is displayed but cannot increase trusted craft counts")
end

-- Reproduce the 22-bandage plan with one cloth in bags and nine on an alt.
-- Moving the cloth changes what we can make now, but never the batch shortage.
do
    local originalDB, backpack, bank = CraftGlanceDB, containers[0], containers[6]
    local originalBankAPI, originalContainerAPI = C_Bank, C_Container
    local originalIDs, originalMain, originalItemID = purchased, Enum.BagIndex.CharacterBankTab_1, GetInventoryItemID
    -- Forever lists an unlocked bank bag socket as a purchased tab even before
    -- a bag is equipped. The permanent bank still has all 48 slots.
    local mainSlots, socket, equipped = 48, 65, nil
    purchased, Enum.BagIndex.CharacterBankTab_1 = {6, 7}, 6
    C_Bank = setmetatable({
        FetchNumPurchasedBankTabs = function() return #purchased end,
        FetchPurchasedBankTabData = function()
            local tabs = {}
            for i, id in ipairs(purchased) do tabs[i] = {ID = id} end
            return tabs
        end,
        ShouldUsePlayerBagsInBank = function() return true end,
    }, {__index = originalBankAPI})
    C_Container = setmetatable({
        GetContainerNumSlots = function(id)
            if id == 6 then return mainSlots end
            return originalContainerAPI.GetContainerNumSlots(id)
        end,
        ContainerIDToInventoryID = function(id) if id == 7 then return socket end end,
    }, {__index = originalContainerAPI})
    local function inventoryItem(unit, slot)
        assert(unit == "player" and slot == 65)
        return equipped
    end
    GetInventoryItemID = inventoryItem
    local linen = {itemID = 2589, stackCount = 1}
    CraftGlanceDB = nil
    containers[0], containers[6] = {linen}, {}
    loadModules()
    character("Player-B", "Bea", 8, 1)
    character("Player-C", "Bea", 0, 0)
    CraftGlanceDB.characters["Player-C"].bank = nil
    local function checkPlan(bags, banked, alts)
        local source = findSource(player.guid, "bank")
        assert(source.scanned and not source.stale and source.live == bankVisible and source.count == banked,
            "An unlocked, unequipped bank bag must not block the permanent bank scan")
        local plan = addon.BuildRecipePlan({item(2589, 1)}, 22)
        local row = plan.ingredients[1]
        assert(plan.craftNow == bags and plan.craftWithKnownStock == 1 + alts and plan.stockUnknown)
        assert(row.inBank == banked and row.onAlts == alts and row.missingKnown == 21 - alts)
        local search = addon.GetMaterialList("linen")[1]
        assert(search.total == 1 + alts and search.unknown and search.inBank == banked and search.onAlts == alts)
    end
    bankVisible = true
    event("BANKFRAME_OPENED")
    checkPlan(1, 0, 9)
    containers[6][1], containers[0][1] = linen, nil
    event("PLAYERBANKSLOTS_CHANGED")
    event("BAG_UPDATE_DELAYED")
    checkPlan(0, 1, 9)
    assert(addon.SetAltExcluded("Player-B", true))
    checkPlan(0, 1, 0)
    assert(addon.SetAltExcluded("Player-B", false))
    checkPlan(0, 1, 9)
    containers[0][1], containers[6][1] = linen, nil
    local function expectIncomplete(reason)
        assert(not addon.ScanBank(), reason)
        local previous = findSource(player.guid, "bank")
        assert(previous.count == 1 and previous.stale and not previous.live,
            "An incomplete scan retains the previous bank count as stale")
    end
    equipped = 4496
    expectIncomplete("An equipped bag with zero slots may still be loading")
    equipped, socket = nil, nil
    expectIncomplete("An unknown inventory slot cannot establish that a bank bag is empty")
    socket, GetInventoryItemID = 65, nil
    expectIncomplete("A missing equipment API cannot establish that a bank bag is empty")
    GetInventoryItemID = function() error("unavailable") end
    expectIncomplete("A failed equipment lookup is not an empty bag socket")
    GetInventoryItemID, mainSlots = inventoryItem, 0
    expectIncomplete("The permanent bank cannot have zero slots")
    mainSlots, purchased = 48, {7}
    expectIncomplete("An empty bag socket alone cannot stand in for the permanent bank")
    purchased = {6, 7}
    C_Bank.ShouldUsePlayerBagsInBank = function() return false end
    expectIncomplete("A zero-capacity regular bank tab still invalidates the scan")
    C_Bank.ShouldUsePlayerBagsInBank = function() return true end
    event("BAG_UPDATE_DELAYED")
    event("PLAYERBANKSLOTS_CHANGED")
    checkPlan(1, 0, 9)
    bankVisible = false
    event("BANKFRAME_CLOSED")
    loadModules()
    checkPlan(1, 0, 9)
    local mainGUID, mainName = player.guid, player.name
    player.guid, player.name = "Player-B", "Bea"
    containers[0] = {{itemID = 2589, stackCount = 8}}
    loadModules()
    local savedBags, savedBank = findSource(mainGUID, "bags"), findSource(mainGUID, "bank")
    assert(savedBags.count == 1 and not savedBags.live and not savedBags.stale)
    assert(savedBank.count == 0 and savedBank.scanned and not savedBank.live and not savedBank.stale,
        "Another character sees the withdrawn cloth in bags and a confirmed empty bank")
    local altPlan = addon.BuildRecipePlan({item(2589, 1)}, 22)
    assert(altPlan.craftNow == 8 and altPlan.craftWithKnownStock == 10 and altPlan.ingredients[1].missingKnown == 12)
    player.guid, player.name = mainGUID, mainName
    C_Bank, C_Container = originalBankAPI, originalContainerAPI
    purchased, Enum.BagIndex.CharacterBankTab_1, GetInventoryItemID = originalIDs, originalMain, originalItemID
    CraftGlanceDB, containers[0], containers[6] = originalDB, backpack, bank
end

-- A bank-specific event can arrive after the bank closes, in either direction.
do
    local originalDB, originalBank = CraftGlanceDB, containers[6]
    for _, change in ipairs({"PLAYERBANKSLOTS_CHANGED", "BANK_TABS_CHANGED"}) do
        for _, bagCount in ipairs({9, 4}) do
            CraftGlanceDB = nil
            containers[0][1].stackCount, containers[6] = 7, originalBank
            loadModules()
            bankVisible = true
            event("BANKFRAME_OPENED")
            bankVisible = false
            event("BANKFRAME_CLOSED")
            event("BAG_UPDATE_DELAYED")
            local before = addon.BuildRecipePlan({item(2589, 1)})
            assert(before.craftWithKnownStock == 9 and not before.stockUnknown,
                "An ordinary bag update away from the bank keeps verified bank stock")

            bankVisible = true
            event("BANKFRAME_OPENED")
            containers[0][1].stackCount = bagCount
            containers[6] = bagCount == 9 and {{itemID = 2592, stackCount = 1}}
                or {{itemID = 2589, stackCount = 9 - bagCount}}
            bankVisible = false
            event("BANKFRAME_CLOSED")
            event(change)
            event("BAG_UPDATE_DELAYED")
            local bank = findSource(player.guid, "bank")
            local plan = addon.BuildRecipePlan({item(2589, 1)})
            assert(bank.stale and bank.count == 2 and plan.stockUnknown and plan.craftNow == bagCount
                and plan.craftWithKnownStock == bagCount, change .. " after close excludes old bank stock")
            bankVisible = true
            event("BANKFRAME_OPENED")
            plan = addon.BuildRecipePlan({item(2589, 1)})
            assert(plan.craftWithKnownStock == 9 and not plan.stockUnknown,
                "Reopening verifies both deposits and withdrawals")
            bankVisible = false
            event("BANKFRAME_CLOSED")
        end
    end
    containers[0][1].stackCount, containers[6], CraftGlanceDB = 7, originalBank, originalDB
end

-- A failed bag read can encounter a second loading slot on its next attempt.
do
    local originalDB, originalTimer, getInfo = CraftGlanceDB, C_Timer, C_Container.GetContainerItemInfo
    local callbacks, pending = {}, true
    CraftGlanceDB = nil
    C_Timer = {After = function(_, callback) callbacks[#callbacks + 1] = callback end}
    loadModules()
    local record = CraftGlanceDB.characters[player.guid]
    itemMetadata[9101], itemMetadata[9102] = {name = "Thread", reagent = true}, {name = "Silk", reagent = true}
    containers[0][2], containers[0][3] = {itemID = 9101, stackCount = 10}, {itemID = 9102}
    C_Container.GetContainerItemInfo = function(id, slot)
        if pending and id == 0 and slot == 2 then return nil end
        return getInfo(id, slot)
    end
    event("BAG_UPDATE_DELAYED")
    event("GET_ITEM_INFO_RECEIVED", 2589, true)
    event("ITEM_DATA_LOAD_RESULT", 9101, false)
    assert(record.bags.stale and record.bags.items[2589] == 7 and #callbacks == 0,
        "An unrelated success or failed load leaves the prior bag observation intact")
    pending = false
    event("ITEM_DATA_LOAD_RESULT", 9101, true)
    event("GET_ITEM_INFO_RECEIVED", 9101, true)
    assert(#callbacks == 1, "Matching notifications share one bag rescan")
    table.remove(callbacks, 1)()
    assert(record.bags.stale and not record.bags.items[9101], "A partial rescan cannot replace a complete snapshot")
    containers[0][3].stackCount = 6
    event("GET_ITEM_INFO_RECEIVED", 9102, true)
    assert(#callbacks == 1, "Missing stack counts can recover on the next item's load event")
    table.remove(callbacks, 1)()
    assert(not record.bags.stale and record.bags.items[9102] == 6 and #addon.GetMaterialList("9101") == 1
        and addon.BuildRecipePlan({item(9101, 2)}).craftNow == 5, "Search and live crafting recover without a bag event")
    event("ITEM_DATA_LOAD_RESULT", 9102, true)
    assert(#callbacks == 0, "A completed scan clears the waiting item")
    containers[0][2], containers[0][3], itemMetadata[9101], itemMetadata[9102] = nil, nil, nil, nil
    CraftGlanceDB, C_Timer, C_Container.GetContainerItemInfo = originalDB, originalTimer, getInfo
end

-- Failed metadata requests allow a later retry without a tight refresh loop.
do
    local originalDB = CraftGlanceDB
    CraftGlanceDB, containers[0][2] = nil, {itemID = 9103, stackCount = 4}
    loadModules()
    assert(#addon.GetMaterialList("9103") == 0 and loadRequests[9103] == 1)
    event("ITEM_DATA_LOAD_RESULT", 9103, false)
    event("GET_ITEM_INFO_RECEIVED", 9103, false)
    for _ = 1, 5 do addon.GetMaterialList("9103") end
    assert(loadRequests[9103] == 1, "Repeated searches must respect a failed request's retry delay")
    clock = clock + 60
    for _ = 1, 5 do addon.GetMaterialList("9103") end
    assert(loadRequests[9103] == 2, "One new lookup is allowed after the delay")
    itemMetadata[9103] = {name = "New thread", reagent = true}
    event("ITEM_DATA_LOAD_RESULT", 9103, true)
    assert(#addon.GetMaterialList("9103") == 1, "A successful retry reveals the material")
    CraftGlanceDB, containers[0][2], clock = originalDB, nil, clock - 60
    itemMetadata[9103], loadRequests[9103] = nil, nil
end

-- A visible list retries missing metadata on its own, even with no completion event.
do
    local originalDB, originalTimer, start = CraftGlanceDB, C_Timer, clock
    local timers, results = {}, nil
    C_Timer = {After = function(delay, callback)
        timers[#timers + 1] = {delay = delay, run = callback}
    end}
    CraftGlanceDB, containers[0][2] = nil, {itemID = 9104, stackCount = 2}
    loadModules()
    addon.InventoryChanged = function() results = addon.GetMaterialList("9104") end
    addon.InventoryChanged()
    assert(#results == 0 and loadRequests[9104] == 1)
    for attempt, delay in ipairs({3, 10}) do
        assert(#timers == 1 and timers[1].delay == delay, "Each pending lookup has one scheduled retry")
        clock = clock + delay - 1
        addon.InventoryChanged()
        assert(loadRequests[9104] == attempt, "An early list refresh must respect the cooldown")
        clock = clock + 1
        table.remove(timers, 1).run()
        assert(loadRequests[9104] == attempt + 1, "The timer retries through the visible list")
        itemMetadata[9104] = {name = "New reagent"}
        event("ITEM_DATA_LOAD_RESULT", 9104, true)
        assert(#results == 0 and loadRequests[9104] == attempt + 1,
            "Success without the crafting flag cannot reset the retry limit")
    end
    clock = clock + 60
    event("GET_ITEM_INFO_RECEIVED", 9104, false)
    addon.InventoryChanged()
    assert(#timers == 0 and loadRequests[9104] == 3, "Only three explicit attempts are allowed")
    itemMetadata[9104].reagent = true
    event("GET_ITEM_INFO_RECEIVED", 9104, true)
    assert(#results == 1 and results[1].itemID == 9104 and loadRequests[9104] == 3,
        "A late valid classification remains usable after the retry limit")
    CraftGlanceDB, C_Timer, clock = originalDB, originalTimer, start
    containers[0][2], itemMetadata[9104], loadRequests[9104] = nil, nil, nil
end

-- A damaged saved table is different from a verified empty inventory.
do
    local originalDB = CraftGlanceDB
    CraftGlanceDB = nil
    loadModules()
    bankVisible = true
    event("BANKFRAME_OPENED")
    character("Player-B", "Bea", 1, 2)
    local alt = CraftGlanceDB.characters["Player-B"]
    alt.bags.items, alt.bank.items = "corrupt", nil
    local bags, bank = findSource(alt.guid, "bags"), findSource(alt.guid, "bank")
    assert((not bags.scanned or bags.stale) and (not bank.scanned or bank.stale)
        and addon.GetScanSummary().unscannedBanks == 1 and addon.BuildRecipePlan({item(2589, 1)}).stockUnknown,
        "A missing or invalid item table must not become a trusted zero")
    alt.bank = {scanned = true, items = {}}
    bank = findSource(alt.guid, "bank")
    assert(bank.scanned and not bank.stale and bank.count == 0, "An observed empty table is a valid zero")
    bankVisible = false
    event("BANKFRAME_CLOSED")
    CraftGlanceDB = originalDB
end

-- Missing faction data cannot erase a known faction or pool unresolved alts.
do
    local originalDB, guid, faction = CraftGlanceDB, player.guid, player.faction
    CraftGlanceDB, player.guid = nil, "Player-6948-00000001"
    loadModules()
    player.faction = nil
    event("BAG_UPDATE_DELAYED")
    assert(CraftGlanceDB.characters[player.guid].faction == faction, "A transient lookup keeps the last known faction")
    player.guid = "Player-6948-00000002"
    loadModules()
    player.guid = "Player-6948-00000003"
    loadModules()
    assert(addon.GetScanSummary().characterCount == 1 and findSource(player.guid, "bags").count == 7
        and addon.BuildRecipePlan({item(2589, 1)}).craftWithKnownStock == 7,
        "An unidentified character can see its own inventory but cannot draw stock from another unknown faction")
    player.faction = faction
    event("BAG_UPDATE_DELAYED")
    assert(addon.GetScanSummary().characterCount == 2, "A resolved faction rejoins known compatible characters")
    CraftGlanceDB, player.guid = originalDB, guid
end

-- A permanent backpack has capacity even when it contains no items.
do
    local originalDB, originalBag, getSlots = CraftGlanceDB, containers[0], C_Container.GetContainerNumSlots
    CraftGlanceDB = nil
    loadModules()
    local record = CraftGlanceDB.characters[player.guid]
    containers[0] = {}
    C_Container.GetContainerNumSlots = function(id) return id == 0 and 0 or getSlots(id) end
    event("BAG_UPDATE_DELAYED")
    assert(record.bags.stale and record.bags.items[2589] == 7, "A zero-capacity backpack retains prior stock as stale")
    C_Container.GetContainerNumSlots = getSlots
    event("BAG_UPDATE_DELAYED")
    assert(record.bags.scanned and not record.bags.stale and not record.bags.items[2589],
        "A genuinely empty backpack and unequipped optional bags can be scanned")
    CraftGlanceDB, containers[0] = originalDB, originalBag
end

-- A worn bag can report no slots while its contents load. Keep the complete
-- observation for alts and keep using the live count for the active player.
do
    local originalDB, originalGUID, originalName = CraftGlanceDB, player.guid, player.name
    local originalContainers, originalAPI, originalItemID = containers, C_Container, GetInventoryItemID
    local previousClock, equipped, hidden = clock, 4496, false
    local linen = {itemID = 2589, stackCount = 7}
    CraftGlanceDB, containers = nil, {[0] = {}, [1] = {linen}}
    C_Container = setmetatable({
        GetContainerNumSlots = function(id)
            if id == 1 and hidden then return 0 end
            return originalAPI.GetContainerNumSlots(id)
        end,
        ContainerIDToInventoryID = function(id)
            if id >= 1 and id <= 4 then return id + 19 end
            error("unsupported optional reagent bag")
        end,
    }, {__index = originalAPI})
    local function equipment(unit, slot)
        assert(unit == "player")
        if slot == 20 then return equipped end
    end
    GetInventoryItemID = equipment
    loadModules()
    local record = CraftGlanceDB.characters[originalGUID]
    assert(record.bags.items[2589] == 7 and not record.bags.stale,
        "Empty and unsupported optional sockets must not block scanning")

    hidden, clock, linen.stackCount = true, clock + 10, 5
    event("BAG_UPDATE_DELAYED")
    local active = findSource(originalGUID, "bags")
    assert(record.bags.stale and record.bags.items[2589] == 7 and record.bags.updatedAt == previousClock,
        "Zero slots on an equipped bag must not overwrite the saved contents")
    assert(active.live and not active.stale and active.count == 5
        and addon.BuildRecipePlan({item(2589, 1)}).craftNow == 5 and #addon.GetMaterialList("linen") == 1,
        "The current player can still use live bag counts and find the reagent")

    player.guid, player.name, containers[1], equipped = "Player-B", "Bea", nil, nil
    loadModules()
    local saved = findSource(originalGUID, "bags")
    assert(saved.count == 7 and saved.stale and not saved.live
        and addon.BuildRecipePlan({item(2589, 1)}).craftWithKnownStock == 0,
        "The alt sees the previous observation without adding stale cloth to known stock")
    local result = addon.GetMaterialList("linen")[1]
    assert(result and result.total == 0 and result.unknown and result.onAlts == 0,
        "An item seen only in a stale bag remains searchable without contributing to Stock")

    player.guid, player.name, containers[1], equipped = originalGUID, originalName, {linen}, 4496
    loadModules()
    GetInventoryItemID = function() error("loading") end
    assert(not addon.ScanBags() and record.bags.items[2589] == 7,
        "A failed equipment read cannot confirm an empty socket")
    local map = C_Container.ContainerIDToInventoryID
    GetInventoryItemID, C_Container.ContainerIDToInventoryID = equipment, function() return nil end
    assert(not addon.ScanBags() and record.bags.items[2589] == 7,
        "Losing a previously valid socket mapping cannot erase saved contents")
    C_Container.ContainerIDToInventoryID, hidden = map, false
    event("BAG_UPDATE_DELAYED")
    assert(not record.bags.stale and record.bags.items[2589] == 5 and record.bags.updatedAt == clock,
        "A complete scan restores the updated bag count")
    containers[1], equipped = nil, nil
    event("BAG_UPDATE_DELAYED")
    assert(not record.bags.stale and not record.bags.items[2589], "A confirmed unequipped bag really is empty")
    CraftGlanceDB, clock, containers, C_Container, GetInventoryItemID =
        originalDB, previousClock, originalContainers, originalAPI, originalItemID
end

-- Without a purchased count, independent tab lists still need to agree.
do
    local originalDB, originalIDs = CraftGlanceDB, purchased
    local count, details = C_Bank.FetchNumPurchasedBankTabs, C_Bank.FetchPurchasedBankTabData
    CraftGlanceDB, bankVisible, purchased, containers[7] = nil, true, {6, 7}, {{itemID = 2589, stackCount = 15}}
    C_Bank.FetchNumPurchasedBankTabs = nil
    local tabs = {{ID = 7}, {ID = 6}}
    C_Bank.FetchPurchasedBankTabData = function() return tabs end
    loadModules()
    event("BANKFRAME_OPENED")
    assert(findSource(player.guid, "bank").count == 17, "Tab order does not affect a complete bank")
    purchased = {6}
    event("BANK_TABS_CHANGED")
    local bank = findSource(player.guid, "bank")
    assert(bank.count == 17 and bank.stale and addon.BuildRecipePlan({item(2589, 1)}).craftWithKnownStock == 7,
        "A partial ID list retains the earlier bank without trusting it")
    tabs = {{ID = 7}}
    event("BANK_TABS_CHANGED")
    bank = findSource(player.guid, "bank")
    assert(bank.count == 17 and bank.stale, "Equal tab counts cannot hide a disagreement about the IDs")
    tabs, purchased = {{ID = 7}, {ID = 6}}, {6, 7}
    event("BANK_TABS_CHANGED")
    assert(not findSource(player.guid, "bank").stale, "Matching tab data recovers verified stock")
    bankVisible = false
    event("BANKFRAME_CLOSED")
    C_Bank.FetchNumPurchasedBankTabs, C_Bank.FetchPurchasedBankTabData = count, details
    CraftGlanceDB, purchased, containers[7] = originalDB, originalIDs, nil
end

-- Keep the real delay between a stock change and the queued bank scan.
do
    local callbacks = {}
    local function runTimer()
        assert(table.remove(callbacks, 1), "Expected a queued bank scan")()
    end
    local originalDB, originalTimer = CraftGlanceDB, C_Timer
    local originalBank = containers[6]
    CraftGlanceDB = nil
    C_Timer = {After = function(_, callback) callbacks[#callbacks + 1] = callback end}
    loadModules()
    local record = CraftGlanceDB.characters[player.guid]
    bankVisible = true
    event("BANKFRAME_OPENED")
    bankVisible = false
    event("BANKFRAME_CLOSED")
    assert(record.bank.scanned and not record.bank.stale, "Closing after a successful open scan keeps its stock")
    bankVisible = true
    event("BANKFRAME_OPENED")
    unavailable = 6
    runTimer()
    assert(not record.bank.stale, "An old timer cannot scan a reopened bank")
    unavailable = nil
    runTimer()

    containers[0][1].stackCount, containers[6] = 9, {{itemID = 2592, stackCount = 1}}
    event("PLAYERBANKSLOTS_CHANGED")
    event("BAG_UPDATE_DELAYED")
    assert(#callbacks == 1, "Related inventory events share one bank rescan")
    bankVisible = false
    event("BANKFRAME_CLOSED")
    runTimer()
    local bank = findSource(player.guid, "bank")
    local plan = addon.BuildRecipePlan({item(2589, 1)})
    assert(bank.stale and bank.count == 2 and bank.updatedAt == 1000 and plan.craftNow == 9
        and plan.craftWithKnownStock == 9 and plan.stockUnknown,
        "A withdrawal followed by a quick close cannot count the old bank stack a second time")

    containers[6], bankVisible, infoLoading = {{itemID = 2589, stackCount = 5}}, true, true
    event("BANKFRAME_OPENED")
    runTimer()
    assert(record.bank.stale and record.bank.items[2589] == 2, "Loading slot data retains the last observation")
    event("GET_ITEM_INFO_RECEIVED", 2592, true)
    event("ITEM_DATA_LOAD_RESULT", 2589, false)
    assert(#callbacks == 0, "Unrelated and failed metadata events do not rescan a bank")
    infoLoading, clock = false, 1050
    event("ITEM_DATA_LOAD_RESULT", 2589, true)
    event("GET_ITEM_INFO_RECEIVED", 2589, true)
    assert(#callbacks == 1, "Two successful notifications for the missing item share one retry")
    runTimer()
    bank = findSource(player.guid, "bank")
    assert(bank.live and not bank.stale and bank.count == 5 and bank.updatedAt == 1050
        and addon.BuildRecipePlan({item(2589, 1)}).craftWithKnownStock == 14,
        "Ready item data restores trusted bank stock without a bag event or bank reopen")
    bankVisible = false
    event("BANKFRAME_CLOSED")

    CraftGlanceDB, C_Timer = originalDB, originalTimer
    containers[0][1].stackCount, containers[6], clock = 7, originalBank, 1000
end

-- The same deposit can produce a successful bank scan and a failed bags scan.
do
    local originalDB, originalGUID, originalBank = CraftGlanceDB, player.guid, containers[6]
    CraftGlanceDB = nil
    loadModules()
    bankVisible = true
    event("BANKFRAME_OPENED")
    local record = CraftGlanceDB.characters[originalGUID]
    assert(record.bags.items[2589] == 7 and record.bank.items[2589] == 2)

    clock, containers[6] = 1050, {{itemID = 2589, stackCount = 9}}
    local originalBag = containers[0]
    containers[0], unavailable = {}, 0
    event("BAG_UPDATE_DELAYED")
    local bags = findSource(originalGUID, "bags")
    assert(record.bags.stale and bags.live and not bags.stale and bags.count == 0
        and record.bank.items[2589] == 9 and not record.bank.stale,
        "After the deposit, live bag stock remains usable and the new bank count is verified")
    bankVisible = false
    event("BANKFRAME_CLOSED")

    player.guid, unavailable = "Player-B", nil
    loadModules()
    bankVisible, containers[6] = true, {{itemID = 2592, stackCount = 1}}
    event("BANKFRAME_OPENED")
    bankVisible = false
    event("BANKFRAME_CLOSED")
    bags = findSource(originalGUID, "bags")
    local bank = findSource(originalGUID, "bank")
    local plan = addon.BuildRecipePlan({item(2589, 1)})
    assert(bags.stale and bags.scanned and not bags.live and bags.count == 7 and bags.updatedAt == 1000
        and bank.count == 9 and bank.updatedAt == 1050 and not bank.stale and plan.craftNow == 0
        and plan.stockUnknown and plan.craftWithKnownStock == 9,
        "A zero-stock alt counts the nine deposited items once and can see the stale seven-bag observation")
    player.guid = originalGUID
    loadModules()
    assert(not record.bags.stale and record.bags.items[2589] == nil, "A successful bags scan restores current stock")

    CraftGlanceDB = originalDB
    containers[0], containers[6], clock = originalBag, originalBank, 1000
end
loadModules()
assert(addon.GetBagCount(2589) == 7)
assert(flags[1] == false and flags[2] == false and flags[3] == false and flags[4] == false, "Bag counts exclude all banks")
assert(addon.GetBagCount(2592) == 3, "Include the reagent bag")
local saved = CraftGlanceDB.characters[player.guid]
assert(saved.bags.containers[5].stacks[1].itemID == 2592)
assert(not saved.bank.scanned and not addon.ScanBank(), "A closed bank cannot be scanned")
bankVisible = true
event("BANKFRAME_OPENED")
assert(saved.bank.items[2589] == 2 and saved.bank.containers[6].name == "Crafting")
bankVisible = false
event("BANKFRAME_CLOSED")
containers[6] = {}
clock = 1100
event("BAG_UPDATE_DELAYED")
assert(saved.bank.items[2589] == 2 and saved.bank.updatedAt == 1000, "Closing a bank preserves its snapshot")
bankVisible = true
event("BANKFRAME_OPENED")
assert(saved.bank.items[2589] == 2 and saved.bank.updatedAt == 1000, "Zero-capacity async bank tabs retain the prior snapshot")
expectStaleBank()
do
    local search = addon.GetMaterialList("linen")[1]
    assert(search.total == 7 and search.unknown and search.inBank == 0,
        "Search excludes the same stale bank as recipe plans")
end
containers[6], infoLoading = {{itemID = 2589, stackCount = 8}}, true
event("PLAYERBANKSLOTS_CHANGED")
assert(saved.bank.items[2589] == 2 and saved.bank.updatedAt == 1000,
    "A known item whose info is loading cannot become an empty bank slot")
infoLoading = false
purchased = {}
event("BANK_TABS_CHANGED")
assert(saved.bank.items[2589] == 2, "A transient empty tab list retains previous bank containers")
purchased = {6}
bankVisible, unavailable = true, 6
event("BANKFRAME_OPENED")
assert(saved.bank.items[2589] == 2 and saved.bank.updatedAt == 1000, "Partial scans retain a complete previous snapshot")
expectStaleBank()
unavailable = nil
event("BANKFRAME_CLOSED")
bankVisible = false
loadModules()
expectStaleBank()
containers[6], bankVisible = {{itemID = 2589, stackCount = 8}}, true
event("BANKFRAME_OPENED")
local recovered = findSource(player.guid, "bank")
assert(recovered.scanned and recovered.count == 8 and not recovered.stale and recovered.live and recovered.updatedAt == 1100,
    "A successful re-scan clears stale state and replaces the observation age")
local recoveredPlan = addon.BuildRecipePlan({item(2589, 1)})
assert(recoveredPlan.ingredients[1].knownTotal == 15 and recoveredPlan.craftWithKnownStock == 15
    and not recoveredPlan.stockUnknown, "Fresh bank stock becomes trusted again")
containers[6] = {{itemID = 2589, stackCount = 2}}
event("PLAYERBANKSLOTS_CHANGED")
bankVisible = false
event("BANKFRAME_CLOSED")
containers[6] = {{itemID = 2589, stackCount = 8}}
character("Player-B", "Bea", 1, 2)
character("Player-C", "PvPAlt", 100, 100, "PvP")
character("Player-E", "EmptyAlt", 0, 0)
local emptyBags, emptyBank = findSource("Player-E", "bags"), findSource("Player-E", "bank")
assert(emptyBags.scanned and emptyBags.count == 0 and emptyBank.scanned and emptyBank.count == 0,
    "A fully scanned zero-stock alt retains explicit 0 / 0 source rows")
local plan = addon.BuildRecipePlan({item(2589, 4), item(2589, 3)})
assert(plan.craftNow == 1 and plan.ingredients[1].required == 7)
assert(plan.ingredients[1].missingOne == 0 and plan.ingredients[1].knownTotal == 12)
assert(plan.ingredients[1].inBank == 2 and plan.ingredients[1].onAlts == 3,
    "The player's bank stays separate from Bea's one bag item and two bank items")
assert(plan.craftWithKnownStock == 1 and not plan.stockUnknown)
assert(plan.targetCrafts == 1 and plan.ready and plan.ingredients[1].requiredTotal == 7
    and plan.ingredients[1].missingBags == 0 and plan.ingredients[1].missingKnown == 0)
do
    local repeats = {item(2589, 4), item(2589, 3)}
    local batch = addon.BuildRecipePlan(repeats, 2)
    local cloth = batch.ingredients[1]
    assert(batch.ready == false and batch.craftNow == 1 and batch.craftWithKnownStock == 1
        and #batch.ingredients == 1 and cloth.required == 7 and cloth.requiredTotal == 14
        and cloth.missingOne == 0 and cloth.missingBags == 7 and cloth.missingKnown == 2
        and cloth.inBank == 2 and cloth.onAlts == 3,
        "Combine repeat costs before scaling and spend each stack only once")
    for _, target in ipairs({0, -2, 0 / 0, math.huge, false, {}, ""}) do
        assert(addon.BuildRecipePlan(repeats, target).targetCrafts == 1, "Invalid targets default to one craft")
    end
    assert(addon.BuildRecipePlan(repeats, "8").targetCrafts == 8)
    assert(addon.BuildRecipePlan(repeats, 8.5).targetCrafts == 8)
    assert(addon.BuildRecipePlan(repeats, 10000).targetCrafts == 9999)
end
assert(plan.target == nil and plan.action == nil and plan.pickups == nil and plan.transfers == nil and plan.acquire == nil,
    "The stock model does not prescribe an extra craft or partial transfers")
local list = addon.GetMaterialList("linen")
assert(#list == 1 and list[1].total == 12, "Account bank and other rulesets cannot inflate totals")
assert(not list[1].unknown and list[1].inBank == 2 and list[1].onAlts == 3 and list[1].bags == 7,
    "Search shows the same breakdown as the selected recipe")
local choices = item(2589, 1)
choices.reagents[2] = {itemID = 2592}
local choicePlan = addon.BuildRecipePlan({choices})
assert(choicePlan.incomplete and choicePlan.craftNow == nil and choicePlan.craftWithKnownStock == nil
    and choicePlan.message and choicePlan.stockUnknown and choicePlan.ready == nil)
C_CurrencyInfo = {GetCurrencyInfo = function() return {name = "Token", quantity = 100} end}
local currencySlot = {required = true, quantityRequired = 3, reagents = {{currencyID = 10}}}
local currencyPlan = addon.BuildRecipePlan({currencySlot})
assert(not currencyPlan.incomplete and currencyPlan.craftNow == 33 and currencyPlan.craftWithKnownStock == 33
    and currencyPlan.ingredients[1].knownTotal == 100 and #currencyPlan.ingredients[1].sources == 0
    and currencyPlan.ingredients[1].inBank == 0 and currencyPlan.ingredients[1].onAlts == 0
    and not currencyPlan.stockUnknown, "Currency quantity supports craft counts without doubling it as item stock")
do
    local function requiredSlot(reagent, base, overrides)
        return {required = true, quantityRequired = base, reagents = {reagent}, variableQuantities = overrides}
    end

    local token = {currencyID = 10}
    local cloth = {itemID = 2589}
    local previousCurrency = C_CurrencyInfo
    C_CurrencyInfo = {GetCurrencyInfo = function() return {name = "Token", quantity = 100, iconFileID = 1234} end}

    local currency = requiredSlot({itemID = 0, currencyID = 10}, 3, {
        {reagent = {itemID = 0, currencyID = 11}, quantity = 50},
        {reagent = {itemID = 0, currencyID = 10}, quantity = 25},
    })
    local plan = addon.BuildRecipePlan({currency})
    assert(plan.craftNow == 4 and plan.craftWithKnownStock == 4 and plan.ingredients[1].required == 25,
        "A currency-specific cost takes precedence over the base quantity")
    assert(plan.ingredients[1].icon == 1234, "The currency icon is available to the recipe panel")
    local batch = addon.BuildRecipePlan({currency, requiredSlot(cloth, 1)}, 5)
    local tokens = batch.ingredients[1]
    assert(batch.ready == false and batch.craftNow == 4 and batch.craftWithKnownStock == 4
        and tokens.requiredTotal == 125 and tokens.missingBags == 25 and tokens.missingKnown == 25
        and batch.ingredients[2].missingBags == 0, "The resolved currency cost can limit a mixed batch")

    local item = requiredSlot({itemID = 2589, currencyID = 0}, 1, {
        {reagent = {itemID = 2592, currencyID = 0}, quantity = 30},
        {reagent = {itemID = 2589, currencyID = 0}, quantity = 5},
    })
    local second = requiredSlot(cloth, 3, {{reagent = {currencyID = 2589}, quantity = 90}})
    local function owned(reagent)
        assert(reagent == item.reagents[1], "The ownership callback retains the original reagent")
        return 6
    end
    local function name(reagent)
        assert(reagent == item.reagents[1], "The name callback retains the original reagent")
        return "Cloth"
    end
    local shortages, incomplete = addon.ReadMaterials({item, second}, owned, name)
    assert(not incomplete and #shortages == 1 and shortages[1].missing == 2,
        "Repeated item slots sum their resolved costs and ignore overrides for other reagent types")

    for _, overrides in ipairs({{}, {{reagent = {currencyID = 20}, quantity = 42}}}) do
        assert(addon.BuildRecipePlan({requiredSlot(token, 3, overrides)}).craftNow == 33,
            "An empty or unrelated override list retains the base cost")
    end
    assert(addon.BuildRecipePlan({requiredSlot(token, 3)}).craftNow == 33,
        "Older schematics without variableQuantities retain their base cost")

    for _, overrides in ipairs({false, {false}, {{reagent = {}}}, {{reagent = {currencyID = 0}}}, {{reagent = token}},
        {{reagent = token, quantity = 0}}, {{reagent = token, quantity = 0.5}}, {{reagent = token, quantity = "25"}}}) do
        local invalid = addon.BuildRecipePlan({requiredSlot(token, 3, overrides)})
        assert(invalid.incomplete and invalid.craftNow == nil and invalid.craftWithKnownStock == nil,
            "A malformed override must not produce a craft estimate")
    end
    C_CurrencyInfo = previousCurrency
end
local function expectCurrencyIncomplete()
    local invalid = addon.BuildRecipePlan({currencySlot})
    assert(invalid.incomplete and invalid.craftNow == nil and invalid.craftWithKnownStock == nil
        and invalid.stockUnknown, "Missing or invalid currency quantity remains incomplete")
    assert(invalid.ready == nil and invalid.ingredients[1].missingBags == nil
        and invalid.ingredients[1].missingKnown == nil, "An unknown balance cannot establish a shortage")
end
for _, quantity in ipairs({-1, math.huge, 0 / 0, "100"}) do
    C_CurrencyInfo.GetCurrencyInfo = function() return {name = "Token", quantity = quantity} end
    expectCurrencyIncomplete()
end
C_CurrencyInfo.GetCurrencyInfo = function() return {name = "Token"} end
expectCurrencyIncomplete()
C_CurrencyInfo.GetCurrencyInfo = function() return nil end
expectCurrencyIncomplete()
C_CurrencyInfo = {}
expectCurrencyIncomplete()
C_CurrencyInfo = nil
expectCurrencyIncomplete()
C_CurrencyInfo = {GetCurrencyInfo = function() return {name = "Token", quantity = 0} end}
currencyPlan = addon.BuildRecipePlan({currencySlot})
assert(not currencyPlan.incomplete and currencyPlan.craftNow == 0 and currencyPlan.craftWithKnownStock == 0,
    "A known zero currency balance is complete rather than unknown")
local shortages = addon.ReadMaterials({item(2589, 4), item(2589, 3)}, function() return 5 end, function() return "Linen Cloth" end)
assert(shortages[1].missing == 2, "Existing repeated-ingredient behavior stays intact")
local originalSources = addon.GetSources
local stockSources = {
    {guid = player.guid, name = player.name, isCurrent = true, location = "bags", count = 4, scanned = true},
    {guid = player.guid, name = player.name, isCurrent = true, location = "bank", count = 0, scanned = true},
    {guid = "Player-B", name = "Bea", isCurrent = false, location = "bags", count = 9, scanned = true, updatedAt = 900},
    {guid = "Player-B", name = "Bea", isCurrent = false, location = "bank", scanned = false},
}
containers[0][1].stackCount = 4
addon.GetSources = function() return stockSources end
plan = addon.BuildRecipePlan({item(2589, 1)})
assert(plan.craftNow == 4 and plan.craftWithKnownStock == 13)
assert(plan.ingredients[1].knownTotal == 13 and plan.ingredients[1].missingOne == 0)
assert(plan.ingredients[1].inBank == 0 and plan.ingredients[1].onAlts == 9,
    "An unscanned alt bank doesn't hide its owner's verified bag stock")
assert(plan.stockUnknown and plan.ingredients[1].unknown, "Unscanned alt banks remain explicitly unknown")
assert(plan.ingredients[1].sources[3].count == 9 and stockSources[3].count == 9,
    "The owner list retains all nine alt items rather than requesting one")
do
    stockSources[2].count = 1
    local cloth = {item(2589, 1)}
    local batch = addon.BuildRecipePlan(cloth, 20)
    local row = batch.ingredients[1]
    assert(batch.craftNow == 4 and batch.craftWithKnownStock == 14 and batch.ready == false
        and row.requiredTotal == 20 and row.missingBags == 16 and row.missingKnown == 6
        and row.unknown and batch.stockUnknown, "Unknown inventories may cover the remaining six")
    assert(addon.BuildRecipePlan(cloth, 4).ready, "An unscanned bank cannot block a bags-only craft")
    batch = addon.BuildRecipePlan(cloth, 14)
    assert(batch.ready == false and batch.ingredients[1].missingKnown == 0,
        "A batch covered by recorded alts still requires collecting materials")
    stockSources[3].stale = true
    batch = addon.BuildRecipePlan(cloth, 20)
    assert(batch.ingredients[1].missingKnown == 15 and batch.ingredients[1].sources[3].count == 9
        and batch.ingredients[1].inBank == 1 and batch.ingredients[1].onAlts == 0,
        "Stale holdings remain visible without reducing the batch shortage")
    stockSources[4].scanned, stockSources[4].count = true, 12
    local partial = addon.BuildRecipePlan(cloth).ingredients[1]
    assert(partial.unknown and partial.onAlts == 12 and partial.inBank == 1 and partial.knownTotal == 17,
        "An alt's verified bank still counts when that character's bags need a rescan")
    stockSources[3].stale, stockSources[4].stale = false, true
    partial = addon.BuildRecipePlan(cloth).ingredients[1]
    assert(partial.unknown and partial.onAlts == 9 and partial.inBank == 1 and partial.knownTotal == 14,
        "A stale alt bank contributes nothing while its owner's verified bags still count")
    stockSources[4].stale, stockSources[4].count = false, -1
    partial = addon.BuildRecipePlan(cloth).ingredients[1]
    assert(partial.unknown and partial.onAlts == 9 and partial.inBank == 1 and partial.knownTotal == 14,
        "Invalid stock cannot reduce the trusted quantity")
    stockSources[3].stale, stockSources[4].scanned, stockSources[4].count = true, false, nil
    local getBagCount = addon.GetBagCount
    addon.GetBagCount = function() return nil end
    batch = addon.BuildRecipePlan(cloth, 20)
    assert(batch.ready == nil and batch.ingredients[1].requiredTotal == 20
        and batch.ingredients[1].missingBags == nil and batch.ingredients[1].missingKnown == nil,
        "A missing live count cannot establish a shortage even if the bank is known")
    addon.GetBagCount = getBagCount
    stockSources[2].count, stockSources[3].stale = 0, nil
end
stockSources[1].count = 400
assert(addon.BuildRecipePlan({item(2589, 1)}).ingredients[1].knownTotal == 13,
    "Current bag snapshots cannot double-count or override the live bag quantity")
containers[0][1].stackCount = 2
stockSources = {
    {isCurrent = true, location = "bags", count = 2, scanned = true},
    {isCurrent = true, location = "bank", count = 9, scanned = true, updatedAt = 900},
}
plan = addon.BuildRecipePlan({item(2589, 5)})
assert(plan.craftNow == 0 and plan.ingredients[1].missingOne == 3)
assert(plan.ingredients[1].knownTotal == 11 and plan.craftWithKnownStock == 2 and not plan.stockUnknown,
    "A missing-three recipe still displays the full nine-bank stock")
assert(plan.ingredients[1].inBank == 9 and plan.ingredients[1].onAlts == 0,
    "A single craft can be covered entirely by the current bank")
stockSources[2].stale = true
plan = addon.BuildRecipePlan({item(2589, 5)})
assert(plan.ingredients[1].knownTotal == 2 and plan.craftWithKnownStock == 0 and plan.stockUnknown
    and plan.ingredients[1].inBank == 0 and plan.ingredients[1].onAlts == 0
    and plan.ingredients[1].sources[2].count == 9,
    "Stale stock keeps its visible full holding but is excluded from known-stock planning")
stockSources[2].stale = false
assert(addon.BuildRecipePlan({item(2589, 5)}).craftWithKnownStock == 2, "Clearing stale status restores the trusted stock count")
addon.GetSources = originalSources
plan = addon.BuildRecipePlan({item(2589, 1), item(2592, 2)})
assert(plan.craftNow == 1 and plan.craftWithKnownStock == 1, "The scarcest ingredient limits craft counts")
containers[0][1].stackCount = 7
loadModules()
assert(CraftGlanceDB.characters[player.guid].bank.items[2589] == 2, "Reload does not erase a bank snapshot")
assert(addon.GetScanSummary().characterCount == 3)
local originalGUID, originalName = player.guid, player.name
player.guid, player.name = "Player-D", "Dee"
purchased = {}
loadModules()
bankVisible = true
event("BANKFRAME_OPENED")
local fresh = CraftGlanceDB.characters[player.guid]
assert(not fresh.bank.scanned and fresh.bank.updatedAt == nil,
    "A newly observed character with a purchased tab awaiting its ID remains unscanned")
local idAPI = C_Bank.FetchPurchasedBankTabIDs
C_Bank.FetchPurchasedBankTabIDs = nil
event("BANK_TABS_CHANGED")
assert(fresh.bank.scanned and fresh.bank.items[2589] == 8,
    "Tab data supplies IDs if the dedicated ID API is missing")
C_Bank.FetchPurchasedBankTabIDs = idAPI
player.guid, player.name = originalGUID, originalName
for _, entry in ipairs({{1251, 40}, {9001, 1}, {9002, 5}, {9003, 6}, {9004, 1}}) do
    containers[0][#containers[0] + 1] = {itemID = entry[1], stackCount = entry[2]}
end
loadModules()
local inventory = CraftGlanceDB.characters[player.guid].bags.items
local beforeLinen = inventory[2589]
list = addon.GetMaterialList("linen")
assert(#list == 1 and list[1].itemID == 2589,
    "A matching name cannot include finished bandages or equipment without the crafting-reagent flag")
assert(#addon.GetMaterialList("1251") == 0 and #addon.GetMaterialList("9001") == 0,
    "An exact item ID cannot bypass crafting-material filtering")
assert(#addon.GetMaterialList("9002") == 0 and #addon.GetMaterialList("9003") == 0,
    "An unknown flag or uncached item stays hidden until confirmed")
assert(loadRequests[9002] == 1 and loadRequests[9003] == 1,
    "Repeated searches request missing item metadata once while pending")
itemMetadata[9002] = {name = "Linen Thread", reagent = true}
local refreshes = 0
addon.InventoryChanged = function() refreshes = refreshes + 1 end
event("ITEM_DATA_LOAD_RESULT", 9002, true)
assert(refreshes == 1 and #addon.GetMaterialList("9002") == 1,
    "Loaded crafting metadata refreshes the list without rescanning or losing stock")
itemMetadata[9003] = {name = "Quest Item", reagent = false}
event("GET_ITEM_INFO_RECEIVED", 9003, true)
assert(#addon.GetMaterialList("9003") == 0, "Loaded non-materials remain excluded")
do
    local function onlyLinen(query)
        local results = addon.GetMaterialList(query)
        assert(#results == 1 and results[1].itemID == 2589, "Expected only Linen Cloth for " .. query)
    end
    assert(#addon.GetMaterialList("  \t ") == #addon.GetMaterialList("") and #addon.GetMaterialList("lin") == 2)
    onlyLinen("  CloTH   liN  ")
    onlyLinen(" [Linen Cloth] ")
    onlyLinen(" 2589 ")
    onlyLinen("#2589")
    onlyLinen("ITEM:2589")
    onlyLinen("|cffffffff|Hitem:2589::::::::15:::::|h[Linen Cloth]|h|r")
    onlyLinen("|Hitem:2589|h[Localized Name]|h")
    for _, query in ipairs({"258", "#258", "item:25890", "lin wool", ".*", "%", "[", "lin [", "[]",
        "|Hitem:1251:0|h[Linen Cloth]|h", "#1251", "item:9001"}) do
        assert(#addon.GetMaterialList(query) == 0, "Unexpected material for " .. query)
    end
end
local apiInfo = C_Item.GetItemInfo
C_Item.GetItemInfo = nil
assert(#addon.GetMaterialList("9004") == 0, "An unavailable metadata API never admits untagged items")
C_Item.GetItemInfo = apiInfo
assert(inventory[1251] == 40 and inventory[9001] == 1 and inventory[2589] == beforeLinen,
    "Display filtering never deletes saved inventory observations")
assert(addon.BuildRecipePlan({item(2589, 1)}).craftNow == 7,
    "The materials-list filter leaves selected-recipe bag counts unchanged")

-- Identity migration must preserve the same character's saved bank when realm IDs arrive late.
local originalDB = CraftGlanceDB
local identityPlayer = {guid = player.guid, name = player.name, realm = player.realm,
    faction = player.faction, realmID = player.realmID}
CraftGlanceDB = {inventoryVersion = 1, characters = {}}
player.guid, player.name, player.realm, player.realmID = "Identity-Main", "Identity", "Normal", nil
bankVisible = false
loadModules()
local identity = CraftGlanceDB.characters[player.guid]
local stableScope = identity.ruleset
assert(stableScope == "realm-v2:3:normal", "Use a region and normalized realm name even before a realm ID is available")
identity.bank = {scanned = true, state = "scanned", updatedAt = 900, items = {[2589] = 4}, containers = {}}
player.realmID = 1
loadModules()
assert(CraftGlanceDB.characters[player.guid] == identity and identity.ruleset == stableScope
    and identity.realmID == 1 and identity.bank.items[2589] == 4,
    "A newly available realm ID keeps the same character, scope and saved bank")
player.realmID, player.realm = nil, " N O R M A L "
loadModules()
assert(identity.ruleset == stableScope and identity.realmID == 1 and identity.bank.items[2589] == 4,
    "A later unavailable realm ID retains known identity across normalized realm spelling")
local identityCount = 0
for _ in pairs(CraftGlanceDB.characters) do identityCount = identityCount + 1 end
assert(identityCount == 1, "Realm API availability cannot duplicate the same GUID")

character("Legacy-Numeric", "Numeric", 3, 2)
character("Legacy-Name", "Named", 5, 1)
CraftGlanceDB.characters["Legacy-Name"].ruleset = "3:Normal"
character("Conflicting-Numeric", "Conflict", 100, 100)
CraftGlanceDB.characters["Conflicting-Numeric"].realmID = 2
character("Other-ID", "OtherID", 100, 100)
local otherID = CraftGlanceDB.characters["Other-ID"]
otherID.ruleset, otherID.region, otherID.realmID = stableScope, 3, 2
character("Other-Region", "Region", 100, 100)
local otherRegion = CraftGlanceDB.characters["Other-Region"]
otherRegion.ruleset, otherRegion.region, otherRegion.realmID = "realm-v2:4:normal", 4, 1
character("Other-Faction", "Faction", 100, 100)
CraftGlanceDB.characters["Other-Faction"].faction = "Horde"
character("Other-Realm", "Realm", 100, 100, "PvP")
character("Custom-Scope", "Custom", 100, 100)
CraftGlanceDB.characters["Custom-Scope"].ruleset = "custom-scope"
loadModules()
assert(CraftGlanceDB.inventoryVersion == 2
    and CraftGlanceDB.characters["Legacy-Numeric"].ruleset == stableScope
    and CraftGlanceDB.characters["Legacy-Name"].ruleset == stableScope,
    "Recognized numeric and realm-name legacy keys migrate to the stable scope")
assert(CraftGlanceDB.characters["Conflicting-Numeric"].ruleset == "3:1"
    and CraftGlanceDB.characters["Custom-Scope"].ruleset == "custom-scope",
    "Conflicting metadata and custom scopes are not silently merged")
assert(addon.GetScanSummary().characterCount == 3,
    "Different region, realm, faction and explicit realm IDs remain isolated after migration")
plan = addon.BuildRecipePlan({item(2589, 1)})
assert(plan.ingredients[1].knownTotal == 22 and plan.craftWithKnownStock == 22 and not plan.stockUnknown,
    "Only the migrated same-scope characters contribute stock")

-- Forever can return zero/empty realm APIs for every recorded character.
CraftGlanceDB = {inventoryVersion = 1, characters = {}}
local foreverMain, foreverStock, foreverEmpty = "Player-6948-00000001", "Player-6948-00000002", "Player-6948-00000003"
local function foreverCharacter(guid, name, bagCount, bankCount)
    CraftGlanceDB.characters[guid] = {
        guid = guid, name = name, realm = "", realmID = 0, region = 3, ruleset = "3:0", faction = "Alliance",
        bags = {scanned = true, updatedAt = 900, items = {[2589] = bagCount}},
        bank = {scanned = bankCount ~= nil, updatedAt = bankCount ~= nil and 800 or nil,
            items = bankCount ~= nil and {[2589] = bankCount} or {}},
    }
end
foreverCharacter(foreverMain, "ForeverMain", 4, 0)
foreverCharacter(foreverStock, "ForeverStock", 9, nil)
-- 0.5.0 saved '<region>:' when both GetRealmID and the realm name were unavailable.
CraftGlanceDB.characters[foreverStock].ruleset, CraftGlanceDB.characters[foreverStock].realmID = "3:", nil
foreverCharacter(foreverEmpty, "ForeverEmpty", 0, 0)
player.guid, player.name, player.realm, player.realmID = foreverMain, "ForeverMain", "", 0
normalizedRealm = ""
containers[0][1].stackCount = 4
loadModules()
local foreverScope = "realm-guid-v1:3:6948"
local function expectForeverRoster()
    assert(addon.GetScanSummary().characterCount == 3, "Blank Forever realm metadata preserves all three same-realm characters")
    for _, guid in ipairs({foreverMain, foreverStock, foreverEmpty}) do
        assert(CraftGlanceDB.characters[guid].ruleset == foreverScope, "Real player GUIDs supply stable realm identity")
    end
    local emptyBag, emptyBank = findSource(foreverEmpty, "bags"), findSource(foreverEmpty, "bank")
    assert(emptyBag.scanned and emptyBag.count == 0 and emptyBank.scanned and emptyBank.count == 0,
        "A migrated Forever zero-stock alt retains its explicit 0 / 0 rows")
    local retained = addon.BuildRecipePlan({item(2589, 1)})
    assert(retained.craftNow == 4 and retained.ingredients[1].knownTotal == 13
        and retained.craftWithKnownStock == 13 and retained.stockUnknown,
        "Realm migration retains four live bags plus nine recorded alt items without trusting its unscanned bank")
    assert(findSource(foreverStock, "bags").updatedAt == 900
        and findSource(foreverMain, "bank").updatedAt == 800, "Scope migration preserves saved inventory ages")
end
expectForeverRoster()
foreverCharacter("Player-6949-00000004", "OtherGuidRealm", 100, 100)
foreverCharacter("Player-6948-00000005", "OtherGuidRegion", 100, 100)
CraftGlanceDB.characters["Player-6948-00000005"].region = 4
CraftGlanceDB.characters["Player-6948-00000005"].ruleset = "4:0"
foreverCharacter("Player-6948-00000006", "OtherGuidFaction", 100, 100)
CraftGlanceDB.characters["Player-6948-00000006"].faction = "Horde"
CraftGlanceDB.characters[foreverMain].ruleset = "unverified:" .. foreverMain
loadModules()
expectForeverRoster()
assert(CraftGlanceDB.characters["Player-6949-00000004"].ruleset == "realm-guid-v1:3:6949",
    "The same legacy 3:0 key cannot merge a different GUID realm component")
player.realmID, player.realm, normalizedRealm = nil, nil, nil
loadModules()
expectForeverRoster()
player.realmID, player.realm, normalizedRealm = 777, "Forever Realm", "ForeverRealm"
loadModules()
expectForeverRoster()
player.realmID, player.realm, normalizedRealm = 0, "", ""
loadModules()
expectForeverRoster()
local foreverRecords = 0
for _ in pairs(CraftGlanceDB.characters) do foreverRecords = foreverRecords + 1 end
assert(foreverRecords == 6, "Realm API changes do not duplicate any saved GUID")

-- Same given name, separate characters. The display order cannot depend on
-- which one is logged in or whether a particular material is in their bags.
do
    local extra = "Player-6948-00000009"
    foreverCharacter(extra, "Bea", 0, 3)
    CraftGlanceDB.characters[foreverStock].name = "Bea"
    CraftGlanceDB.characters[foreverEmpty].name = "Bea"
    local indexes = addon.GetScanSummary().nameIndexes
    assert(not indexes[foreverMain] and indexes[foreverStock] == 1 and
        indexes[foreverEmpty] == 2 and indexes[extra] == 3)
    local stock = addon.BuildRecipePlan({item(2589, 1)})
    assert(stock.craftNow == 4 and stock.craftWithKnownStock == 16, "Count each same-name alt once")
    assert(stock.ingredients[1].onAlts == 12 and stock.ingredients[1].inBank == 0,
        "Separate alts with the same name can contribute both bags and banks")

    local function summaryRow(summary, guid)
        for _, row in ipairs(summary.characters) do
            if row.guid == guid then return row end
        end
        error("Missing character " .. guid)
    end
    local changes, records = 0, CraftGlanceDB.characters
    addon.InventoryChanged = function() changes = changes + 1 end
    assert(not addon.SetAltExcluded(foreverMain, true) and not addon.SetAltExcluded(extra, false))
    assert(not addon.SetAltExcluded(nil, true) and not addon.SetAltExcluded({}, true)
        and not addon.SetAltExcluded("unknown", true) and not addon.SetAltExcluded(extra, "true"))
    for _, guid in ipairs({"Player-6949-00000004", "Player-6948-00000005", "Player-6948-00000006"}) do
        assert(not addon.SetAltExcluded(guid, true) and not records[guid].excluded,
            "An incompatible region, realm or faction cannot be opted out here")
    end
    records.alias, records.broken = records[extra], "invalid"
    assert(not addon.SetAltExcluded("alias", true) and not addon.SetAltExcluded("broken", true)
        and addon.GetScanSummary().characterCount == 4 and changes == 0,
        "Invalid or redundant updates must not touch another character or trigger refresh")
    records.alias, records.broken = nil, nil
    local bags = records[foreverStock].bags
    bags.items[9191] = 8
    itemMetadata[9191] = {name = "Silk Cloth", reagent = true}
    assert(addon.GetMaterialList("9191")[1].total == 8)
    assert(addon.SetAltExcluded(foreverStock, true) and not addon.SetAltExcluded(foreverStock, true)
        and changes == 1, "A real exclusion refreshes inventory exactly once")
    loadModules()
    local summary = addon.GetScanSummary()
    assert(summary.characterCount == 4 and summary.excludedCount == 1 and summary.unscannedBanks == 0)
    assert(summaryRow(summary, foreverStock).excluded == true and summaryRow(summary, extra).excluded == false
        and summary.nameIndexes[foreverStock] == 1 and summary.nameIndexes[foreverEmpty] == 2
        and summary.nameIndexes[extra] == 3, "Excluded duplicates keep their place in the character list")
    local filtered = addon.BuildRecipePlan({item(2589, 1)}, 22)
    assert(filtered.craftNow == 4 and filtered.craftWithKnownStock == 7 and not filtered.stockUnknown
        and filtered.ingredients[1].missingKnown == 15 and filtered.ingredients[1].onAlts == 3,
        "An excluded alt contributes neither its cloth nor an unknown-bank warning")
    assert(#addon.GetSources(2589) == 6 and #addon.GetMaterialList("9191") == 0
        and addon.GetMaterialList("2589")[1].total == 7, "Both inventory views honour the same exclusion")
    assert(addon.SetAltExcluded(foreverStock, false) and records[foreverStock].bags == bags
        and bags.items[9191] == 8 and bags.updatedAt == 900 and addon.GetMaterialList("9191")[1].total == 8
        and addon.GetScanSummary().unscannedBanks == 1, "Re-enabling an alt restores its previous scans")

    assert(addon.SetAltExcluded(extra, true))
    player.guid, player.name = extra, "Bea"
    UnitClass = function() return "Chasseur", "HUNTER" end
    UnitLevel = function() return 14 end
    loadModules()
    summary = addon.GetScanSummary()
    indexes = summary.nameIndexes
    assert(indexes[foreverStock] == 1 and indexes[foreverEmpty] == 2 and indexes[extra] == 3)
    local active = summaryRow(summary, extra)
    assert(active.isCurrent and active.excluded == false and summary.excludedCount == 0
        and active.classToken == "HUNTER" and active.className == "Chasseur" and active.level == 14
        and findSource(extra, "bank").count == 3 and not addon.SetAltExcluded(extra, false),
        "An excluded character is always included while active, with their localized class and colour key")
    UnitClass = function() error("Class lookup unavailable") end
    event("BAG_UPDATE_DELAYED")
    UnitClass, UnitLevel = nil, nil
    loadModules()
    local source = findSource(extra, "bags")
    assert(source.className == "Chasseur" and source.classToken == "HUNTER" and source.level == 14 and source.name == "Bea",
        "Keep a last observed class and level when a lookup fails, without renaming the character")
    player.guid, player.name = foreverMain, "ForeverMain"
    loadModules()
    summary = addon.GetScanSummary()
    assert(summary.excludedCount == 1 and summaryRow(summary, extra).excluded
        and summaryRow(summary, extra).classToken == "HUNTER"
        and addon.BuildRecipePlan({item(2589, 1)}).craftWithKnownStock == 13,
        "The preference applies again when that character is an alt")
    assert(addon.SetAltExcluded(extra, false) and findSource(extra, "bank").classToken == "HUNTER")
    records[extra].classToken, records[extra].level, records[extra].excluded = {}, "invalid", "true"
    records[extra].realm = {}
    records[extra].bank.items[2589] = -1
    source = findSource(extra, "bank")
    assert(source.count == nil and not source.scanned and source.classToken == nil and source.level == nil
        and not summaryRow(addon.GetScanSummary(), extra).excluded, "Corrupt saved values cannot fabricate data or hide an alt")
end

CraftGlanceDB = originalDB
for key, value in pairs(identityPlayer) do player[key] = value end
normalizedRealm = nil
containers[0][1].stackCount = 7
print("CraftGlance inventory persistence and recipe planning passed")
