local _, addon = ...
local api = C_TradeSkillUI
local events = CreateFrame("Frame")
local panel, form, body, scroll, filter, search, headline, summary, scanText
local collapse, recipeTab, materialsTab, hero, recipeName, recipeIcon, stockSummary, stockNote
local tableHeader, needHeader
local batchControls, batchInput, batchQuick, meter, holdersOnly
local planNow, planKnown
local maxBatch = 9999
local charactersButton, characterHeader
local characterRows, managing = {}, false
local batchSize = 1
local view, collapsed = "recipe", false
local queued, lastRecipe, baseExtra, reservedExtra
local refreshErrorLogged = false
local rows, ownerLines = {}, {}
local nameIndexes = {}
local layoutEntries
local width, compactWidth, dockGap = 400, 200, 55
local rowWidth = width - 44
local ownerHeight, ownerInset, shortageHeight = 24, 4, 46
local footerHeight = 73
local maxPanelHeight = 560
local borderCollapsed = false
local colors = {
    text = {1, 0.97, 0.90}, muted = {0.76, 0.76, 0.72},
    good = {0.48, 0.87, 0.52}, short = {1, 0.57, 0.42}, bank = {0.53, 0.77, 1},
    uncertain = {1, 0.82, 0},
}

local function text(parent, style, x, y, value, textWidth)
    local label = parent:CreateFontString(nil, "OVERLAY", style)
    label:SetPoint("TOPLEFT", x, y)
    label:SetWidth(textWidth or width - 28)
    label:SetJustifyH("LEFT")
    label:SetJustifyV("TOP")
    label:SetText(value or "")
    return label
end

local function tint(label, color)
    label:SetTextColor(unpack(color))
end

local function tintCharacter(label, character)
    local class = RAID_CLASS_COLORS and RAID_CLASS_COLORS[character.classToken]
    if character.excluded then
        tint(label, colors.muted)
    elseif class and class.r and class.g and class.b then
        label:SetTextColor(class.r, class.g, class.b)
    else
        tint(label, colors.text)
    end
end

local function singleLine(label)
    label:SetWordWrap(false)
    label:SetNonSpaceWrap(false)
    return label
end

local function button(parent, caption, x, y, buttonWidth, callback)
    local control = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    control:SetSize(buttonWidth, 25)
    control:SetPoint("TOPLEFT", x, y)
    control:SetText(caption)
    control:SetScript("OnClick", callback)
    return control
end

local function background(parent, r, g, b, a)
    local texture = parent:CreateTexture(nil, "BACKGROUND")
    texture:SetAllPoints()
    texture:SetColorTexture(r, g, b, a)
    return texture
end

local function itemIcon(itemID)
    if itemID and C_Item then
        local icon = C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)
        if icon then return icon end
        if C_Item.GetItemInfoInstant then
            icon = select(5, C_Item.GetItemInfoInstant(itemID))
            if icon then return icon end
        end
    end
    return 134400
end

local function age(timestamp)
    if not timestamp then return "not scanned" end
    local seconds = math.max(0, GetServerTime() - timestamp)
    if seconds < 60 then return "just scanned" end
    if seconds < 3600 then return math.floor(seconds / 60) .. "m ago" end
    if seconds < 86400 then return math.floor(seconds / 3600) .. "h ago" end
    return math.floor(seconds / 86400) .. "d ago"
end

