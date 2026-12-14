local _, addon = ...
local api = C_TradeSkillUI
local events = CreateFrame("Frame")
local panel, form, body, scroll, filter, search, headline, summary, scanText
local collapse, recipeTab, materialsTab, hero, recipeName, recipeIcon, stockSummary, stockNote
local tableHeader, needHeader
local batchControls, batchInput, batchQuick, meter, holdersOnly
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
                isCurrent = source.isCurrent, className = source.className, level = source.level}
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

-- Keep the bank column visible when hovering controls below the table.
local function anchorFooterTooltip(control)
    local offset = math.max(0, panel:GetRight() - control:GetRight()) + 4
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

local function batchBalance(entry)
    if entry.shortKnown == 0 then return "Covered by stock", colors.bank end
    if entry.unknown then return entry.shortKnown .. " short (check scans)", colors.uncertain end
    return entry.shortKnown .. " still needed", colors.short
end

local function addBatchTooltip(row)
    if not row.target or row.target <= 1 then return end
    GameTooltip:AddLine("For " .. row.target .. " crafts: " .. row.total, 1, 0.82, 0)
    if not row.shortBags then
        GameTooltip:AddLine("Waiting for inventory data.", 1, 0.65, 0.42)
    elseif row.currencyID then
        if row.shortBags > 0 then GameTooltip:AddLine(row.shortBags .. " short", 1, 0.65, 0.42) end
    elseif row.shortBags > 0 then
        GameTooltip:AddLine(batchHoldings(row), 0.92, 0.92, 0.92, true)
        local balance, color = batchBalance(row)
        GameTooltip:AddLine(balance, unpack(color))
        GameTooltip:AddLine("Elsewhere counts recorded banks and alts. Starred counts are excluded.", 0.8, 0.8, 0.8, true)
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
            addBatchTooltip(material)
            GameTooltip:AddLine(sourceDetail("Bags", holding.bags), 0.9, 0.9, 0.9, true)
            GameTooltip:AddLine(sourceDetail("Bank", holding.bank), 0.9, 0.9, 0.9, true)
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
    tint(line.owner, colors.text)
    tint(line.bags, owner.bags and (not owner.bags.scanned or owner.bags.stale) and colors.muted or colors.text)
    tint(line.bank, owner.bank and (not owner.bank.scanned or owner.bank.stale) and colors.muted or colors.text)
    if owner.isCurrent and required and owner.bags and owner.bags.scanned then
        tint(line.bags, owner.bags.count >= required and colors.good or colors.short)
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
        if self.target and self.target > 1 then
            addBatchTooltip(self)
        elseif self.missingOne and self.missingOne > 0 then
            GameTooltip:AddLine("Missing to craft: " .. self.missingOne, 1, 0.57, 0.42)
        end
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
    row.required, row.missingOne = entry.required, entry.missingOne
    row.target, row.total, row.unknown, row.bags = entry.target, entry.total, entry.unknown, entry.bags
    row.shortBags, row.shortKnown, row.elsewhere = entry.shortBags, entry.shortKnown, entry.elsewhere
    local material = entry.kind == "material"
    row.icon:SetShown(material)
    row.cardTop:SetShown(material); row.cardBottom:SetShown(material)
    row.requirement:SetShown(material and entry.required ~= nil)
    row.title:ClearAllPoints()
    row.detail:SetShown(not material or entry.currencyID ~= nil); row.note:Hide(); row.balance:Hide()
    if material then
        local planning = entry.target and entry.target > 1
        -- Keep the left columns beside the visible owners, stopping at this card's bottom divider.
        local offset = math.max(0, math.min(viewportTop - entry.top, entry.height - ownerHeight - 2 * ownerInset))
        row.title:SetPoint("TOPLEFT", 30, -7 - offset)
        row.icon:ClearAllPoints(); row.icon:SetPoint("TOPLEFT", 4, -4 - offset)
        row.requirement:ClearAllPoints(); row.requirement:SetPoint("TOPLEFT", planning and 137 or 145, -7 - offset)
        row.requirement:SetWidth(planning and 43 or 28)
        row.title:SetWidth(planning and 104 or entry.required and 110 or 144)
        row.title:SetWordWrap(false); row.title:SetText(entry.title)
        row.icon:SetTexture(entry.icon or itemIcon(entry.itemID))
        local cost = entry.total or entry.required
        row.requirement:SetFontObject(cost and cost >= 10000 and "GameFontHighlightSmall" or "GameFontHighlight")
        row.requirement:SetText(cost and tostring(cost) or "")
        tint(row.requirement, colors.text)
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
                row.note:SetText(entry.shortBags .. " short"); tint(row.note, colors.short)
            else
                row.note:SetText(batchHoldings(entry)); tint(row.note, colors.text)
                if row.note.IsTruncated and row.note:IsTruncated() then
                    row.note:SetText("Bags " .. entry.bags .. " / Other " .. entry.elsewhere)
                end
                if entry.height - offset >= 54 then
                    row.balance:ClearAllPoints(); row.balance:SetPoint("TOPLEFT", 30, -39 - offset)
                    local balance, color = batchBalance(entry)
                    row.balance:SetText(balance); tint(row.balance, color)
                    row.balance:Show()
                end
            end
            row.note:Show()
        elseif not planning and entry.missingOne and entry.missingOne > 0 and entry.height - offset >= shortageHeight then
            row.note:ClearAllPoints(); row.note:SetPoint("TOPLEFT", 30, -28 - offset)
            row.note:SetText("Missing: " .. entry.missingOne)
            tint(row.note, colors.short); row.note:Show()
        end
    else
        row.title:SetPoint("TOPLEFT", 4, -8)
        setMessage(row, entry)
    end
    row:Show()
    updateOwnedTooltip(row)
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
    local cardCount, ownerCount = 0, 0
    for i = first, #layoutEntries do
        local entry = layoutEntries[i]
        if entry.top >= bottom then break end
        cardCount = cardCount + 1
        local row = getRow(cardCount)
        placeRow(row, entry, top)
        if entry.holdings then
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
end

