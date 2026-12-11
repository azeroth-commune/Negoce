-- Journal dans wow-ui-sim (tools/sim.sh test Negoce) : la fenêtre s'ouvre, un clic sur un objet montre son tracé.
local function outil(libelle)
    for _, r in ipairs(AzerothCommune.regroupes) do
        if r.nom == "Négoce" then for _, t in ipairs(r.outils) do if t.libelle == libelle then return t end end end
    end
end

local function ligneCliquable(f)
    for _, c in ipairs({ f:GetChildren() }) do
        if c.item and c:GetScript("OnMouseUp") then return c end
        local r = ligneCliquable(c)
        if r then return r end
    end
end

test("Journal : clic sur un objet → son tracé, sur tout l'historique", function()
    local garde = NegoceDB.ledger
    NegoceDB.ledger = {
        { t = time() - 10 * 86400, kind = "achat_marchand", id = 2589, qty = 4, money = -400 },
        { t = time() - 10 * 86400, kind = "mise_hv", id = 2589, qty = 4, money = -40, deposit = 40 },
        { t = time() - 2 * 86400, kind = "vente_hv", id = 2589, qty = 4, money = 990, deposit = 40 },
    }
    outil("Journal").ouvrir()
    local f = NegoceLedgerFrame
    assertTrue(f:IsShown())
    local ligne = ligneCliquable(f)
    assertNotNil(ligne)
    ligne:GetScript("OnMouseUp")(ligne, "LeftButton")
    local texte = f.status:GetText()
    print("tracé : " .. texte)
    assertTrue(texte:find("tout l'historique", 1, true) ~= nil)
    assertTrue(texte:find("1 mise(s) en vente pour 1 vente(s)", 1, true) ~= nil)
    f:Hide()
    NegoceDB.ledger = garde
end)

test("Journal : une fabrication s'affiche, son coût de revient au tracé", function()
    local garde = NegoceDB.ledger
    NegoceDB.ledger = {
        { t = time(), kind = "consommation", id = 2770, qty = 20, money = 200, own = 20, ownValue = 200, craft = 2840 },
        { t = time(), kind = "fabrication", id = 2840, qty = 10, money = -200, unit = 20 },
    }
    local f = NegoceLedgerFrame
    if f:IsShown() then f:Hide() end
    outil("Journal").ouvrir()
    local ligne = ligneCliquable(f)
    assertNotNil(ligne)
    ligne:GetScript("OnMouseUp")(ligne, "LeftButton")
    local texte = f.status:GetText()
    print("tracé : " .. texte)
    assertTrue(texte:find("tout l'historique", 1, true) ~= nil)
    f:Hide()
    NegoceDB.ledger = garde
end)

