-- RuneclothHelper
-- 1) Markiert Runecloth im Auktionshaus grün, wenn der Preis pro Stück innerhalb der
--    Kaufgrenze liegt (Standard 4s 75c), und zeigt pro Zeile einen g/h-Wert.
-- 2) Liest "You won an auction for [Runecloth]x86 for 4g 88s 48c" aus dem Chat und
--    rechnet Preis pro Stück, Craftzeit und erwarteten Gewinn aus.
-- 3) Fenster mit Session-Einkäufen, Runecloth in Taschen/Briefkasten und
--    Heavy Runecloth Bandages samt Gesamtwert.
--    Buttons "Start crafting" (Erste Hilfe) und "Alle Bandages verkaufen" (Händler).

local ADDON_NAME = ...
local RUNECLOTH_ID = 14047
local BANDAGE_ID   = 14530   -- Heavy Runecloth Bandage

local defaults = {
    sellPrice = 500,  -- Kupfer pro Stück: Wert für die Gewinnberechnung (500 = 5s)
    craftTime = 1.5,  -- Sekunden pro Stück
    clothPerBandage = 2,  -- Runecloth pro Heavy Runecloth Bandage
    buyPrice  = 475,  -- Kupfer pro Stück: Kaufgrenze, bis hier wird im AH grün markiert (475 = 4s 75c)
    -- bandagePrice = nil -> Händlerpreis aus dem Spiel
}

local db                                   -- SavedVariables (RuneclothHelperDB)
local session = { count = 0, cost = 0 }    -- Käufe seit dem Einloggen
local pending = {}                         -- Sofortkäufe, die noch auf die Chatmeldung warten
local UpdateWindow = function() end        -- wird weiter unten gesetzt
local ShowWindow = function() end          -- wird weiter unten gesetzt