local function renderRows(entries)
    local top, hasMaterials = 0, false
    for _, entry in ipairs(entries) do
        entry.top = top
        if entry.kind == "material" then
            hasMaterials = true
            entry.holdings = owners(entry.sources, view == "materials" and holdersOnly:GetChecked())
            entry.height = math.max(1, #entry.holdings) * ownerHeight + 2 * ownerInset
            if entry.target and entry.target > 1 then
                local needBalance = not entry.currencyID and entry.shortBags and entry.shortBags > 0
                entry.height = math.max(entry.height, needBalance and 56 or shortageHeight)
            elseif entry.missingOne and entry.missingOne > 0 then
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
    local listTop = view == "recipe" and 190 or 166
    panel:SetHeight(math.min(maxPanelHeight, math.max(280, listTop + 69 + body:GetHeight())))
    fitBackground()
    tableHeader:SetShown(hasMaterials)
    needHeader:SetShown(hasMaterials and view == "recipe")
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
    if not state then return "Log in to record your inventory." end
    local bank = state.bank or {}
    local line
    if bank.stale then
        line = "Your bank: rescan needed"
    elseif bank.scanned then
        line = state.bankOpen and "Your bank: live" or ("Your bank: " .. age(bank.updatedAt))
    else
        line = "Open your bank to scan it"
    end
    return (state.characterCount or 1) .. " characters  |  " .. line
end

local function setRecipeHeader(name, icon)
    recipeName:SetText(name or "")
    recipeIcon:SetTexture(icon or 134400)
    recipeIcon:SetShown(name ~= nil)
    recipeName:SetShown(name ~= nil)
end

local function setPlanningVisible(visible)
    batchControls:SetShown(visible)
    if not visible then meter:Hide() end
end

local function showPlan(plan, learned)
    local target = plan.targetCrafts
    setPlanningVisible(true)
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
        tint(stockNote, colors.short)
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

local function refreshContents()
    layoutEntries = nil
    position()
    for _, widget in ipairs({recipeTab, materialsTab, scroll, hero, scanText, tableHeader}) do
        widget:SetShown(not collapsed)
    end
    holdersOnly:SetShown(not collapsed and view == "materials")
    if collapsed then
        setPlanningVisible(false)
        search:Hide(); filter:Hide(); recipeIcon:Hide(); recipeName:Hide()
        return
    end
    local linked = (api.IsTradeSkillLinked and api.IsTradeSkillLinked()) or
        (api.IsTradeSkillGuild and api.IsTradeSkillGuild()) or
        (api.IsNPCCrafting and api.IsNPCCrafting())
    search:SetShown(view == "materials")
    PanelTemplates_SelectTab(view == "recipe" and recipeTab or materialsTab)
    PanelTemplates_DeselectTab(view == "recipe" and materialsTab or recipeTab)
    local state = addon.GetScanSummary()
    nameIndexes = state and state.nameIndexes or {}
    scanText:SetText(scanStatus(state))
    local supportsFilter = type(api.GetOnlyShowMakeableRecipes) == "function"
        and type(api.SetOnlyShowMakeableRecipes) == "function"
    filter:SetShown(supportsFilter and not linked)
    if supportsFilter then filter:SetChecked(api.GetOnlyShowMakeableRecipes()) end
    stockSummary:Hide(); stockNote:Hide(); summary:Show()
    tint(headline, colors.text); tint(summary, colors.muted); tint(stockNote, colors.muted)
    if view == "materials" then
        setPlanningVisible(false)
        setRecipeHeader(nil)
        headline:SetText("Find your materials")
        summary:Hide()
        hero:ClearAllPoints(); hero:SetPoint("TOPLEFT", 14, -78); hero:SetHeight(22)
        tableHeader:ClearAllPoints(); tableHeader:SetPoint("TOPLEFT", 14, -144)
        scroll:ClearAllPoints(); scroll:SetPoint("TOPLEFT", 14, -166); scroll:SetPoint("BOTTOMRIGHT", -30, 69)
        local entries = {}
        for _, material in ipairs(addon.GetMaterialList(search:GetText()) or {}) do
            entries[#entries + 1] = {kind = "material", title = material.name, itemID = material.itemID,
                bags = material.bags, sources = material.sources}
        end
        stockSummary:SetText(#entries .. (#entries == 1 and " material" or " materials"))
        stockSummary:Show()
        if #entries == 0 then entries[1] = {title = "No recorded material matches.",
            detail = "Try a name or item ID. Visit banks and log into alts to record more."} end
        renderRows(entries)
        return
    end
    hero:ClearAllPoints(); hero:SetPoint("TOPLEFT", 14, -112); hero:SetHeight(44)
    tableHeader:ClearAllPoints(); tableHeader:SetPoint("TOPLEFT", 14, -168)
    scroll:ClearAllPoints(); scroll:SetPoint("TOPLEFT", 14, -190); scroll:SetPoint("BOTTOMRIGHT", -30, 69)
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
        headline:SetText(plan.craftNow and ("Craft now: " .. plan.craftNow) or "Check reagent choices")
        tint(headline, plan.craftNow and plan.craftNow > 0 and colors.good or colors.short)
        summary:SetText("From your bags only")
    else
        headline:SetText("Recipe not learned")
        tint(headline, colors.short)
        summary:SetText(plan.craftNow and ("Materials for " .. plan.craftNow ..
            (plan.craftNow == 1 and " craft" or " crafts")) or "Check reagent choices")
    end
    if plan.craftWithKnownStock then
        stockSummary:SetText("Known stock: " .. plan.craftWithKnownStock .. " crafts"); stockSummary:Show()
        stockNote:SetText(plan.stockUnknown and "Banks / alts need scanning" or "Recorded bags, banks and alts")
        stockNote:Show()
    end
    local entries, hasCurrency = {}, false
    for _, ingredient in ipairs(plan.ingredients) do
        hasCurrency = hasCurrency or ingredient.currencyID ~= nil
        entries[#entries + 1] = {kind = "material", title = ingredient.name, itemID = ingredient.itemID,
            currencyID = ingredient.currencyID, icon = ingredient.icon,
            required = ingredient.required, bags = ingredient.bags, sources = ingredient.sources,
            missingOne = ingredient.missingOne, target = plan.targetCrafts, total = ingredient.requiredTotal,
            shortBags = ingredient.missingBags, shortKnown = ingredient.missingKnown, unknown = ingredient.unknown,
            elsewhere = ingredient.knownTotal and ingredient.bags and ingredient.knownTotal - ingredient.bags}
    end
    if hasCurrency and recipe.learned then summary:SetText("Bags and owned currency") end
    showPlan(plan, recipe.learned)
    if plan.incomplete then entries[#entries + 1] = {title = "Review this recipe", detail = plan.message} end
    renderRows(entries)
end

local function refreshFallback()
    layoutEntries = nil
    setPlanningVisible(false); holdersOnly:Hide()
    -- Avoid inventory/recipe APIs and row rendering while handling their failure.
    for _, row in ipairs(rows) do row:Hide() end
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

local function createPlanner()
    -- Independent of Create Multiple, which can't exceed current inventory.
    batchControls = CreateFrame("Frame", nil, panel)
    batchControls:SetSize(236, 26)
    batchControls:SetPoint("BOTTOMRIGHT", -14, 30)
    singleLine(text(batchControls, "GameFontNormalSmall", 0, -7, "Plan crafts", 76))
    batchInput = CreateFrame("EditBox", "CraftGlanceBatchSize", batchControls, "NumericInputSpinnerTemplate")
    batchInput:SetPoint("TOPLEFT", 106, -3)
    batchInput:SetWidth(44); batchInput:SetMaxLetters(4); batchInput:SetJustifyH("CENTER")
    batchInput:SetMinMaxValues(1, 9999); batchInput:SetValue(1)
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
        anchorFooterTooltip(self)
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
    recipeTab = tab("This Recipe", 14, function() view = "recipe"; scroll:SetVerticalScroll(0); refresh() end)
    materialsTab = tab("All Materials", 202, function() view = "materials"; scroll:SetVerticalScroll(0); refresh() end)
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
        if not GameTooltip then return end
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
    hero:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    createPlanner()
    search = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    search:SetPoint("TOPLEFT", 21, -108); search:SetSize(width - 46, 26)
    search:SetAutoFocus(false); search:SetMaxLetters(80)
    search:SetScript("OnEscapePressed", search.ClearFocus)
    search:SetScript("OnEnterPressed", search.ClearFocus)
    search:SetScript("OnTextChanged", function() if view == "materials" then scroll:SetVerticalScroll(0); schedule() end end)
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
        end
        GameTooltip:AddLine("Bags and Bank show each character's full holding. Not scanned means that inventory is unknown. Counts marked * need a new scan and are excluded from Known stock. Hover a character for scan times.", 0.9, 0.9, 0.9, true)
        GameTooltip:Show()
    end)
    tableHeader:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    scroll = CreateFrame("ScrollFrame", "CraftGlanceScroll", panel, "UIPanelScrollFrameTemplate")
    scroll.scrollBarHideable = true
    body = CreateFrame("Frame", nil, scroll); body:SetSize(rowWidth, 1); scroll:SetScrollChild(body)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", scrollMaterials)
    scroll:HookScript("OnVerticalScroll", function() protectedRefresh(renderViewport) end)
    holdersOnly = CreateFrame("CheckButton", "CraftGlanceHoldersOnly", panel, "UICheckButtonTemplate")
    holdersOnly:SetSize(23, 23); holdersOnly:SetPoint("BOTTOMLEFT", 210, 31)
    holdersOnly.Text:SetText("Only alts with stock"); holdersOnly:SetHitRectInsets(0, -140, 0, 0)
    holdersOnly:SetChecked(false); holdersOnly:Hide()
    holdersOnly:SetScript("OnClick", function() scroll:SetVerticalScroll(0); refresh() end)
    holdersOnly:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        anchorFooterTooltip(self)
        GameTooltip:SetText("Only alts with stock")
        GameTooltip:AddLine("Keep your row and alts with a recorded quantity above zero. Unscanned inventories may hold more.", 0.92, 0.92, 0.92, true)
        GameTooltip:Show()
    end)
    holdersOnly:SetScript("OnLeave", hideOwnedTooltip)
    holdersOnly:SetScript("OnHide", hideOwnedTooltip)
    filter = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    filter:SetSize(23, 23); filter:SetPoint("BOTTOMLEFT", 10, 31)
    filter.Text:SetText("Craftable only"); filter:SetHitRectInsets(0, -105, 0, 0)
    filter:SetScript("OnClick", function(self) api.SetOnlyShowMakeableRecipes(self:GetChecked() == true); schedule() end)
    scanText = text(panel, "GameFontHighlightSmall", 14, 0, "", width - 28)
    scanText:ClearAllPoints(); scanText:SetPoint("BOTTOMLEFT", 14, 15); tint(scanText, colors.muted)
    page:HookScript("OnShow", function() view = "recipe"; schedule() end)
    form:HookScript("OnShow", schedule); form:HookScript("OnHide", schedule)
    if type(form.Init) == "function" then
        local function sameRecipe()
            local recipe = form:GetRecipeInfo()
            return recipe and recipe.recipeID and recipe.recipeID == lastRecipe
        end
        hooksecurefunc(form, "Init", function()
            -- The native form can still be loading. Always queue a protected read of the final selection.
            local ok, same = pcall(sameRecipe)
            if not ok or not same then
                view = "recipe"
                scroll:SetVerticalScroll(0)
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
    "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "SPELL_UPDATE_COOLDOWN", "PLAYER_REGEN_ENABLED"}) do events:RegisterEvent(event) end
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