-- Show full holdings rather than allocating a single item to the next craft.
local function owners(sources, hideEmpty)
    local result, byKey = {}, {}
    for _, source in ipairs(sources or {}) do
        local key = source.guid or ((source.name or "Character") .. ":" .. (source.realm or ""))
        local owner = byKey[key]
        if not owner then
            local name = source.name or "Character"
            local index = nameIndexes[source.guid]
            local label = source.isCurrent and "You" or name
            -- Prefix the number so even a truncated long name stays distinct.
            owner = {name = index and ("#" .. index .. " " .. label) or label,
                fullName = index and (name .. " #" .. index) or name,
                isCurrent = source.isCurrent, className = source.className, classToken = source.classToken,
                level = source.level}
            result[#result + 1], byKey[key] = owner, owner
        end
        owner[source.location] = source
    end
    if not hideEmpty then return result end
    local visible = {}
    for _, owner in ipairs(result) do
        -- Keep the current character as an anchor, even with empty bags.
        if owner.isCurrent or (owner.bags and (owner.bags.count or 0) > 0)
            or (owner.bank and (owner.bank.count or 0) > 0) then
            visible[#visible + 1] = owner
        end
    end
    return visible
end

local function countText(source)
    if not source or not source.scanned or source.count == nil then return "Not scanned" end
    return tostring(source.count) .. (source.stale and "*" or "")
end

local function scrollMaterials(_, delta)
    scroll:SetVerticalScroll(math.max(0, math.min(scroll:GetVerticalScrollRange(), scroll:GetVerticalScroll() - delta * 35)))
end

local function scanTime(source)
    if source and source.scanned and not source.live and source.updatedAt and date then
        local ok, stamp = pcall(date, "%d %b %Y %H:%M", source.updatedAt)
        if ok and stamp then return "  " .. stamp end
    end
    return ""
end

local function sourceDetail(label, source)
    if source and source.scanned and source.stale then
        return label .. ": " .. tostring(source.count) .. " (last observed " .. age(source.updatedAt) .. "; rescan needed)"
    end
    return label .. ": " .. countText(source) ..
        (source and source.scanned and (" (" .. (source.live and "live" or age(source.updatedAt)) .. ")") or "")
end

local function hideOwnedTooltip(frame)
    if GameTooltip and GameTooltip:IsOwned(frame) then GameTooltip:Hide() end
end

-- Keep both counts and the bank column visible while hovering a control.
local function anchorPanelTooltip(control)
    local right, edge = panel:GetRight(), control:GetRight()
    local offset = right and edge and math.max(0, right - edge) + 4 or 4
    GameTooltip:SetOwner(control, "ANCHOR_RIGHT", offset, 0)
end

local function updateOwnedTooltip(frame)
    if GameTooltip and GameTooltip:IsShown() and GameTooltip:IsOwned(frame) then
        frame:GetScript("OnEnter")(frame)
    end
end

-- A bag deficit can be covered by a bank or an alt. Show holdings first
-- and use shortage wording only for the gap after all trusted counts.
local function batchHoldings(entry)
    return entry.bags .. " in bags, " .. entry.elsewhere .. " elsewhere"
end

local function stockBalance(entry)
    if entry.shortKnown == 0 then
        if entry.target == 1 then
            if entry.onAlts == 0 then return entry.inBank .. " in your bank", colors.bank end
            if entry.inBank == 0 then return entry.onAlts .. " on alts", colors.bank end
            return entry.inBank .. " in bank, " .. entry.onAlts .. " on alts", colors.bank
        end
        return "Covered by stock", colors.bank
    end
    if entry.unknown then return entry.shortKnown .. " short (check scans)", colors.uncertain end
    return entry.shortKnown .. " still needed", colors.short
end

local function addStockTooltip(row)
    if row.stock ~= nil then
        if row.stock == 0 and row.unknown then
            GameTooltip:AddLine("Stock unknown. Rescan the starred inventories.", 1, 0.82, 0, true)
        else
            GameTooltip:AddLine("Known stock: " .. row.stock, 1, 0.82, 0)
            GameTooltip:AddLine("Your bags: " .. (row.bags or "unknown"), 0.92, 0.92, 0.92)
            if row.inBank > 0 then GameTooltip:AddLine("Your bank: " .. row.inBank, unpack(colors.bank)) end
            if row.onAlts > 0 then GameTooltip:AddLine("On alts: " .. row.onAlts, 0.92, 0.92, 0.92) end
            if row.unknown then
                GameTooltip:AddLine("Unscanned and starred counts are excluded.", 0.8, 0.8, 0.8, true)
            end
        end
        return
    end
    if not row.target then return end
    local batch = row.target > 1
    if batch then GameTooltip:AddLine("For " .. row.target .. " crafts: " .. row.total, 1, 0.82, 0) end
    if not row.shortBags then
        GameTooltip:AddLine("Waiting for inventory data.", 1, 0.65, 0.42)
    elseif row.currencyID then
        if row.shortBags > 0 then GameTooltip:AddLine(row.shortBags .. " still needed", unpack(colors.short)) end
    elseif row.shortBags > 0 then
        if batch or row.shortKnown > 0 then
            GameTooltip:AddLine(batchHoldings(row), 0.92, 0.92, 0.92, true)
        end
        local balance, color = stockBalance(row)
        GameTooltip:AddLine(balance, unpack(color))
        if batch then
            GameTooltip:AddLine("Elsewhere counts recorded banks and alts. Starred counts are excluded.", 0.8, 0.8, 0.8, true)
        end
        if row.unknown then GameTooltip:AddLine("Unverified inventories may hold more.", 0.8, 0.8, 0.8, true) end
    end
end

local function placeOwner(row, owner, index, poolIndex, required)
    local line = ownerLines[poolIndex]
    if not line then
        line = CreateFrame("Frame", nil, row)
        line.divider = line:CreateTexture(nil, "BORDER")
        line.divider:SetHeight(1)
        line.divider:SetPoint("TOPLEFT", 0, 0)
        line.divider:SetPoint("TOPRIGHT", 0, 0)
        line.divider:SetColorTexture(0.39, 0.30, 0.17, 0.8)
        line.owner = singleLine(text(line, "GameFontHighlight", 0, -3, "", 64))
        line.bags = singleLine(text(line, "GameFontHighlight", 68, -3, "", 40))
        line.bank = singleLine(text(line, "GameFontHighlightSmall", 112, -3, "", 64))
        line.bags:SetJustifyH("CENTER"); line.bank:SetJustifyH("CENTER")
        line:EnableMouse(true); line:EnableMouseWheel(true)
        line:SetScript("OnMouseWheel", scrollMaterials)
        line:SetScript("OnEnter", function(self)
            if not GameTooltip then return end
            local holding = self.holding
            local material = self:GetParent()
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(holding.isCurrent and ("You - " .. holding.fullName) or holding.fullName)
            if type(holding.className) == "string" then
                local level = type(holding.level) == "number" and ("Level " .. holding.level .. " ") or ""
                GameTooltip:AddLine(level .. holding.className, 0.8, 0.8, 0.8)
            end
            GameTooltip:AddLine(material.title:GetText() ..
                (material.required and (" (" .. material.required .. " per craft)") or ""), 1, 0.82, 0, true)
            addStockTooltip(material)
            GameTooltip:AddLine(sourceDetail("Bags", holding.bags) .. scanTime(holding.bags), 0.9, 0.9, 0.9, true)
            GameTooltip:AddLine(sourceDetail("Bank", holding.bank) .. scanTime(holding.bank), 0.9, 0.9, 0.9, true)
            GameTooltip:Show()
        end)
        line:SetScript("OnLeave", hideOwnedTooltip)
        line:SetScript("OnHide", hideOwnedTooltip)
        ownerLines[poolIndex] = line
    elseif line:GetParent() ~= row then
        line:SetParent(row)
    end
    line.holding = owner
    line:ClearAllPoints(); line:SetPoint("TOPLEFT", 180, -ownerInset - (index - 1) * ownerHeight)
    line:SetSize(rowWidth - 180, ownerHeight)
    line.divider:SetShown(index > 1)
    line.owner:SetText(owner.name)
    line.bags:SetText(countText(owner.bags)); line.bank:SetText(countText(owner.bank))
    tintCharacter(line.owner, owner)
    tint(line.bags, owner.bags and (not owner.bags.scanned or owner.bags.stale) and colors.muted or colors.text)
    tint(line.bank, owner.bank and (not owner.bank.scanned or owner.bank.stale) and colors.muted or colors.text)
    if owner.isCurrent and required and owner.bags and owner.bags.scanned then
        tint(line.bags, owner.bags.count >= required and colors.good or colors.text)
    end
    if owner.bank and owner.bank.scanned and not owner.bank.stale and (owner.bank.count or 0) > 0 then tint(line.bank, colors.bank) end
    line:Show()
    updateOwnedTooltip(line)
end

local function fitBackground()
    -- Crop shorter views from one fixed-height background so its header rule
    -- stays beneath the tabs instead of moving with the material list height.
    local referenceHeight = collapsed and panel:GetHeight() or maxPanelHeight
    for _, layer in ipairs({
        {panel.Bg, "Profession-Background-Overview", 23},
        {panel.InsetBg, "Profession-Background-Template2", 24},
    }) do
        local texture, atlas, inset = unpack(layer)
        local info = C_Texture.GetAtlasInfo(atlas)
        if info and (info.file or info.filename) then
            local fraction = math.max(0, math.min(1, (panel:GetHeight() - inset) / (referenceHeight - inset)))
            texture:SetTexture(info.file or info.filename)
            texture:SetHorizTile(false); texture:SetVertTile(false)
            texture:SetTexCoord(info.leftTexCoord, info.rightTexCoord, info.topTexCoord,
                info.topTexCoord + (info.bottomTexCoord - info.topTexCoord) * fraction)
        end
    end
end

local function getRow(index)
    local row = rows[index]
    if row then return row end
    row = CreateFrame("Frame", nil, body)
    row.background = background(row, 0, 0, 0, 0)
    row.cardTop = row:CreateTexture(nil, "BORDER")
    row.cardTop:SetHeight(1)
    row.cardTop:SetPoint("TOPLEFT", 0, 0)
    row.cardTop:SetPoint("TOPRIGHT", 0, 0)
    row.cardTop:SetColorTexture(0.57, 0.43, 0.24, 0.8)
    row.cardBottom = row:CreateTexture(nil, "BORDER")
    row.cardBottom:SetHeight(1)
    row.cardBottom:SetPoint("BOTTOMLEFT", 0, 0)
    row.cardBottom:SetPoint("BOTTOMRIGHT", 0, 0)
    row.cardBottom:SetColorTexture(0.57, 0.43, 0.24, 0.8)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(20, 20); row.icon:SetPoint("TOPLEFT", 4, -4)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.title = singleLine(text(row, "GameFontNormal", 30, -7, "", 110))
    row.requirement = singleLine(text(row, "GameFontHighlight", 145, -7, "", 28))
    row.requirement:SetJustifyH("CENTER")
    row.note = singleLine(text(row, "GameFontHighlightSmall", 30, -28, "", 144))
    row.balance = singleLine(text(row, "GameFontHighlightSmall", 30, -39, "", 144))
    row.detail = text(row, "GameFontHighlight", 12, -40, "", rowWidth - 24)
    row:EnableMouse(true)
    row:EnableMouseWheel(true)
    row:SetScript("OnMouseWheel", scrollMaterials)
    row:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        if not (self.itemID or (self.currencyID and GameTooltip.SetCurrencyByID)) then
            hideOwnedTooltip(self)
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.itemID then GameTooltip:SetItemByID(self.itemID) else GameTooltip:SetCurrencyByID(self.currencyID) end
        if self.required then GameTooltip:AddLine("Per craft: " .. self.required, 0.9, 0.9, 0.9) end
        addStockTooltip(self)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", hideOwnedTooltip)
    row:SetScript("OnHide", hideOwnedTooltip)
    rows[index] = row
    return row
end

local function setMessage(row, entry)
    row.title:SetWidth(rowWidth - 8)
    row.title:SetWordWrap(true); row.title:SetText(entry.title)
    row.detail:ClearAllPoints(); row.detail:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -10)
    row.detail:SetWidth(rowWidth - 24)
    row.detail:SetText(entry.detail or ""); tint(row.detail, colors.text)
end

local function placeRow(row, entry, viewportTop)
    row:ClearAllPoints(); row:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -entry.top)
    row:SetSize(rowWidth, entry.height)
    row.itemID, row.currencyID = entry.itemID, entry.currencyID
    row.stock = entry.stock
    row.required, row.inBank, row.onAlts = entry.required, entry.inBank, entry.onAlts
    row.target, row.total, row.unknown, row.bags = entry.target, entry.total, entry.unknown, entry.bags
    row.shortBags, row.shortKnown, row.elsewhere = entry.shortBags, entry.shortKnown, entry.elsewhere
    local material = entry.kind == "material"
    row.icon:SetShown(material)
    row.cardTop:SetShown(material); row.cardBottom:SetShown(material)
    row.requirement:SetShown(material and (entry.required ~= nil or entry.stock ~= nil))
    row.title:ClearAllPoints()
    row.detail:SetShown(not material or entry.currencyID ~= nil); row.note:Hide(); row.balance:Hide()
    if material then
        local planning = entry.target and entry.target > 1
        local wideCount = planning or entry.stock ~= nil
        -- Keep the left columns beside the visible owners, stopping at this card's bottom divider.
        local offset = math.max(0, math.min(viewportTop - entry.top, entry.height - ownerHeight - 2 * ownerInset))
        row.title:SetPoint("TOPLEFT", 30, -7 - offset)
        row.icon:ClearAllPoints(); row.icon:SetPoint("TOPLEFT", 4, -4 - offset)
        row.requirement:ClearAllPoints(); row.requirement:SetPoint("TOPLEFT", wideCount and 137 or 145, -7 - offset)
        row.requirement:SetWidth(wideCount and 43 or 28)
        row.title:SetWidth(wideCount and 104 or 110)
        row.title:SetWordWrap(false); row.title:SetText(entry.title)
        row.icon:SetTexture(entry.icon or itemIcon(entry.itemID))
        local quantity = entry.stock or entry.total or entry.required
        row.requirement:SetFontObject(quantity >= 10000 and "GameFontHighlightSmall" or "GameFontHighlight")
        row.requirement:SetText(entry.stock == 0 and entry.unknown and "?" or tostring(quantity))
        tint(row.requirement, entry.stock and entry.unknown and colors.uncertain or colors.text)
        if entry.currencyID then
            row.detail:ClearAllPoints(); row.detail:SetPoint("TOPLEFT", 180, -7)
            row.detail:SetWidth(rowWidth - 180)
            row.detail:SetText("Owned: " .. (entry.bags ~= nil and tostring(entry.bags) or "unknown"))
            tint(row.detail, entry.bags ~= nil and colors.text or colors.muted)
        end
        if planning and entry.height - offset >= shortageHeight then
            row.note:ClearAllPoints(); row.note:SetPoint("TOPLEFT", 30, -24 - offset)
            if entry.shortBags == nil then
                row.note:SetText("Checking stock"); tint(row.note, colors.muted)
            elseif entry.shortBags == 0 then
                row.note:SetText(entry.currencyID and "Covered" or "In bags"); tint(row.note, colors.good)
            elseif entry.currencyID then
                row.note:SetText(entry.shortBags .. " still needed"); tint(row.note, colors.short)
            else
                row.note:SetText(batchHoldings(entry)); tint(row.note, colors.text)
                if row.note.IsTruncated and row.note:IsTruncated() then
                    row.note:SetText("Bags " .. entry.bags .. " / Other " .. entry.elsewhere)
                end
                if entry.height - offset >= 54 then
                    row.balance:ClearAllPoints(); row.balance:SetPoint("TOPLEFT", 30, -39 - offset)
                    local balance, color = stockBalance(entry)
                    row.balance:SetText(balance); tint(row.balance, color)
                    row.balance:Show()
                end
            end
            row.note:Show()
        elseif not planning and entry.shortBags and entry.shortBags > 0 and entry.height - offset >= shortageHeight then
            row.note:ClearAllPoints(); row.note:SetPoint("TOPLEFT", 30, -28 - offset)
            local balance, color = stockBalance(entry)
            row.note:SetText(balance)
            if row.note.IsTruncated and row.note:IsTruncated() then
                row.note:SetText(entry.shortKnown == 0 and (entry.elsewhere .. " elsewhere")
                    or (entry.shortKnown .. (entry.unknown and " short*" or " needed")))
            end
            tint(row.note, color); row.note:Show()
        end
    else
        row.title:SetPoint("TOPLEFT", 4, -8)
        setMessage(row, entry)
    end
    row:Show()
    updateOwnedTooltip(row)