local function CharKey()
    return (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?")
end

-- Neuere Clients haben die Item-Funktionen unter C_Item; alte globale Versionen
-- können fehlen oder kaputt sein. Daher: C_Item zuerst, und alles mit pcall absichern.
local function Safe(fn, ...)
    if not fn then return end
    local function unpackOk(ok, ...)
        if ok then return ... end
    end
    return unpackOk(pcall(fn, ...))
end

local function GetItemInfo(id)
    return Safe((C_Item and C_Item.GetItemInfo) or _G.GetItemInfo, id)
end

local function ItemCount(id)
    return Safe((C_Item and C_Item.GetItemCount) or _G.GetItemCount, id) or 0
end

local function ItemIcon(id)
    return Safe((C_Item and C_Item.GetItemIconByID) or _G.GetItemIcon, id)
end

local function BandagePrice()
    if db.bandagePrice then return db.bandagePrice end
    return (select(11, GetItemInfo(BANDAGE_ID)))
end

-------------------------------------------------------------------------------
-- Hilfsfunktionen
-------------------------------------------------------------------------------

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffRuneclothHelper:|r " .. msg)
end

-- Kupfer -> "4g 88s 48c". colored = farbige g/s/c-Buchstaben.
local function FormatMoney(copper, colored)
    local neg = copper < 0
    copper = math.floor(math.abs(copper) + 0.5)
    local g = math.floor(copper / 10000)
    local s = math.floor(copper / 100) % 100
    local c = copper % 100
    local G, S, C = "g", "s", "c"
    if colored then
        G, S, C = "|cffffd700g|r", "|cffc7c7cfs|r", "|cffeda55fc|r"
    end
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. G end
    if s > 0 then parts[#parts + 1] = s .. S end
    if c > 0 or #parts == 0 then parts[#parts + 1] = c .. C end
    return (neg and "-" or "") .. table.concat(parts, " ")
end

-- Sekunden -> "1h 2min 3s"
local function FormatTime(sec)
    sec = math.floor(sec + 0.5)
    local h = math.floor(sec / 3600)
    local m = math.floor(sec / 60) % 60
    local s = sec % 60
    if h > 0 then
        return string.format("%dh %dmin %ds", h, m, s)
    elseif m > 0 then
        return string.format("%dmin %ds", m, s)
    end
    return string.format("%ds", s)
end

-- Farbcodes und Item-Links entfernen: "|cff..|Hitem:..|h[Runecloth]|h|r" -> "[Runecloth]"
local function StripCodes(s)
    s = s:gsub("|c%x%x%x%x%x%x%x%x", "")
    s = s:gsub("|cn[^:]*:", "")
    s = s:gsub("|r", "")
    s = s:gsub("|H.-|h(.-)|h", "%1")
    return s
end

-- "4g 88s 48c" (oder "4 gold 88 silver 48 copper" oder Münz-Icons) -> Kupfer
local function ParseMoney(text)
    text = text:gsub("|T[^|]*GoldIcon[^|]*|t", "g")
    text = text:gsub("|T[^|]*SilverIcon[^|]*|t", "s")
    text = text:gsub("|T[^|]*CopperIcon[^|]*|t", "c")
    local function part(letter)
        local v = text:match("([%d%.,]+)%s*" .. letter)
        if v then return tonumber((v:gsub("[%.,]", ""))) end
    end
    local g, s, c = part("g"), part("s"), part("c")
    if not (g or s or c) then return nil end
    return (g or 0) * 10000 + (s or 0) * 100 + (c or 0)
end

local function RuneclothName()
    return (GetItemInfo(RUNECLOTH_ID)) or "Runecloth"
end

-------------------------------------------------------------------------------
-- Kauf auswerten
-------------------------------------------------------------------------------

local function Report(count, price, isTest)
    local unit    = price / count
    local craft   = count * db.craftTime
    local profit  = db.sellPrice * count - price
    local pColor  = profit >= 0 and "|cff00ff00+" or "|cffff4040"
    local hColor  = profit >= 0 and "|cff00ff00" or "|cffff4040"           -- g/h: Minus nur wenn negativ
    local uColor  = unit <= db.buyPrice and "|cff00ff00" or "|cffff4040"   -- rot = über der Grenze
    local perHour = craft > 0 and profit / (craft / 3600) or 0

    -- Eine Zeile: 4s 70c/Stück, Craftzeit 2min 9s, Gewinn: +25s 80c, 7.2g/h
    Print(string.format("%s%s%s/Stück|r, Craftzeit %s, Gewinn: %s%s|r, %s%.1fg/h|r",
        isTest and "|cffaaaaaa[Test]|r " or "",
        uColor, FormatMoney(unit),
        FormatTime(craft),
        pColor, FormatMoney(profit),
        hColor, perHour / 10000))

    if not isTest then
        session.count = session.count + count
        session.cost  = session.cost + price
        db.total.count = db.total.count + count
        db.total.cost  = db.total.cost + price
        -- Gewonnene Auktionen landen im Briefkasten: Schätzung bis zum nächsten Öffnen erhöhen
        local m = db.mail[CharKey()]
        if m then m.count = m.count + count
        else db.mail[CharKey()] = { count = count, time = time() } end
        UpdateWindow()
    end
end

local function TakePending(count)
    local now = GetTime()
    for i = #pending, 1, -1 do                       -- alte Einträge (> 5 min) wegwerfen
        if now - pending[i].time > 300 then table.remove(pending, i) end
    end
    for i, p in ipairs(pending) do
        if not count or p.count == count then
            return table.remove(pending, i)
        end
    end
end

-- Text vor dem Itemnamen: aus dem Spiel (lokalisiert) und fest auf Englisch
local WON_PREFIXES = { "You won an auction for " }
do
    local p = type(ERR_AUCTION_WON_S) == "string" and ERR_AUCTION_WON_S:match("^(.-)%%s")
    if p and p ~= "" and p ~= WON_PREFIXES[1] then table.insert(WON_PREFIXES, 1, p) end
end

-- Liefert den Text ab "You won an auction for ..." (ohne Zeitstempel davor) oder nil
local function FindWon(plain)
    for _, prefix in ipairs(WON_PREFIXES) do
        local s, e = plain:find(prefix, 1, true)
        if s then return plain:sub(s), plain:sub(e + 1) end
    end
end

local lastPriced = -100                      -- GetTime() der letzten vollständigen Kaufzeile

local function OnSystemMessage(msg, isTest)
    local plain = StripCodes(msg)
    local _, after = FindWon(plain)
    if not after then return end
    local itemName, rest = after:match("^%s*%[(.-)%](.*)$")
    if not itemName then
        itemName, rest = after:match("^%s*(.-)%s*([xX]%s*%d+.*)$")
    end
    if not itemName then
        itemName, rest = after:match("^%s*(.-)%s*$"), ""
    end

    local isRunecloth = msg:find("|Hitem:" .. RUNECLOTH_ID .. ":", 1, true)
        or itemName == RuneclothName() or itemName == "Runecloth"
    if not isRunecloth then return end

    local count = tonumber(rest:match("^%s*[xX]%s*(%d+)"))
    local price = ParseMoney((rest:gsub("^%s*[xX]%s*%d+", "")))

    if count and price then
        TakePending(count)                           -- passenden Merkeintrag aufräumen
        lastPriced = GetTime()
        Report(count, price, isTest)
        return
    end

    -- Zeile ohne Menge/Preis: kurz warten, ob noch eine vollständige Zeile kommt
    -- (z. B. von einem anderen Addon). Sonst Werte vom Sofortkauf nehmen.
    local t = GetTime()
    C_Timer.After(1, function()
        if lastPriced >= t - 1 then return end       -- wurde schon vollständig gezählt
        local p = TakePending(count)
        if p then
            Report(count or p.count, price or p.price, isTest)
        else
            Print("Runecloth gekauft, aber Menge/Preis nicht erkannt: " .. after)
        end
    end)
end

-- Chatzeilen kommen über zwei Wege: das Ereignis CHAT_MSG_SYSTEM und direkt in die
-- Chatfenster (z. B. wenn ein anderes Addon die Zeile schreibt). Dieselbe Zeile kann
-- dabei mehrfach auftauchen (Ereignis + mehrere Chatfenster). Pro Quelle wird gezählt,
-- wie oft eine Zeile im selben Moment kam; ausgewertet wird nur, was neu dazukommt.
local seenTime, seen, handled = -1, {}, {}
local printing = false

local function OnChatLine(source, text)
    if printing or type(text) ~= "string" or text:find("RuneclothHelper", 1, true) then return end
    local plain = StripCodes(text)
    local key = FindWon(plain)
    if not key then
        if db.debug and plain:lower():find("auction", 1, true) then
            printing = true
            DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffRuneclothHelper|r |cff808080[debug " .. source .. "]|r "
                .. text:gsub("|", "||"))
            printing = false
        end
        return
    end
    local now = GetTime()
    if now ~= seenTime then seenTime, seen, handled = now, {}, {} end
    seen[source] = seen[source] or {}
    local n = (seen[source][key] or 0) + 1
    seen[source][key] = n
    if n > (handled[key] or 0) then
        handled[key] = n
        if db.debug then
            printing = true
            Print("|cff808080[debug " .. source .. "] erkannt:|r " .. key)
            printing = false
        end
        OnSystemMessage(text)
    end
end

local function HookChatFrames()
    for i = 1, (NUM_CHAT_WINDOWS or 10) do
        local cf = _G["ChatFrame" .. i]
        if cf and cf.AddMessage then
            local source = "ChatFrame" .. i
            hooksecurefunc(cf, "AddMessage", function(_, text) OnChatLine(source, text) end)
        end
    end
end

-- Sofortkäufe merken (Fallback, falls die Chatmeldung Menge/Preis nicht enthält)
local function OnPlaceAuctionBid(listType, index, bid)
    if not GetAuctionItemInfo then return end
    local name, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemId = GetAuctionItemInfo(listType, index)
    if (itemId == RUNECLOTH_ID or name == RuneclothName()) and buyout and buyout > 0 and bid and bid >= buyout then
        pending[#pending + 1] = { count = count or 1, price = bid, time = GetTime() }
    end
end

-------------------------------------------------------------------------------
-- Auktionshaus-Markierung (klassisches Blizzard-AH, Browse-Tab)
-------------------------------------------------------------------------------

local marks = {}

local function GetMark(button)
    local tex = marks[button]
    if not tex then
        tex = button:CreateTexture(nil, "BACKGROUND", nil, 7)
        tex:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
        tex:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 0, 0)
        tex:SetColorTexture(0, 1, 0, 0.3)
        tex:Hide()
        marks[button] = tex
    end
    return tex
end

local function UpdateBrowse()
    if not db or not BrowseScrollFrame or not GetAuctionItemInfo then return end
    local offset = FauxScrollFrame_GetOffset(BrowseScrollFrame)
    local runeName = RuneclothName()
    for i = 1, (NUM_BROWSE_TO_DISPLAY or 8) do
        local button = _G["BrowseButton" .. i]
        if button then
            local mark = GetMark(button)
            mark:Hide()
            if button:IsShown() then
                local name, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemId =
                    GetAuctionItemInfo("list", offset + i)
                if (itemId == RUNECLOTH_ID or name == runeName) and count and count > 0
                        and buyout and buyout > 0 then
                    local unit  = buyout / count
                    local cheap = unit <= db.buyPrice
                    if cheap then mark:Show() end
                    local nameFS = _G["BrowseButton" .. i .. "Name"]
                    if nameFS and nameFS:GetText() then
                        nameFS:SetText(nameFS:GetText() .. "\n"
                            .. (cheap and "|cff00ff00" or "|cffff6060")
                            .. FormatMoney(unit) .. "/Stk|r")
                    end
                end
            end
        end
    end
end

local hooked = false
local function HookAuctionUI()
    if hooked or not AuctionFrameBrowse_Update then return end
    hooksecurefunc("AuctionFrameBrowse_Update", UpdateBrowse)
    hooked = true
end

-------------------------------------------------------------------------------
-- Auktionshaus-Markierung (neues AH: AuctionHouseFrame, auch Auctionator-Listen)
-- Statt fester Fensternamen werden alle Scroll-Listen im AH-Fenster gesucht und
-- deren sichtbare Zeilen anhand ihrer Daten geprüft.
-------------------------------------------------------------------------------

local modernMarks = setmetatable({}, { __mode = "k" })   -- row -> { tex, text }
local scrollBoxes = {}

local function FindScrollBoxes(frame, out, depth)
    if depth > 15 then return end
    if frame.GetFrames and frame.GetDataProvider then
        out[#out + 1] = frame
    end
    for _, child in ipairs({ frame:GetChildren() }) do
        FindScrollBoxes(child, out, depth + 1)
    end
end

-- Daten einer Listenzeile. Blizzards AH-Listen speichern im ScrollBox oft nur eine
-- Nummer (Index); die eigentlichen Daten stehen dann in row.rowData.
local function RowData(row)
    if type(row.rowData) == "table" then return row.rowData end
    local data = row.GetElementData and Safe(row.GetElementData, row)
    if type(data) == "table" then return data end
    return nil
end

-- Preis pro Stück, wenn die Zeile Runecloth ist, sonst nil
local function RowUnitPrice(data)
    if type(data) ~= "table" then return end
    local id = data.itemID or (type(data.itemKey) == "table" and data.itemKey.itemID)
    if id ~= RUNECLOTH_ID then return end
    if data.unitPrice and data.unitPrice > 0 then return data.unitPrice end
    if data.buyoutAmount and data.quantity and data.quantity > 0 then
        return data.buyoutAmount / data.quantity
    end
    if data.minPrice and data.minPrice > 0 then return data.minPrice end
end

-- Grüne Markierung + g/h-Text pro Zeile (Zeilen werden beim Scrollen wiederverwendet)
local function GetRowDeco(row)
    local d = modernMarks[row]
    if not d then
        d = {}
        d.tex = row:CreateTexture(nil, "OVERLAY")
        d.tex:SetAllPoints(row)
        d.tex:SetColorTexture(0, 1, 0, 0.35)
        d.text = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        d.text:SetPoint("LEFT", row, "CENTER", 10, 0)       -- zwischen Preis und Menge
        modernMarks[row] = d
    end
    return d
end

-- Farbe für den g/h-Wert im AH: bis 0 rot, bis 2 orange, unter 5 gelb, ab 5 grün
local function GphColor(gph)
    local r = math.floor(gph * 10 + 0.5) / 10        -- so wie angezeigt (eine Nachkommastelle)
    if r <= 0 then return "|cffff4040" end
    if r <= 2 then return "|cffff8000" end
    if r < 5 then return "|cffffd100" end
    return "|cff00ff00"
end

-- Gold pro Stunde Craften, wenn man zu diesem Preis pro Stück kauft
local function GoldPerHour(unit)
    return (db.sellPrice - unit) / db.craftTime * 3600 / 10000
end

-- Gibt true zurück, wenn gerade Runecloth-Zeilen sichtbar sind
local function UpdateModern()
    local seen = false
    for _, sb in ipairs(scrollBoxes) do
        if sb:IsVisible() then
            for _, row in ipairs(Safe(sb.GetFrames, sb) or {}) do
                local unit = row:IsShown() and RowUnitPrice(RowData(row))
                local d = modernMarks[row]
                if unit then
                    seen = true
                    d = d or GetRowDeco(row)
                    d.tex:SetShown(unit <= db.buyPrice)         -- grün nur bis zur Kaufgrenze
                    local gph = GoldPerHour(unit)
                    d.text:SetText(string.format("%s%+.1fg/h|r", GphColor(gph), gph))   -- nur der Wert farbig
                    d.text:Show()
                elseif d then
                    d.tex:Hide()
                    d.text:Hide()
                end
            end
        end
    end
    return seen
end

-- Eingabefeld für die Kaufgrenze (sitzt im RuneclothHelper-Fenster)
local buyLimitBox
local function UpdateBuyLimitBox()
    if buyLimitBox and not buyLimitBox:HasFocus() then
        buyLimitBox:SetText(string.format("%.2f", db.buyPrice / 100))
    end
end

-- Werte als Text, z. B. "14047, 86" (Tabellen nur als "table")
local function ArgsText(...)
    local t = {}
    for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end
    return table.concat(t, ", ")
end

-- Debug: alle Auktionshaus-Ereignisse mit Werten in den Chat schreiben
local eventSpy
local function SetEventSpy(on)
    if on and not eventSpy then
        eventSpy = CreateFrame("Frame")
        eventSpy:SetScript("OnEvent", function(_, event, ...)
            if event:find("COMMODIT", 1, true) or event:find("AUCTION", 1, true) then
                DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffRuneclothHelper|r |cff808080[event] " .. event .. "|r "
                    .. ArgsText(...))
            end
        end)
    end
    if eventSpy then
        if on then eventSpy:RegisterAllEvents() else eventSpy:UnregisterAllEvents() end
    end
end

local modernHooked = false
local function HookModernAH()
    if modernHooked or not AuctionHouseFrame then return end
    modernHooked = true
    -- Kind-Frame des AH: sein OnUpdate läuft nur, solange das AH offen ist
    local ticker = CreateFrame("Frame", nil, AuctionHouseFrame)
    local acc, sinceDiscover = 0, 99
    local runeclothShown = false
    ticker:SetScript("OnShow", function() sinceDiscover = 99; runeclothShown = false end)
    ticker:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + elapsed
        sinceDiscover = sinceDiscover + elapsed
        if acc < 0.2 or not db then return end
        acc = 0
        if sinceDiscover > 2 then                    -- neue Listen (z. B. Auctionator-Tabs) finden
            sinceDiscover = 0
            scrollBoxes = {}
            FindScrollBoxes(AuctionHouseFrame, scrollBoxes, 0)
        end
        local seen = UpdateModern()
        if seen and not runeclothShown then ShowWindow() end   -- Runecloth-Seite aufgerufen
        runeclothShown = seen
    end)
