local _, addon = ...

local function validCount(value)
    return (not issecretvalue or not issecretvalue(value)) and type(value) == "number"
        and value >= 0 and value < math.huge
end

local function reagentIdentity(reagent)
    if type(reagent) ~= "table" then return end
    if validCount(reagent.itemID) and reagent.itemID > 0 then return "itemID", reagent.itemID end
    if validCount(reagent.currencyID) and reagent.currencyID > 0 then return "currencyID", reagent.currencyID end
end

local function requiredQuantity(slot, kind, id)
    if slot.variableQuantities == nil then return slot.quantityRequired end
    if type(slot.variableQuantities) ~= "table" then return nil end
    for _, override in ipairs(slot.variableQuantities) do
        if type(override) ~= "table" then return nil end
        local otherKind, otherID = reagentIdentity(override.reagent)
        if not otherKind then return nil end
        if otherKind == kind and otherID == id then return override.quantity end
    end
    return slot.quantityRequired
end

local function ingredientsFrom(slots)
    local ingredients, ordered, incomplete, choices = {}, {}, false, false
    if type(slots) ~= "table" then return ordered, true end
    for _, slot in ipairs(slots) do
        local basic = Enum and Enum.CraftingReagentType and slot.reagentType == Enum.CraftingReagentType.Basic
        if slot.required == true or (basic and slot.required ~= false) then
            local options = slot.reagents
            if type(options) == "table" and #options > 1 then choices = true end
            local reagent = type(options) == "table" and #options == 1 and options[1]
            local kind, id = reagentIdentity(reagent)
            local required = kind and requiredQuantity(slot, kind, id)
            if not validCount(required) or required < 1 or required ~= math.floor(required) then
                incomplete = true
            else
                local key = kind .. id
                local ingredient = ingredients[key]
                if not ingredient then
                    ingredient = {reagent = reagent, [kind] = id, required = 0}
                    ingredients[key] = ingredient
                    ordered[#ordered + 1] = ingredient
                end
                ingredient.required = ingredient.required + required
            end
        end
    end
    return ordered, incomplete, choices
end

-- Count repeated ingredients once, against the combined requirement.
function addon.ReadMaterials(slots, getOwned, getName)
    local ordered, incomplete = ingredientsFrom(slots)
    local shortages = {}
    for _, ingredient in ipairs(ordered) do
        local owned = getOwned(ingredient.reagent)
        if not validCount(owned) then
            incomplete = true
        elseif owned < ingredient.required then
            shortages[#shortages + 1] = {
                name = getName(ingredient.reagent),
                missing = ingredient.required - owned,
            }
        end
    end
    return shortages, incomplete
end

local function identify(ingredient)
    if ingredient.itemID then
        local name = C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(ingredient.itemID)
        return name or ("Item #" .. ingredient.itemID), addon.GetBagCount(ingredient.itemID)
    end
    local currency = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo and C_CurrencyInfo.GetCurrencyInfo(ingredient.currencyID)
    if type(currency) ~= "table" then return "Currency #" .. ingredient.currencyID, nil end
    local owned = validCount(currency.quantity) and currency.quantity or nil
    local icon = validCount(currency.iconFileID) and currency.iconFileID > 0 and currency.iconFileID or nil
    return currency.name or ("Currency #" .. ingredient.currencyID), owned, icon
end

-- Recipe plans and material searches must count exactly the same inventories.
function addon.GetKnownStock(ingredient)
    local unknown = not validCount(ingredient.bags)
    local bags = unknown and 0 or ingredient.bags
    local inBank, onAlts = 0, 0
    for _, source in ipairs(ingredient.sources) do
        -- Only the live bag query supplies the active character's bag count.
        if source.location == "bank" or (source.location == "bags" and not source.isCurrent) then
            if not source.scanned or source.stale or not validCount(source.count) then
                unknown = true
            elseif source.isCurrent then
                inBank = inBank + source.count
            else
                onAlts = onAlts + source.count
            end
        end
    end
    return bags + inBank + onAlts, unknown, inBank, onAlts
end

-- Targets count recipe executions, regardless of how many items each craft yields.
local function targetCrafts(value)
    if issecretvalue and issecretvalue(value) then return 1 end
    if type(value) == "string" then value = tonumber(value) end
    if not validCount(value) then return 1 end
    return math.max(1, math.min(9999, math.floor(value)))
end

function addon.BuildRecipePlan(slots, target)
    local ingredients, incomplete, choices = ingredientsFrom(slots)
    local plan = {ingredients = ingredients, incomplete = incomplete, stockUnknown = incomplete,
        targetCrafts = targetCrafts(target)}
    local crafts, stockCrafts = math.huge, math.huge
    for _, ingredient in ipairs(ingredients) do
        ingredient.name, ingredient.bags, ingredient.icon = identify(ingredient)
        ingredient.sources = ingredient.itemID and addon.GetSources(ingredient.itemID) or {}
        ingredient.knownTotal, ingredient.unknown, ingredient.inBank, ingredient.onAlts = addon.GetKnownStock(ingredient)
        ingredient.requiredTotal = ingredient.required * plan.targetCrafts
        if validCount(ingredient.bags) then
            ingredient.missingOne = math.max(0, ingredient.required - ingredient.bags)
            ingredient.missingBags = math.max(0, ingredient.requiredTotal - ingredient.bags)
            ingredient.missingKnown = math.max(0, ingredient.requiredTotal - ingredient.knownTotal)
            crafts = math.min(crafts, math.floor(ingredient.bags / ingredient.required))
        else
            plan.incomplete = true
        end
        plan.stockUnknown = plan.stockUnknown or ingredient.unknown
        stockCrafts = math.min(stockCrafts, math.floor(ingredient.knownTotal / ingredient.required))
    end
    if #ingredients == 0 then plan.incomplete = true end
    if plan.incomplete then
        plan.stockUnknown = true
        if choices then
            plan.status = "Check reagent choices"
            plan.message = "This recipe has alternative reagents. Check the available options in your profession window."
        elseif incomplete then
            plan.status = "Recipe data missing"
            plan.message = "WoW has not reported all the required materials and quantities for this recipe."
        elseif #ingredients == 0 then
            plan.status = "No materials listed"
            plan.message = "WoW lists no required materials for this recipe. Check the profession window for other requirements."
        else
            plan.status = "Stock unavailable"
            plan.message = "Waiting for WoW to report your bag or currency counts."
        end
    else
        plan.craftNow, plan.craftWithKnownStock = crafts, stockCrafts
        plan.ready = crafts >= plan.targetCrafts
    end
    return plan
end
