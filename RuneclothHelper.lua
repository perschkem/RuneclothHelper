-- RuneclothHelper
-- Runecloth billig im Auktionshaus kaufen, zu Heavy Runecloth Bandages craften und
-- beim Händler verkaufen.
-- 1) Markiert Runecloth im AH bis zur Kaufgrenze und zeigt pro Zeile einen g/h-Wert.
-- 2) Liest "You won an auction for [Runecloth]x86 for 4g 88s 48c" aus dem Chat und
--    rechnet Preis pro Stück, Craftzeit und erwarteten Gewinn aus.
-- 3) Fenster mit Session, Runecloth in Taschen/Briefkasten, Bandages, "Nach allem",
--    Buttons "Start crafting" und "Alle Bandages verkaufen".
-- 4) Statistikseite (pro Tag / pro Session) und Einstellungsseite.
-- Texte: Locales.lua (Deutsch/Englisch, Standard = Sprache des Spiels).

local ADDON_NAME, ns = ...
local RUNECLOTH_ID         = 14047
local BANDAGE_ID           = 14530   -- Heavy Runecloth Bandage
local BANDAGE_SPELL_ID     = 18630   -- Craft-Zauber "Heavy Runecloth Bandage"
local FIRST_AID_SKILL_LINE = 129     -- Erste Hilfe
local MAX_SESSIONS         = 100     -- so viele Sessions bleiben gespeichert
local MAX_DAYS             = 120     -- so viele Tage bleiben gespeichert

local defaults = {
    language        = "auto",  -- "auto" (Sprache des Spiels), "de" oder "en"
    buyPrice        = 475,     -- Kupfer pro Stück: Kaufgrenze, bis hier wird im AH markiert
    sellPrice       = 500,     -- Kupfer pro Stück: Wert für die Gewinnberechnung
    craftTime       = 1.5,     -- Sekunden pro Runecloth (2 Runecloth = 3 s pro Bandage)
    clothPerBandage = 2,       -- Runecloth pro Heavy Runecloth Bandage
    -- bandagePrice = nil -> Händlerpreis aus dem Spiel
    gphRed    = 0,             -- g/h bis hier rot
    gphOrange = 2,             -- g/h bis hier orange
    gphYellow = 5,             -- g/h unter diesem Wert gelb, ab hier grün
    colRed       = { r = 1, g = 0.25, b = 0.25 },
    colOrange    = { r = 1, g = 0.5,  b = 0 },
    colYellow    = { r = 1, g = 0.82, b = 0 },
    colGreen     = { r = 0, g = 1,    b = 0 },
    colHighlight = { r = 0, g = 1,    b = 0, a = 0.35 },   -- Zeilenmarkierung im AH
    chatReport    = true,      -- Chatzeile nach jedem Kauf
    showHighlight = true,      -- AH: Zeilen bis zur Kaufgrenze markieren
    showGph       = true,      -- AH: g/h-Wert pro Zeile
    openOnCraft   = true,      -- Fenster beim Craften öffnen
    openOnAH      = true,      -- Fenster öffnen, wenn im AH Runecloth angezeigt wird
    countWonMail  = true,      -- gewonnene Auktionen sofort zum Briefkasten zählen
}

local db                                   -- SavedVariables (RuneclothHelperDB)
local L = {}                               -- Texte, wird bei ADDON_LOADED belegt
local curSession                           -- laufende Session (Eintrag in db.stats.sessions)
local UpdateWindow    = function() end     -- werden weiter unten gesetzt
local ShowWindow      = function() end
local RefreshStats    = function() end
local ToggleSettings  = function() end
local ToggleStatsPage = function() end

-------------------------------------------------------------------------------
-- Hilfsfunktionen
-------------------------------------------------------------------------------

local function Copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = Copy(x) end
    return t
end

-- Aufruf mit pcall: Fehler (z. B. fehlende Funktion im Client) ergeben nil
local function Safe(fn, ...)
    if not fn then return end
    local function unpackOk(ok, ...)
        if ok then return ... end
    end
    return unpackOk(pcall(fn, ...))
end

-- In Schlachtfeldern u. Ä. liefert der Client "geheime" Werte (Chattext, Zauber-IDs).
-- Addons dürfen sie nicht vergleichen oder durchsuchen, sonst gibt es einen Lua-Fehler.
local function IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v)
end

-- Neuere Clients haben die Item-Funktionen unter C_Item; die globale Version ist in
-- WoW Forever kaputt. Daher: C_Item zuerst, alles mit pcall.
local function GetItemInfo(id)
    return Safe((C_Item and C_Item.GetItemInfo) or _G.GetItemInfo, id)
end

local function ItemCount(id)
    return Safe((C_Item and C_Item.GetItemCount) or _G.GetItemCount, id) or 0
end

local function ItemIcon(id)
    return Safe((C_Item and C_Item.GetItemIconByID) or _G.GetItemIcon, id)
end

local function VendorPrice(id)
    return (select(11, GetItemInfo(id)))
end

local function BandagePrice()
    return db.bandagePrice or VendorPrice(BANDAGE_ID)
end

local function RuneclothName() return (GetItemInfo(RUNECLOTH_ID)) or L.runecloth end
local function BandageName()   return (GetItemInfo(BANDAGE_ID)) or L.bandage end