end

-------------------------------------------------------------------------------
-- Briefkasten zählen (geht nur, solange er offen ist)
-------------------------------------------------------------------------------

local function ScanMail()
    if not (GetInboxNumItems and GetInboxItemLink and GetInboxItem) then return end
    local count = 0
    for i = 1, (GetInboxNumItems() or 0) do
        for a = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
            local link = GetInboxItemLink(i, a)
            if link and tonumber(link:match("item:(%d+)")) == RUNECLOTH_ID then
                count = count + (select(4, GetInboxItem(i, a)) or 1)
            end
        end
    end
    db.mail[CharKey()] = { count = count, time = time() }
end

-- Beim Leeren des Briefkastens ändern sich Taschen und Briefkasten nicht gleichzeitig.
-- Solange noch Änderungen kommen, zeigt das Fenster "öffne Post..." statt springender Zahlen.
local mailOpen, mailBusy, busyToken = false, false, 0

-- Ist der Briefkasten gerade offen? Das Ereignis MAIL_CLOSED kommt nicht in jedem
-- Client zuverlässig, darum wird direkt geschaut, ob das Briefkasten-Fenster sichtbar ist.
local function IsMailOpen()
    if MailFrame then return MailFrame:IsShown() and true or false end
    return mailOpen
end

local function OnMailClosed()
    mailOpen, mailBusy = false, false
    busyToken = busyToken + 1                        -- laufende "öffne Post..."-Timer verwerfen
    UpdateWindow()