-- En-tête « Objet » du tableau montré, et nombre de lignes montrées (#37).
local function enTeteObjet(f)
    for _, c in ipairs({ f:GetChildren() }) do
        if type(c.text) == "table" and c.text.GetText and c:IsVisible() and c.text:GetText() == "Objet" then return c end
        local r = enTeteObjet(c)
        if r then return r end
    end
end
local function lignesMontrees(f, n)
    n = n or 0
    for _, c in ipairs({ f:GetChildren() }) do
        if c.item and c:IsVisible() then n = n + 1 end
        n = lignesMontrees(c, n)
    end
    return n
end

-- Asynchrone : le jeu (et le simulateur) signale un changement de taille (OnSizeChanged) à l'image suivante.
async_test("Journal agrandi : la colonne Objet s'élargit, plus de lignes (#37)", function(done)
    local garde = NegoceDB.ledger
    NegoceDB.ledger = {}
    for i = 1, 60 do NegoceDB.ledger[i] = { t = time() - i * 60, kind = "achat_marchand", id = 2589 + i, qty = 1, money = -10 } end
    local f = NegoceLedgerFrame
    if f:IsShown() then f:Hide() end
    outil("Journal").ouvrir()
    f.vues.Tabs[2]:Click() -- Opérations : une ligne par opération
    local w, h = f:GetSize()
    local larg, n = enTeteObjet(f):GetWidth(), lignesMontrees(f)
    f:SetSize(w + 200, h + 200)
    C_Timer.After(0.05, function()
        local larg2, n2 = enTeteObjet(f):GetWidth(), lignesMontrees(f)
        f:SetSize(w, h)
        f:Hide()
        NegoceDB.ledger = garde
        done(function()
            print(("Objet %d → %d px, %d → %d lignes"):format(larg, larg2, n, n2))
            assertEquals(math.floor(larg + 200 + 0.5), math.floor(larg2 + 0.5), "la colonne Objet prend la largeur gagnée")
            assertTrue(n2 >= n + 8, "plus haute : plus de lignes")
        end)
    end)
end)

-- Devant nous à la pose (#68) : la mise en vente porte les quantités moins chère et au même prix lues dans la recherche
-- présente ; sans recherche, rien. Recherche et objet bouchonnés le temps du test.
test("Journal : devant nous à la pose (#68)", function()
    local AH, garde = C_AuctionHouse, {}
    local bouchons = {
        GetNumCommoditySearchResults = function() return 3 end,
        GetCommoditySearchResultInfo = function(_, i) return ({ { unitPrice = 400, quantity = 7 }, { unitPrice = 500, quantity = 5 },
            { unitPrice = 600, quantity = 9 } })[i] end,
        GetItemKeyFromItem = function() return { itemID = 2589, itemLevel = 20, itemSuffix = 0 } end,
        GetItemKeyInfo = function() return { isEquipment = true } end,
        GetNumItemSearchResults = function(cle) return cle.itemLevel == 0 and 2 or 0 end, -- équipement : clé au niveau 0
        GetItemSearchResultInfo = function(_, i) return ({ { buyoutAmount = 900, quantity = 1 }, { buyoutAmount = 1000, quantity = 2 } })[i] end,
        CalculateCommodityDeposit = function() return 10 end,
    }
    for k, v in pairs(bouchons) do garde[k], AH[k] = AH[k], v end
    local gardeId, gardeLedger = C_Item.GetItemID, NegoceDB.ledger
    C_Item.GetItemID = function() return 2589 end
    NegoceDB.ledger = {}
    local function pose(f, ...)
        pcall(AH[f], ...) -- l'original peut refuser l'objet bouchonné ; le crochet du Journal passe quand même
        FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 4243)
        return NegoceDB.ledger[#NegoceDB.ledger]
    end
    local ok, err = pcall(function()
        local m = pose("PostCommodity", {}, 2, 10, 500)
        assertEquals("mise_hv", m.kind)
        assertEquals(7, m.devant, "marchandise : moins cher")
        assertEquals(5, m.memePrix, "marchandise : au même prix")
        m = pose("PostItem", {}, 2, 1, nil, 1000)
        assertEquals(1, m.devant, "objet : moins cher")
        assertEquals(2, m.memePrix, "objet : au même prix")
        AH.GetNumCommoditySearchResults = function() return 0 end
        m = pose("PostCommodity", {}, 2, 10, 500)
        assertEquals(nil, m.devant, "sans recherche : absent")
        assertEquals(nil, m.memePrix, "sans recherche : absent")
    end)
    for k, v in pairs(garde) do AH[k] = v end
    C_Item.GetItemID, NegoceDB.ledger = gardeId, gardeLedger
    assertTrue(ok, tostring(err))
end)

-- Courrier entre mes persos (Negoce#94) : une lettre confirmée par le jeu, vue par le crochet de SendMail du socle, est
-- inscrite au Journal avec l'or sortant ; une lettre qui échoue n'inscrit rien.
test("Journal : une lettre envoyée avec or et objet → courrier_envoye", function()
    local n = #(NegoceDB.ledger or {})
    local argent, item = GetSendMailMoney, GetSendMailItem
    GetSendMailMoney = function() return 10000 end
    GetSendMailItem = function(i) if i == 1 then return "Étoffe de lin", 2589, 134, 5, 1 end end
    local ok, err = pcall(SendMail, "Faelith", "or", "")
    GetSendMailMoney, GetSendMailItem = argent, item
    assert(ok, err)
    FireEvent("MAIL_SEND_SUCCESS")
    assertEquals(n + 1, #NegoceDB.ledger)
    local e = NegoceDB.ledger[#NegoceDB.ledger]
    assertEquals("courrier_envoye", e.kind)
    assertEquals(-10000, e.money)
    assertEquals("Faelith", e.dest)
    assertEquals(2589, e.objets[1].id); assertEquals(5, e.objets[1].count)
    assertNil(e.id)
end)

test("Journal : une lettre qui échoue n'est pas inscrite", function()
    local n = #(NegoceDB.ledger or {})
    local argent = GetSendMailMoney
    GetSendMailMoney = function() return 500 end
    local ok, err = pcall(SendMail, "Faelith", "or", "")
    GetSendMailMoney = argent
    assert(ok, err)
    FireEvent("MAIL_FAILED")
    assertEquals(n, #NegoceDB.ledger)
end)

test("Journal : la fenêtre s'ouvre avec des lignes de courrier", function()
    outil("Journal").ouvrir()
    assertTrue(NegoceLedgerFrame:IsShown())
    NegoceLedgerFrame:Hide()
end)

-- Repris par courrier (Negoce#103) : une lettre confirmée par le jeu, à un de mes persos (relevé par le socle), avec un objet
-- d'un lot ouvert de l'expéditeur, inscrit sa valeur à l'unité : le moins cher du scan (Cours), net de la part de l'HV.
test("Journal : une lettre à un de mes persos avec un objet de lot inscrit sa valeur à l'unité (repris)", function()
    local AC, moi, garde = AzerothCommuneTest, UnitGUID("player"), NegoceDB.ledger
    local fae = "Player-" .. moi:match("^Player%-(%d+)%-") .. "-0000FAE1"
    AC.remplir{ personnages = { [fae] = { nom = "Faelith Poudrelune" } }, cours = { [2589] = { min = 1000, qty = 40 } } }
    NegoceDB.ledger = { { t = time() - 60, who = moi, kind = "achat_hv", id = 2589, qty = 10, money = -5000, revente = 900, seance = 1 } }
    local item = GetSendMailItem
    GetSendMailItem = function(i) if i == 1 then return "Étoffe de lin", 2589, 134, 4, 1 end end
    local ok, err = pcall(SendMail, "Faelith Poudrelune", "pour toi", "")
    GetSendMailItem = item
    assert(ok, err)
    FireEvent("MAIL_SEND_SUCCESS")
    local e = NegoceDB.ledger[#NegoceDB.ledger]
    NegoceDB.ledger = garde
    assertEquals("courrier_envoye", e.kind)
    assertEquals(fae, e.pour, "à un de mes persos")
    assertEquals(4, e.objets[1].count)
    assertEquals(950, e.objets[1].valeur, "1 000 − 5 %")
end)

-- La mise qui en découle est vérifiée par check.lua (Lot.lua) ; ici, la commande et ce qu'elle écrit.
test("/negoce apport 50 : noté au Journal (50 po du mis de côté à la mise)", function()
    local garde = NegoceDB.ledger
    NegoceDB.ledger = {}
    SlashCmdList.NEGOCE("apport 50")
    local e = NegoceDB.ledger[#NegoceDB.ledger]
    assertEquals("apport", e.kind)
    assertEquals(500000, e.money)
    SlashCmdList.NEGOCE("apport -2,5")
    assertEquals(-25000, NegoceDB.ledger[#NegoceDB.ledger].money)
    NegoceDB.ledger = garde
end)
