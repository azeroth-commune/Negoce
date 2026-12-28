-- La carte des prix (28/12/2026) : lue du barème, ouverte d'un clic dans l'onglet Acheter ou par l'achat ouvert à l'HV.
-- Des objets que les autres tests n'utilisent pas : le Négoce garde en mémoire le prix lu à l'HV (ici, un faux).
local ID, AUTRE = 3182, 4338
local C = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"
local function signes(prix)
    local n = prix and 1 + math.floor(math.log(prix) / 0.005 + 0.5) or 0
    local a, b = math.floor(n / 62) + 1, n % 62 + 1
    return C:sub(a, a) .. C:sub(b, b)
end
-- 168 heures à 1 000, sauf la première (sans relevé) et la dernière.
local function avec(dernier, fn, cor)
    local avant, scan = NegoceDonnees, C_AuctionHouse.GetCommoditySearchResultInfo
    NegoceDonnees = { bareme = { t = time(), regle = {}, [ID] = { cor = cor, carte = "00" .. signes(1000):rep(166) .. signes(dernier) } } }
    local ok, err = pcall(fn)
    NegoceDonnees, C_AuctionHouse.GetCommoditySearchResultInfo = avant, scan
    if NegoceCartePrixFrame then NegoceCartePrixFrame:Hide() end
    if not ok then error(err, 0) end
end
local function clic(id)
    NegoceDB.surveillance = { { id = id, qte = 1, pour = UnitGUID("player"), ajout = time() } }
    FireEvent("AUCTION_HOUSE_CLOSED")
    FireEvent("AUCTION_HOUSE_SHOW")
    NegoceMarchandFrame.Tabs[1]:Click()
    for _, l in ipairs(NegoceMarchandFrame.lignes) do
        if l:IsShown() and l.ordre.soi and l.id == id then l.objet:GetScript("OnClick")(l.objet, "LeftButton") return end
    end
    error("pas de ligne pour " .. id)
end
local function verdict() return NegoceCartePrixFrame.verdict:GetText() end

test("Carte des prix : un clic sur une ligne d'Acheter l'ouvre, avec le conseil du prix du moment", function()
    local surv = NegoceDB.surveillance
    for _, x in ipairs({ { 700, "Achète" }, { 1000, "Achète, rien à attendre" }, { 1200, "Attends, si rien ne presse" }, { 1500, "Attends demain" } }) do
        avec(x[1], function()
            clic(ID)
            assertTrue(NegoceCartePrixFrame:IsShown(), "ouverte")
            assertEquals(x[2], verdict())
            local f = NegoceCartePrixFrame
            assertEquals(nil, f.cases[1].prix, "sans relevé")
            assertTrue(math.abs(f.cases[2].prix - 1000) <= 3 and math.abs(f.cases[168].prix - x[1]) <= 4, "prix relus à 0,3 % près")
            assertEquals(1000, math.floor(f.habitude / 10 + 0.5) * 10)
            assertEquals(math.floor(time() / 3600) * 3600, f.cases[168].t, "la dernière case : l'heure du barème")
            local _, _, _, x1, y1 = f.cases[168]:GetPoint(1)
            local _, _, _, x2, y2 = f.cases[144]:GetPoint(1) -- la même heure, la veille
            assertEquals(y1, y2); assertEquals(42, x1 - x2)
        end)
    end
    avec(1500, function() clic(ID); assertEquals("Prudence", verdict()) end, time() - 86400)
    avec(1000, function() clic(AUTRE); assertFalse(NegoceCartePrixFrame:IsShown(), "pas de relevés : pas de carte") end)
    NegoceDB.surveillance = surv
    FireEvent("AUCTION_HOUSE_CLOSED")
end)

test("Carte des prix : suit l'achat d'Auctionator, pas les recherches du Négoce, et se ferme avec lui", function()
    avec(1000, function()
        local vrai = AuctionatorBuyCommodityFrame
        local bouchonPile
        local a = CreateFrame("Frame", nil, UIParent)
        AuctionatorBuyCommodityFrame = a
        a:Show()
        a.expectedItemID = AUTRE
        C_AuctionHouse.GetCommoditySearchResultInfo = function(_, k)
            return ({ { unitPrice = 700, quantity = 1 }, { unitPrice = 1500, quantity = 500 } })[k] -- une unité bradée, puis le vrai prix
        end
        bouchonPile = C_Item.GetItemMaxStackSizeByID
        C_Item.GetItemMaxStackSizeByID = function() return 20 end
        FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", ID)
        assertFalse(NegoceCartePrixFrame:IsShown(), "un autre objet que celui qu'on regarde")
        a.expectedItemID = ID
        FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", ID)
        assertTrue(NegoceCartePrixFrame:IsShown())
        assertEquals("Attends demain", verdict(), "le prix de l'HV, pas le dernier relevé")
        NegoceCartePrixFrame:Hide()
        FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", ID)
        assertFalse(NegoceCartePrixFrame:IsShown(), "fermée à la main : elle le reste")
        a:Hide(); a:Show()
        FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", ID)
        assertTrue(NegoceCartePrixFrame:IsShown(), "l'achat rouvert : la carte aussi")
        a:Hide()
        assertFalse(NegoceCartePrixFrame:IsShown(), "fermée avec l'achat")
        AuctionatorBuyCommodityFrame, C_Item.GetItemMaxStackSizeByID = vrai, bouchonPile
    end)
end)