end
local function MarkMailBusy()
    mailBusy = true
    busyToken = busyToken + 1
    local token = busyToken
    UpdateWindow()
    C_Timer.After(1.0, function()
        if token ~= busyToken then return end        -- inzwischen kam noch etwas
        mailBusy = false
        UpdateWindow()
    end)
end

local function FormatAge(sec)
    if sec < 60 then return "gerade eben" end
    if sec < 3600 then return "vor " .. math.floor(sec / 60) .. " min" end
    if sec < 86400 then return "vor " .. math.floor(sec / 3600) .. " h" end
    return "vor " .. math.floor(sec / 86400) .. " Tg"
end

-------------------------------------------------------------------------------
-- Fenster
-------------------------------------------------------------------------------

local win, sellBtn
local rows = {}

local function IsMerchantOpen()
    return MerchantFrame and MerchantFrame:IsShown() and true or false
end

-- Alle Heavy Runecloth Bandages aus den Taschen an den offenen Händler verkaufen.
-- Ohne offenen Händler würde "benutzen" die Bandage anlegen, darum die Prüfung.
local function SellAllBandages()
    if not IsMerchantOpen() then
        Print("Erst einen Händler öffnen.")
        return
    end
    local C = C_Container
    local numSlots = (C and C.GetContainerNumSlots) or GetContainerNumSlots
    local slotItem = (C and C.GetContainerItemID) or GetContainerItemID
    local slotInfo = C and C.GetContainerItemInfo
    local use      = (C and C.UseContainerItem) or UseContainerItem
    local before   = ItemCount(BANDAGE_ID)
    if before == 0 then
        Print("Keine Heavy Runecloth Bandages in den Taschen.")
        return
    end
    for bag = 0, (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) do
        for slot = 1, (Safe(numSlots, bag) or 0) do
            if Safe(slotItem, bag, slot) == BANDAGE_ID then
                local info = slotInfo and Safe(slotInfo, bag, slot)
                if not (info and info.isLocked) then
                    local ok, err = pcall(use, bag, slot)
                    if not ok then
                        Print("|cffff4040Verkaufen fehlgeschlagen:|r " .. tostring(err))
                        return
                    end
                end
            end
        end
    end
    -- Die Taschen aktualisieren sich erst kurz danach: dann nachzählen
    C_Timer.After(1.5, function()
        local sold = before - ItemCount(BANDAGE_ID)
        if sold <= 0 then
            Print("|cffff4040Es wurde nichts verkauft.|r Vielleicht blockiert WoW das Verkaufen per Addon.")
            return
        end
        local vendor = select(11, GetItemInfo(BANDAGE_ID))
        Print(string.format("%d Heavy Runecloth Bandages verkauft%s.", sold,
            (vendor and vendor > 0) and (" für " .. FormatMoney(sold * vendor, true)) or ""))
    end)
end

-------------------------------------------------------------------------------
-- Craften: alles Runecloth aus den Taschen zu Heavy Runecloth Bandages
-- Unterstützt das alte Berufe-Fenster (DoTradeSkill) und das neue (C_TradeSkillUI).
-------------------------------------------------------------------------------

local FIRST_AID_SKILL_LINE = 129    -- Erste Hilfe
local tradeOpen = false             -- Berufe-Fenster offen (TRADE_SKILL_SHOW/CLOSE)
local crafting                      -- laufende Craft-Runde (siehe StartCrafting) oder nil
local craftBtn