local function CharKey()
    return (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?")
end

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

-- Sekunden -> "1h 20min" (ohne Sekunden, für Session-Dauer)
local function FormatDuration(sec)
    local m = math.floor(math.max(sec, 0) / 60)
    if m >= 60 then return string.format("%dh %dmin", math.floor(m / 60), m % 60) end
    return string.format("%dmin", m)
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

-- "4,75" oder "4.75" -> 4.75
local function ParseNumber(text)
    return tonumber(((text or ""):gsub(",", "."):match("^%s*(.-)%s*$")))
end

-- Farbe {r,g,b} -> "|cffrrggbb"
local function Hex(c)
    return string.format("|cff%02x%02x%02x", math.floor(c.r * 255 + 0.5),
        math.floor(c.g * 255 + 0.5), math.floor(c.b * 255 + 0.5))
end

-- Farbe für einen g/h-Wert nach den Grenzen aus den Einstellungen
local function GphColor(gph)
    local r = math.floor(gph * 10 + 0.5) / 10        -- so wie angezeigt (eine Nachkommastelle)
    if r <= db.gphRed then return Hex(db.colRed) end
    if r <= db.gphOrange then return Hex(db.colOrange) end
    if r < db.gphYellow then return Hex(db.colYellow) end
    return Hex(db.colGreen)
end

-- Gold pro Stunde Craften, wenn man zu diesem Preis pro Stück kauft
local function GoldPerHour(unit)
    return (db.sellPrice - unit) / db.craftTime * 3600 / 10000
end

-------------------------------------------------------------------------------
-- Statistik: pro Tag, pro Session und gesamt
-- Eintrag: { bought, cost, crafted, sold, soldValue, start, stop }
-------------------------------------------------------------------------------

local function NewRec(now)
    return { bought = 0, cost = 0, crafted = 0, sold = 0, soldValue = 0, start = now, stop = now }
end

local function IsEmptyRec(r)
    return (r.bought or 0) == 0 and (r.crafted or 0) == 0 and (r.sold or 0) == 0
end

local function DayKey(t) return date("%Y-%m-%d", t) end

local function TrimDays()
    local keys = {}
    for k in pairs(db.stats.days) do keys[#keys + 1] = k end
    if #keys <= MAX_DAYS then return end
    table.sort(keys)
    for i = 1, #keys - MAX_DAYS do db.stats.days[keys[i]] = nil end
end

-- Neue Session anfangen. Eine leere Vorgänger-Session wird nicht aufgehoben.
local function StartSession()
    local list = db.stats.sessions
    if list[#list] and IsEmptyRec(list[#list]) then table.remove(list) end
    curSession = NewRec(time())
    curSession.char = CharKey()
    list[#list + 1] = curSession
    while #list > MAX_SESSIONS do table.remove(list, 1) end
end

-- Werte zu Session, Tag und Gesamt addieren, z. B. AddStats({ bought = 86, cost = 48848 })
local function AddStats(values)
    local now = time()
    local key = DayKey(now)
    local day = db.stats.days[key]
    if not day then
        day = NewRec(now)
        db.stats.days[key] = day
        TrimDays()
    end
    for _, r in ipairs({ curSession, day, db.total }) do
        for k, v in pairs(values) do r[k] = (r[k] or 0) + v end
        r.stop = now
    end
    RefreshStats()
end

-- Erwarteter Gewinn und g/h eines Eintrags (Wert pro Runecloth − Kaufpreis)
local function RecProfit(r) return db.sellPrice * r.bought - r.cost end
local function RecGph(r)
    if r.bought <= 0 or db.craftTime <= 0 then return nil end
    return RecProfit(r) / (r.bought * db.craftTime) * 3600 / 10000
end

-------------------------------------------------------------------------------
-- Kauf auswerten
-------------------------------------------------------------------------------

local function Report(count, price, isTest)
    local unit    = price / count
    local craft   = count * db.craftTime
    local profit  = db.sellPrice * count - price
    local good    = profit >= 0
    local perHour = craft > 0 and profit / craft * 3600 or 0

    -- Eine Zeile: 4s 70c/Stück, Craftzeit 2min 9s, Gewinn: +25s 80c, 7.2g/h
    if db.chatReport or isTest then
        Print(string.format(L.report,
            isTest and ("|cffaaaaaa" .. L.testTag .. "|r ") or "",
            unit <= db.buyPrice and "|cff00ff00" or "|cffff4040", FormatMoney(unit),
            FormatTime(craft),
            good and "|cff00ff00+" or "|cffff4040", FormatMoney(profit),
            good and "|cff00ff00" or "|cffff4040", perHour / 10000))   -- g/h: Minus nur wenn negativ
    end
    if isTest then return end

    AddStats({ bought = count, cost = price })
    if db.countWonMail then
        -- Gewonnene Auktionen landen im Briefkasten: Schätzung bis zum nächsten Öffnen erhöhen
        local m = db.mail[CharKey()]
        if m then m.count = m.count + count
        else db.mail[CharKey()] = { count = count, time = time() } end
    end
    UpdateWindow()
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
        lastPriced = GetTime()
        Report(count, price, isTest)
        return
    end

    -- Zeile ohne Menge/Preis: kurz warten, ob noch eine vollständige Zeile kommt
    -- (z. B. von einem anderen Addon)
    local t = GetTime()
    C_Timer.After(1, function()
        if lastPriced >= t - 1 then return end       -- wurde schon vollständig gezählt
        Print(L.notRecognized .. after)
    end)
end

-- Chatzeilen kommen über zwei Wege: das Ereignis CHAT_MSG_SYSTEM und direkt in die
-- Chatfenster (z. B. wenn ein anderes Addon die Zeile schreibt). Dieselbe Zeile kann
-- dabei mehrfach auftauchen (Ereignis + mehrere Chatfenster). Pro Quelle wird gezählt,
-- wie oft eine Zeile im selben Moment kam; ausgewertet wird nur, was neu dazukommt.
local seenTime, seen, handled = -1, {}, {}
local printing = false

-- Der Chat wird nur in Hauptstädten gelesen. Karten-IDs statt Namen, damit es in jeder
-- Sprache funktioniert.
local CITY_MAPS = {
    [1453] = true,   -- Stormwind
    [1454] = true,   -- Orgrimmar
    [1455] = true,   -- Ironforge
    [1456] = true,   -- Thunder Bluff
    [1457] = true,   -- Darnassus
    [1458] = true,   -- Undercity
}

local function InCity()
    local map = C_Map and Safe(C_Map.GetBestMapForUnit, "player")
    if IsSecret(map) or not map then return false end
    return CITY_MAPS[map] == true
end

local function OnChatLine(source, text)
    if not InCity() or IsSecret(text) then return end    -- geheim = für Addons nicht lesbar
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
            Print("|cff808080[debug " .. source .. "] " .. L.debugMatched .. "|r " .. key)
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

-------------------------------------------------------------------------------
-- Auktionshaus-Markierung (AuctionHouseFrame, auch Auctionator-Listen)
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

-- Markierung + g/h-Text pro Zeile (Zeilen werden beim Scrollen wiederverwendet)
local function GetRowDeco(row)
    local d = modernMarks[row]
    if not d then
        d = {}
        d.tex = row:CreateTexture(nil, "OVERLAY")
        d.tex:SetAllPoints(row)
        d.text = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        d.text:SetPoint("LEFT", row, "CENTER", 10, 0)       -- zwischen Preis und Menge
        modernMarks[row] = d
    end
    return d
end

-- Gibt true zurück, wenn gerade Runecloth-Zeilen sichtbar sind
local function UpdateModern()
    local seenRune = false
    local hl = db.colHighlight
    for _, sb in ipairs(scrollBoxes) do
        if sb:IsVisible() then
            for _, row in ipairs(Safe(sb.GetFrames, sb) or {}) do
                local unit = row:IsShown() and RowUnitPrice(RowData(row))
                local d = modernMarks[row]
                if unit then
                    seenRune = true
                    d = d or GetRowDeco(row)
                    if db.showHighlight and unit <= db.buyPrice then   -- Zeile nur bis zur Kaufgrenze
                        d.tex:SetColorTexture(hl.r, hl.g, hl.b, hl.a or 0.35)
                        d.tex:Show()
                    else
                        d.tex:Hide()
                    end
                    if db.showGph then                                -- nur der Wert farbig
                        local gph = GoldPerHour(unit)
                        d.text:SetText(string.format("%s%+.1fg/h|r", GphColor(gph), gph))
                        d.text:Show()
                    else
                        d.text:Hide()
                    end
                elseif d then
                    d.tex:Hide()
                    d.text:Hide()
                end
            end
        end
    end
    return seenRune
end

-- Werte als Text, z. B. "14047, 86" (Tabellen nur als "table")
local function ArgsText(...)
    local t = {}
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        t[i] = IsSecret(v) and "?" or tostring(v)
    end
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
        local seenRune = UpdateModern()
        if seenRune and not runeclothShown and db.openOnAH then ShowWindow() end   -- Runecloth-Seite aufgerufen
        runeclothShown = seenRune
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

-- Ist der Briefkasten gerade offen? MAIL_CLOSED kommt nicht in jedem Client zuverlässig,
-- darum wird direkt geschaut, ob das Briefkasten-Fenster sichtbar ist.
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
    if sec < 60 then return L.ageNow end
    if sec < 3600 then return string.format(L.ageMin, math.floor(sec / 60)) end
    if sec < 86400 then return string.format(L.ageHour, math.floor(sec / 3600)) end
    return string.format(L.ageDay, math.floor(sec / 86400))
end

-------------------------------------------------------------------------------
-- Händler: Verkaufen und Verkäufe mitzählen
-------------------------------------------------------------------------------

local function IsMerchantOpen()
    return MerchantFrame and MerchantFrame:IsShown() and true or false
end

-- Bandages in den Taschen, solange ein Händler offen ist. Sinkt die Zahl, wurde verkauft
-- (egal ob per Button oder von Hand) und das kommt in die Statistik.
local merchantBandages

local function CheckMerchantSales()
    if not merchantBandages then return end
    local now = ItemCount(BANDAGE_ID)
    if now < merchantBandages then
        local n = merchantBandages - now
        AddStats({ sold = n, soldValue = n * (VendorPrice(BANDAGE_ID) or 0) })
    end
    merchantBandages = now
end

-- Alle Heavy Runecloth Bandages aus den Taschen an den offenen Händler verkaufen.
-- Ohne offenen Händler würde "benutzen" die Bandage anlegen, darum die Prüfung.
local function SellAllBandages()
    if not IsMerchantOpen() then
        Print(L.needMerchant)
        return
    end
    local C = C_Container
    local numSlots = (C and C.GetContainerNumSlots) or GetContainerNumSlots
    local slotItem = (C and C.GetContainerItemID) or GetContainerItemID
    local slotInfo = C and C.GetContainerItemInfo
    local use      = (C and C.UseContainerItem) or UseContainerItem
    local before   = ItemCount(BANDAGE_ID)
    if before == 0 then
        Print(string.format(L.noBandages, BandageName()))
        return
    end
    for bag = 0, (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) do
        for slot = 1, (Safe(numSlots, bag) or 0) do
            if Safe(slotItem, bag, slot) == BANDAGE_ID then
                local info = slotInfo and Safe(slotInfo, bag, slot)
                if not (info and info.isLocked) then
                    local ok, err = pcall(use, bag, slot)
                    if not ok then
                        Print("|cffff4040" .. L.sellFailed .. "|r " .. tostring(err))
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
            Print("|cffff4040" .. L.nothingSold .. "|r " .. L.nothingSoldHint)
            return
        end
        local vendor = VendorPrice(BANDAGE_ID)
        Print(string.format(L.soldMsg, sold, BandageName(),
            (vendor and vendor > 0) and string.format(L.soldFor, FormatMoney(sold * vendor, true)) or ""))
    end)
end

-------------------------------------------------------------------------------
-- Craften: alles Runecloth aus den Taschen zu Heavy Runecloth Bandages
-- Unterstützt das alte Berufe-Fenster (DoTradeSkill) und das neue (C_TradeSkillUI).
-------------------------------------------------------------------------------

local tradeOpen = false             -- Berufe-Fenster offen (TRADE_SKILL_SHOW/CLOSE)
local crafting                      -- laufende Craft-Runde (siehe StartCrafting) oder nil
local craftBtn, UpdateCraftButton

local function LinkItemID(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

-- Wie viele Bandages das Runecloth in den Taschen ergibt
local function CraftableFromBags()
    return math.floor(ItemCount(RUNECLOTH_ID) / db.clothPerBandage)
end

-- Sekunden pro Bandage (Craftzeit pro Runecloth × Runecloth pro Bandage = 1,5 × 2 = 3 s)
local function SecondsPerBandage()
    return db.craftTime * db.clothPerBandage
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
            Print("|cffff4040" .. L.craftAborted .. "|r " .. string.format(L.craftAbortedCount, math.max(made, 0), c.total))
        else
            Print(string.format(L.craftDone, c.total, BandageName()))
        end
        UpdateWindow()
    end)
end

-- Läuft das Craften noch? Wird jede halbe Sekunde geprüft, auch bei geschlossenem Fenster.
-- Beendet gilt, wenn kein Zauber läuft und seit über einem Craft (3 s + Puffer) keine neue
-- Bandage angefangen wurde, oder das Berufe-Fenster zu ist. Das erkennt jeden Abbruchgrund.
local function CheckCrafting()
    local c = crafting
    if not c then return end
    local casting = UnitCastingInfo and Safe(UnitCastingInfo, "player")
    if IsSecret(casting) then casting = true end     -- geheim heißt: es läuft ein Zauber
    local idle = not casting and GetTime() - c.lastCast > SecondsPerBandage() + 1.5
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
        Print(string.format(L.notEnoughCloth, RuneclothName(), db.clothPerBandage))
        return
    end
    local craft = FindBandageRecipe()
    if not craft then
        -- Erst Erste Hilfe öffnen, der nächste Klick craftet
        if C_TradeSkillUI and C_TradeSkillUI.OpenTradeSkill then
            Safe(C_TradeSkillUI.OpenTradeSkill, FIRST_AID_SKILL_LINE)
        end
        C_Timer.After(1.5, function()
            Print(FindBandageRecipe() and L.firstAidOpen or L.openFirstAid)
        end)
        return
    end
    local ok, err = pcall(craft, n)
    if not ok then
        Print("|cffff4040" .. L.craftFailed .. "|r " .. tostring(err))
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
    Print(string.format(L.craftStart, n, BandageName(), FormatTime(duration)))
    UpdateWindow()
end

UpdateCraftButton = function()
    if not craftBtn then return end
    if crafting then
        -- Countdown läuft gleichmäßig runter; ob noch gecraftet wird, prüft CheckCrafting.
        local left = math.ceil(crafting.endTime - GetTime())
        craftBtn:SetText(left > 0 and string.format(L.craftingLeft, FormatTime(left)) or L.craftingAlmost)
        craftBtn:SetEnabled(false)
        return
    end
    local n = CraftableFromBags()
    craftBtn:SetText(n > 0 and string.format(L.craftBtnN, n) or L.craftBtn)
    craftBtn:SetEnabled(n > 0)
end

-------------------------------------------------------------------------------
-- Fenster-Bausteine
-------------------------------------------------------------------------------

-- Dialog im klassischen WoW-Stil, verschiebbar, Position in db[posKey]
local function MakeDialog(name, width, posKey, titleText, defX, defY)
    local f = CreateFrame("Frame", name, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetWidth(width)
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
        db[posKey] = { p, rp, x, y }
    end)
    local pos = db[posKey]
    if pos then
        f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        f:SetPoint("CENTER", UIParent, "CENTER", defX or 0, defY or 0)
    end

    local header = f:CreateTexture(nil, "ARTWORK")
    header:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
    header:SetSize(math.min(width - 10, 320), 64)
    header:SetPoint("TOP", 0, 12)
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", header, "TOP", 0, -14)
    title:SetText(titleText)

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)
    close:SetScript("OnClick", function() f:Hide() end)
    return f
end

-- Kleiner Icon-Button mit Tooltip
local function IconButton(parent, icon, tip, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(20, 20)
    b:SetNormalTexture(icon)
    local nt = b:GetNormalTexture()
    if nt then nt:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(tip)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

-- Eingabefeld, das einen Wert aus db anzeigt und beim Verlassen übernimmt.
-- get() liefert den Text, set(text) übernimmt ihn (ungültig -> alter Wert bleibt).
local boxRefreshers = {}
local function ValueBox(parent, name, width, get, set, onChange)
    local box = CreateFrame("EditBox", name, parent, "InputBoxTemplate")
    box:SetSize(width, 18)
    box:SetAutoFocus(false)
    box:SetMaxLetters(8)
    box:SetJustifyH("CENTER")
    local function show() if not box:HasFocus() then box:SetText(get()) end end
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEscapePressed", function(self) self:SetText(get()); self:ClearFocus() end)
    box:SetScript("OnEditFocusLost", function(self)
        set(self:GetText())
        self:SetText(get())
        if onChange then onChange() end
    end)
    boxRefreshers[#boxRefreshers + 1] = show
    show()
    return box
end

local function RefreshBoxes()
    for _, fn in ipairs(boxRefreshers) do fn() end
end

-- Silber-Felder (Kupfer in db, Eingabe in Silber)
local function SilverGet(key)
    return function() return string.format("%.2f", db[key] / 100) end
end
local function SilverSet(key)
    return function(text)
        local v = ParseNumber(text)
        if v and v > 0 then db[key] = math.floor(v * 100 + 0.5) end
    end
end

-------------------------------------------------------------------------------
-- Hauptfenster
-------------------------------------------------------------------------------

local win, sellBtn
local rows = {}

local function OnValuesChanged()
    RefreshBoxes()
    UpdateWindow()
    RefreshStats()
end

local function CreateWindow()
    local f = MakeDialog("RuneclothHelperFrame", 300, "pos", "Runecloth Helper", 300, 0)
    f:SetFrameStrata("MEDIUM")

    -- Zahnrad (Einstellungen) und Statistik oben links
    local gear = IconButton(f, "Interface\\Icons\\INV_Misc_Gear_01", L.settingsTitle, function() ToggleSettings() end)
    gear:SetPoint("TOPLEFT", 16, -12)
    local stats = IconButton(f, "Interface\\Icons\\INV_Misc_Note_01", L.statsTitle, function() ToggleStatsPage() end)
    stats:SetPoint("LEFT", gear, "RIGHT", 4, 0)

    local y = -36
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
    local function Button(text, width, onClick)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(width, 22)
        b:SetPoint("TOP", 0, y - 4)
        if text then b:SetText(text) end
        b:SetScript("OnClick", onClick)
        b:SetMotionScriptsWhileDisabled(true)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        y = y - 26
        return b
    end

    Header(L.session, "Interface\\Icons\\INV_Misc_Coin_02")
    Row("count",  L.bought)
    Row("cost",   L.spent)
    Row("avg",    L.avgEach)
    Row("craft",  L.craftTime)
    Row("profit", L.expProfit)
    Gap()
    Header(RuneclothName(), ItemIcon(RUNECLOTH_ID) or "Interface\\Icons\\INV_Fabric_Purple_01")
    Row("bags",     L.inBags)
    Row("mail",     L.inMail)
    Row("total",    L.together)
    Row("allcraft", L.craftTimeAll)
    do  -- Kaufgrenze: Eingabefeld statt Wert
        local l = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        l:SetPoint("TOPLEFT", 30, y - 4)
        l:SetText(L.buyLimitSilver)
        local box = ValueBox(f, "RuneclothHelperBuyLimit", 46, SilverGet("buyPrice"), SilverSet("buyPrice"), OnValuesChanged)
        box:SetPoint("TOPRIGHT", -24, y)
        y = y - 22
    end
    Gap()
    Header(BandageName(), ItemIcon(BANDAGE_ID) or "Interface\\Icons\\INV_Misc_Bandage_12")
    Row("bbags",  L.inBags)
    Row("bprice", L.priceEach)
    Row("bvalue", L.totalValue)
    craftBtn = Button(nil, 190, StartCrafting)
    craftBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if crafting then
            GameTooltip:SetText(L.craftTipRunning)
            GameTooltip:AddLine(L.craftTipMove, 1, 1, 1, true)
        else
            GameTooltip:SetText(string.format(L.craftTip, RuneclothName(), BandageName()), 1, 1, 1, 1, true)
            if not FindBandageRecipe() then
                GameTooltip:AddLine(L.craftTipOpen, 1, 0.82, 0, true)
            end
        end
        GameTooltip:Show()
    end)
    sellBtn = Button(L.sellAll, 190, SellAllBandages)
    sellBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(string.format(L.sellTip, BandageName()), 1, 1, 1, 1, true)
        if not IsMerchantOpen() then GameTooltip:AddLine(L.sellTipMerchant, 1, 0.3, 0.3) end
        GameTooltip:Show()
    end)
    y = y - 4
    Gap()
    Header(L.afterAll, "Interface\\Icons\\INV_Misc_Coin_01")
    Row("allband",   L.allBandages)
    Row("allvalue",  L.revenue)
    Row("goldafter", L.goldAfter)
    Gap()

    local newSession = Button(L.newSession, 170, function()
        StartSession()
        UpdateWindow()
        RefreshStats()
    end)
    newSession:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L.newSessionTip, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)

    f:SetHeight(-y + 18)
    f:SetScript("OnShow", function() UpdateWindow() end)
    win = f
end

local WAIT = "|cffffd100...|r"

-- "240 (12 Stapel)", optional mit Zusatz: "240 (12 Stapel, vor 5 min)"
local STACK_SIZE = 20
local function CountWithStacks(count, extra)
    local stacks = math.ceil(count / STACK_SIZE)
    local text = stacks .. " " .. (stacks == 1 and L.stack or L.stacks)
    if extra then text = text .. ", " .. extra end
    return count .. " |cff808080(" .. text .. ")|r"
end

UpdateWindow = function()
    if not win or not win:IsShown() then return end
    local s = curSession
    rows.count:SetText(s.bought .. " " .. L.pcs)
    rows.cost:SetText(FormatMoney(s.cost, true))
    rows.avg:SetText(s.bought > 0 and FormatMoney(s.cost / s.bought, true) or "-")
    rows.craft:SetText(FormatTime(s.bought * db.craftTime))
    local profit = RecProfit(s)
    rows.profit:SetText((profit >= 0 and "|cff00ff00+" or "|cffff4040") .. FormatMoney(profit) .. "|r")

    local bags = ItemCount(RUNECLOTH_ID)
    local m = db.mail[CharKey()]
    if mailBusy then
        local wait = "|cffffd100" .. L.openingMail .. "|r"
        rows.bags:SetText(wait)
        rows.mail:SetText(wait)
        rows.total:SetText(WAIT)
        rows.allcraft:SetText(WAIT)
    else
        rows.bags:SetText(CountWithStacks(bags))
        if m then
            local age = IsMailOpen() and L.mailOpenNow or FormatAge(time() - m.time)
            rows.mail:SetText(CountWithStacks(m.count, age))
        else
            rows.mail:SetText("|cff808080" .. L.openMailbox .. "|r")
        end
        local total = bags + (m and m.count or 0)
        rows.total:SetText(total)
        rows.allcraft:SetText(FormatTime(total * db.craftTime))
    end

    local bb = ItemCount(BANDAGE_ID)
    local price = BandagePrice()
    rows.bbags:SetText(CountWithStacks(bb))
    if price then
        rows.bprice:SetText(FormatMoney(price, true) .. (db.bandagePrice and "" or " |cff808080(" .. L.vendor .. ")|r"))
        rows.bvalue:SetText(FormatMoney(bb * price, true))
    else
        rows.bprice:SetText("?")
        rows.bvalue:SetText("?")
    end
    if sellBtn then sellBtn:SetEnabled(IsMerchantOpen() and bb > 0) end
    UpdateCraftButton()

    -- Nach allem: alles Runecloth (Taschen + Briefkasten) zu Bandages, dann alle Bandages verkaufen
    if mailBusy then
        rows.allband:SetText(WAIT)
        rows.allvalue:SetText(WAIT)
        rows.goldafter:SetText(WAIT)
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
-- Statistikseite: pro Tag / pro Session
-------------------------------------------------------------------------------

local statsFrame
local statsMode, statsOffset = "days", 0
local STATS_ROWS = 14
local STATS_COLS = {
    { key = "label",   w = 130, left = true },
    { key = "bought",  w = 55 },
    { key = "avg",     w = 70 },
    { key = "cost",    w = 85 },
    { key = "crafted", w = 60 },
    { key = "sold",    w = 120 },
    { key = "profit",  w = 85 },
    { key = "gph",     w = 50 },
}

-- Werte eines Eintrags als Texte für die Spalten
local function StatsCells(r, label)
    local dash = "|cff808080-|r"
    local c = { label = label }
    c.bought  = r.bought > 0 and tostring(r.bought) or dash
    c.avg     = r.bought > 0 and FormatMoney(r.cost / r.bought, true) or dash
    c.cost    = r.cost > 0 and FormatMoney(r.cost, true) or dash
    c.crafted = (r.crafted or 0) > 0 and tostring(r.crafted) or dash
    c.sold    = (r.sold or 0) > 0 and (r.sold .. " |cff808080(|r" .. FormatMoney(r.soldValue or 0, true) .. "|cff808080)|r") or dash
    if r.bought > 0 then
        local p = RecProfit(r)
        c.profit = (p >= 0 and "|cff00ff00+" or "|cffff4040") .. FormatMoney(p) .. "|r"
        local g = RecGph(r)
        c.gph = g and (GphColor(g) .. string.format("%.1f", g) .. "|r") or dash
    else
        c.profit, c.gph = dash, dash
    end
    return c
end

-- Zeilen der Statistik, neueste zuerst
local function StatsData()
    local out = {}
    if statsMode == "days" then
        local keys = {}
        for k in pairs(db.stats.days) do keys[#keys + 1] = k end
        table.sort(keys, function(a, b) return a > b end)
        local today = DayKey(time())
        for _, k in ipairs(keys) do
            local r = db.stats.days[k]
            local label = date(L.dayFormat, r.start)
            if k == today then label = "|cff00ff00" .. label .. "|r" end
            out[#out + 1] = { label = label, rec = r }
        end
    else
        local list = db.stats.sessions
        for i = #list, 1, -1 do
            local r = list[i]
            local isCur = r == curSession
            if isCur or not IsEmptyRec(r) then
                local stop = isCur and time() or r.stop
                local label = date(L.sessionFormat, r.start) .. " |cff808080(" .. FormatDuration(stop - r.start) .. ")|r"
                if isCur then label = "|cff00ff00" .. date(L.sessionFormat, r.start) .. "|r |cff808080(" .. L.current .. ")|r" end
                out[#out + 1] = { label = label, rec = r }
            end
        end
    end
    return out
end

local function ClearStats()
    db.stats = { days = {}, sessions = {} }
    db.total = NewRec(time())
    StartSession()
    UpdateWindow()
    RefreshStats()
    Print(L.statsCleared)
end

local function CreateStatsPage()
    local width = 48
    for _, col in ipairs(STATS_COLS) do width = width + col.w end
    local f = MakeDialog("RuneclothHelperStats", width, "posStats", L.statsTitle, 0, 80)
    f:SetFrameStrata("HIGH")
    tinsert(UISpecialFrames, "RuneclothHelperStats")      -- Esc schließt

    -- Umschalter Pro Tag / Pro Session
    local function Tab(text, mode, x)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(110, 22)
        b:SetPoint("TOPLEFT", x, -30)
        b:SetText(text)
        b:SetScript("OnClick", function() statsMode, statsOffset = mode, 0; RefreshStats() end)
        return b
    end
    f.tabDays     = Tab(L.perDay, "days", 20)
    f.tabSessions = Tab(L.perSession, "sessions", 134)

    -- Spalten anlegen: Kopfzeile, Datenzeilen, Gesamtzeile
    local function Cells(y, font)
        local cells, x = {}, 24
        for j, col in ipairs(STATS_COLS) do
            local fs = f:CreateFontString(nil, "OVERLAY", font)
            fs:SetPoint("TOPLEFT", x, y)
            fs:SetWidth(col.w - 6)
            fs:SetJustifyH(col.left and "LEFT" or "RIGHT")
            fs:SetWordWrap(false)
            cells[j] = fs
            x = x + col.w
        end
        return cells
    end
    local function Line(y)
        local t = f:CreateTexture(nil, "ARTWORK")
        t:SetColorTexture(1, 1, 1, 0.15)
        t:SetHeight(1)
        t:SetPoint("TOPLEFT", 20, y)
        t:SetPoint("TOPRIGHT", -20, y)
    end

    f.head = Cells(-62, "GameFontNormalSmall")
    Line(-76)
    f.rows = {}
    for i = 1, STATS_ROWS do
        f.rows[i] = Cells(-82 - (i - 1) * 16, "GameFontHighlightSmall")
    end
    local yTotal = -82 - STATS_ROWS * 16 - 4
    Line(yTotal + 2)
    f.total = Cells(yTotal - 4, "GameFontNormalSmall")

    f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.empty:SetPoint("TOP", 0, -130)
    f.empty:SetText(L.statsEmpty)

    f.scrollInfo = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.scrollInfo:SetPoint("TOPLEFT", 24, yTotal - 28)

    local note = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    note:SetPoint("TOPLEFT", 24, yTotal - 42)
    note:SetText(L.statsNote)

    local clear = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    clear:SetSize(150, 22)
    clear:SetPoint("TOPRIGHT", -20, yTotal - 28)
    clear:SetText(L.clearStats)
    clear:SetScript("OnClick", function()
        StaticPopupDialogs["RUNECLOTHHELPER_CLEAR_STATS"] = {
            text = L.clearStatsConfirm,
            button1 = YES or "Yes",
            button2 = NO or "No",
            OnAccept = ClearStats,
            timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
        }
        StaticPopup_Show("RUNECLOTHHELPER_CLEAR_STATS")
    end)

    f:SetHeight(-(yTotal - 60) + 10)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        statsOffset = math.max(0, statsOffset - delta * 3)
        RefreshStats()
    end)
    f:SetScript("OnShow", function() RefreshStats() end)
    statsFrame = f
end

RefreshStats = function()
    if not statsFrame or not statsFrame:IsShown() then return end
    local f = statsFrame
    local heads = {
        label = statsMode == "days" and L.colDay or L.colSession,
        bought = L.colBought, avg = L.colAvg, cost = L.colCost, crafted = L.colCrafted,
        sold = L.colSold, profit = L.colProfit, gph = L.colGph,
    }
    for j, col in ipairs(STATS_COLS) do f.head[j]:SetText(heads[col.key]) end
    f.tabDays:SetEnabled(statsMode ~= "days")              -- ausgegraut = ausgewählt
    f.tabSessions:SetEnabled(statsMode ~= "sessions")

    local data = StatsData()
    local maxOff = math.max(0, #data - STATS_ROWS)
    if statsOffset > maxOff then statsOffset = maxOff end
    for i = 1, STATS_ROWS do
        local item = data[statsOffset + i]
        local cells = item and StatsCells(item.rec, item.label)
        for j, col in ipairs(STATS_COLS) do f.rows[i][j]:SetText(cells and cells[col.key] or "") end
    end
    local total = StatsCells(db.total, L.totalAll)
    for j, col in ipairs(STATS_COLS) do f.total[j]:SetText(total[col.key]) end
    f.empty:SetShown(#data == 0)
    if #data > STATS_ROWS then
        f.scrollInfo:SetText(string.format(L.scrollInfo, statsOffset + 1, math.min(statsOffset + STATS_ROWS, #data), #data))
    else
        f.scrollInfo:SetText("")
    end
end

ToggleStatsPage = function()
    if not statsFrame then CreateStatsPage() statsFrame:Hide() end
    statsFrame:SetShown(not statsFrame:IsShown())
end

-------------------------------------------------------------------------------
-- Einstellungsseite
-------------------------------------------------------------------------------

local settingsFrame
local settingsRefresh = {}          -- Funktionen, die Häkchen und Farbfelder neu laden

-- Farbwähler des Spiels öffnen (neue und alte Schnittstelle). Ändert c direkt.
local function OpenColorPicker(c, hasAlpha, onChange)
    local prev = { r = c.r, g = c.g, b = c.b, a = c.a }
    local CPF = ColorPickerFrame
    local function apply(restore)
        if restore then
            c.r, c.g, c.b, c.a = restore.r, restore.g, restore.b, restore.a
        else
            c.r, c.g, c.b = CPF:GetColorRGB()
            if hasAlpha then
                if CPF.GetColorAlpha then c.a = CPF:GetColorAlpha()
                elseif OpacitySliderFrame then c.a = 1 - OpacitySliderFrame:GetValue() end
            end
        end
        onChange()
    end
    if CPF.SetupColorPickerAndShow then
        CPF:SetupColorPickerAndShow({
            r = c.r, g = c.g, b = c.b,
            hasOpacity = hasAlpha, opacity = c.a,
            swatchFunc  = function() apply() end,
            opacityFunc = function() apply() end,
            cancelFunc  = function() apply(prev) end,
        })
    else
        CPF.hasOpacity = hasAlpha
        CPF.opacity = hasAlpha and (1 - (c.a or 1)) or nil
        CPF.previousValues = prev
        CPF.func        = function() apply() end
        CPF.opacityFunc = function() apply() end
        CPF.cancelFunc  = function() apply(prev) end
        CPF:SetColorRGB(c.r, c.g, c.b)
        CPF:Hide()
        CPF:Show()
    end
end

local function LanguageName(code)
    return code == "de" and "Deutsch" or "English"
end
local function GameLanguage()
    return (GetLocale and GetLocale() == "deDE") and "de" or "en"
end

local function CreateSettings()
    local f = MakeDialog("RuneclothHelperSettings", 340, "posSettings", L.settingsTitle, -300, 0)
    f:SetFrameStrata("HIGH")
    tinsert(UISpecialFrames, "RuneclothHelperSettings")   -- Esc schließt

    local y = -32
    local function Section(text)
        y = y - 6
        local fs = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        fs:SetPoint("TOPLEFT", 20, y)
        fs:SetText(text)
        y = y - 20
    end
    local function Label(text, x)
        local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("TOPLEFT", x or 28, y - 3)
        fs:SetText(text)
        return fs
    end
    local function NumberRow(label, name, get, set)
        Label(label)
        local box = ValueBox(f, "RuneclothHelperOpt" .. name, 56, get, set, OnValuesChanged)
        box:SetPoint("TOPRIGHT", -26, y)
        y = y - 22
    end
    local function Swatch(key, hasAlpha, x)
        local sw = CreateFrame("Button", nil, f)
        sw:SetSize(16, 16)
        sw:SetPoint("TOPLEFT", x or 28, y - 1)
        local border = sw:CreateTexture(nil, "BACKGROUND")
        border:SetAllPoints()
        border:SetColorTexture(0.8, 0.8, 0.8, 1)
        local inner = sw:CreateTexture(nil, "ARTWORK")
        inner:SetPoint("TOPLEFT", 1, -1)
        inner:SetPoint("BOTTOMRIGHT", -1, 1)
        local function show()
            local c = db[key]
            inner:SetColorTexture(c.r, c.g, c.b, hasAlpha and (c.a or 1) or 1)
        end
        sw:SetScript("OnClick", function()
            OpenColorPicker(db[key], hasAlpha, function() show(); OnValuesChanged() end)
        end)
        sw:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(L.pickColor)
            GameTooltip:Show()
        end)
        sw:SetScript("OnLeave", function() GameTooltip:Hide() end)
        settingsRefresh[#settingsRefresh + 1] = show
        show()
    end
    local function Check(key, label)
        local cb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
        cb:SetSize(24, 24)
        cb:SetPoint("TOPLEFT", 22, y + 3)
        local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("LEFT", cb, "RIGHT", 2, 0)
        fs:SetText(label)
        cb:SetScript("OnClick", function(self)
            db[key] = self:GetChecked() and true or false
            OnValuesChanged()
        end)
        settingsRefresh[#settingsRefresh + 1] = function() cb:SetChecked(db[key]) end
        cb:SetChecked(db[key])
        y = y - 22
    end

    -- Sprache: Klick wechselt Automatisch -> Deutsch -> English
    Section(L.optLanguage)
    local langBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    langBtn:SetSize(180, 22)
    langBtn:SetPoint("TOPLEFT", 26, y)
    local reloadBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    reloadBtn:SetSize(100, 22)
    reloadBtn:SetPoint("LEFT", langBtn, "RIGHT", 6, 0)
    reloadBtn:SetText(L.reload)
    reloadBtn:SetScript("OnClick", function() ReloadUI() end)
    reloadBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L.reloadTip, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    reloadBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    reloadBtn:Hide()
    local function showLang()
        local lang = db.language
        if lang == "de" or lang == "en" then
            langBtn:SetText(LanguageName(lang))
        else
            langBtn:SetText(string.format(L.langAuto, LanguageName(GameLanguage())))
        end
    end
    langBtn:SetScript("OnClick", function()
        local order = { auto = "de", de = "en", en = "auto" }
        db.language = order[db.language] or "auto"
        showLang()
        reloadBtn:Show()                                 -- neue Sprache gilt nach dem Neuladen
    end)
    settingsRefresh[#settingsRefresh + 1] = showLang
    showLang()
    y = y - 28

    -- Preise und Zeiten
    Section(L.optPrices)
    NumberRow(L.buyLimitSilver, "BuyPrice", SilverGet("buyPrice"), SilverSet("buyPrice"))
    NumberRow(L.optSellPrice, "SellPrice", SilverGet("sellPrice"), SilverSet("sellPrice"))
    NumberRow(L.optBandagePrice, "BandagePrice",
        function() return db.bandagePrice and string.format("%.2f", db.bandagePrice / 100) or "" end,
        function(text)
            if (text or ""):match("^%s*$") then db.bandagePrice = nil return end
            local v = ParseNumber(text)
            if v and v > 0 then db.bandagePrice = math.floor(v * 100 + 0.5) end
        end)
    NumberRow(L.optCraftTime, "CraftTime",
        function() return string.format("%g", db.craftTime) end,
        function(text)
            local v = ParseNumber(text)
            if v and v > 0 then db.craftTime = v end
        end)
    NumberRow(L.optClothPer, "ClothPer",
        function() return tostring(db.clothPerBandage) end,
        function(text)
            local v = ParseNumber(text)
            if v and v >= 1 then db.clothPerBandage = math.floor(v) end
        end)

    -- g/h-Farben und Grenzen im AH
    Section(L.optGphColors)
    local function ThresholdRow(colKey, thrKey, label)
        Swatch(colKey, false)
        Label(label, 50)
        local box = ValueBox(f, "RuneclothHelperOpt" .. thrKey, 56,
            function() return string.format("%g", db[thrKey]) end,
            function(text)
                local v = ParseNumber(text)
                if v then db[thrKey] = v end
            end, OnValuesChanged)
        box:SetPoint("TOPRIGHT", -26, y)
        y = y - 22
    end
    ThresholdRow("colRed",    "gphRed",    L.optRedUpTo)
    ThresholdRow("colOrange", "gphOrange", L.optOrangeUpTo)
    ThresholdRow("colYellow", "gphYellow", L.optYellowBelow)
    Swatch("colGreen", false)
    Label(L.optGreenRest, 50)
    y = y - 22
    Swatch("colHighlight", true)
    Label(L.optHighlight, 50)
    y = y - 22

    -- Ein / Aus
    Section(L.optToggles)
    Check("chatReport",    L.optChatReport)
    Check("showHighlight", L.optShowHighlight)
    Check("showGph",       L.optShowGph)
    Check("openOnCraft",   L.optOpenOnCraft)
    Check("openOnAH",      L.optOpenOnAH)
    Check("countWonMail",  L.optCountWonMail)

    -- Alles zurück auf Standard (außer Sprache)
    y = y - 8
    local reset = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    reset:SetSize(170, 22)
    reset:SetPoint("TOP", 0, y)
    reset:SetText(L.optDefaults)
    reset:SetScript("OnClick", function()
        for k, v in pairs(defaults) do
            if k ~= "language" then db[k] = Copy(v) end
        end
        db.bandagePrice = nil
        for _, fn in ipairs(settingsRefresh) do fn() end
        OnValuesChanged()
        Print(L.optDefaultsDone)
    end)
    y = y - 26

    f:SetHeight(-y + 18)
    f:SetScript("OnShow", function()
        RefreshBoxes()
        for _, fn in ipairs(settingsRefresh) do fn() end
    end)
    settingsFrame = f
end

ToggleSettings = function()
    if not settingsFrame then CreateSettings() settingsFrame:Hide() end
    settingsFrame:SetShown(not settingsFrame:IsShown())
end

-------------------------------------------------------------------------------
-- Slash-Befehle
-------------------------------------------------------------------------------

local function AhDiagnose()
    local function say(s) DEFAULT_CHAT_FRAME:AddMessage("   " .. s) end
    local function yn(v) return v and ("|cff00ff00" .. L.yes .. "|r") or ("|cffff4040" .. L.no .. "|r") end
    Print(L.ahDiag)
    for _, n in ipairs({ "AuctionHouseFrame", "C_AuctionHouse" }) do
        say(n .. ": " .. yn(_G[n]))
    end
    local numFn  = (C_AddOns and C_AddOns.GetNumAddOns) or GetNumAddOns
    local infoFn = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
    local loadFn = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    say("Blizzard_AuctionHouseUI: " .. yn(Safe(loadFn, "Blizzard_AuctionHouseUI")))
    for i = 1, (Safe(numFn) or 0) do
        local n = Safe(infoFn, i)
        if n and (n:lower():find("auction") or n:lower():find("ah")) then
            say("Addon: " .. n .. " (" .. L.loaded .. ": " .. yn(Safe(loadFn, n)) .. ")")
        end
    end
    local function dump(prefix, data)
        for k, v in pairs(data) do
            local vs = tostring(v)
            if type(v) == "table" then
                local parts = {}
                for k2, v2 in pairs(v) do parts[#parts + 1] = tostring(k2) .. "=" .. tostring(v2) end
                vs = "{" .. table.concat(parts, ", ") .. "}"
            end
            say(prefix .. "data." .. tostring(k) .. " = " .. vs:gsub("|", "||"))
        end
    end
    -- Sichtbare Listen und die Daten ihrer ersten Zeile
    if AuctionHouseFrame and AuctionHouseFrame:IsVisible() then
        local list = {}
        FindScrollBoxes(AuctionHouseFrame, list, 0)
        for _, sb in ipairs(list) do
            if sb:IsVisible() then
                say("|cffffd100" .. L.list .. ":|r " .. tostring((sb.GetDebugName and sb:GetDebugName()) or "?"))
                local row = (Safe(sb.GetFrames, sb) or {})[1]
                local data = row and RowData(row)
                if type(data) == "table" then
                    dump("    ", data)
                    say("    " .. L.priceDetected .. ": " .. tostring(RowUnitPrice(data)))
                else
                    say("    (" .. L.noRows .. ")")
                end
            end
        end
    end
    -- Fenster unter dem Mauszeiger samt Eltern (wie /fstack)
    local f = (GetMouseFoci and GetMouseFoci()[1]) or (GetMouseFocus and GetMouseFocus())
    if not f or f == WorldFrame then say("|cffffd100Tipp:|r " .. L.ahDiagTip) end
    local depth = 0
    while f and depth < 8 do
        local name = (f.GetDebugName and f:GetDebugName()) or (f.GetName and f:GetName()) or "?"
        say(string.rep("  ", depth) .. "|cffffd100" .. tostring(name) .. "|r")
        local data = f.GetElementData and Safe(f.GetElementData, f)
        if type(data) == "table" then dump(string.rep("  ", depth) .. "  ", data) end
        f = f.GetParent and f:GetParent()
        depth = depth + 1
    end
end

SLASH_RUNECLOTHHELPER1 = "/rch"
SLASH_RUNECLOTHHELPER2 = "/runecloth"
SLASH_RUNECLOTHHELPER3 = "/rc"
SlashCmdList.RUNECLOTHHELPER = function(input)
    local cmd = (input or ""):lower():match("^%s*(%S*)")
    if cmd == "" then
        ToggleWindow()
    elseif cmd == "config" or cmd == "settings" or cmd == "optionen" or cmd == "einstellungen" then
        ToggleSettings()
    elseif cmd == "stats" or cmd == "statistik" then
        ToggleStatsPage()
    elseif cmd == "test" then
        OnSystemMessage(WON_PREFIXES[#WON_PREFIXES] .. "|cffffffff|Hitem:14047::::::::60:::::|h[Runecloth]|h|rx86 for 4g 88s 48c", true)
    elseif cmd == "ah" then
        AhDiagnose()
    elseif cmd == "debug" then
        db.debug = not db.debug
        SetEventSpy(db.debug)
        Print(db.debug and L.debugOn or L.debugOff)
    else
        Print(L.helpTitle)
        for _, line in ipairs(L.helpLines) do DEFAULT_CHAT_FRAME:AddMessage("   " .. line) end
    end
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------

local frame = CreateFrame("Frame")
for _, ev in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "CHAT_MSG_SYSTEM",
                      "PLAYER_MONEY", "BAG_UPDATE", "MAIL_INBOX_UPDATE", "MAIL_SHOW", "MAIL_CLOSED",
                      "MERCHANT_SHOW", "MERCHANT_CLOSED", "GET_ITEM_INFO_RECEIVED" }) do
    frame:RegisterEvent(ev)
end
-- Berufe-Events heißen nicht in jedem Client gleich: unbekannte einfach überspringen
for _, ev in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_UPDATE",
                      "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED" }) do
    pcall(frame.RegisterEvent, frame, ev)
end
for _, ev in ipairs({ "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED" }) do
    if not pcall(frame.RegisterUnitEvent, frame, ev, "player") then
        pcall(frame.RegisterEvent, frame, ev)
    end
end

-- Ist dieser Zauber das Craften einer Heavy Runecloth Bandage?
local function IsBandageCraft(spellID)
    if IsSecret(spellID) or not spellID then return false end
    if spellID == BANDAGE_SPELL_ID then return true end
    local name = Safe((C_Spell and C_Spell.GetSpellName) or GetSpellInfo, spellID)
    local item = GetItemInfo(BANDAGE_ID)
    return name ~= nil and name == item
end

local lastBandageCast = 0
local loginHandled = false

-- Gespeicherte Daten laden, alte Versionen umstellen, Sprache wählen
local function InitDB()
    RuneclothHelperDB = RuneclothHelperDB or {}
    db = RuneclothHelperDB
    for k, v in pairs(defaults) do
        if db[k] == nil then db[k] = Copy(v) end
    end
    db.maxPrice, db.shown = nil, nil                 -- aus alten Versionen
    db.mail  = db.mail or {}
    db.stats = db.stats or {}
    db.stats.days     = db.stats.days or {}
    db.stats.sessions = db.stats.sessions or {}
    if type(db.total) ~= "table" or db.total.bought == nil then
        local old = type(db.total) == "table" and db.total or {}
        db.total = NewRec(time())
        db.total.bought, db.total.cost = old.count or 0, old.cost or 0
    end

    local lang = db.language
    if lang ~= "de" and lang ~= "en" then lang = GameLanguage() end
    local chosen, fallback = ns.locales[lang] or ns.locales.en, ns.locales.en
    setmetatable(L, { __index = function(_, k) return chosen[k] or fallback[k] or k end })

    -- Nach /reload läuft die letzte Session weiter; beim Einloggen startet eine neue
    curSession = db.stats.sessions[#db.stats.sessions]
    if not curSession then StartSession() end
end

frame:SetScript("OnEvent", function(_, event, arg1, arg2, arg3)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON_NAME then
            InitDB()
            HookModernAH()                           -- falls das AH-Addon schon geladen ist
        elseif arg1 == "Blizzard_AuctionHouseUI" then
            HookModernAH()
        end
    elseif not db then
        return
    elseif event == "PLAYER_LOGIN" then
        GetItemInfo(BANDAGE_ID)                      -- Namen und Händlerpreis vom Server anfordern
        GetItemInfo(RUNECLOTH_ID)
        HookChatFrames()
        if db.debug then SetEventSpy(true) end
        if MailFrame then MailFrame:HookScript("OnHide", OnMailClosed) end
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- arg1 = Einloggen, arg2 = /reload. Fehlen die Angaben: nach 10 min Pause neue Session.
        if not loginHandled then
            loginHandled = true
            local isLogin = arg1
            if arg1 == nil and arg2 == nil then
                isLogin = time() - (curSession.stop or 0) > 600
            end
            if isLogin or curSession.char ~= CharKey() then StartSession() end
        end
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
    elseif event == "BAG_UPDATE" then
        if merchantBandages then CheckMerchantSales() end
        if IsMailOpen() then MarkMailBusy() else QueueUpdate() end
    elseif event == "MERCHANT_SHOW" then
        merchantBandages = ItemCount(BANDAGE_ID)
        QueueUpdate()
    elseif event == "MERCHANT_CLOSED" then
        CheckMerchantSales()
        merchantBandages = nil
        QueueUpdate()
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
            if GetTime() - lastBandageCast > 15 and db.openOnCraft then ShowWindow() end
            lastBandageCast = GetTime()
            if crafting then crafting.lastCast = GetTime() end
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if arg1 == "player" and IsBandageCraft(arg3) then AddStats({ crafted = 1 }) end
    elseif event == "UNIT_SPELLCAST_INTERRUPTED" then
        if arg1 == "player" and crafting and IsBandageCraft(arg3) then EndCrafting() end
    else                                             -- PLAYER_MONEY, GET_ITEM_INFO_RECEIVED
        QueueUpdate()
    end
end)