end

local function scanLabel(label, record, live)
    if not record or not record.scanned then
        label:SetText("Not scanned"); tint(label, colors.uncertain)
    elseif record.stale then
        label:SetText("Rescan"); tint(label, colors.uncertain)
    elseif live then
        label:SetText("Live"); tint(label, colors.good)
    else
        label:SetText(record.updatedAt and age(record.updatedAt) or "Scanned"); tint(label, colors.text)
    end
end

local function characterTooltip(self)
    if not GameTooltip then return end
    local row = self.character and self or self:GetParent()
    local character = row.character
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(row.title:GetText())
    if character.className then
        local level = character.level and ("Level " .. character.level .. " ") or ""
        GameTooltip:AddLine(level .. character.className, 0.8, 0.8, 0.8)
    end
    local help = character.isCurrent and "The character you are playing always counts."
        or character.excluded and "Tick to include this alt's saved bags and bank again."
        or "Untick to leave this alt out of both tabs and stock totals. Saved counts are kept."
    GameTooltip:AddLine(help, 1, 0.95, 0.8, true)
    GameTooltip:AddLine("Log in to refresh bags. Open this character's bank to refresh its contents.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
end

-- Reuse a bounded number of controls even on accounts with many alts.
local function placeCharacter(entry, index)
    local row = characterRows[index]
    if not row then
        row = CreateFrame("Frame", nil, body)
        row:SetSize(rowWidth, 28)
        row.include = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
        row.include:SetSize(23, 23); row.include:SetPoint("TOPLEFT", 0, -2)
        row.include:SetHitRectInsets(0, -128, 0, 0)
        row.include:SetScript("OnClick", function(self)
            local character = self:GetParent().character
            if not addon.SetAltExcluded(character.guid, not self:GetChecked()) then
                self:SetChecked(not character.excluded)
            end
        end)
        row.title = singleLine(text(row, "GameFontHighlight", 26, -7, "", 126))
        row.bags = singleLine(text(row, "GameFontHighlightSmall", 154, -8, "", 100))
        row.bank = singleLine(text(row, "GameFontHighlightSmall", 256, -8, "", 100))
        row.bags:SetJustifyH("CENTER"); row.bank:SetJustifyH("CENTER")
        local divider = row:CreateTexture(nil, "BORDER")
        divider:SetHeight(1); divider:SetPoint("BOTTOMLEFT", 0, 0); divider:SetPoint("BOTTOMRIGHT", 0, 0)
        divider:SetColorTexture(0.39, 0.30, 0.17, 0.8)
        for _, widget in ipairs({row, row.include}) do
            widget:EnableMouse(true); widget:EnableMouseWheel(true)
            widget:SetScript("OnMouseWheel", scrollMaterials)
            widget:SetScript("OnEnter", characterTooltip)
            widget:SetScript("OnLeave", hideOwnedTooltip); widget:SetScript("OnHide", hideOwnedTooltip)
        end
        characterRows[index] = row
    end
    local character = entry.character
    row.character = character
    row:ClearAllPoints(); row:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -entry.top)
    local number = nameIndexes[character.guid]
    local name = (number and ("#" .. number .. " ") or "") .. (character.name or "Character")
    row.title:SetText(character.isCurrent and ("You (" .. name .. ")") or name)
    tintCharacter(row.title, character)
    row.include:SetChecked(not character.excluded)
    row.include:SetShown(not character.isCurrent)
    scanLabel(row.bags, character.bags, character.isCurrent)
    scanLabel(row.bank, character.bank, character.isCurrent and entry.bankOpen)
    row:Show()
    updateOwnedTooltip(row); updateOwnedTooltip(row.include)