local function LinkItemID(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

-- Wie viele Bandages das Runecloth in den Taschen ergibt
local function CraftableFromBags()
    return math.floor(ItemCount(RUNECLOTH_ID) / db.clothPerBandage)
end

-- Bandage-Rezept im offenen Berufe-Fenster suchen.
-- Gibt eine Funktion zurück, die n Stück craftet, oder nil.
local function FindBandageRecipe()
    if not tradeOpen then return end
    -- altes Berufe-Fenster
    if GetNumTradeSkills and GetTradeSkillItemLink and DoTradeSkill then
        for i = 1, (Safe(GetNumTradeSkills) or 0) do
            if LinkItemID(Safe(GetTradeSkillItemLink, i)) == BANDAGE_ID then
                return function(n) DoTradeSkill(i, n) end
            end
        end
    end
    -- neues Berufe-Fenster
    local T = C_TradeSkillUI
    if T and T.GetAllRecipeIDs and T.CraftRecipe then
        for _, recipeID in ipairs(Safe(T.GetAllRecipeIDs) or {}) do
            local out
            if T.GetRecipeSchematic then
                local s = Safe(T.GetRecipeSchematic, recipeID, false)
                out = type(s) == "table" and s.outputItemID or nil
            end
            if not out and T.GetRecipeItemLink then
                out = LinkItemID(Safe(T.GetRecipeItemLink, recipeID))
            end
            if out == BANDAGE_ID then
                return function(n) T.CraftRecipe(recipeID, n) end
            end
        end
    end
end

-- Sekunden pro Bandage (Craftzeit pro Runecloth × Runecloth pro Bandage = 1,5 × 2 = 3 s)
local function SecondsPerBandage()
    return db.craftTime * db.clothPerBandage
end

local UpdateCraftButton

-- Craft-Runde beenden. Nach kurzer Pause (Taschen aktualisieren sich verzögert)
-- nachzählen und melden, falls nicht alles fertig wurde.
local function EndCrafting()
    local c = crafting
    if not c then return end
    crafting = nil
    if c.ticker then c.ticker:Cancel() end
    UpdateWindow()
    C_Timer.After(1, function()
        local made = ItemCount(BANDAGE_ID) - c.startCount
        if made < c.total then
            Print(string.format("|cffff4040Craften abgebrochen:|r %d von %d Bandages fertig.",
                math.max(made, 0), c.total))
        else
            Print(string.format("Fertig: %d Heavy Runecloth Bandages gecraftet.", c.total))
        end
        UpdateWindow()
    end)
end

-- Läuft das Craften noch? Wird jede halbe Sekunde geprüft, auch bei geschlossenem Fenster.
-- Abgebrochen gilt, wenn kein Zauber läuft und seit über einem Craft (3 s + Puffer)
-- keine neue Bandage angefangen wurde. Das erkennt jeden Abbruchgrund.
local function CheckCrafting()
    local c = crafting
    if not c then return end
    local casting = UnitCastingInfo and Safe(UnitCastingInfo, "player")
    local idle = not casting and GetTime() - c.lastCast > SecondsPerBandage() + 1.5
    -- Berufe-Fenster zu = Craften hört auf; fertig, sobald das laufende Stück durch ist
    if idle or (c.windowClosed or CraftableFromBags() < 1) and not casting then
        EndCrafting()
    else
        UpdateCraftButton()
    end
end

local function StartCrafting()
    if crafting then return end
    local n = CraftableFromBags()
    if n < 1 then
        Print("Zu wenig Runecloth in den Taschen (" .. db.clothPerBandage .. " pro Bandage).")
        return
    end
    local craft = FindBandageRecipe()
    if not craft then
        -- Erst Erste Hilfe öffnen, der nächste Klick craftet
        if C_TradeSkillUI and C_TradeSkillUI.OpenTradeSkill then
            Safe(C_TradeSkillUI.OpenTradeSkill, FIRST_AID_SKILL_LINE)
        end
        C_Timer.After(1.5, function()
            if FindBandageRecipe() then
                Print("Erste Hilfe ist offen. Nochmal auf |cffffd100Start crafting|r klicken.")
            else
                Print("Bitte Erste Hilfe öffnen (Zauberbuch), dann nochmal auf |cffffd100Start crafting|r klicken.")
            end
        end)
        return
    end
    local ok, err = pcall(craft, n)
    if not ok then
        Print("|cffff4040Craften fehlgeschlagen:|r " .. tostring(err))
        return
    end
    local duration = n * SecondsPerBandage()
    crafting = {
        endTime    = GetTime() + duration,
        lastCast   = GetTime(),                 -- Zeit des letzten Craft-Starts
        startCount = ItemCount(BANDAGE_ID),
        total      = n,
    }
    crafting.ticker = C_Timer.NewTicker(0.5, CheckCrafting)
    Print(string.format("Crafte %d Heavy Runecloth Bandages (ca. %s). Bewegen bricht ab.",
        n, FormatTime(duration)))
    UpdateWindow()
end

UpdateCraftButton = function()
    if not craftBtn then return end
    if crafting then
        -- Countdown läuft gleichmäßig runter; ob noch gecraftet wird, prüft CheckCrafting.
        -- Ist er etwas zu früh bei 0, steht "fast fertig" da.
        local left = math.ceil(crafting.endTime - GetTime())
        craftBtn:SetText(left > 0 and ("Crafting... " .. FormatTime(left)) or "Crafting... fast fertig")
        craftBtn:SetEnabled(false)
        return
    end
    local n = CraftableFromBags()
    craftBtn:SetText(n > 0 and ("Start crafting (" .. n .. ")") or "Start crafting")
    craftBtn:SetEnabled(n > 0)
end

local function CreateWindow()
    local f = CreateFrame("Frame", "RuneclothHelperFrame", UIParent,
        BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetWidth(260)
    f:SetFrameStrata("MEDIUM")
    f:SetBackdrop({
        bgFile   = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint()
        db.pos = { p, rp, x, y }
    end)
    if db.pos then
        f:SetPoint(db.pos[1], UIParent, db.pos[2], db.pos[3], db.pos[4])
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 300, 0)
    end

    -- Titel im klassischen Dialog-Header
    local header = f:CreateTexture(nil, "ARTWORK")
    header:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
    header:SetSize(250, 64)
    header:SetPoint("TOP", 0, 12)
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", header, "TOP", 0, -14)
    title:SetText("Runecloth Helper")

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)
    close:SetScript("OnClick", function() f:Hide() end)

    local y = -30
    local function Header(text, icon)
        local tex = f:CreateTexture(nil, "ARTWORK")
        tex:SetSize(18, 18)
        tex:SetPoint("TOPLEFT", 20, y)
        tex:SetTexture(icon)
        local fs = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        fs:SetPoint("LEFT", tex, "RIGHT", 6, 0)
        fs:SetText(text)
        y = y - 22
    end
    local function Row(key, label)
        local l = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        l:SetPoint("TOPLEFT", 30, y)
        l:SetText(label)
        local v = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        v:SetPoint("TOPRIGHT", -22, y)
        v:SetJustifyH("RIGHT")
        rows[key] = v
        y = y - 15
    end
    local function Gap() y = y - 8 end

    Header("Session", "Interface\\Icons\\INV_Misc_Coin_02")
    Row("count",  "Gekauft")
    Row("cost",   "Ausgegeben")
    Row("avg",    "Ø pro Stück")
    Row("craft",  "Craftzeit")
    Row("profit", "Erw. Gewinn")
    Gap()
    Header("Runecloth", ItemIcon(RUNECLOTH_ID) or "Interface\\Icons\\INV_Fabric_Purple_01")
    Row("bags",     "In Taschen")
    Row("mail",     "Im Briefkasten")
    Row("total",    "Zusammen")
    Row("allcraft", "Craftzeit (alles)")
    do  -- Kaufgrenze: Eingabefeld statt Wert
        local l = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        l:SetPoint("TOPLEFT", 30, y - 4)
        l:SetText("Kaufgrenze (Silber)")
        local box = CreateFrame("EditBox", "RuneclothHelperBuyLimit", f, "InputBoxTemplate")
        box:SetSize(46, 18)
        box:SetPoint("TOPRIGHT", -24, y)
        box:SetAutoFocus(false)
        box:SetMaxLetters(6)
        box:SetJustifyH("CENTER")
        box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)   -- Fokusverlust übernimmt
        box:SetScript("OnEscapePressed", function(self)
            self:SetText(string.format("%.2f", db.buyPrice / 100))
            self:ClearFocus()
        end)
        box:SetScript("OnEditFocusLost", function(self)
            local v = tonumber((self:GetText():gsub(",", ".")))
            if v and v > 0 then db.buyPrice = math.floor(v * 100 + 0.5) end
            self:SetText(string.format("%.2f", db.buyPrice / 100))   -- ungültige Eingabe -> alter Wert
        end)
        buyLimitBox = box
        UpdateBuyLimitBox()
        y = y - 22
    end
    Gap()
    Header("Heavy Runecloth Bandage", ItemIcon(BANDAGE_ID) or "Interface\\Icons\\INV_Misc_Bandage_12")
    Row("bbags",  "In Taschen")
    Row("bprice", "Preis pro Stück")
    Row("bvalue", "Gesamtwert")
    local cb = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    cb:SetSize(190, 22)
    cb:SetPoint("TOP", 0, y - 4)
    cb:SetScript("OnClick", StartCrafting)
    cb:SetMotionScriptsWhileDisabled(true)
    cb:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if crafting then
            GameTooltip:SetText("Restzeit, bis alle Bandages fertig sind.")
            GameTooltip:AddLine("Bewegen bricht das Craften ab.", 1, 1, 1, true)
        else
            GameTooltip:SetText("Craftet aus allem Runecloth in den Taschen Heavy Runecloth Bandages.")
            if not FindBandageRecipe() then
                GameTooltip:AddLine("Erste Hilfe ist nicht offen: der erste Klick öffnet sie, der zweite craftet.", 1, 0.82, 0, true)
            end
        end
        GameTooltip:Show()
    end)
    cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    craftBtn = cb
    y = y - 26
    local sell = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    sell:SetSize(190, 22)
    sell:SetPoint("TOP", 0, y - 4)
    sell:SetText("Alle Bandages verkaufen")
    sell:SetScript("OnClick", SellAllBandages)
    sell:SetMotionScriptsWhileDisabled(true)
    sell:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Verkauft alle Heavy Runecloth Bandages aus den Taschen.")
        if not IsMerchantOpen() then GameTooltip:AddLine("Geht nur, solange ein Händler offen ist.", 1, 0.3, 0.3) end
        GameTooltip:Show()
    end)
    sell:SetScript("OnLeave", function() GameTooltip:Hide() end)
    sellBtn = sell
    y = y - 30
    Gap()
    Header("Nach allem", "Interface\\Icons\\INV_Misc_Coin_01")
    Row("allband",   "Bandages gesamt")
    Row("allvalue",  "Erlös")
    Row("goldafter", "Gold danach")
    Gap()

    local reset = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    reset:SetSize(170, 22)
    reset:SetPoint("TOP", 0, y)
    reset:SetText("Session zurücksetzen")
    reset:SetScript("OnClick", function()
        session.count, session.cost = 0, 0
        UpdateWindow()
    end)
    y = y - 22

    f:SetHeight(-y + 18)
    f:SetScript("OnShow", function() UpdateWindow() end)
    win = f
end

UpdateWindow = function()
    if not win or not win:IsShown() then return end
    local s = session
    rows.count:SetText(s.count .. " Stk")
    rows.cost:SetText(FormatMoney(s.cost, true))
    rows.avg:SetText(s.count > 0 and FormatMoney(s.cost / s.count, true) or "-")
    rows.craft:SetText(FormatTime(s.count * db.craftTime))
    local profit = db.sellPrice * s.count - s.cost
    rows.profit:SetText((profit >= 0 and "|cff00ff00+" or "|cffff4040") .. FormatMoney(profit) .. "|r")

    local bags = ItemCount(RUNECLOTH_ID)
    local m = db.mail[CharKey()]
    if mailBusy then
        local wait = "|cffffd100öffne Post...|r"
        rows.bags:SetText(wait)
        rows.mail:SetText(wait)
        rows.total:SetText("|cffffd100...|r")
        rows.allcraft:SetText("|cffffd100...|r")
    else
        rows.bags:SetText(bags)
        if m then
            local age = IsMailOpen() and "offen" or FormatAge(time() - m.time)
            rows.mail:SetText(m.count .. " |cff808080(" .. age .. ")|r")
        else
            rows.mail:SetText("|cff808080Briefkasten öffnen|r")
        end
        local total = bags + (m and m.count or 0)
        rows.total:SetText(total)
        rows.allcraft:SetText(FormatTime(total * db.craftTime))
    end

    local bb = ItemCount(BANDAGE_ID)
    local price = BandagePrice()
    rows.bbags:SetText(bb)
    if price then
        rows.bprice:SetText(FormatMoney(price, true) .. (db.bandagePrice and "" or " |cff808080(Händler)|r"))
        rows.bvalue:SetText(FormatMoney(bb * price, true))
    else
        rows.bprice:SetText("?")
        rows.bvalue:SetText("?")
    end
    if sellBtn then sellBtn:SetEnabled(IsMerchantOpen() and bb > 0) end
    UpdateCraftButton()

    -- Nach allem: alles Runecloth (Taschen + Briefkasten) zu Bandages, dann alle Bandages verkaufen
    if mailBusy then
        rows.allband:SetText("|cffffd100...|r")
        rows.allvalue:SetText("|cffffd100...|r")
        rows.goldafter:SetText("|cffffd100...|r")
    else
        local cloth = bags + (m and m.count or 0)
        local crafted = math.floor(cloth / db.clothPerBandage)
        local allBandages = bb + crafted
        rows.allband:SetText(allBandages .. " |cff808080(" .. bb .. " + " .. crafted .. ")|r")
        if price then
            local value = allBandages * price
            rows.allvalue:SetText("|cff00ff00+|r" .. FormatMoney(value, true))
            rows.goldafter:SetText(FormatMoney(GetMoney() + value, true))
        else
            rows.allvalue:SetText("?")
            rows.goldafter:SetText("?")
        end
    end
end

ShowWindow = function()
    if not win then CreateWindow() end           -- neue Frames sind sofort sichtbar
    win:Show()
    UpdateWindow()
end

local function ToggleWindow()
    if win and win:IsShown() then win:Hide() else ShowWindow() end
end

-- Mehrere Taschen-Events kurz hintereinander nur einmal auswerten
local updateQueued = false
local function QueueUpdate()
    if updateQueued or not win or not win:IsShown() then return end
    updateQueued = true
    C_Timer.After(0.3, function() updateQueued = false; UpdateWindow() end)
end

-------------------------------------------------------------------------------
-- Slash-Befehle
-------------------------------------------------------------------------------

local function ShowStats(label, t)
    if t.count == 0 then
        DEFAULT_CHAT_FRAME:AddMessage("   " .. label .. ": noch nichts gekauft")
        return
    end
    local profit = db.sellPrice * t.count - t.cost
    DEFAULT_CHAT_FRAME:AddMessage(string.format("   %s: %d Stk für %s (Ø %s/Stk), Craftzeit %s, Gewinn %s%s|r",
        label, t.count, FormatMoney(t.cost, true), FormatMoney(t.cost / t.count, true),
        FormatTime(t.count * db.craftTime),
        profit >= 0 and "|cff00ff00+" or "|cffff4040", FormatMoney(profit)))