end

-- Keep one pool for cards and one for owner lines, including very tall single-material cards.
local function renderViewport()
    if not layoutEntries or not scroll:IsVisible() then return end
    local top = scroll:GetVerticalScroll()
    local bottom = top + scroll:GetHeight()
    local first, last = 1, #layoutEntries
    while first <= last do
        local mid = math.floor((first + last) / 2)
        local entry = layoutEntries[mid]
        if entry.top + entry.height <= top then first = mid + 1 else last = mid - 1 end
    end
    local cardCount, ownerCount, characterCount = 0, 0, 0
    for i = first, #layoutEntries do
        local entry = layoutEntries[i]
        if entry.top >= bottom then break end
        if entry.character then
            characterCount = characterCount + 1
            placeCharacter(entry, characterCount)
        else
            cardCount = cardCount + 1
            placeRow(getRow(cardCount), entry, top)
        end
        if entry.holdings then
            local row = rows[cardCount]
            local ownerTop = entry.top + ownerInset
            local firstOwner = math.max(1, math.floor((top - ownerTop) / ownerHeight) + 1)
            local lastOwner = math.min(#entry.holdings, math.ceil((bottom - ownerTop) / ownerHeight))
            for index = firstOwner, lastOwner do
                ownerCount = ownerCount + 1
                placeOwner(row, entry.holdings[index], index, ownerCount, entry.total or entry.required)
            end
        end
    end
    for i = ownerCount + 1, #ownerLines do ownerLines[i]:Hide() end
    for i = cardCount + 1, #rows do rows[i]:Hide() end
    for i = characterCount + 1, #characterRows do characterRows[i]:Hide() end
end

local function renderRows(entries)
    local top, hasMaterials, hasItems = 0, false, false
    for _, entry in ipairs(entries) do
        entry.top = top
        if entry.character then
            entry.height = 28
        elseif entry.kind == "material" then
            hasMaterials = true
            hasItems = hasItems or entry.itemID ~= nil
            entry.holdings = owners(entry.sources, holdersOnly:GetChecked())
            entry.height = math.max(1, #entry.holdings) * ownerHeight + 2 * ownerInset
            if entry.target and entry.target > 1 then
                local needBalance = not entry.currencyID and entry.shortBags and entry.shortBags > 0
                entry.height = math.max(entry.height, needBalance and 56 or shortageHeight)
            elseif entry.shortBags and entry.shortBags > 0 then
                entry.height = math.max(entry.height, shortageHeight)
            end
        else
            local row = getRow(1)
            setMessage(row, entry)
            entry.height = row.title:GetStringHeight() + row.detail:GetStringHeight() + 28
        end
        top = top + entry.height + 4
    end
    body:SetHeight(math.max(top, 1))
    -- Fit short lists, then keep the window bounded and scroll longer lists.
    local listTop = managing and 150 or view == "recipe" and 190 or 166
    scroll:ClearAllPoints(); scroll:SetPoint("TOPLEFT", 14, -listTop); scroll:SetPoint("BOTTOMRIGHT", -30, footerHeight)
    panel:SetHeight(math.min(maxPanelHeight, math.max(280, listTop + footerHeight + body:GetHeight())))
    fitBackground()
    holdersOnly:SetShown(not managing and (hasItems or view == "materials"))
    characterHeader:SetShown(managing)
    tableHeader:SetShown(hasMaterials)
    needHeader:SetShown(hasMaterials)
    scroll:UpdateScrollChildRect()
    local range = math.max(0, math.floor(scroll:GetVerticalScrollRange()))
    scroll:SetVerticalScroll(math.min(scroll:GetVerticalScroll(), range))
    ScrollFrame_OnScrollRangeChanged(scroll, 0, range)
    layoutEntries = entries
    renderViewport()
end

local function reserveSpace(visible)
    local frame = ProfessionsFrame
    if not frame or not SetUIPanelAttribute or not UpdateUIPanelPositions then return end
    if InCombatLockdown and InCombatLockdown() then return end
    local extra = (baseExtra or 0) + (visible and ((collapsed and compactWidth or width) + dockGap) or 0)
    if reservedExtra == extra then return end
    reservedExtra = extra
    SetUIPanelAttribute(frame, "extraWidth", extra)
    UpdateUIPanelPositions(frame)
end

local function updateBorder()
    if borderCollapsed == collapsed then return end
    local border = panel.NineSlice
    NineSliceUtil.ApplyLayoutByName(border, "ButtonFrameTemplateNoPortrait")
    if collapsed then
        -- Preserve the native outer border; shorten only the corners' inner tails.
        for _, key in ipairs({"TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner"}) do
            local piece = border[key]
            local info = C_Texture.GetAtlasInfo(piece:GetAtlas())
            if info and (info.file or info.filename) then
                local upper = key == "TopLeftCorner" or key == "TopRightCorner"
                local keep = math.min(info.height, upper and 40 or 20)
                local span = (info.bottomTexCoord - info.topTexCoord) * keep / info.height
                local top = upper and info.topTexCoord or info.bottomTexCoord - span
                local bottom = upper and info.topTexCoord + span or info.bottomTexCoord
                piece:SetTexture(info.file or info.filename)
                piece:SetTexCoord(info.leftTexCoord, info.rightTexCoord, top, bottom)
                piece:SetSize(info.width, keep)
            end
        end
    end
    borderCollapsed = collapsed
end

local function position()
    if not panel then return end
    local frame = ProfessionsFrame
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", frame, "TOPRIGHT", dockGap, -45)
    panel:SetWidth(collapsed and compactWidth or width)
    maxPanelHeight = math.max(500, math.min(700, frame:GetHeight() - 45))
    panel:SetHeight(collapsed and 52 or maxPanelHeight)
    fitBackground()
    collapse:ClearAllPoints()
    collapse:SetPoint("TOPRIGHT", -5, -3)
    collapse:SetText(collapsed and "+" or "-")
    panel.InsetBg:SetShown(not collapsed)
    updateBorder()
    reserveSpace(panel:IsVisible())
end

local function scanStatus(state)
    if not state then return "No inventory" end
    local bank = state.bank or {}
    if not bank.scanned then return "Scan bank" end
    if bank.stale then return "Rescan bank" end
    if state.bankOpen then return "Bank: live" end
    local lastScan = bank.updatedAt and age(bank.updatedAt) or "scanned"
    return "Bank: " .. (lastScan == "just scanned" and "<1m" or lastScan)
end

local function setRecipeHeader(name, icon)
    recipeName:SetText(name or "")
    recipeIcon:SetTexture(icon or 134400)
    recipeIcon:SetShown(name ~= nil)
    recipeName:SetShown(name ~= nil)
end

local function setPlanCount(control, count)
    local enabled = count ~= nil and count > 0
    control.count, control.recipeID = count, count and lastRecipe
    control:SetEnabled(enabled)
    for _, edge in ipairs(control.goldEdges) do edge:SetShown(enabled) end
    control:SetShown(count ~= nil)
    if not enabled then control.highlight:Hide() end
    if count ~= nil then updateOwnedTooltip(control) end
end

local function setPlanningVisible(visible)
    batchControls:SetShown(visible)
    if not visible then
        meter:Hide()
        setPlanCount(planNow, nil)
        setPlanCount(planKnown, nil)
    end
end

local function showPlan(plan, learned)
    local target = plan.targetCrafts
    setPlanningVisible(true)
    local available = learned and not plan.incomplete
    setPlanCount(planNow, available and plan.craftNow or nil)
    setPlanCount(planKnown, available and plan.craftWithKnownStock or nil)
    batchQuick:SetText(target == 1 and "x20" or "Reset")
    needHeader:SetText(target == 1 and "Need" or "Total")
    meter:Hide()
    if target == 1 or plan.incomplete then return end
    if learned then
        summary:SetText(plan.ready and ("Ready for " .. target .. " crafts") or ("Planning " .. target .. " crafts"))
        tint(summary, plan.ready and colors.good or colors.text)
    end
    local short = target - plan.craftWithKnownStock
    if short > 0 then
        stockNote:SetText(short .. (short == 1 and " craft short" or " crafts short") ..
            (plan.stockUnknown and " (check scans)" or ""))
        tint(stockNote, plan.stockUnknown and colors.uncertain or colors.short)
    elseif not plan.ready then
        stockNote:SetText("Covered by recorded stock")
        tint(stockNote, colors.bank)
    end
    -- Fill from the same origin. Live crafts cover the left portion of the
    -- longer recorded-stock bar. Both are capped at the player's target.
    for bar, count in pairs({[meter.known] = plan.craftWithKnownStock, [meter.live] = plan.craftNow}) do
        bar:SetShown(count > 0)
        if count > 0 then bar:SetWidth(rowWidth * math.min(count, target) / target) end
    end
    meter:Show()
end

local function showCharacters(state)
    setPlanningVisible(false)
    setRecipeHeader(nil)
    PanelTemplates_DeselectTab(recipeTab); PanelTemplates_DeselectTab(materialsTab)
    hero:ClearAllPoints(); hero:SetPoint("TOPLEFT", 14, -76); hero:SetHeight(44)
    headline:SetText("Characters")
    summary:SetText("Tick the alts to include in your material counts.")
    local records = state and state.characters or {}
    local included = #records - (state and state.excludedCount or 0)
    stockSummary:SetText(included .. " of " .. #records .. " included"); stockSummary:Show()
    local entries = {}
    for _, record in ipairs(records) do
        entries[#entries + 1] = {character = record, bankOpen = state.bankOpen}
    end
    renderRows(entries)
end

local function refreshContents()
    layoutEntries = nil
    position()
    for _, widget in ipairs({recipeTab, materialsTab, scroll, hero, scanText, tableHeader, charactersButton}) do
        widget:SetShown(not collapsed)
    end
    if collapsed then
        setPlanningVisible(false)
        holdersOnly:Hide(); characterHeader:Hide()
        search:Hide(); filter:Hide(); recipeIcon:Hide(); recipeName:Hide()
        return
    end
    local linked = (api.IsTradeSkillLinked and api.IsTradeSkillLinked()) or
        (api.IsTradeSkillGuild and api.IsTradeSkillGuild()) or
        (api.IsNPCCrafting and api.IsNPCCrafting())
    search:SetShown(not managing and view == "materials")
    local state = addon.GetScanSummary()
    nameIndexes = state and state.nameIndexes or {}
    scanText:SetText(scanStatus(state))
    tint(scanText, state and state.bank and state.bank.scanned and not state.bank.stale and colors.muted or colors.uncertain)
    local count = state and state.characterCount or 0
    local excluded = state and state.excludedCount or 0
    local total = excluded > 0 and ((count - excluded) .. "/" .. count) or count
    charactersButton:SetText(managing and "Done" or ("Characters (" .. total .. ")"))
    holdersOnly:SetChecked(type(CraftGlanceDB) == "table" and CraftGlanceDB.holdersOnly == true)
    local supportsFilter = type(api.GetOnlyShowMakeableRecipes) == "function"
        and type(api.SetOnlyShowMakeableRecipes) == "function"
    filter:SetShown(supportsFilter and not linked and not managing)
    if supportsFilter then filter:SetChecked(api.GetOnlyShowMakeableRecipes()) end
    stockSummary:Hide(); stockNote:Hide(); summary:Show()
    tint(headline, colors.text); tint(summary, colors.muted); tint(stockNote, colors.muted)
    if managing then return showCharacters(state) end
    PanelTemplates_SelectTab(view == "recipe" and recipeTab or materialsTab)
    PanelTemplates_DeselectTab(view == "recipe" and materialsTab or recipeTab)
    if view == "materials" then
        setPlanningVisible(false)
        setRecipeHeader(nil)
        headline:SetText("Find your materials")
        needHeader:SetText("Stock")
        summary:Hide()
        hero:ClearAllPoints(); hero:SetPoint("TOPLEFT", 14, -78); hero:SetHeight(22)
        tableHeader:ClearAllPoints(); tableHeader:SetPoint("TOPLEFT", 14, -144)
        local entries = {}
        for _, material in ipairs(addon.GetMaterialList(search:GetText()) or {}) do
            entries[#entries + 1] = {kind = "material", title = material.name, itemID = material.itemID,
                bags = material.bags, sources = material.sources, stock = material.total,
                unknown = material.unknown, inBank = material.inBank, onAlts = material.onAlts}
        end
        stockSummary:SetText(#entries .. (#entries == 1 and " material" or " materials"))
        stockSummary:Show()
        if #entries == 0 then entries[1] = {title = "No recorded material matches.",
            detail = "Try part of a name, an item ID or a pasted item link. Visit banks and log into alts to record more."} end
        renderRows(entries)
        return
    end
    hero:ClearAllPoints(); hero:SetPoint("TOPLEFT", 14, -112); hero:SetHeight(44)
    tableHeader:ClearAllPoints(); tableHeader:SetPoint("TOPLEFT", 14, -168)
    if linked then
        setPlanningVisible(false)
        setRecipeHeader(nil)
        headline:SetText("Your recipes")
        summary:SetText("Open your own profession to compare materials.")
        renderRows({})
        return
    end
    if api.IsTradeSkillReady and not api.IsTradeSkillReady() then
        setPlanningVisible(false)
        setRecipeHeader(nil)
        headline:SetText("Recipe loading")
        summary:SetText("Waiting for your profession's recipes.")
        renderRows({})
        return
    end
    local recipe = form:GetRecipeInfo()
    if not recipe or not recipe.recipeID or not form:IsVisible() then
        setPlanningVisible(false)
        setRecipeHeader(nil)
        headline:SetText("Select a recipe")
        summary:SetText("Click a recipe in the profession window.")
        renderRows({})
        return
    end
    if lastRecipe ~= recipe.recipeID then
        lastRecipe, batchSize = recipe.recipeID, 1
        batchInput:ClearFocus()
        batchInput:SetValue(1)
    end
    local level = form.GetCurrentRecipeLevel and form:GetCurrentRecipeLevel()
    local schematic = api.GetRecipeSchematic(recipe.recipeID, false, level)
    if not schematic or not schematic.reagentSlotSchematics then
        setPlanningVisible(false)
        setRecipeHeader(recipe.name, recipe.icon)
        headline:SetText("Recipe loading")
        summary:SetText("Waiting for the recipe's materials.")
        renderRows({})
        return
    end
    setRecipeHeader(recipe.name, recipe.icon or recipe.iconID or schematic.icon)
    local plan = addon.BuildRecipePlan(schematic.reagentSlotSchematics, batchSize)
    if recipe.learned then
        headline:SetText(plan.craftNow and ("Craft now: " .. plan.craftNow) or plan.status)
        tint(headline, plan.craftNow and plan.craftNow > 0 and colors.good or colors.short)
        summary:SetText(plan.incomplete and "" or "From your bags only")
    else
        headline:SetText("Recipe not learned")
        tint(headline, colors.short)
        summary:SetText(plan.craftNow and ("Materials for " .. plan.craftNow ..
            (plan.craftNow == 1 and " craft" or " crafts")) or plan.status)
    end
    if plan.craftWithKnownStock then
        local known = plan.craftWithKnownStock
        stockSummary:SetText("Known stock: " .. known .. (known == 1 and " craft" or " crafts")); stockSummary:Show()
        stockNote:SetText(plan.stockUnknown and "Banks / alts need scanning" or "Recorded bags, banks and alts")
        stockNote:Show()
    end
    local entries, hasCurrency = {}, false
    for _, ingredient in ipairs(plan.ingredients) do
        hasCurrency = hasCurrency or ingredient.currencyID ~= nil
        entries[#entries + 1] = {kind = "material", title = ingredient.name, itemID = ingredient.itemID,
            currencyID = ingredient.currencyID, icon = ingredient.icon,
            required = ingredient.required, bags = ingredient.bags, sources = ingredient.sources,
            inBank = ingredient.inBank, onAlts = ingredient.onAlts, target = plan.targetCrafts, total = ingredient.requiredTotal,
            shortBags = ingredient.missingBags, shortKnown = ingredient.missingKnown, unknown = ingredient.unknown,
            elsewhere = ingredient.knownTotal and ingredient.bags and ingredient.knownTotal - ingredient.bags}
    end
    if hasCurrency and recipe.learned and not plan.incomplete then summary:SetText("Bags and owned currency") end
    showPlan(plan, recipe.learned)
    if plan.incomplete then entries[#entries + 1] = {title = "Craft count unavailable", detail = plan.message} end
    renderRows(entries)
end

local function refreshFallback()
    layoutEntries = nil
    managing = false
    setPlanningVisible(false); holdersOnly:Hide(); charactersButton:Hide(); characterHeader:Hide()
    -- Avoid inventory/recipe APIs and row rendering while handling their failure.
    for _, row in ipairs(rows) do row:Hide() end
    for _, row in ipairs(characterRows) do row:Hide() end
    body:SetHeight(1)
    for _, widget in ipairs({search, filter, scroll, tableHeader, recipeIcon, recipeName, stockSummary, stockNote}) do
        widget:Hide()
    end
    recipeTab:SetShown(not collapsed); materialsTab:SetShown(not collapsed)
    hero:SetShown(not collapsed); scanText:SetShown(not collapsed)
    if collapsed then return end
    panel:SetHeight(280)
    fitBackground()
    hero:ClearAllPoints(); hero:SetPoint("TOPLEFT", 14, -112); hero:SetHeight(44)
    headline:SetText("Recipe loading"); tint(headline, colors.text)
    summary:SetText("Unable to read materials. Select a recipe to try again."); summary:Show()
    scanText:SetText("Inventory details unavailable.")
end

local function protectedRefresh(callback)
    if not panel or not panel:IsVisible() then return end
    local ok, err = pcall(callback)
    if not ok then
        refreshFallback()
        if not refreshErrorLogged then
            refreshErrorLogged = true
            print("CraftGlance: material refresh failed; select a recipe to retry. " .. tostring(err))
        end
    end
end

local function refresh()
    protectedRefresh(refreshContents)
end

local function schedule()
    if queued or not panel then return end
    queued = true
    C_Timer.After(0.05, function() queued = false; refresh() end)
end
addon.RefreshPanel, addon.InventoryChanged = schedule, schedule

local function planFromCount(self, mouseButton)
    if mouseButton and mouseButton ~= "LeftButton" then return end
    local count, recipeID = self.count, self.recipeID
    if not count or count < 1 or not self:IsVisible() then return end
    -- A bag update or recipe change can still be waiting for the next refresh.
    -- Never use a count that changed under the pointer.
    refresh()
    if not self:IsVisible() or self.recipeID ~= recipeID or self.count ~= count then return end
    batchInput:ClearFocus()
    batchInput:SetValue(math.min(count, maxBatch))
end

local function enterPlanCount(self)
    local count = self.count
    if not count then return end
    self.highlight:SetShown(count > 0)
    if not GameTooltip then return end
    anchorPanelTooltip(self)
    GameTooltip:SetText(self == planNow and "Craft now" or "Known stock")
    if count > 0 then
        local target = math.min(count, maxBatch)
        GameTooltip:AddLine("Click to plan " .. target .. (target == 1 and " craft" or " crafts"), 1, 0.82, 0)
        if count > maxBatch then
            GameTooltip:AddLine("The planner supports up to 9,999 crafts per batch.", 0.9, 0.9, 0.9, true)
        end
    else
        GameTooltip:AddLine("Not enough materials for one craft.", unpack(colors.short))
    end
    if self == planNow then
        GameTooltip:AddLine("Uses your bags and owned currency.", 0.92, 0.92, 0.92, true)
    else
        GameTooltip:AddLine("Includes your bank and enabled alts. Starred and unscanned counts are excluded.", 0.92, 0.92, 0.92, true)
    end
    GameTooltip:AddLine("Planning leaves WoW's Create quantity alone.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
end

local function leavePlanCount(self)
    self.highlight:Hide()
    hideOwnedTooltip(self)
end

local function countButton(name, label)
    -- Match the existing heading without covering the subtitle or progress bar.
    local control = CreateFrame("Button", name, hero)
    control:SetPoint("TOPLEFT", label, "TOPLEFT", -3, 3)
    control:SetSize(label:GetWidth(), 20)
    control.goldEdges = {}
    for _, side in ipairs({"TOP", "BOTTOM", "LEFT", "RIGHT"}) do
        local edge = control:CreateTexture(nil, "BORDER")
        edge:SetPoint(side, control, side)
        if side == "TOP" or side == "BOTTOM" then
            edge:SetSize(label:GetWidth(), 1)
        else
            edge:SetSize(1, 20)
        end
        edge:SetColorTexture(0.91, 0.68, 0.25, 0.68)
        table.insert(control.goldEdges, edge)
    end
    control.highlight = background(control, 1, 0.78, 0.2, 0.12)
    control.highlight:Hide()
    control:SetScript("OnClick", planFromCount)
    control:SetScript("OnEnter", enterPlanCount)
    control:SetScript("OnLeave", leavePlanCount)
    control:SetScript("OnHide", leavePlanCount)
    return control
end

local function createPlanner()
    -- Independent of Create Multiple, which can't exceed current inventory.
    batchControls = CreateFrame("Frame", nil, panel)
    batchControls:SetSize(236, 26)
    batchControls:SetPoint("BOTTOMRIGHT", -14, 34)
    singleLine(text(batchControls, "GameFontNormalSmall", 0, -7, "Plan crafts", 76))
    batchInput = CreateFrame("EditBox", "CraftGlanceBatchSize", batchControls, "NumericInputSpinnerTemplate")
    batchInput:SetPoint("TOPLEFT", 106, -3)
    batchInput:SetWidth(44); batchInput:SetMaxLetters(4); batchInput:SetJustifyH("CENTER")
    batchInput:SetMinMaxValues(1, maxBatch); batchInput:SetValue(1)
    batchInput:SetOnValueChangedCallback(function(_, value)
        if value == batchSize then return end
        batchSize = value
        schedule()
    end)
    batchInput:HookScript("OnEnterPressed", function(self) self:ClearFocus() end)
    batchInput:HookScript("OnEditFocusLost", function(self)
        if self:GetText() ~= tostring(batchSize) then self:SetNumber(batchSize) end
    end)
    batchInput:HookScript("OnHide", function(self) self:ClearFocus() end)
    batchQuick = button(batchControls, "x20", 179, -1, 57, function()
        batchInput:ClearFocus()
        batchInput:SetValue(batchSize == 1 and 20 or 1)
    end)
    local function explainPlan(self)
        if not GameTooltip then return end
        anchorPanelTooltip(self)
        GameTooltip:SetText("Plan a batch")
        GameTooltip:AddLine("Type the number of crafts or use the arrows. Shift + mouse wheel changes it by 10.", 1, 0.96, 0.82, true)
        GameTooltip:AddLine("The plan updates the materials table and leaves WoW's Create quantity alone.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end
    batchControls:EnableMouse(true)
    for _, control in ipairs({batchControls, batchInput, batchQuick}) do
        control:HookScript("OnEnter", explainPlan)
        control:HookScript("OnLeave", hideOwnedTooltip)
        control:HookScript("OnHide", hideOwnedTooltip)
    end
    meter = CreateFrame("Frame", nil, hero)
    meter:SetPoint("TOPLEFT", 0, -43); meter:SetSize(rowWidth, 5)
    meter.track = background(meter, 0.24, 0.16, 0.09, 0.95)
    local function bar(layer, r, g, b)
        local fill = meter:CreateTexture(nil, layer)
        fill:SetPoint("TOPLEFT", 0, 0); fill:SetHeight(5); fill:SetColorTexture(r, g, b, 1)
        return fill
    end
    meter.known = bar("BORDER", 0.92, 0.65, 0.17)
    meter.live = bar("ARTWORK", 0.32, 0.79, 0.37)
    planNow = countButton("CraftGlancePlanNow", headline)
    planKnown = countButton("CraftGlancePlanKnown", stockSummary)
    setPlanningVisible(false)
end

local function attach()
    local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
    if panel or not page or not page.SchematicForm then return end
    form = page.SchematicForm
    local registered = UIPanelWindows and UIPanelWindows.ProfessionsFrame
    baseExtra = (ProfessionsFrame.GetAttribute and ProfessionsFrame:GetAttribute("UIPanelLayout-extraWidth")) or
        (registered and registered.extraWidth) or 0
    panel = CreateFrame("Frame", "CraftGlancePanel", page, "DefaultPanelTemplate")
    panel:SetSize(width, 560); panel:SetFrameLevel(page:GetFrameLevel() + 5)
    panel.TitleText = panel.TitleContainer.TitleText
    panel.TitleText:SetText("CraftGlance")
    local title = panel.TitleContainer
    title:EnableMouse(true)
    title:HookScript("OnEnter", function(self)
        if not GameTooltip then return end
        local metadata = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
        local version = metadata and metadata("CraftGlance", "Version")
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("CraftGlance " .. (version or ""))
        GameTooltip:AddLine("Click a gold-bordered count to plan a batch.", 1, 0.82, 0, true)
        GameTooltip:Show()
    end)
    title:HookScript("OnLeave", hideOwnedTooltip)
    title:HookScript("OnHide", hideOwnedTooltip)
    -- Use the same client art as the native Forever profession frame.
    SetTextureWithAddressModeOptions(panel.Bg, "Profession-Background-Overview")
    panel.TopTileStreaks:Hide()
    panel.InsetBg = panel:CreateTexture(nil, "BACKGROUND", nil, -3)
    panel.InsetBg:SetAtlas("Profession-Background-Template2")
    panel.InsetBg:SetPoint("TOPLEFT", 3, -21)
    panel.InsetBg:SetPoint("BOTTOMRIGHT", -3, 3)
    panel.minTabWidth, panel.maxTabWidth, panel.tabPadding = 180, 180, 0
    collapse = button(panel, "-", width - 32, -3, 26, function() collapsed = not collapsed; refresh() end)
    collapse:SetFrameLevel(panel.TitleContainer:GetFrameLevel() + 1)
    local function tab(caption, x, callback)
        local control = CreateFrame("Button", nil, panel, "PanelTopTabButtonTemplate")
        control:SetPoint("TOPLEFT", x, -34); control:SetText(caption)
        PanelTemplates_TabResize(control, 0, 180); control:SetScript("OnClick", callback)
        -- Keep native tab geometry, with the profession frame's quieter brown palette.
        for _, key in ipairs({"LeftActive", "MiddleActive", "RightActive"}) do
            local piece = control[key]
            if piece then
                piece:SetDesaturated(true); piece:SetVertexColor(0.60, 0.43, 0.24); piece:SetAlpha(0.75)
            end
        end
        for _, key in ipairs({"Left", "Middle", "Right"}) do
            local piece = control[key]
            if piece then piece:SetVertexColor(0.90, 0.78, 0.60); piece:SetAlpha(0.75) end
        end
        for _, key in ipairs({"LeftHighlight", "MiddleHighlight", "RightHighlight"}) do
            local piece = control[key]
            if piece then piece:SetAlpha(0.12) end
        end
        return control
    end
    local function showView(nextView, openCharacters)
        view, managing = nextView, openCharacters == true
        scroll:SetVerticalScroll(0)
        refresh()
    end
    recipeTab = tab("This Recipe", 14, function() showView("recipe") end)
    materialsTab = tab("All Materials", 202, function() showView("materials") end)
    recipeIcon = panel:CreateTexture(nil, "ARTWORK")
    recipeIcon:SetSize(28, 28); recipeIcon:SetPoint("TOPLEFT", 18, -75)
    recipeIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    recipeName = singleLine(text(panel, "GameFontNormalLarge", 56, -80, "", width - 76))
    hero = CreateFrame("Frame", nil, panel)
    hero:SetSize(width - 28, 44)
    hero.background = background(hero, 0, 0, 0, 0)
    headline = singleLine(text(hero, "GameFontHighlightLarge", 0, 0, "", 190))
    summary = text(hero, "GameFontHighlightSmall", 0, -23, "", width - 28)
    tint(summary, colors.muted)
    stockSummary = singleLine(text(hero, "GameFontNormal", 196, -2, "", width - 224))
    stockNote = singleLine(text(hero, "GameFontHighlightSmall", 196, -23, "", width - 224))
    tint(stockNote, colors.muted)
    hero:EnableMouse(true)
    hero:SetScript("OnEnter", function(self)
        if not GameTooltip or managing or view ~= "recipe" then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Craft now uses bags and owned currency")
        if meter:IsVisible() then
            GameTooltip:AddLine("Green shows crafts covered now.", 0.48, 0.87, 0.52)
            GameTooltip:AddLine("Gold shows extra crafts from recorded stock.", 1, 0.82, 0)
            GameTooltip:AddLine("The empty portion is still missing from the plan.", 0.9, 0.9, 0.9, true)
        end
        GameTooltip:AddLine("Known stock includes recorded bags and banks. Counts marked * need a new scan. Known stock excludes these amounts. Required tools, location and cooldowns still apply.", 0.9, 0.9, 0.9, true)
        GameTooltip:Show()
    end)
    hero:SetScript("OnLeave", hideOwnedTooltip)
    hero:SetScript("OnHide", hideOwnedTooltip)
    createPlanner()
    search = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    search:SetPoint("TOPLEFT", 21, -108); search:SetSize(width - 72, 26)
    search:SetAutoFocus(false); search:SetMaxLetters(255)
    search:SetScript("OnEscapePressed", search.ClearFocus)
    search:SetScript("OnEnterPressed", search.ClearFocus)
    local clear = CreateFrame("Button", "CraftGlanceClearSearch", search, "UIPanelCloseButton")
    clear:SetSize(25, 25)
    clear:SetPoint("LEFT", search, "RIGHT", 2, 0)
    clear:SetScript("OnClick", function()
        search:SetText("")
        search:ClearFocus()
    end)
    clear:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Clear search")
        GameTooltip:Show()
    end)
    clear:SetScript("OnLeave", hideOwnedTooltip)
    clear:SetScript("OnHide", hideOwnedTooltip)
    clear:Hide()
    search:SetScript("OnTextChanged", function(self)
        clear:SetShown(self:GetText() ~= "")
        if view == "materials" then scroll:SetVerticalScroll(0); schedule() end
    end)
    search:SetText(""); search:Hide()
    tableHeader = CreateFrame("Frame", nil, panel); tableHeader:SetSize(rowWidth, 20)
    tableHeader.divider = tableHeader:CreateTexture(nil, "BORDER")
    tableHeader.divider:SetHeight(1)
    tableHeader.divider:SetPoint("BOTTOMLEFT", 0, 0); tableHeader.divider:SetPoint("BOTTOMRIGHT", 0, 0)
    tableHeader.divider:SetColorTexture(0.62, 0.48, 0.27, 0.8)
    singleLine(text(tableHeader, "GameFontNormal", 4, 0, "Material", 136))
    needHeader = singleLine(text(tableHeader, "GameFontNormal", 137, 0, "Need", 44))
    needHeader:SetJustifyH("CENTER")
    singleLine(text(tableHeader, "GameFontNormal", 180, 0, "Character", 64))
    local bagHeader = singleLine(text(tableHeader, "GameFontNormal", 248, 0, "Bags", 40))
    local bankHeader = singleLine(text(tableHeader, "GameFontNormal", 292, 0, "Bank", 64))
    bagHeader:SetJustifyH("CENTER"); bankHeader:SetJustifyH("CENTER")
    tableHeader:EnableMouse(true)
    tableHeader:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText("Material stock")
        if view == "recipe" then
            GameTooltip:AddLine(batchSize > 1 and ("Total is the amount for " .. batchSize .. " crafts.") or
                "Need is the quantity for one craft. Change Plan crafts below to see a batch.", 1, 0.82, 0, true)
        else
            GameTooltip:AddLine("Stock adds up your bags, bank and included alts. Gold means some scans are missing. A ? means only stale stock was found.", 1, 0.82, 0, true)
        end
        GameTooltip:AddLine("Bags and Bank show each character's full holding. Not scanned means that inventory is unknown. Counts marked * need a new scan and are excluded from Known stock. Hover a character for scan times.", 0.9, 0.9, 0.9, true)
        GameTooltip:Show()
    end)
    tableHeader:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    characterHeader = CreateFrame("Frame", nil, panel)
    characterHeader:SetSize(rowWidth, 20); characterHeader:SetPoint("TOPLEFT", 14, -128)
    singleLine(text(characterHeader, "GameFontNormal", 4, 0, "Character", 146))
    singleLine(text(characterHeader, "GameFontNormal", 154, 0, "Bags", 100)):SetJustifyH("CENTER")
    singleLine(text(characterHeader, "GameFontNormal", 256, 0, "Bank", 100)):SetJustifyH("CENTER")
    characterHeader:Hide()
    scroll = CreateFrame("ScrollFrame", "CraftGlanceScroll", panel, "UIPanelScrollFrameTemplate")
    scroll.scrollBarHideable = true
    body = CreateFrame("Frame", nil, scroll); body:SetSize(rowWidth, 1); scroll:SetScrollChild(body)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", scrollMaterials)
    scroll:HookScript("OnVerticalScroll", function() protectedRefresh(renderViewport) end)
    holdersOnly = CreateFrame("CheckButton", "CraftGlanceHoldersOnly", panel, "UICheckButtonTemplate")
    holdersOnly:SetSize(23, 23); holdersOnly:SetPoint("BOTTOMLEFT", 224, 8)
    holdersOnly.Text:SetText("Only alts with stock"); holdersOnly:SetHitRectInsets(0, -140, 0, 0)
    holdersOnly:SetChecked(false); holdersOnly:Hide()
    holdersOnly:SetScript("OnClick", function(self)
        if type(CraftGlanceDB) ~= "table" then CraftGlanceDB = {} end
        CraftGlanceDB.holdersOnly = self:GetChecked() == true
        scroll:SetVerticalScroll(0)
        refresh()
    end)
    holdersOnly:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        anchorPanelTooltip(self)
        GameTooltip:SetText("Only alts with stock")
        GameTooltip:AddLine("Hide empty alt rows on both tabs. Your row and stock totals stay the same.", 0.92, 0.92, 0.92, true)
        GameTooltip:AddLine("Open Characters to check unscanned bags and banks.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    holdersOnly:SetScript("OnLeave", hideOwnedTooltip)
    holdersOnly:SetScript("OnHide", hideOwnedTooltip)
    filter = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    filter:SetSize(23, 23); filter:SetPoint("BOTTOMLEFT", 10, 35)
    filter.Text:SetText("Craftable only"); filter:SetHitRectInsets(0, -105, 0, 0)
    filter:SetScript("OnClick", function(self) api.SetOnlyShowMakeableRecipes(self:GetChecked() == true); schedule() end)
    charactersButton = button(panel, "Characters", 0, 0, 120, function()
        hideOwnedTooltip(charactersButton)
        showView(view, not managing)
    end)
    charactersButton:ClearAllPoints(); charactersButton:SetPoint("BOTTOMLEFT", 10, 7)
    charactersButton:SetScript("OnEnter", function(self)
        if not GameTooltip or managing then return end
        anchorPanelTooltip(self)
        GameTooltip:SetText("Characters")
        GameTooltip:AddLine("Check bag and bank scans and choose which alts count towards your plans.", 1, 0.95, 0.8, true)
        GameTooltip:Show()
    end)
    charactersButton:SetScript("OnLeave", hideOwnedTooltip)
    charactersButton:SetScript("OnHide", hideOwnedTooltip)
    scanText = singleLine(text(panel, "GameFontHighlightSmall", 14, 0, "", 88))
    scanText:ClearAllPoints(); scanText:SetPoint("BOTTOMLEFT", 134, 14); scanText:SetJustifyH("CENTER")
    local function resetRecipeView()
        view, managing = "recipe", false
        scroll:SetVerticalScroll(0)
    end
    page:HookScript("OnShow", function() resetRecipeView(); schedule() end)
    form:HookScript("OnShow", schedule); form:HookScript("OnHide", schedule)
    if type(form.Init) == "function" then
        local function selectedRecipeID()
            local recipe = form:GetRecipeInfo()
            local id = recipe and recipe.recipeID
            if issecretvalue and issecretvalue(id) then return nil end
            return id
        end
        hooksecurefunc(form, "Init", function()
            -- The native form can still be loading. Always queue a protected read of the final selection.
            local ok, recipeID = pcall(selectedRecipeID)
            if not ok or not recipeID or recipeID ~= lastRecipe then
                -- A collapsed panel skips rendering, so remember even a brief switch away from this batch.
                if ok and recipeID then lastRecipe = nil end
                resetRecipeView()
            end
            schedule()
        end)
    end
    panel:HookScript("OnShow", schedule)
    panel:HookScript("OnHide", function() reserveSpace(false) end)
    position(); schedule()
end

for _, event in ipairs({"ADDON_LOADED", "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED",
    "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED", "CURRENCY_DISPLAY_UPDATE", "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED", "PLAYER_ENTERING_WORLD",
    "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYER_REGEN_ENABLED"}) do events:RegisterEvent(event) end
events:SetScript("OnEvent", function(_, event)
    if not panel then attach() end
    if event == "PLAYER_REGEN_ENABLED" and panel then reserveSpace(panel:IsVisible()) end
    schedule()
end)
SLASH_CRAFTGLANCE1, SLASH_CRAFTGLANCE2 = "/craftglance", "/cg"
SlashCmdList.CRAFTGLANCE = function()
    attach()
    if panel and ProfessionsFrame:IsShown() then collapsed = false; refresh()
    else print("CraftGlance: open a crafting profession and select a recipe.") end
end