end

local function ParseSilver(arg)
    local v = tonumber((((arg or ""):gsub(",", "."))))
    return v and math.floor(v * 100 + 0.5)
end

SLASH_RUNECLOTHHELPER1 = "/rch"
SLASH_RUNECLOTHHELPER2 = "/runecloth"
SLASH_RUNECLOTHHELPER3 = "/rc"
SlashCmdList.RUNECLOTHHELPER = function(input)
    local cmd, arg = (input or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    if cmd == "" then
        ToggleWindow()
    elseif cmd == "verband" then
        if arg == "auto" then
            db.bandagePrice = nil
            Print("Bandage-Wert: Händlerpreis.")
        else
            local v = ParseSilver(arg)
            if v then db.bandagePrice = v; Print("Bandage-Wert: " .. FormatMoney(v, true) .. "/Stk.")
            else Print("Beispiel: /rch verband 12  (in Silber)  oder  /rch verband auto") end
        end
        UpdateWindow()
    elseif cmd == "kaufgrenze" or cmd == "grenze" then
        local v = ParseSilver(arg)
        if v then
            db.buyPrice = v
            Print("Kaufgrenze: " .. FormatMoney(v, true) .. "/Stk.")
            UpdateBuyLimitBox()
            if hooked and AuctionFrame and AuctionFrame:IsShown() then UpdateBrowse() end
        else
            Print("Beispiel: /rch kaufgrenze 4.75  (in Silber)")
        end
    elseif cmd == "stoff" then
        local v = tonumber(arg)
        if v and v >= 1 then
            db.clothPerBandage = math.floor(v)
            Print(db.clothPerBandage .. " Runecloth pro Heavy Runecloth Bandage.")
        else
            Print("Beispiel: /rch stoff 2  (Runecloth pro Bandage)")
        end
        UpdateWindow()
    elseif cmd == "wert" then
        local v = ParseSilver(arg)
        if v then db.sellPrice = v; Print("Gewinn wird mit " .. FormatMoney(v, true) .. "/Stk berechnet.")
        else Print("Beispiel: /rch wert 5  (in Silber)") end
        UpdateWindow()
    elseif cmd == "zeit" then
        local v = tonumber((arg:gsub(",", ".")))
        if v then db.craftTime = v; Print("Craftzeit: " .. v .. " s pro Stück.")
        else Print("Beispiel: /rch zeit 1.5  (Sekunden pro Stück)") end
        UpdateWindow()
    elseif cmd == "stats" then
        Print("Statistik")
        ShowStats("Diese Session", session)
        ShowStats("Gesamt", db.total)
    elseif cmd == "reset" then
        db.total.count, db.total.cost = 0, 0
        session.count, session.cost = 0, 0
        Print("Statistik zurückgesetzt.")
        UpdateWindow()
    elseif cmd == "test" then
        OnSystemMessage(WON_PREFIXES[1] .. "|cffffffff|Hitem:14047::::::::60:::::|h[Runecloth]|h|rx86 for 4g 88s 48c", true)
    elseif cmd == "ah" then
        -- Diagnose: Wie ist das Auktionshaus in diesem Client aufgebaut?
        local function say(s) DEFAULT_CHAT_FRAME:AddMessage("   " .. s) end
        local function yn(v) return v and "|cff00ff00ja|r" or "|cffff4040nein|r" end
        Print("AH-Diagnose")
        for _, n in ipairs({ "AuctionFrame", "AuctionHouseFrame", "AuctionFrameBrowse_Update",
                             "BrowseButton1", "GetAuctionItemInfo", "PlaceAuctionBid", "C_AuctionHouse" }) do
            say(n .. ": " .. yn(_G[n]))
        end
        local numFn  = (C_AddOns and C_AddOns.GetNumAddOns) or GetNumAddOns
        local infoFn = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
        local loadFn = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
        for _, n in ipairs({ "Blizzard_AuctionUI", "Blizzard_AuctionHouseUI" }) do
            say(n .. " geladen: " .. yn(Safe(loadFn, n)))
        end
        for i = 1, (Safe(numFn) or 0) do
            local n = Safe(infoFn, i)
            if n and (n:lower():find("auction") or n:lower():find("ah")) then
                say("Addon: " .. n .. " (geladen: " .. tostring(Safe(loadFn, n)) .. ")")
            end
        end
        -- Sichtbare Listen im neuen AH und die Daten ihrer ersten Zeile
        if AuctionHouseFrame and AuctionHouseFrame:IsVisible() then
            local list = {}
            FindScrollBoxes(AuctionHouseFrame, list, 0)
            for _, sb in ipairs(list) do
                if sb:IsVisible() then
                    say("|cffffd100Liste:|r " .. tostring((sb.GetDebugName and sb:GetDebugName()) or "?"))
                    local row = (Safe(sb.GetFrames, sb) or {})[1]
                    local data = row and RowData(row)
                    if type(data) == "table" then
                        for k, v in pairs(data) do
                            local vs = tostring(v)
                            if type(v) == "table" then
                                local parts = {}
                                for k2, v2 in pairs(v) do parts[#parts + 1] = tostring(k2) .. "=" .. tostring(v2) end
                                vs = "{" .. table.concat(parts, ", ") .. "}"
                            end
                            say("    data." .. tostring(k) .. " = " .. vs:gsub("|", "||"))
                        end
                        say("    Runecloth-Preis erkannt: " .. tostring(RowUnitPrice(data)))
                    else
                        say("    (keine Zeilen)")
                    end
                end
            end
        end
        -- Fenster unter dem Mauszeiger samt Eltern (wie /fstack)
        local f = (GetMouseFoci and GetMouseFoci()[1]) or (GetMouseFocus and GetMouseFocus())
        if not f or f == WorldFrame then
            say("|cffffd100Tipp:|r Maus über eine AH-Zeile halten und dann /rch ah eingeben.")
        end
        local depth = 0
        while f and depth < 8 do
            local name = (f.GetDebugName and f:GetDebugName()) or (f.GetName and f:GetName()) or "?"
            say(string.rep("  ", depth) .. "|cffffd100" .. tostring(name) .. "|r")
            if depth == 0 or f.GetElementData then
                local data = f.GetElementData and Safe(f.GetElementData, f)
                if type(data) == "table" then
                    for k, v in pairs(data) do
                        local vs = type(v) == "table" and "{...}" or tostring(v)
                        if type(v) == "table" then
                            local parts = {}
                            for k2, v2 in pairs(v) do parts[#parts + 1] = tostring(k2) .. "=" .. tostring(v2) end
                            vs = "{" .. table.concat(parts, ", ") .. "}"
                        end
                        say(string.rep("  ", depth) .. "  data." .. tostring(k) .. " = " .. vs:gsub("|", "||"))
                    end
                end
            end
            f = f.GetParent and f:GetParent()
            depth = depth + 1
        end
    elseif cmd == "debug" then
        db.debug = not db.debug
        SetEventSpy(db.debug)
        Print("Debug " .. (db.debug and "AN: Auktions-Chatzeilen, AH-Ereignisse und Kaufschritte werden angezeigt." or "AUS."))
    else
        Print("Befehle:")
        DEFAULT_CHAT_FRAME:AddMessage("   /rc, /rch oder /runecloth  – Fenster ein-/ausblenden")
        DEFAULT_CHAT_FRAME:AddMessage("   /rch verband <silber|auto>  – Wert einer Heavy Runecloth Bandage (jetzt "
            .. (db.bandagePrice and FormatMoney(db.bandagePrice, true) or "Händlerpreis") .. ")")
        DEFAULT_CHAT_FRAME:AddMessage("   /rch stoff <anzahl>  – Runecloth pro Bandage (jetzt " .. db.clothPerBandage .. ")")
        DEFAULT_CHAT_FRAME:AddMessage("   /rch grenze <silber>  – Kaufgrenze: bis hier wird im AH grün markiert (jetzt " .. FormatMoney(db.buyPrice, true) .. ")")
        DEFAULT_CHAT_FRAME:AddMessage("   /rch wert <silber>  – Wert/Stk für den Gewinn (jetzt " .. FormatMoney(db.sellPrice, true) .. ")")
        DEFAULT_CHAT_FRAME:AddMessage("   /rch zeit <sek>  – Craftzeit pro Stück (jetzt " .. db.craftTime .. " s)")
        DEFAULT_CHAT_FRAME:AddMessage("   /rch stats  – Einkäufe dieser Session und gesamt")
        DEFAULT_CHAT_FRAME:AddMessage("   /rch reset  – Statistik zurücksetzen")
        DEFAULT_CHAT_FRAME:AddMessage("   /rch test  – Beispielkauf durchrechnen")
        DEFAULT_CHAT_FRAME:AddMessage("   /rch debug  – zeigt, welche Auktions-Chatzeilen ankommen")
    end
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("CHAT_MSG_SYSTEM")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_MONEY")
frame:RegisterEvent("BAG_UPDATE")
frame:RegisterEvent("MAIL_INBOX_UPDATE")
frame:RegisterEvent("MAIL_SHOW")
frame:RegisterEvent("MAIL_CLOSED")
frame:RegisterEvent("MERCHANT_SHOW")
frame:RegisterEvent("MERCHANT_CLOSED")
frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
-- Berufe-Events heißen nicht in jedem Client gleich: unbekannte einfach überspringen
for _, ev in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_UPDATE",
                      "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED" }) do
    pcall(frame.RegisterEvent, frame, ev)
end
for _, ev in ipairs({ "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_START" }) do
    if not pcall(frame.RegisterUnitEvent, frame, ev, "player") then
        pcall(frame.RegisterEvent, frame, ev)
    end
end

-- Ist dieser Zauber das Craften einer Heavy Runecloth Bandage?
local BANDAGE_SPELL_ID = 18630
local function IsBandageCraft(spellID)
    if not spellID then return false end
    if spellID == BANDAGE_SPELL_ID then return true end
    local name = Safe((C_Spell and C_Spell.GetSpellName) or GetSpellInfo, spellID)
    local item = GetItemInfo(BANDAGE_ID)
    return name ~= nil and name == item
end
local lastBandageCast = 0

frame:SetScript("OnEvent", function(_, event, arg1, arg2, arg3)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON_NAME then
            RuneclothHelperDB = RuneclothHelperDB or {}
            db = RuneclothHelperDB
            for k, v in pairs(defaults) do
                if db[k] == nil then db[k] = v end
            end
            db.total = db.total or { count = 0, cost = 0 }
            db.mail  = db.mail or {}
            if PlaceAuctionBid then hooksecurefunc("PlaceAuctionBid", OnPlaceAuctionBid) end
            HookAuctionUI()   -- falls das AH-Addon schon geladen ist
            HookModernAH()
        elseif arg1 == "Blizzard_AuctionUI" then
            HookAuctionUI()
        elseif arg1 == "Blizzard_AuctionHouseUI" then
            HookModernAH()
        end
    elseif not db then
        return
    elseif event == "PLAYER_LOGIN" then
        GetItemInfo(BANDAGE_ID)                      -- Händlerpreis vom Server anfordern
        HookChatFrames()
        if db.debug then SetEventSpy(true) end
        if MailFrame then MailFrame:HookScript("OnHide", OnMailClosed) end
        db.shown = nil                               -- Fenster öffnet nicht mehr beim Einloggen
    elseif event == "CHAT_MSG_SYSTEM" then
        OnChatLine("event", arg1)
    elseif event == "MAIL_SHOW" then
        mailOpen = true
    elseif event == "MAIL_CLOSED" then
        OnMailClosed()
    elseif event == "MAIL_INBOX_UPDATE" then
        if IsMailOpen() then                         -- nur bei offenem Briefkasten sind die Daten echt
            ScanMail()                               -- Daten sofort merken, Anzeige erst wenn Ruhe ist
            MarkMailBusy()
        end
    elseif event == "BAG_UPDATE" and IsMailOpen() then
        MarkMailBusy()
    elseif event == "TRADE_SKILL_CLOSE" then
        tradeOpen = false
        if crafting then crafting.windowClosed = true end   -- Schließen bricht das Craften ab
        QueueUpdate()
    elseif event:find("^TRADE_SKILL") then          -- SHOW / UPDATE / LIST_UPDATE / DATA_SOURCE_CHANGED
        tradeOpen = true
        QueueUpdate()
    elseif event == "UNIT_SPELLCAST_START" then
        -- Bandages craften: Fenster öffnen, aber nur zu Beginn einer neuen Craft-Runde
        if arg1 == "player" and IsBandageCraft(arg3) then
            if GetTime() - lastBandageCast > 15 then ShowWindow() end
            lastBandageCast = GetTime()
            if crafting then crafting.lastCast = GetTime() end
        end
    elseif event == "UNIT_SPELLCAST_INTERRUPTED" then
        if arg1 == "player" and crafting and IsBandageCraft(arg3) then EndCrafting() end
    else                                             -- BAG_UPDATE, GET_ITEM_INFO_RECEIVED
        QueueUpdate()
    end
end)
