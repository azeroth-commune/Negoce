-- Mode marchand dans wow-ui-sim (tools/sim.sh test Negoce), par la fenêtre seulement (Negoce#41, #42) : le simulateur
-- ouvre l'HV du jeu sur AUCTION_HOUSE_SHOW et la ferme sur AUCTION_HOUSE_CLOSED. Les données du socle : AC.remplir{ … }
-- (l'adapter de test du socle, AzerothCommune#128), remis en état avant chaque test.
local AC = AzerothCommuneTest
-- Le barème du disque (Donnees.lua) ne joue pas : chaque test pose le sien (achats).
if NegoceDonnees then NegoceDonnees.bareme = nil end
local B = {} -- bouchons posés par un test, levés à la fin
local function bouchon(t, k, v) B[#B + 1] = { t, k, t[k] }; t[k] = v end
local function lever() for i = #B, 1, -1 do B[i][1][B[i][2]] = B[i][3] end; B = {} end
local function ecouler(s) pcall(A_Admin.SetManualClock, GetTime()); A_Admin.AdvanceTime(s) end
-- Ouverte par hv(true), l'HV a oublié les réponses gardées d'avant (plus de 10 min) : chaque test part de zéro.
local function hv(ouverte)
    if ouverte then ecouler(601) end
    FireEvent(ouverte and "AUCTION_HOUSE_SHOW" or "AUCTION_HOUSE_CLOSED")
end
local function visible() return NegoceMarchandFrame ~= nil and NegoceMarchandFrame:IsShown() end

-- Ce que dit le chat pendant fn().
local function dits(fn)
    local t, vrai = {}, print
    print = function(...) t[#t + 1] = table.concat({ ... }, " ") end
    local ok, err = pcall(fn)
    print = vrai
    assertTrue(ok, tostring(err))
    return table.concat(t, "\n")
end

-- Le mode marchand sur ce perso (on) ou pas, quel que soit l'état de départ : /negoce marchand dit l'état.
local function mode(on)
    local d = dits(function() SlashCmdList.NEGOCE("marchand") end)
    if (d:find("marchand activé", 1, true) ~= nil) ~= on then d = dits(function() SlashCmdList.NEGOCE("marchand") end) end
    return d
end

-- « Coller la séance », la ligne dans le champ, Accepter ; renvoie ce que dit le chat.
local function coller(ligne)
    return dits(function()
        NegoceMarchandFrame.coller:Click()
        local d = StaticPopup_FindVisible("NEGOCE_COLLER")
        assertNotNil(d, "le champ de collage s'ouvre")
        local box = d.GetEditBox and d:GetEditBox() or d.editBox
        box:SetText(ligne)
        StaticPopup_OnClick(d, 1)
    end)
end

-- Les ordres d'achat viennent du barème et du scan du socle (Ordres.lua, Negoce#113) : achats("id:qté:prix max:revente,…")
-- (ou une ligne « … A=… ») pose un barème et un scan dont le calcul rend ces ordres-là (scan à 1 pc, autant que la quantité ;
-- la revente doit porter le gain mini de 20 pa), une mise large (l'arrêté ; lui et NegoceDonnees rendus par lever()) et une séance neuve (time() ne
-- suit pas l'horloge avancée des tests : chacune une seconde avant la précédente, jamais la même). "" : plus aucun ordre.
local seances = 0
local function achats(liste)
    liste = liste:match("A=([%d:,]*)") or liste
    seances = seances + 1
    local b, cours = { t = time(), regle = {} }, {}
    for id, q, pm, rv in liste:gmatch("(%d+):(%d+):(%d+):(%d+)") do
        id, q = tonumber(id), tonumber(q)
        b[id] = { pm = tonumber(pm), rv = tonumber(rv), pd = q, d = q }
        cours[id] = { min = 1, qty = q, tiers = { { price = 1, qty = q } } }
    end
    local d = {} -- une copie : le Donnees.lua du disque n'est pas touché
    for k, v in pairs(NegoceDonnees or {}) do d[k] = v end
    d.bareme = b
    bouchon(_G, "NegoceDonnees", d)
    AC.remplir{ cours = cours }
    if NegoceDB.arrete == nil or NegoceDB.arrete.mise ~= 10000000 then
        bouchon(NegoceDB, "arrete", { mise = 10000000, cote = 0, envoye = 0 })
    end
    NegoceDB.marchand[UnitGUID("player")].seance = time() - seances
    hv(false); hv(true) -- comme en jeu : les ordres sont là à l'ouverture de l'HV, et recherchés
end

-- Les lignes d'ordre montrées, dans l'ordre.
local function lignes()
    local t = {}
    for _, l in ipairs(NegoceMarchandFrame.lignes) do if l:IsShown() then t[#t + 1] = l end end
    return t
end
local function bouton(id)
    for _, l in ipairs(lignes()) do if l.id == id then return l.bouton end end
end
local function ligne(id)
    for _, l in ipairs(lignes()) do if l.id == id then return l end end
end

test("sans mode marchand, l'HV ouvre la fenêtre sur la Surveillance seule (#83)", function()
    mode(false)
    hv(true)
    assertTrue(AuctionHouseFrame:IsShown(), "l'HV du jeu est ouverte")
    assertTrue(visible(), "la fenêtre, pour la Surveillance")
    local f = NegoceMarchandFrame
    assertTrue(not f.Tabs[1]:IsShown() and not f.Tabs[2]:IsShown(), "ni Lots en cours ni Séance")
    assertTrue(f.Tabs[3]:IsShown(), "l'onglet Surveillance")
    assertTrue(f.vueSurv:IsShown() and not f.vueLots:IsShown() and not f.vueSeance:IsShown())
    assertTrue(not f.coller:IsShown() and not f.reglage:IsShown(), "pas les boutons de la séance")
    hv(false)
    assertTrue(not visible(), "fermée avec l'HV")
end)

test("/negoce marchand : la fenêtre s'ouvre avec l'HV, à sa droite ; retapée, elle n'y est plus", function()
    local d = mode(true)
    assertTrue(d:find("perso de négoce", 1, true) ~= nil, d)
    hv(true)
    assertTrue(visible(), "ouverte avec l'HV")
    assertEquals(math.floor(AuctionHouseFrame:GetRight() + 0.5), math.floor(NegoceMarchandFrame:GetLeft() + 0.5) - 4)
    assertTrue(NegoceMarchandFrame.compte:IsShown() and NegoceMarchandFrame.compte:GetText():find("Dispo", 1, true) ~= nil, "le compte de la mise")
    hv(false)
    assertTrue(not visible(), "fermée avec l'HV")
    d = mode(false)
    assertTrue(d:find("désactivé", 1, true) ~= nil, d)
    hv(true)
    assertTrue(not NegoceMarchandFrame.Tabs[1]:IsShown(), "plus que la Surveillance")
    mode(true) -- HV ouverte : les onglets du marchand apparaissent tout de suite
    assertTrue(NegoceMarchandFrame.Tabs[1]:IsShown(), "le mode activé HV ouverte montre les lots")
    mode(false)
    assertTrue(not NegoceMarchandFrame.Tabs[1]:IsShown(), "le mode retiré HV ouverte les cache")
    assertTrue(NegoceMarchandFrame.vueSurv:IsShown(), "et revient à la Surveillance")
    hv(false)
end)

test("la case des options règle le même mode", function()
    mode(false)
    assertNotNil(NegoceCaseMarchand, "case sur la page Négoce des options")
    assertTrue(not NegoceCaseMarchand:GetChecked())
    NegoceCaseMarchand:Click()
    hv(true)
    assertTrue(visible() and NegoceMarchandFrame.Tabs[1]:IsShown(), "case cochée : le mode marchand à l'HV")
    hv(false)
    mode(false)
    assertTrue(not NegoceCaseMarchand:GetChecked(), "/negoce marchand décoche la case")
end)

test("Resynchroniser (#115) : les écarts sur le bouton des options ; un clic, l'arrêté neuf, plus de lot", function()
    mode(false)
    NegoceCaseMarchand:Click() -- la case met le bouton à jour
    assertNotNil(NegoceResynchroniser, "bouton sur la page Négoce des options")
    local moi, avant, arrete = UnitGUID("player"), NegoceDB.ledger, NegoceDB.arrete
    -- un lot ouvert de 5 que le perso n'a pas : un écart
    NegoceDB.ledger = { { t = time() - 60, who = moi, kind = "achat_hv", id = 2589, qty = 5, money = -50, revente = 20, seance = 1 } }
    NegoceDB.arrete = { mise = 1000, cote = 0, envoye = 0 }
    NegoceCaseMarchand:Click(); NegoceCaseMarchand:Click()
    assertEquals("Resynchroniser (1 écart)", NegoceResynchroniser:GetText())
    local d = dits(function()
        NegoceResynchroniser:Click()
        local p = StaticPopup_FindVisible("NEGOCE_RESYNCHRONISER")
        assertNotNil(p, "confirmation")
        StaticPopup_OnClick(p, 1)
    end)
    assertTrue(d:find("resynchronisé", 1, true) ~= nil, d)
    assertNotNil(NegoceDB.arrete.apres, "arrêté neuf")
    assertEquals("Resynchroniser (0 écart)", NegoceResynchroniser:GetText())
    NegoceDB.ledger, NegoceDB.arrete = avant, arrete
    mode(false)
end)

test("une ligne collée : une ligne par ordre ; une ligne invalide est refusée, la liste gardée", function()
    mode(true)
    hv(true)
    coller("NEGOCE2 V=2589:20:150,2592:5:30000")
    local l = lignes()
    assertEquals(2, #l)
    assertEquals(2589, l[1].id)
    assertEquals("20", l[1].qte:GetText())
    assertEquals(AzerothCommune.ArgentCourt(150), l[1].prix:GetText())
    assertTrue(NegoceMarchandFrame.titreV:IsShown() and not NegoceMarchandFrame.titreA:IsShown(), "titre Ventes seul")
    assertEquals(2592, l[2].id)
    for _, mauvaise in ipairs({ "NEGOCE0 V=2589:1:1", "n'importe quoi", "NEGOCE2 V=2589:0:150", "NEGOCE2 V=2589:3",
        "NEGOCE2 V=2589:1:1 A=1:1", "NEGOCE2 A=1:1:1 A=2:2:2", "NEGOCE2 X=1:1:1" }) do
        local d = coller(mauvaise)
        assertTrue(d:find("refusée", 1, true) ~= nil, mauvaise .. " → " .. d)
        assertEquals(2, #lignes(), "liste gardée après " .. mauvaise)
    end
    hv(false)
    hv(true)
    assertEquals(2, #lignes(), "la liste reste d'une ouverture à l'autre")
    coller("NEGOCE2 V=2771:7:90")
    assertEquals(1, #lignes(), "une nouvelle ligne remplace la liste")
    hv(false)
    mode(false)
end)

local function ids() local t = {}; for _, l in ipairs(lignes()) do t[#t + 1] = l.id end; return table.concat(t, ",") end

test("une seule liste, ventes en haut, achats en bas ; les achats viennent du barème, une ligne A= n'y touche plus (#113)", function()
    mode(true)
    hv(true)
    coller("NEGOCE2 V=2589:20:150")
    achats("2771:7:90:1800,2592:3:30000:60000")
    local f, l = NegoceMarchandFrame, lignes()
    assertEquals(3, #l)
    assertEquals(2589, l[1].id, "ventes puis achats")
    assertTrue(f.titreV:GetTop() > l[1]:GetTop() - 1 and l[1]:GetTop() > f.titreA:GetTop() and f.titreA:GetTop() > l[2]:GetTop() - 1,
        "titre Ventes, la vente, titre Achats, les achats")
    assertEquals("7", ligne(2771).qte:GetText())
    assertEquals(AzerothCommune.ArgentCourt(90), ligne(2771).prix:GetText(), "le prix max")
    assertEquals("Prix max", f.titreA.prix:GetText())
    assertEquals("Plancher", f.titreV.prix:GetText())
    -- l'offre des ventes (#109) : la même jauge que les lots (repli texte sans étiage) ; rien pour un achat
    assertEquals("Offre", f.titreV.offre:GetText())
    local etiage = NegoceDonnees.etiage
    NegoceDonnees.etiage = nil -- sans étiage (le vrai Donnees.lua en a un pour 2589) : le repli texte
    NegoceDB.offre = { [2589] = { { t = time() - 3600, q = 40 }, { t = time(), q = 20 } } }
    FireEvent("BAG_UPDATE_DELAYED")
    local vente, achat = lignes()[1].offre:GetText(), ligne(2771).offre:GetText()
    NegoceDB.offre, NegoceDonnees.etiage = nil, etiage
    assertEquals("20 |cff40ff40-50 %|r", vente, "vente : l'offre")
    assertEquals("", achat, "achat : pas de jauge")
    coller("NEGOCE2 V=4306:2:50")
    assertEquals(4306, lignes()[1].id)
    assertEquals(3, #lignes(), "les achats gardés")
    coller("NEGOCE2 S=1796500000 A=2318:4:100:200")
    assertEquals(3, #lignes(), "une ligne A= collée ne touche plus aux achats")
    assertNil(ligne(2318))
    achats("")
    assertEquals("4306", ids(), "rien sous le prix max : plus d'achat, les ventes gardées")
    assertTrue(not f.titreA:IsShown(), "section Achats vide : cachée")
    coller("NEGOCE2 V=")
    assertEquals(0, #lignes())
    assertTrue(f.vide:IsShown() and not f.titreV:IsShown() and not f.titreA:IsShown(), "tout vide : le texte seul")
    hv(false)
    mode(false)
    lever()
end)

test("achat : l'objet se comporte comme un objet du jeu, le bouton est grisé", function()
    mode(true)
    hv(true)
    achats("2771:7:90:1800")
    local l = lignes()[1]
    l.objet:GetScript("OnEnter")(l.objet)
    local bulle = {}
    for i = 1, GameTooltip:NumLines() do bulle[#bulle + 1] = _G["GameTooltipTextLeft" .. i]:GetText() or "" end
    GameTooltip:Hide()
    bulle = table.concat(bulle, "\n")
    assertTrue(bulle:find("7 à acheter", 1, true) ~= nil, bulle)
    assertTrue(bulle:find("Revente", 1, true) ~= nil and bulle:find("gain estimé", 1, true) ~= nil, bulle)
    assertTrue(l.objet:GetScript("OnClick") ~= nil, "clics du jeu (Maj+clic = lien)")
    assertTrue(not l.bouton:IsEnabled(), "pas encore d'achat")
    hv(false)
    mode(false)
    lever()
end)

test("l'âge du barème sur l'onglet Séance, rouge au-delà de 2 h (#113)", function()
    mode(true)
    hv(true)
    achats("2771:7:90:1800")
    local onglet = NegoceMarchandFrame.Tabs[2]
    assertEquals("Séance 0 min", onglet:GetText())
    NegoceDonnees.bareme.t = time() - 3 * 3600
    FireEvent("BAG_UPDATE_DELAYED")
    assertEquals("Séance |cffff4040" .. "3 h|r", onglet:GetText(), "plus de 2 h : rouge")
    NegoceDonnees.bareme = nil
    FireEvent("BAG_UPDATE_DELAYED")
    assertEquals(0, #lignes(), "sans barème : pas d'ordre d'achat")
    assertTrue(onglet:GetText():find("sans barème", 1, true) ~= nil, onglet:GetText())
    hv(false)
    mode(false)
    lever()
end)

test("⚙ → Vider la liste vide les ventes, pas les achats du barème", function()
    mode(true)
    hv(true)
    coller("NEGOCE2 V=2589:20:150")
    achats("2771:7:90:1800")
    assertEquals(2, #lignes())
    local dd = NegoceMarchandFrame.reglage
    dd:GenerateMenu()
    local vider
    for _, e in dd:GetMenuDescription():EnumerateElementDescriptions() do
        if MenuUtil.GetElementText(e) == "Vider la liste" then vider = e end
    end
    assertNotNil(vider, "« Vider la liste » dans le menu ⚙")
    dd:Pick(vider, MenuInputContext.MouseButton, "LeftButton")
    assertEquals("2771", ids())
    achats("")
    assertTrue(NegoceMarchandFrame.vide:IsShown(), "le texte de la liste vide")
    hv(false)
    mode(false)
    lever()
end)

---------------------------------------------------------------------------------------------------
-- Prix et mise en vente en un clic (#42) : sacs, statut marchandise, recherches et réponses de l'HV simulés ici.

-- Chaque appel de mise en vente, noté (hooksecurefunc : le crochet du Journal reste en place).
local poses = {}
hooksecurefunc(C_AuctionHouse, "PostCommodity", function(loc, duree, q, prix) poses[#poses + 1] = { "PostCommodity", loc, duree, q, prix } end)
hooksecurefunc(C_AuctionHouse, "PostItem", function(loc, duree, q, mise, rachat) poses[#poses + 1] = { "PostItem", loc, duree, q, rachat } end)

-- sac = { { id, quantité }, … } : une pile par objet dans le sac 0 ; marchandises = { [id] = true } (le reste se vend à l'unité) ;
-- equipement = { [id] = true }. requetes : les objets recherchés dans l'ordre ; comment[id] : « recherche » ou « vente »
-- (SendSellSearchQuery) ; cles[id] : la clé envoyée (celle de l'objet des sacs porte itemLevel = 7).
local requetes, comment, cles
local liste -- les objets de la liste de l'HV du jeu (SearchForItemKeys), la dernière fois
local function monde(sac, marchandises, equipement)
    equipement = equipement or {}
    local cases = {}
    for i, s in ipairs(sac) do cases[i] = { itemID = s[1], stackCount = s[2] } end
    local function idDe(loc) local _, slot = loc:GetBagAndSlot() return cases[slot] and cases[slot].itemID end
    bouchon(C_Container, "GetContainerNumSlots", function(bag) return bag == 0 and #cases or 0 end)
    bouchon(C_Container, "GetContainerItemInfo", function(bag, slot) return bag == 0 and cases[slot] or nil end)
    bouchon(C_AuctionHouse, "GetItemCommodityStatus", function(loc)
        return marchandises[idDe(loc)] and Enum.ItemCommodityStatus.Commodity or Enum.ItemCommodityStatus.Item
    end)
    bouchon(C_Item, "GetItemID", function(loc) return type(loc) == "table" and loc.GetBagAndSlot and idDe(loc) or loc end)
    bouchon(C_AuctionHouse, "CalculateCommodityDeposit", function(_, _, q) return 12 * q end)
    bouchon(C_AuctionHouse, "CalculateItemDeposit", function() return 40 end)
    bouchon(C_AuctionHouse, "IsThrottledMessageSystemReady", function() return true end)
    bouchon(C_AuctionHouse, "GetItemKeyFromItem", function(loc) return { itemID = idDe(loc), itemLevel = 7, itemSuffix = 0, battlePetSpeciesID = 0 } end)
    bouchon(C_AuctionHouse, "GetItemKeyInfo", function(k) return { itemID = k.itemID, isEquipment = equipement[k.itemID] or false } end)
    requetes, comment, cles = {}, {}, {}
    local function noter(mode) return function(cle) requetes[#requetes + 1] = cle.itemID; comment[cle.itemID], cles[cle.itemID] = mode, cle end end
    bouchon(C_AuctionHouse, "SendSearchQuery", noter("recherche"))
    bouchon(C_AuctionHouse, "SendSellSearchQuery", noter("vente"))
    liste = nil
    bouchon(C_AuctionHouse, "SearchForItemKeys", function(k) liste = {}; for _, c in ipairs(k) do liste[#liste + 1] = c.itemID end end)
    poses = {}
    -- Ce que renvoient les deux appels de mise en vente (needsConfirmation) : non, sauf si un test le change (confirmer()).
    for _, nom in ipairs({ "PostCommodity", "PostItem" }) do
        local avant = C_AuctionHouse[nom] -- avec le crochet du Journal et le nôtre
        bouchon(C_AuctionHouse, nom, function(...) avant(...) return false end)
    end
end
-- La pose demande une confirmation (avertissement de maintenance) ; les confirmations, notées.
local confirmations
local function confirmer()
    local avant = C_AuctionHouse.PostCommodity
    bouchon(C_AuctionHouse, "PostCommodity", function(...) avant(...) return true end)
    confirmations = {}
    bouchon(C_AuctionHouse, "ConfirmPostCommodity", function(...) confirmations[#confirmations + 1] = { "ConfirmPostCommodity", ... } end)
    bouchon(C_AuctionHouse, "ConfirmPostItem", function(...) confirmations[#confirmations + 1] = { "ConfirmPostItem", ... } end)
end
local function pret() FireEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") end -- le jeu accepte la recherche suivante

-- La réponse de l'HV à la recherche d'un objet : annonces = { { prix unitaire, quantité, à moi }, … }.
local function reponseMarchandise(id, annonces)
    bouchon(C_AuctionHouse, "GetNumCommoditySearchResults", function(i) return i == id and #annonces or 0 end)
    bouchon(C_AuctionHouse, "GetCommoditySearchResultInfo", function(i, k)
        local a = i == id and annonces[k]
        return a and { itemID = id, unitPrice = a[1], quantity = a[2], containsOwnerItem = a[3] or false, numOwnerItems = a[3] and a[2] or 0 }
    end)
    FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id)
end
local function reponseObjet(id, annonces)
    bouchon(C_AuctionHouse, "GetNumItemSearchResults", function(k) return k.itemID == id and #annonces or 0 end)
    bouchon(C_AuctionHouse, "GetItemSearchResultInfo", function(k, i)
        local a = k.itemID == id and annonces[i]
        return a and { itemKey = k, buyoutAmount = a[1], quantity = a[2], containsOwnerItem = a[3] or false, auctionID = a[4] or 1000 + i }
    end)
    FireEvent("ITEM_SEARCH_RESULTS_UPDATED", C_AuctionHouse.MakeItemKey(id))
end

local P = AzerothCommune.Argent

local A, B_, C, D, E, F, G = 2589, 2592, 2771, 4306, 2318, 5000, 2319
-- Donnees.lua (plafonds, #74) : celui du disque ne joue pas dans les tests ; donnees = ceux du test.
local DONNEES = NegoceDonnees
local function preparer(donnees)
    NegoceDonnees = donnees
    mode(true)
    monde({ { A, 20 }, { B_, 10 }, { C, 3 }, { D, 3 }, { E, 10 }, { G, 4 } }, { [A] = true, [B_] = true, [E] = true, [G] = true }, { [D] = true })
    hv(true)
    coller(("NEGOCE2 V=%d:6:100,%d:5:300,%d:3:50,%d:3:50,%d:4:100,%d:2:100,%d:9:100 A="):format(A, B_, C, D, E, F, G))
    assertEquals(0, #requetes, "d'abord la liste de l'HV filtrée sur nos objets")
    assertEquals(table.concat({ A, B_, C, D, E, F, G }, ","), table.concat(liste or {}, ","), "la liste : nos 7 ordres")
    FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") -- la liste est montrée : les recherches objet par objet
end
local function finir() hv(false); mode(false); lever(); NegoceDonnees = DONNEES end

test("recherches une à une, puis le prix et l'état sur chaque bouton", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        preparer()
        assertEquals(1, #requetes, "une recherche à la fois")
        assertEquals(A, requetes[1])
        assertEquals("Recherche...", bouton(A):GetText())
        assertTrue(not bouton(A):IsEnabled(), "pas de prix : pas de pose")
        reponseMarchandise(A, { { 120, 50 }, { 130, 10 } })         -- moins cher au-dessus du plancher : aligné
        assertEquals(B_, requetes[2], "la suivante après la réponse")
        reponseMarchandise(B_, { { 250, 40 } })                     -- sous le plancher : au plancher, au-dessus
        reponseObjet(C, { { 80, 1, true }, { 90, 1 } })             -- l'annonce la moins chère est à moi : pas de coupe
        reponseObjet(D, { { 80, 17 }, { 95, 1 } })                  -- à l'unité : 1 pc dessous (80 = prix d'une, 17 en vente)
        reponseMarchandise(E, {})                                   -- personne : le plancher
        reponseMarchandise(G, { { 150, 5 } })                       -- 4 dans les sacs pour 9 : plafonné
        assertEquals(table.concat({ A, B_, C, D, E, G }, ","), table.concat(requetes, ","), "F, absent des sacs, n'est pas cherché")
        -- Comme l'HV du jeu : marchandise par son id ; à l'unité par la clé de l'objet des sacs, l'équipement par la recherche de vente.
        assertEquals("recherche", comment[A])
        assertEquals("recherche", comment[C])
        assertEquals(7, cles[C].itemLevel, "la clé de l'objet des sacs")
        assertEquals("vente", comment[D])
        assertEquals(0, cles[D].itemLevel, "équipement : sans niveau d'objet, comme le jeu")
        assertEquals("Poser 6 × " .. P(120), bouton(A):GetText())
        assertEquals("Poser 5 × " .. P(300) .. " (au-dessus)", bouton(B_):GetText())
        assertEquals("Poser 1 / 3 à " .. P(80), bouton(C):GetText())
        assertEquals("Poser 1 / 3 à " .. P(79), bouton(D):GetText())
        assertEquals("Poser 4 × " .. P(100), bouton(E):GetText())
        assertEquals("pas dans les sacs", bouton(F):GetText())
        assertTrue(not bouton(F):IsEnabled(), "absent des sacs : grisé")
        assertEquals("Poser 4 × " .. P(150) .. " (sacs)", bouton(G):GetText())
        assertTrue(bouton(A):IsEnabled())
        -- Le dépôt dans la bulle du bouton.
        bouton(A):GetScript("OnEnter")(bouton(A))
        local bulle = {}
        for i = 1, GameTooltip:NumLines() do bulle[#bulle + 1] = _G["GameTooltipTextLeft" .. i]:GetText() or "" end
        GameTooltip:Hide()
        bulle = table.concat(bulle, "\n")
        assertTrue(bulle:find("Dépôt (24 h) : " .. P(72), 1, true) ~= nil, bulle)
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("HV fermée puis rouverte : les prix sont là tout de suite, puis remplacés par les recherches relancées", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        preparer()
        reponseMarchandise(A, { { 120, 50 } })
        assertEquals("Poser 6 × " .. P(120), bouton(A):GetText())
        FireEvent("AUCTION_HOUSE_CLOSED")
        FireEvent("AUCTION_HOUSE_SHOW")
        assertEquals("Poser 6 × " .. P(120), bouton(A):GetText(), "le prix gardé, sans attendre")
        FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        assertEquals(A, requetes[#requetes], "la recherche relancée")
        reponseMarchandise(A, { { 110, 50 } })
        assertEquals("Poser 6 × " .. P(110), bouton(A):GetText(), "remplacé par la nouvelle réponse")
        FireEvent("AUCTION_HOUSE_CLOSED")
        ecouler(601)
        FireEvent("AUCTION_HOUSE_SHOW")
        assertEquals("Recherche...", bouton(A):GetText(), "plus de 10 min : oublié")
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

-- Plafond (#74) : prix posé = max(plancher, min(moins cher aligné, plafond)) ; plafond de Donnees.lua, sinon 3 × plancher.
test("plafond : aligné dessous, au plafond dessus, 3 × plancher sans données, jamais sous le plancher", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        preparer({ t = 0, plafond = { [A] = 200, [B_] = 400, [G] = 50 } })
        reponseMarchandise(A, { { 150, 50 } })                      -- sous le plafond (200) : aligné
        reponseMarchandise(B_, { { 900, 1 } })                      -- annonce isolée au-dessus du plafond (400) : au plafond
        reponseObjet(C, { { 30, 1 } })                              -- marché sous le plancher (50) : au plancher, au-dessus
        reponseObjet(D, { { 80, 17 } })                             -- sans données, sous 3 × plancher (300) : 1 pc dessous
        reponseMarchandise(E, { { 500, 3 } })                       -- sans données : 3 × plancher (100) = 300
        reponseMarchandise(G, { { 900, 5 } })                       -- plafond (50) sous le plancher (100) : le plancher
        assertEquals("Poser 6 × " .. P(150), bouton(A):GetText())
        assertEquals("Poser 5 × " .. P(400), bouton(B_):GetText())
        assertEquals("Poser 1 / 3 à " .. P(50) .. " (au-dessus)", bouton(C):GetText())
        assertEquals("Poser 1 / 3 à " .. P(79), bouton(D):GetText())
        assertEquals("Poser 4 × " .. P(300), bouton(E):GetText())
        assertEquals("Poser 4 × " .. P(100) .. " (sacs)", bouton(G):GetText())
        local function bulle(id)
            bouton(id):GetScript("OnEnter")(bouton(id))
            local t = {}
            for i = 1, GameTooltip:NumLines() do t[#t + 1] = _G["GameTooltipTextLeft" .. i]:GetText() or "" end
            GameTooltip:Hide()
            return table.concat(t, "\n")
        end
        local b = bulle(B_)
        assertTrue(b:find("Moins cher hors marché : posé à " .. P(400), 1, true) ~= nil, b)
        b = bulle(A)
        assertTrue(b:find("hors marché", 1, true) == nil, b)
        b = bulle(C)
        assertTrue(b:find("sous le plancher", 1, true) ~= nil and b:find("hors marché", 1, true) == nil, b)
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

-- La découpe (PRD #67) : Donnees.lua donne la taille des annonces et l'écart au moins cher ; le clic pose cette taille, à
-- cet écart du moins cher vu maintenant, jamais sous le plancher ; un objet sans découpe pose tout.
test("découpe : le clic pose la taille conseillée à l'écart conseillé, jamais sous le plancher", function()
    local ok, err = pcall(function()
        preparer({ decoupe = { [A] = { q = 4, e = -3 }, [B_] = { q = 2, e = -10 } } })
        reponseMarchandise(A, { { 120, 50 } })
        assertEquals("Poser 4 × " .. P(116) .. " (découpe)", bouton(A):GetText(), "4 sur les 6 à poser, 3 % sous le moins cher")
        bouton(A):Click()
        assertEquals(4, poses[1][4])
        assertEquals(116, poses[1][5], "120 − 3 % = 116,4 → 116")
        FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 1); pret()
        reponseMarchandise(A, { { 116, 4, true }, { 120, 50 } })
        assertTrue(bouton(A):GetText():find("attend : 4 en vente", 1, true) ~= nil, "échelonner : pas de 2e annonce tant que la 1re est là, " .. bouton(A):GetText())
        reponseMarchandise(A, { { 116, 1, true }, { 120, 50 } })
        assertTrue(bouton(A):GetText():find("Poser 2 ×", 1, true) ~= nil, "3 partis : place pour 3, il en reste 2 à poser, " .. bouton(A):GetText())
        reponseMarchandise(B_, { { 310, 50 } })
        bouton(B_):Click()
        assertEquals(2, poses[2][4])
        assertEquals(300, poses[2][5], "310 − 10 % = 279 < plancher 300 : au plancher")
    end)
    finir()
    if not ok then error(err) end
end)

test("clic : un seul PostCommodity (quantité, prix, 24 h), puis fait et au Journal", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        preparer()
        reponseMarchandise(A, { { 120, 50 } })
        local n = #(NegoceDB.ledger or {})
        bouton(A):Click()
        assertEquals(1, #poses, "un clic, un appel")
        local p = poses[1]
        assertEquals("PostCommodity", p[1])
        assertEquals(3, p[3], "24 h (durée 3 de Forever)")
        assertEquals(6, p[4])
        assertEquals(120, p[5])
        assertEquals(A, C_Item.GetItemID(p[2]), "l'objet pris dans les sacs")
        assertTrue(not bouton(A):IsEnabled(), "en attente de la pose")
        assertEquals(n, #NegoceDB.ledger, "au Journal seulement une fois créée par le jeu (#44)")
        FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 1)
        local e = NegoceDB.ledger[#NegoceDB.ledger]
        assertEquals(n + 1, #NegoceDB.ledger)
        assertEquals("mise_hv", e.kind)
        assertEquals(A, e.id)
        assertEquals(72, e.deposit)
        pret()
        assertEquals(A, requetes[#requetes], "l'objet recherché à nouveau")
        assertEquals("0 / 6", ligne(A).qte:GetText())
        assertEquals("fait", bouton(A):GetText():sub(1, 4))
        assertTrue(not bouton(A):IsEnabled())
        bouton(A):Click()
        assertEquals(1, #poses, "fait : plus rien à poser")
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("à l'unité : un clic pose un exemplaire, 1 / N descend", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        preparer()
        reponseMarchandise(A, {}); reponseMarchandise(B_, {}); reponseObjet(C, {})
        reponseObjet(D, { { 80, 1 } })
        bouton(D):Click()
        assertEquals(1, #poses)
        assertEquals("PostItem", poses[1][1])
        assertEquals(3, poses[1][3])
        assertEquals(1, poses[1][4])
        assertEquals(79, poses[1][5])
        FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 2)
        pret()
        assertEquals(D, requetes[#requetes])
        reponseObjet(D, { { 79, 1, true }, { 80, 1 } }) -- notre annonce est la moins chère : pas de coupe
        assertEquals("Poser 1 / 2 à " .. P(79), bouton(D):GetText())
        assertEquals("2 / 3", ligne(D).qte:GetText())
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

-- Devant nous à la pose (#68) : le jeu ne garde que la dernière recherche ; le mode marchand, la sienne par objet.
test("à l'unité : la pose relève devant nous dans la réponse gardée, même après une autre recherche", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil
        preparer()
        reponseMarchandise(A, {}); reponseMarchandise(B_, {})
        reponseObjet(D, { { 80, 1 }, { 90, 2 } })
        reponseObjet(C, { { 40, 1 } }) -- la dernière recherche du jeu porte maintenant sur un autre objet
        bouton(D):Click()
        FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 3)
        local m = NegoceDB.ledger[#NegoceDB.ledger]
        assertEquals("mise_hv", m.kind)
        assertEquals(0, m.devant, "1 pc sous le moins cher : personne devant")
        assertEquals(0, m.memePrix)
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("maintenance : la pose demande une confirmation, le clic suivant confirme (un clic, un appel)", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        preparer()
        confirmer()
        reponseMarchandise(A, { { 120, 50 } })
        local n = #NegoceDB.ledger
        bouton(A):Click()
        FireEvent("AUCTION_HOUSE_POST_WARNING")
        assertEquals(1, #poses)
        assertEquals("Confirmer (maintenance)", bouton(A):GetText())
        assertTrue(bouton(A):IsEnabled(), "le bouton attend le clic de confirmation")
        assertEquals(0, #confirmations, "rien de confirmé sans clic")
        bouton(A):Click()
        assertEquals(1, #poses, "la confirmation ne repose pas")
        assertEquals(1, #confirmations)
        local c = confirmations[1]
        assertEquals("ConfirmPostCommodity", c[1])
        assertEquals(A, C_Item.GetItemID(c[2]))
        assertEquals(3, c[3])
        assertEquals(6, c[4])
        assertEquals(120, c[5])
        assertTrue(not bouton(A):IsEnabled(), "en attente de la pose")
        bouton(A):Click()
        assertEquals(1, #confirmations, "un seul appel par clic")
        assertEquals(n, #NegoceDB.ledger, "rien au Journal avant la création")
        FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 3)
        assertEquals(n + 1, #NegoceDB.ledger, "une seule mise en vente au Journal")
        assertEquals("0 / 6", ligne(A).qte:GetText())
        assertEquals("fait", bouton(A):GetText():sub(1, 4))
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("erreur de l'HV après un clic : l'attente se libère, l'objet est recherché à nouveau", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        preparer()
        reponseMarchandise(A, { { 120, 50 } })
        bouton(A):Click()
        assertTrue(not bouton(A):IsEnabled())
        FireEvent("AUCTION_HOUSE_SHOW_ERROR", 1)
        pret()
        assertEquals(A, requetes[#requetes], "recherché à nouveau")
        reponseMarchandise(A, { { 120, 50 } })
        assertEquals("Poser 6 × " .. P(120), bouton(A):GetText())
        assertTrue(bouton(A):IsEnabled(), "plus d'attente")
        assertEquals("6", ligne(A).qte:GetText(), "rien de posé")
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("pile verrouillée pendant la pose : quand les sacs changent, l'objet sans prix est recherché", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        preparer()
        reponseMarchandise(A, { { 120, 50 } })
        reponseMarchandise(B_, { { 250, 40 } })
        reponseObjet(C, { { 80, 1 } })
        reponseObjet(D, { { 80, 1 } })
        reponseMarchandise(E, {})
        reponseMarchandise(G, { { 150, 5 } })
        bouton(G):Click() -- 4 posés sur 9
        local info = C_Container.GetContainerItemInfo
        bouchon(C_Container, "GetContainerItemInfo", function(bag, slot) -- la pile posée, encore verrouillée
            local it = info(bag, slot)
            if it and it.itemID == G then return { itemID = G, stackCount = 4, isLocked = true } end
            return it
        end)
        local n = #requetes
        FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 1)
        pret()
        assertEquals(n, #requetes, "pile verrouillée : pas de recherche")
        bouchon(C_Container, "GetContainerItemInfo", function(bag, slot) -- 5 de plus reçus (courrier), libres
            local it = info(bag, slot)
            if it and it.itemID == G then return { itemID = G, stackCount = 5 } end
            return it
        end)
        FireEvent("BAG_UPDATE_DELAYED")
        pret()
        assertEquals(G, requetes[#requetes], "recherché quand les sacs changent")
        reponseMarchandise(G, { { 150, 5 } })
        assertEquals("Poser 5 × " .. P(150), bouton(G):GetText())
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

---------------------------------------------------------------------------------------------------
-- Acheter un objet à l'unité (#48) : un clic = un PlaceBid au prix d'achat immédiat.
local bids -- chaque PlaceBid, noté
local argent = 1000000
local pile = 1 -- taille de pile des objets achetés (1 : ne s'empile pas)
local function preparerAchat(ligne, taille)
    pile = taille or 1
    bouchon(C_Item, "GetItemMaxStackSizeByID", function() return pile end)
    mode(true)
    monde({}, {}) -- rien dans les sacs : les achats se cherchent quand même
    bids = {}
    bouchon(C_AuctionHouse, "PlaceBid", function(id, montant) bids[#bids + 1] = { id, montant } end)
    argent = 1000000
    bouchon(_G, "GetMoney", function() return argent end)
    hv(true)
    coller("NEGOCE2 V=") -- les ventes d'un test précédent passeraient devant (même objet, liste unique)
    achats(ligne)
    FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
end
local function bulle(b)
    b:GetScript("OnEnter")(b)
    local t = {}
    for i = 1, GameTooltip:NumLines() do t[#t + 1] = _G["GameTooltipTextLeft" .. i]:GetText() or "" end
    GameTooltip:Hide()
    return table.concat(t, "\n")
end

test("achat d'objet : un clic = un PlaceBid sur la moins chère ≤ prix max, pas à moi", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        preparerAchat(("NEGOCE2 A=%d:2:900:1800"):format(C))
        assertEquals(C, requetes[1], "cherché sans être dans les sacs")
        assertEquals("recherche", comment[C])
        assertEquals("Recherche...", bouton(C):GetText())
        -- au-dessus du prix max ; plus chère ; à moi ; la bonne
        reponseObjet(C, { { 950, 1 }, { 880, 1 }, { 800, 1, true }, { 870, 2, false, 77 } })
        assertEquals("Acheter 1 à " .. P(870) .. " (2 / 2)", bouton(C):GetText())
        assertTrue(bouton(C):IsEnabled())
        bouton(C):Click()
        assertEquals(1, #bids, "un clic, un appel")
        assertEquals(77, bids[1][1], "la bonne annonce")
        assertEquals(870, bids[1][2], "le prix d'achat immédiat (jamais une enchère)")
        assertTrue(not bouton(C):IsEnabled(), "en attente de l'achat")
        bouton(C):Click()
        assertEquals(1, #bids, "rien de plus avant la réponse du jeu")
        assertEquals("2", ligne(C).qte:GetText(), "reste inchangé avant la confirmation du jeu")
        FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 12345) -- l'achat d'un autre (l'HV du jeu) : rien
        assertEquals("2", ligne(C).qte:GetText())
        FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 77)
        assertEquals("1 / 2", ligne(C).qte:GetText(), "reste baissé à la confirmation")
        pret()
        assertEquals(C, requetes[#requetes], "recherché aussitôt")
        reponseObjet(C, { { 880, 1, false, 78 }, { 950, 1 } })
        assertEquals("Acheter 1 à " .. P(880) .. " (1 / 2)", bouton(C):GetText())
        bouton(C):Click()
        assertEquals(2, #bids)
        assertEquals(880, bids[2][2])
        FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 78)
        assertEquals("fait", bouton(C):GetText():sub(1, 4))
        assertTrue(not bouton(C):IsEnabled())
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("ne s'empile pas : une ligne de l'HV = des annonces identiques d'une unité, un clic en achète une au buyoutAmount", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        preparerAchat(("NEGOCE2 A=%d:20:900:1800"):format(C), 1)
        -- 35 annonces d'une unité à 879 regroupées (Negoce#45) : plus que le reste, achetables quand même
        reponseObjet(C, { { 879, 35, false, 90 }, { 950, 4 } })
        assertEquals("Acheter 1 à " .. P(879) .. " (20 / 20)", bouton(C):GetText())
        bouton(C):Click()
        assertEquals(1, #bids)
        assertEquals(90, bids[1][1])
        assertEquals(879, bids[1][2], "le buyoutAmount, comme le bouton d'achat du jeu")
        FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 90)
        assertEquals("19 / 20", ligne(C).qte:GetText(), "une unité achetée")
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("achat d'objet : rien sous le prix max, pas assez d'or", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        preparerAchat(("NEGOCE2 A=%d:3:900:1800,%d:2:500:1100"):format(C, D))
        reponseObjet(C, { { 1200, 1 }, { 800, 1, true } })
        assertEquals("rien sous le prix max (moins cher : " .. AzerothCommune.ArgentCourt(1200) .. ")", bouton(C):GetText())
        assertTrue(not bouton(C):IsEnabled())
        reponseObjet(D, { { 400, 2 } })
        argent = 399
        FireEvent("PLAYER_MONEY")
        assertEquals("pas assez d'or", bouton(D):GetText())
        assertTrue(not bouton(D):IsEnabled())
        local b = bulle(bouton(D))
        assertTrue(b:find(P(400), 1, true) ~= nil, b)
        bouton(D):Click()
        assertEquals(0, #bids)
        argent = 400
        FireEvent("PLAYER_MONEY")
        assertTrue(bouton(D):IsEnabled(), "assez d'or")
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("achat d'objet : une erreur libère le bouton et relance la recherche, rien compté", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        preparerAchat(("NEGOCE2 A=%d:3:900:1800"):format(C))
        reponseObjet(C, { { 870, 1, false, 77 } })
        bouton(C):Click()
        assertEquals(1, #bids)
        FireEvent("AUCTION_HOUSE_SHOW_ERROR", 1)
        pret()
        assertEquals(C, requetes[#requetes], "recherché à nouveau")
        reponseObjet(C, { { 870, 1, false, 79 } })
        assertTrue(bouton(C):IsEnabled(), "bouton libéré")
        assertEquals("3", ligne(C).qte:GetText(), "rien compté")
        -- l'achat envoyé reste retiré de ce qui reste à acheter (une erreur étrangère ne fait pas racheter au-delà)
        assertEquals("Acheter 1 à " .. P(870) .. " (3 / 3)", bouton(C):GetText())
        FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 77) -- en retard : compté quand même
        assertEquals("2 / 3", ligne(C).qte:GetText())
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("achat d'objet : HV fermée avant la réponse du jeu, l'achat est compté quand elle arrive", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        preparerAchat(("NEGOCE2 A=%d:1:900:2500"):format(C))
        reponseObjet(C, { { 870, 1, false, 77 } })
        bouton(C):Click()
        hv(false)
        FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 77)
        hv(true)
        assertEquals("fait", bouton(C):GetText():sub(1, 4), "pas de second achat à la réouverture")
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("pile hors marchandise : pas achetée d'ici (montant de PlaceBid inconnu, jamais payer trop)", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        preparerAchat(("NEGOCE2 A=%d:5:900:1800"):format(C), 20)
        reponseObjet(C, { { 500, 5, false, 77 } })
        assertEquals("pile hors marchandise : HV du jeu", bouton(C):GetText())
        assertTrue(not bouton(C):IsEnabled())
        bouton(C):Click()
        assertEquals(0, #bids)
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("achats et ventes partagent la file des recherches, une à la fois, les achats d'abord", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        mode(true)
        monde({ { A, 20 } }, { [A] = true })
        bids = {}
        bouchon(_G, "GetMoney", function() return 1000000 end)
        hv(true)
        achats(("%d:3:900:9000,%d:1:50:2200"):format(C, D)) -- C passe devant D (priorité, puis rendement de la place)
        coller(("NEGOCE2 V=%d:6:100"):format(A))
        assertEquals(table.concat({ A, C, D }, ","), table.concat(liste or {}, ","), "la liste de l'HV : ventes et achats")
        FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        assertEquals(1, #requetes, "une recherche à la fois")
        assertEquals(C, requetes[1], "les achats en tête de file")
        reponseObjet(C, {})
        assertEquals(D, requetes[2])
        reponseObjet(D, {})
        assertEquals(A, requetes[3])
        assertEquals(3, #requetes)
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

---------------------------------------------------------------------------------------------------
-- Acheter une marchandise (#49) : clic 1 = StartCommoditiesPurchase, devis du jeu, clic 2 = ConfirmCommoditiesPurchase.
local starts, confirms, annulations, plusTard
local function marchandises(ligne)
    preparerAchat(ligne)
    starts, confirms, annulations, plusTard = {}, {}, 0, nil
    -- Sans appeler ceux du simulateur (sa confirmation annonce l'achat réussi d'elle-même) : le Journal (Ledger.lua, inchangé)
    -- n'est pas vérifié ici.
    bouchon(C_AuctionHouse, "StartCommoditiesPurchase", function(id, q) starts[#starts + 1] = { id, q } end)
    bouchon(C_AuctionHouse, "ConfirmCommoditiesPurchase", function(id, q) confirms[#confirms + 1] = { id, q } end)
    bouchon(C_AuctionHouse, "CancelCommoditiesPurchase", function() annulations = annulations + 1 end)
    bouchon(C_AuctionHouse, "GetQuoteDurationRemaining", function() return 30 end)
    bouchon(C_Timer, "After", function(_, fn) plusTard = fn end)
end
-- 4 à 90 ; 5 à 95, les miennes ; 3 à 100 ; 50 à 120 (au-dessus du prix max 100)
local COURS = { { 90, 4 }, { 95, 5, true }, { 100, 3 }, { 120, 50 } }

test("marchandise : clic 1 = un StartCommoditiesPurchase du bon N ; devis ≤ N × prix max → Confirmer ; clic 2 = un Confirm", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        marchandises(("NEGOCE2 A=%d:10:100:250"):format(E))
        assertEquals(E, requetes[1])
        reponseMarchandise(E, COURS)
        assertEquals("Acheter 7 à ≤ " .. P(100), bouton(E):GetText(), "hors les miennes, sous le prix max, moins que le reste")
        bouton(E):Click()
        assertEquals(1, #starts, "un clic, un appel")
        assertEquals(E, starts[1][1])
        assertEquals(7, starts[1][2])
        assertTrue(not bouton(E):IsEnabled(), "en attente du devis")
        bouton(E):Click()
        assertEquals(1, #starts)
        FireEvent("COMMODITY_PRICE_UPDATED", 95, 665)
        assertEquals("Confirmer 7 pour " .. P(665), bouton(E):GetText())
        assertTrue(bouton(E):IsEnabled())
        assertEquals(0, #confirms, "rien sans le clic")
        bouton(E):Click()
        assertEquals(1, #confirms)
        assertEquals(E, confirms[1][1])
        assertEquals(7, confirms[1][2])
        assertTrue(not bouton(E):IsEnabled(), "en attente de l'achat")
        bouton(E):Click()
        assertEquals(1, #confirms, "un seul appel par clic")
        assertEquals("10", ligne(E).qte:GetText(), "reste inchangé avant la réponse du jeu")
        FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
        assertEquals("3 / 10", ligne(E).qte:GetText(), "reste baissé à la confirmation du jeu")
        pret()
        assertEquals(E, requetes[#requetes], "recherché aussitôt")
        reponseMarchandise(E, { { 120, 50 } })
        assertEquals("rien sous le prix max (moins cher : " .. AzerothCommune.ArgentCourt(120) .. ")", bouton(E):GetText())
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("marchandise : N limité par l'or ; pas assez d'or ; un échec relance la recherche sans rien compter", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        marchandises(("NEGOCE2 A=%d:10:100:250"):format(E))
        argent = 500
        reponseMarchandise(E, COURS)
        assertEquals("Acheter 5 à ≤ " .. P(100), bouton(E):GetText(), "4 × 90 + 1 × 100 ≤ 500")
        argent = 50
        FireEvent("PLAYER_MONEY")
        assertEquals("pas assez d'or", bouton(E):GetText())
        assertTrue(not bouton(E):IsEnabled())
        argent = 1000000
        FireEvent("PLAYER_MONEY")
        bouton(E):Click()
        FireEvent("COMMODITY_PRICE_UPDATED", 95, 665)
        bouton(E):Click()
        FireEvent("COMMODITY_PURCHASE_FAILED")
        assertEquals("10", ligne(E).qte:GetText(), "rien compté")
        pret()
        assertEquals(E, requetes[#requetes], "recherché à nouveau")
        reponseMarchandise(E, COURS)
        assertTrue(bouton(E):IsEnabled(), "retour au clic 1")
        assertEquals("Acheter 7 à ≤ " .. P(100), bouton(E):GetText())
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("marchandise : devis trop cher → annulé, nouvelle recherche, pas de Confirmer, la raison dans la bulle", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        marchandises(("NEGOCE2 A=%d:10:100:250"):format(E))
        reponseMarchandise(E, COURS)
        bouton(E):Click()
        local n = #requetes
        FireEvent("COMMODITY_PRICE_UPDATED", 110, 701) -- > 7 × 100 : des annonces sont parties entre-temps
        assertEquals(1, annulations, "le devis est annulé")
        assertEquals(0, #confirms)
        assertTrue(bouton(E):GetText():find("Confirmer", 1, true) == nil, bouton(E):GetText())
        pret()
        assertEquals(n + 1, #requetes, "nouvelle recherche")
        assertEquals(E, requetes[#requetes])
        reponseMarchandise(E, { { 90, 4 }, { 120, 50 } })
        assertEquals("Acheter 4 à ≤ " .. P(90), bouton(E):GetText())
        local b = bulle(bouton(E))
        assertTrue(b:find("annulé", 1, true) ~= nil, b)
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("marchandise : devis expiré ou HV fermée → retour au clic 1, rien acheté", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        marchandises(("NEGOCE2 A=%d:10:100:250"):format(E))
        reponseMarchandise(E, COURS)
        bouton(E):Click()
        FireEvent("COMMODITY_PRICE_UPDATED", 95, 665)
        assertEquals("Confirmer 7 pour " .. P(665), bouton(E):GetText())
        assertNotNil(plusTard, "le bouton se remet à l'expiration du devis")
        bouchon(C_AuctionHouse, "GetQuoteDurationRemaining", function() return 0 end)
        plusTard()
        assertEquals(1, annulations)
        assertTrue(bouton(E):GetText():find("Confirmer", 1, true) == nil, bouton(E):GetText())
        pret()
        assertEquals(E, requetes[#requetes])
        reponseMarchandise(E, COURS)
        assertEquals("Acheter 7 à ≤ " .. P(100), bouton(E):GetText(), "retour au clic 1")
        -- Expiré sans que le bouton l'ait su : le clic ne confirme pas, il revient au clic 1.
        bouchon(C_AuctionHouse, "GetQuoteDurationRemaining", function() return 30 end)
        bouton(E):Click()
        FireEvent("COMMODITY_PRICE_UPDATED", 95, 665)
        bouchon(C_AuctionHouse, "GetQuoteDurationRemaining", function() return 0 end)
        bouton(E):Click()
        assertEquals(0, #confirms, "devis expiré : pas de confirmation")
        assertEquals(2, annulations)
        -- HV fermée pendant le devis : rouverte, clic 1.
        bouchon(C_AuctionHouse, "GetQuoteDurationRemaining", function() return 30 end)
        pret()
        reponseMarchandise(E, COURS)
        bouton(E):Click()
        FireEvent("COMMODITY_PRICE_UPDATED", 95, 665)
        hv(false); hv(true)
        FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        reponseMarchandise(E, COURS)
        assertEquals("Acheter 7 à ≤ " .. P(100), bouton(E):GetText())
        assertEquals(0, #confirms)
        assertEquals("10", ligne(E).qte:GetText())
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("marchandise : confirmée, ni une erreur étrangère ni l'HV fermée ne la perdent ; le devis de l'HV du jeu n'est pas le nôtre", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        marchandises(("NEGOCE2 A=%d:10:100:250"):format(E))
        reponseMarchandise(E, COURS)
        bouton(E):Click()
        -- l'HV du jeu a sa fenêtre d'achat ouverte : son devis n'est pas le nôtre
        local dialogue = AuctionHouseFrame and AuctionHouseFrame.BuyDialog
        if dialogue then
            bouchon(dialogue, "IsShown", function() return true end)
            FireEvent("COMMODITY_PRICE_UPDATED", 50, 50)
            assertEquals("Devis...", bouton(E):GetText())
            lever()
            marchandises(("NEGOCE2 A=%d:10:100:250"):format(E))
            reponseMarchandise(E, COURS)
            bouton(E):Click()
        end
        FireEvent("COMMODITY_PRICE_UPDATED", 95, 665)
        bouton(E):Click()
        assertEquals(1, #confirms)
        FireEvent("AUCTION_HOUSE_SHOW_ERROR", 1) -- une erreur d'autre chose : on attend toujours la réponse de l'achat
        assertEquals(0, annulations)
        hv(false)
        FireEvent("COMMODITY_PURCHASE_SUCCEEDED") -- la réponse arrive HV fermée : comptée
        hv(true)
        assertEquals("3 / 10", ligne(E).qte:GetText())
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

---------------------------------------------------------------------------------------------------
-- Onglet Lots en cours (#57) : les lots relus du Journal, un tableau trié, un bouton par lot.
local function lotsAffiches()
    local t = {}
    for _, r in ipairs(NegoceMarchandFrame.lots.rows) do if r:IsShown() then t[#t + 1] = r end end
    table.sort(t, function(a, b) return a:GetTop() > b:GetTop() end)
    return t
end
local function texteBouton(r) return r.cells[#r.cells]:GetText() end

test("lots en cours : onglet d'ouverture, colonnes, tri, bouton qui pose au-dessus de la revente", function()
    local moi, journal = UnitGUID("player"), NegoceDB.ledger
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        mode(true)
        hv(true)
        coller("NEGOCE2 V= A=") -- rien à jouer à la séance
        hv(false)
        NegoceDB.sort = NegoceDB.sort or {}
        NegoceDB.sort.marchand_lots = nil
        NegoceDB.ledger = {
            { t = time() - 3600, who = moi, kind = "achat_hv", id = A, qty = 25, money = -2500, revente = 150, colle = 1 },
            { t = time() - 1800, who = moi, kind = "achat_hv", id = A, qty = 10, money = -1200, revente = 200, colle = 2 },
            { t = time() - 900, who = moi, kind = "achat_hv", id = C, qty = 3, money = -900, revente = 500, colle = 3 },
            { t = time() - 60, who = moi, kind = "achat_hv", id = D, qty = 2, money = -100 }, -- sans ordre : pas un lot
        }
        NegoceDB.owned = { [moi] = { t = time(), q = { [C] = 3 } } }
        monde({ { A, 30 } }, { [A] = true })
        hv(true)
        local f = NegoceMarchandFrame
        assertTrue(f.vueLots:IsShown() and not f.vueSeance:IsShown(), "rien à jouer à la séance : ouverte sur les lots")
        FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        assertEquals(A, requetes[1], "le moins cher de l'objet du lot est cherché")
        reponseMarchandise(A, { { 180, 20 } })
        local r = lotsAffiches()
        assertEquals(3, #r, "un lot par ordre, l'achat sans ordre n'en est pas un")
        -- écart à la revente, décroissant : +20 % (revente 150), −10 % jaune (revente 200, payé 120), puis le lot sans prix relevé
        assertEquals(150, r[1].item.revente)
        assertEquals("25", r[1].cells[2]:GetText())
        assertEquals(AzerothCommune.ArgentCourt(100), r[1].cells[3]:GetText(), "payé à l'unité")
        assertEquals(AzerothCommune.ArgentCourt(180), r[1].cells[5]:GetText(), "le moins cher")
        assertEquals("|cff40ff40+20 %|r", r[1].cells[6]:GetText())
        assertEquals("|cffffd100-10 %|r", r[2].cells[6]:GetText(), "sous la revente, au-dessus du prix payé : attendre")
        -- marge du reste : 25 × (171 − 100) ; 10 × (171 − 120)
        assertEquals(AzerothCommune.ArgentSigne(25 * (171 - 100)), r[1].cells[7]:GetText(), "marge du reste, lot 1")
        assertEquals(AzerothCommune.ArgentSigne(10 * (171 - 120)), r[2].cells[7]:GetText(), "marge du reste, lot 2")
        assertEquals("–", r[3].cells[7]:GetText(), "sans moins cher relevé : pas de marge")
        -- offre : 20 en vente (aucune à nous), notée à la réponse ; un relevé d'il y a 1 h à 40 : elle fond de moitié
        assertEquals("20", r[1].cells[8]:GetText(), "offre sans relevé plus ancien")
        table.insert(NegoceDB.offre[A], 1, { t = time() - 3600, q = 40 })
        f.lots:Refresh()
        assertEquals("20 |cff40ff40-50 %|r", lotsAffiches()[1].cells[8]:GetText(), "l'offre fond")
        -- jauge (#108) : étiage 10, crue 50 ; maintenant 20 (barre 4, blanche), il y a 1 h 40 (barre 10, gris clair)
        local F = { "2f6b2f", "2f6b2f", "2f6b2f", "2f6b2f", "6b6b2f", "6b6b2f", "6b6b2f", "6b6b2f", "6b2f2f", "6b2f2f", "6b2f2f", "6b2f2f" }
        local function jauge(pre, couleurs, post)
            local x = { pre }
            for k = 1, 12 do
                local c, trait = couleurs[k] or F[k], couleurs[k] == "ffffff" or couleurs[k] == "b0b0b0"
                x[#x + 1] = ("|TInterface\\Buttons\\WHITE8x8:%d:4:0:0:8:8:0:8:0:8:%d:%d:%d|t"):format(trait and 14 or 9,
                    tonumber(c:sub(1, 2), 16), tonumber(c:sub(3, 4), 16), tonumber(c:sub(5, 6), 16))
            end
            x[#x + 1] = post
            return table.concat(x)
        end
        NegoceDonnees = { etiage = { [A] = { e = 10, c = 50, h = 9 } } }
        f.lots:Refresh()
        assertEquals(jauge(" ", { [4] = "ffffff", [10] = "b0b0b0" }, " "), lotsAffiches()[1].cells[8]:GetText(), "jauge")
        -- dont 10 à nous : hors les nôtres, 10 = l'étiage (barre 1) ; barres 2 et 3 en gris
        NegoceDB.offre[A][#NegoceDB.offre[A]].m = 10
        f.lots:Refresh()
        assertEquals(jauge(" ", { [2] = "808080", [3] = "808080", [4] = "ffffff", [10] = "b0b0b0" }, " "), lotsAffiches()[1].cells[8]:GetText(), "notre part")
        -- sous l'étiage : la pointe verte, la barre du moment collée au bord
        NegoceDonnees.etiage[A] = { e = 30, c = 90, h = 9 }
        f.lots:Refresh()
        assertEquals(jauge("|cff40ff40<|r", { [1] = "ffffff", [3] = "b0b0b0" }, " "), lotsAffiches()[1].cells[8]:GetText(), "sous l'étiage")
        -- la courbe des 24 h dans la bulle (#111)
        NegoceDonnees.courbe = { [A] = { t = time(), q = { 90, 60, 30 } } }
        local r1 = lotsAffiches()[1]
        r1:GetScript("OnEnter")(r1)
        local bulle = {}
        for i = 1, GameTooltip:NumLines() do bulle[#bulle + 1] = _G["GameTooltipTextLeft" .. i]:GetText() or "" end
        GameTooltip:Hide()
        bulle = table.concat(bulle, "\n")
        assertTrue(bulle:find("Offre heure par heure, 3 h", 1, true) ~= nil, bulle)
        assertTrue(bulle:find("Étiage habituel 30 (vers 9h), crue 90", 1, true) ~= nil, bulle)
        NegoceDonnees = nil
        NegoceDB.offre = nil
        assertEquals("Poser 25", texteBouton(r[1]))
        assertEquals(200, r[2].item.revente)
        assertEquals("Poser 10", texteBouton(r[2]))
        assertEquals(C, r[3].item.id)
        assertTrue(texteBouton(r[3]):find("en vente : 3", 1, true) ~= nil, texteBouton(r[3]))
        r[3].cells[#r[3].cells]:Click()
        assertEquals(0, #poses, "rien à poser : le clic ne fait rien")
        r[1].cells[#r[1].cells]:Click()
        assertEquals(1, #poses)
        assertEquals("PostCommodity", poses[1][1])
        assertEquals(25, poses[1][4])
        assertEquals(180, poses[1][5])
        -- tri par la colonne Revente (4e en-tête), décroissant
        select(4, f.lots.header:GetChildren()):Click()
        r = lotsAffiches()
        assertEquals("500,200,150", table.concat({ r[1].item.revente, r[2].item.revente, r[3].item.revente }, ","))
        assertEquals("revente", NegoceDB.sort.marchand_lots.key, "tri gardé")
        -- vendus : le lot le plus ancien se ferme
        NegoceDB.ledger[#NegoceDB.ledger + 1] = { t = time(), who = moi, kind = "vente_hv", id = A, qty = 25, money = 4000 }
        FireEvent("BAG_UPDATE_DELAYED")
        assertEquals(2, #lotsAffiches(), "tout vendu : le lot quitte l'onglet")
        -- des ordres d'achat : l'HV s'ouvre sur l'onglet Séance
        achats(("%d:2:900:1800"):format(C))
        assertTrue(f.vueSeance:IsShown() and not f.vueLots:IsShown(), "ordres d'achat : onglet Séance")
        f.Tabs[1]:Click()
        assertTrue(f.vueLots:IsShown(), "l'onglet Lots en cours")
        coller("NEGOCE2 V= A=")
    end)
    NegoceDB.ledger, NegoceDB.owned = journal, nil
    if NegoceDB.sort then NegoceDB.sort.marchand_lots = nil end
    finir()
    assertEquals("ok", ok and "ok" or tostring(err))
    assertTrue(ok, tostring(err))
end)

test("lots en cours : moins cher hors marché, écart en gris, pose au plafond (#74)", function()
    local moi, journal = UnitGUID("player"), NegoceDB.ledger
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        NegoceDB.ledger = { { t = time() - 3600, who = moi, kind = "achat_hv", id = A, qty = 25, money = -2500, revente = 100, colle = 1 } }
        mode(true)
        hv(true)
        coller("NEGOCE2 V= A=")
        hv(false)
        monde({ { A, 30 } }, { [A] = true })
        hv(true)
        FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        reponseMarchandise(A, { { 500, 1 } })
        local r = lotsAffiches()
        assertEquals(1, #r)
        assertEquals("|cff9d9d9d+400 %|r", r[1].cells[6]:GetText(), "écart inchangé, en gris")
        assertEquals("Poser 25", texteBouton(r[1]), "bouton inchangé")
        r[1].cells[#r[1].cells]:Click()
        assertEquals(1, #poses)
        assertEquals(300, poses[1][5], "posé au plafond : 3 × revente")
        coller("NEGOCE2 V= A=")
    end)
    NegoceDB.ledger, NegoceDB.owned = journal, nil
    finir()
    assertTrue(ok, tostring(err))
end)

-- L'arrêté (#101) : le Journal (limite abaissée à 2) oublie l'achat du lot en le reportant dans l'arrêté ; l'onglet montre
-- toujours le lot, avec le même reste.
test("lots en cours : le Journal oublie l'achat, le lot reste (arrêté)", function()
    local moi, journal = UnitGUID("player"), NegoceDB.ledger
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        NegoceDB.arrete = nil
        NegoceDB.ledger = {
            { t = time() - 3600, who = moi, kind = "achat_hv", id = A, qty = 25, money = -2500, revente = 150, colle = 1 },
            { t = time() - 1800, who = moi, kind = "vente_hv", id = A, qty = 5, money = 700 },
        }
        mode(true)
        monde({ { A, 20 } }, { [A] = true })
        hv(true)
        coller("NEGOCE2 V= A=")
        FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        reponseMarchandise(A, { { 180, 20 } })
        assertEquals("20/25", lotsAffiches()[1].cells[2]:GetText(), "avant : 20 sur 25")
        NegoceDB.journalMax = 2
        local argent = GetSendMailMoney
        GetSendMailMoney = function() return 100 end
        pcall(SendMail, "Faelith", "or", "")
        GetSendMailMoney = argent
        FireEvent("MAIL_SEND_SUCCESS")
        assertEquals(2, #NegoceDB.ledger, "le Journal à sa limite")
        assertEquals("vente_hv", NegoceDB.ledger[1].kind, "l'achat oublié")
        assertNotNil(NegoceDB.arrete, "reporté dans l'arrêté")
        FireEvent("BAG_UPDATE_DELAYED")
        local r = lotsAffiches()
        assertEquals(1, #r)
        assertEquals("20/25", r[1].cells[2]:GetText(), "après : le même lot, le même reste")
        coller("NEGOCE2 V= A=")
    end)
    NegoceDB.ledger, NegoceDB.owned, NegoceDB.arrete, NegoceDB.journalMax = journal, nil, nil, nil
    finir()
    assertTrue(ok, tostring(err))
end)

-- Objet à l'unité (un patron) : pas plus en vente à la fois que le débit par jour (annonces de 24 h) (au moins un), nos annonces
-- déjà en vente ôtées de ce qui reste à poser.
test("lots en cours : patron, en vente à la fois selon le débit", function()
    local moi, journal = UnitGUID("player"), NegoceDB.ledger
    local ok, err = pcall(function()
        NegoceDB.ledger = { { t = time() - 3600, who = moi, kind = "achat_hv", id = C, qty = 4, money = -200, revente = 50, colle = 1 } } -- payé 50 : vendre au-dessus (conseil)
        NegoceDonnees = { t = 0, plafond = {}, debit = { [C] = 1 } } -- 1 par jour : un seul à la fois
        mode(true)
        hv(true)
        coller("NEGOCE2 V= A=")
        hv(false)
        monde({ { C, 3 } }, {})
        hv(true)
        FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        reponseObjet(C, { { 80, 1, true }, { 90, 1 } }) -- le nôtre, le moins cher
        local r = lotsAffiches()
        assertEquals(1, #r)
        assertTrue(texteBouton(r[1]):find("attend : 1 en vente", 1, true) ~= nil, texteBouton(r[1]))
        r[1].cells[#r[1].cells]:Click()
        assertEquals(0, #poses, "déjà un en vente : rien à poser")
        NegoceDonnees.debit[C] = 15 -- 15 par jour : 15 à la fois, 1 déjà en vente
        FireEvent("BAG_UPDATE_DELAYED")
        assertEquals("Poser 1 / 3", texteBouton(lotsAffiches()[1]))
        coller("NEGOCE2 V= A=")
    end)
    NegoceDB.ledger, NegoceDB.owned = journal, nil
    finir()
    assertTrue(ok, tostring(err))
end)

test("V= sur l'objet d'un lot : plancher de la séance, sa quantité, pas de doublon à la Séance (#58)", function()
    local moi, journal = UnitGUID("player"), NegoceDB.ledger
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        NegoceDB.ledger = { { t = time() - 3600, who = moi, kind = "achat_hv", id = A, qty = 25, money = -2500, revente = 150, colle = 1 } }
        mode(true)
        monde({ { A, 30 }, { F, 2 } }, { [A] = true, [F] = true })
        hv(true)
        local f = NegoceMarchandFrame
        coller(("NEGOCE2 V=%d:5:100,%d:2:100"):format(A, F))
        assertTrue(f.vueSeance:IsShown(), "une vente hors lot : onglet Séance")
        assertEquals(tostring(F), ids(), "l'ordre sur l'objet du lot n'est pas en double à la Séance")
        coller(("NEGOCE2 V=%d:5:100"):format(A))
        assertTrue(f.vueLots:IsShown(), "seulement le plancher d'un lot : onglet Lots en cours")
        FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        reponseMarchandise(A, { { 120, 20 } })
        local r = lotsAffiches()
        assertEquals(1, #r)
        assertEquals("|cffff9933" .. AzerothCommune.ArgentCourt(150) .. "|r", r[1].cells[4]:GetText(), "la revente du lot, en orange : la séance la remplace")
        assertEquals("25", r[1].cells[2]:GetText(), "le reste du lot")
        assertEquals("Poser 5", texteBouton(r[1]), "la quantité de la séance")
        r[1].cells[#r[1].cells]:Click()
        assertEquals(5, poses[1][4])
        FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 1)
        r = lotsAffiches()
        assertTrue(texteBouton(r[1]):find("fait", 1, true) ~= nil, "posé pour la séance : fait, " .. texteBouton(r[1]))
        coller("NEGOCE2 V=")
        r = lotsAffiches()
        assertEquals(AzerothCommune.ArgentCourt(150), r[1].cells[4]:GetText(), "recollé sans l'objet : la revente")
    end)
    NegoceDB.ledger = journal
    finir()
    assertEquals("ok", ok and "ok" or tostring(err))
end)

test("lots : au courrier sur le bouton ; ⟳ relève le moins cher de chaque lot, même hors des sacs", function()
    local moi, journal = UnitGUID("player"), NegoceDB.ledger
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        NegoceDB.ledger = {
            { t = time() - 3600, who = moi, kind = "achat_hv", id = A, qty = 25, money = -2500, revente = 150, colle = 1 },
            { t = time() - 900, who = moi, kind = "achat_hv", id = C, qty = 3, money = -900, revente = 500, colle = 3 },
        }
        -- 3 au courrier (l'achat immédiat ajouté par le socle) ; avant monde(), qui pose les sacs du test par-dessus.
        AC.remplir{ inventaires = { [moi] = { [C] = { courrier = 3 } } } }
        mode(true)
        monde({ { A, 30 } }, { [A] = true })
        hv(true)
        coller("NEGOCE2 V= A=")
        FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        reponseMarchandise(A, { { 180, 20 } })
        assertEquals(C, requetes[2], "le lot au courrier est cherché par son id")
        reponseObjet(C, { { 450, 1 } })
        local r = lotsAffiches()
        local lc = r[1].item.id == C and r[1] or r[2]
        assertTrue(texteBouton(lc):find("au courrier : 3", 1, true) ~= nil, texteBouton(lc))
        assertEquals(AzerothCommune.ArgentCourt(450), lc.cells[5]:GetText(), "le moins cher du lot hors des sacs")
        local avant = #requetes
        NegoceMarchandFrame.relever:Click()
        r = lotsAffiches()
        local la = r[1].item.id == A and r[1] or r[2]
        assertEquals("|cff9d9d9dRecherche...|r", texteBouton(la), "⟳ : le prix oublié, en attente de la réponse")
        reponseMarchandise(A, { { 170, 20 } })
        assertEquals(avant + 2, #requetes, "⟳ : une recherche par lot")
        assertEquals(C, requetes[#requetes])
    end)
    NegoceDB.ledger = journal
    finir()
    assertEquals("ok", ok and "ok" or tostring(err))
end)

-- Conseils de vente (#114, Conseils.lua) : sans section V= collée, chaque lot en cours et ce que le perso a hors lot dans
-- ses sacs portent leur conseil, tiré du barème et du moins cher ; le bouton le joue (solder au moins cher, vendre hors lot
-- aligné), ou dit l'état sans agir (garder, au marchand).
test("conseils : lot vieux soldé, lot gardé, hors lot vendu ou au marchand, un clic les joue (#114)", function()
    local moi, journal = UnitGUID("player"), NegoceDB.ledger
    local ok, err = pcall(function()
        -- A : 25 payés 100, revente 150, il y a 5 jours (plus de 4 : solder) ; C (à l'unité) : 3 payés 300, il y a 1 h, sous
        -- le prix d'achat (garder) ; E hors lot (marchand 10, 100 par jour) ; G hors lot (marchand 100 : au marchand).
        NegoceDB.ledger = {
            { t = time() - 5 * 86400, who = moi, kind = "achat_hv", id = A, qty = 25, money = -2500, revente = 150, colle = 1 },
            { t = time() - 3600, who = moi, kind = "achat_hv", id = C, qty = 3, money = -900, revente = 500, colle = 2 },
        }
        NegoceDonnees = { bareme = { t = time(), regle = { cut = 0.05, taux_24h = 0.6 },
            [A] = { sell = 10 }, [C] = { sell = 10, u = true }, [E] = { sell = 10, d = 100 }, [G] = { sell = 100, d = 100 } } }
        mode(true)
        monde({ { A, 25 }, { C, 3 }, { E, 10 }, { G, 4 } }, { [A] = true, [E] = true, [G] = true })
        local cases = C_Container.GetContainerNumSlots
        bouchon(C_Container, "GetContainerNumSlots", function(bag) return bag == 0 and 30 or 0 end) -- 26 cases libres
        hv(true)
        coller("NEGOCE2 V=")
        FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        local prix = { [A] = 80, [C] = 200, [E] = 130, [G] = 50 }
        for k = 1, 4 do
            local id = requetes[k]
            if id == C then reponseObjet(C, { { 200, 1 } }) else reponseMarchandise(id, { { prix[id], 20 } }) end
            pret()
        end
        local f = NegoceMarchandFrame
        -- la Séance : ce qu'on a hors lot
        f.Tabs[2]:Click()
        assertEquals(("%d,%d"):format(E, G), ids(), "hors lot : les objets du barème dans les sacs")
        assertEquals("|cff9d9d9dau marchand|r", bouton(G):GetText(), "au marchand : l'état sur le bouton " .. table.concat(requetes, ","))
        assertTrue(not bouton(G):IsEnabled(), "au marchand : pas de clic")
        assertTrue(bouton(E):GetText():find("Poser 10", 1, true) ~= nil, bouton(E):GetText())
        bouton(E):Click()
        assertEquals(1, #poses)
        assertEquals(10, poses[1][4])
        assertEquals(130, poses[1][5], "hors lot : aligné sur le moins cher")
        FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 1)
        -- les lots en cours
        f.Tabs[1]:Click()
        local r = lotsAffiches()
        local la = r[1].item.id == A and r[1] or r[2]
        local lc = r[1].item.id == C and r[1] or r[2]
        assertEquals("Solder 25", texteBouton(la), "lot de 5 jours : solder")
        assertEquals("|cff9d9d9dgarder|r", texteBouton(lc), "sous le prix d'achat, acheté il y a 1 h : garder")
        assertTrue(la.item.conseil.texte:find("lot de 5 jours", 1, true) ~= nil, la.item.conseil.texte)
        lc.cells[#lc.cells]:Click()
        assertEquals(1, #poses, "garder : le clic ne fait rien")
        la.cells[#la.cells]:Click()
        assertEquals(2, #poses)
        assertEquals(25, poses[2][4])
        assertEquals(80, poses[2][5], "soldé au moins cher, sous la revente (plancher : le marchand après part et dépôt)")
        -- sacs pleins (aucune case libre) : le lot gardé, le plus encombrant, se solde pour la place
        C_Container.GetContainerNumSlots = cases
        FireEvent("BAG_UPDATE_DELAYED")
        lc = lotsAffiches()[1].item.id == C and lotsAffiches()[1] or lotsAffiches()[2]
        assertEquals("Solder 1 / 1", texteBouton(lc), "pour la place")
        assertTrue(lc.item.conseil.texte:find("pour la place", 1, true) ~= nil, lc.item.conseil.texte)
    end)
    NegoceDB.ledger, NegoceDB.owned = journal, nil
    finir()
    assertEquals("ok", ok and "ok" or tostring(err))
end)

---------------------------------------------------------------------------------------------------
-- La Surveillance (#83) : Alt+clic par le crochet du jeu, onglet sur tous les persos, lignes à la main.
local function survAffichees()
    local t = {}
    for _, r in ipairs(NegoceMarchandFrame.surv.rows) do if r:IsShown() then t[#t + 1] = r end end
    table.sort(t, function(a, b) return a:GetTop() > b:GetTop() end)
    return t
end
local function survLigne(id) for _, r in ipairs(survAffichees()) do if r.item.id == id then return r end end end
local function lien(id) return ("|cffffffff|Hitem:%d::::::::::::::::|h[%d]|h|r"):format(id, id) end

test("Surveillance : Alt+clic ajoute par le crochet, une fois ; rien sans Alt ni chez un marchand", function()
    local ok, err = pcall(function()
        NegoceDB.surveillance = nil
        local alt = true
        bouchon(_G, "IsAltKeyDown", function() return alt end)
        local d = dits(function() HandleModifiedItemClick(lien(C)) end)
        assertTrue(d:find("ajouté", 1, true) ~= nil, d)
        local t = NegoceDB.surveillance
        assertEquals(1, #t)
        assertEquals(C, t[1].id)
        assertEquals(1, t[1].qte)
        assertEquals(UnitGUID("player"), t[1].pour, "pour le perso connecté")
        assertNil(t[1].prix)
        d = dits(function() HandleModifiedItemClick(lien(C)) end)
        assertTrue(d:find("déjà surveillé", 1, true) ~= nil, d)
        assertEquals(1, #t)
        MerchantFrame:Show()
        dits(function() HandleModifiedItemClick(lien(A)) end)
        MerchantFrame:Hide()
        assertEquals(1, #t, "chez un marchand : l'achat en lot garde l'Alt+clic")
        alt = false
        dits(function() HandleModifiedItemClick(lien(A)) end)
        assertEquals(1, #t, "sans Alt : rien")
    end)
    lever()
    NegoceDB.surveillance = nil
    assertTrue(ok, tostring(err))
end)

test("Surveillance : à l'HV hors perso de négoce, le moins cher sur le bouton, Retirer, quantité et prix fixé", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        NegoceDB.surveillance = nil
        bouchon(_G, "IsAltKeyDown", function() return false end)
        dits(function() HandleModifiedItemClick(lien(C)) end) -- sans Alt : rien
        assertNil(NegoceDB.surveillance and NegoceDB.surveillance[1])
        bouchon(_G, "IsAltKeyDown", function() return true end)
        dits(function() HandleModifiedItemClick(lien(C)); HandleModifiedItemClick(lien(A)) end)
        mode(false)
        monde({}, {}) -- rien dans les sacs : les objets surveillés se cherchent quand même
        bouchon(C_Item, "GetItemMaxStackSizeByID", function() return 1 end)
        bouchon(_G, "GetMoney", function() return 1000000 end)
        hv(true)
        assertTrue(NegoceMarchandFrame.vueSurv:IsShown(), "l'onglet Surveillance")
        assertEquals(C, requetes[1], "cherché par son id")
        assertEquals("|cff9d9d9dRecherche...|r", survLigne(C).cells[6]:GetText())
        reponseObjet(C, { { 870, 1, false, 77 }, { 950, 1 } })
        assertEquals("Acheter 1 à " .. P(870), survLigne(C).cells[6]:GetText(), "sans seuil : au moins cher, neutre (#84)")
        pret()
        assertEquals(A, requetes[2])
        reponseMarchandise(A, {})
        assertEquals("|cff9d9d9drien en vente|r", survLigne(A).cells[6]:GetText())
        local r = survLigne(C)
        assertEquals("à la main", r.cells[3]:GetText())
        assertEquals("1", r.cells[4]:GetText())
        assertEquals(AzerothCommune.Personnage().nom, r.cells[2]:GetText())
        -- le menu de la ligne (clic droit) s'ouvre ; ses saisies : quantité, prix fixé (po), vide = aucun
        r:GetScript("OnMouseUp")(r, "RightButton")
        local l = r.item
        local function saisir(champ, texte)
            StaticPopup_Show("NEGOCE_SURVEILLANCE", "?", nil, { l = l, champ = champ })
            local p = StaticPopup_FindVisible("NEGOCE_SURVEILLANCE")
            local box = p.GetEditBox and p:GetEditBox() or p.editBox
            box:SetText(texte)
            StaticPopup_OnClick(p, 1)
        end
        saisir("qte", "3")
        saisir("prix", "1,5")
        assertEquals(3, l.qte)
        assertEquals(15000, l.prix)
        r = survLigne(C)
        assertEquals("3", r.cells[4]:GetText())
        assertEquals(AzerothCommune.ArgentCourt(15000), r.cells[5]:GetText())
        saisir("prix", "")
        assertNil(l.prix)
        -- Retirer : la ligne part de la table du compte (NegoceDB, sauvegardée : elle survit au /reload)
        survLigne(A).cells[7]:Click()
        assertEquals(1, #NegoceDB.surveillance)
        assertEquals(C, NegoceDB.surveillance[1].id)
        assertNil(survLigne(A))
    end)
    NegoceDB.surveillance = nil
    finir()
    assertTrue(ok, tostring(err))
end)

test("Surveillance : seuil effectif dans sa colonne ; avant la réponse de l'HV, le dernier vu par Bourselourde (#85)", function()
    local ok, err = pcall(function()
        NegoceDonnees = { seuil = { [C] = 900, [A] = 500 }, vu = { [C] = { p = 850, t = time() - 40 * 60 }, [A] = { p = 300, t = time() - 3 * 3600 } } }
        NegoceDB.surveillance = { { id = C, qte = 1, pour = UnitGUID("player"), ajout = time() },
            { id = A, qte = 1, pour = UnitGUID("player"), prix = 200, ajout = time() },
            { id = D, qte = 1, pour = UnitGUID("player"), ajout = time() } }
        mode(false)
        monde({}, {})
        hv(true)
        local AC = AzerothCommune.ArgentCourt
        assertEquals(AC(900), survLigne(C).cells[5]:GetText(), "seuil calculé")
        assertEquals(AC(200), survLigne(A).cells[5]:GetText(), "le prix fixé passe devant le seuil calculé")
        assertEquals("–", survLigne(D).cells[5]:GetText(), "sans seuil")
        assertEquals("|cff40ff40vu à " .. AC(850) .. " il y a 40 min|r", survLigne(C).cells[6]:GetText(), "sous le seuil : vert")
        assertEquals("vu à " .. AC(300) .. " il y a 3 h", survLigne(A).cells[6]:GetText(), "au-dessus du prix fixé : neutre")
        assertEquals("|cff9d9d9dRecherche...|r", survLigne(D).cells[6]:GetText(), "jamais vu : la recherche")
    end)
    NegoceDB.surveillance = nil
    finir()
    assertTrue(ok, tostring(err))
end)

test("Surveillance : sur le perso de négoce, un onglet à part, sans les boutons de la séance", function()
    mode(true)
    hv(true)
    local f = NegoceMarchandFrame
    assertTrue(f.Tabs[1]:IsShown() and f.Tabs[2]:IsShown() and f.Tabs[3]:IsShown())
    f.Tabs[3]:Click()
    assertTrue(f.vueSurv:IsShown() and not f.vueLots:IsShown() and not f.vueSeance:IsShown())
    assertTrue(not f.coller:IsShown() and not f.reglage:IsShown())
    f.Tabs[2]:Click()
    assertTrue(f.coller:IsShown() and not f.vueSurv:IsShown())
    hv(false)
    mode(false)
end)

---------------------------------------------------------------------------------------------------
-- L'achat pour soi (#84) : le bouton de la ligne achète par le mécanisme des ordres d'achat ; au Journal par le rappel du
-- socle (ses crochets gardés sous nos bouchons), marqué « pour soi », jamais un lot, même avec un ordre valable du même objet.
-- (La confirmation du simulateur annonce l'achat réussi d'elle-même, avant que le socle ne l'ait retenu : le rappel du
-- socle vient alors après notre compte, à l'événement suivant ; les deux ordres sont ainsi couverts.)
local function survBouton(id) local r = survLigne(id) return r and r.cells[6] end
local function dernierAchat(id)
    for i = #NegoceDB.ledger, 1, -1 do local e = NegoceDB.ledger[i]; if e.kind == "achat_hv" and e.id == id then return e end end
end

-- La séance (#113) : elle commence à l'ouverture de l'HV quand la précédente a plus de 4 h, son identifiant est l'heure de
-- début. L'achat confirmé, inscrit au Journal par le socle (ses crochets, sans les appels du simulateur derrière eux), porte
-- la séance, la revente et le prix max : le premier fait naître le lot, qui les fige ; le Journal fait foi pour ce qui reste.
test("séance : l'achat porte séance, revente et prix max ; le lot les fige ; nouvelle séance après 4 h (#113)", function()
    local journal, g = NegoceDB.ledger, UnitGUID("player")
    local ok, err = pcall(function()
        NegoceDB.ledger = {}
        NegoceDonnees = nil -- rendu par finir()
        local start, confirm = C_AuctionHouse.StartCommoditiesPurchase, C_AuctionHouse.ConfirmCommoditiesPurchase
        marchandises(("NEGOCE2 A=%d:5:100:500"):format(E))
        local S = NegoceDB.marchand[g].seance
        bouchon(C_AuctionHouse, "StartCommoditiesPurchase", function(id, q) starts[#starts + 1] = { id, q }; pcall(start, id, q) end)
        bouchon(C_AuctionHouse, "ConfirmCommoditiesPurchase", function(id, q) confirms[#confirms + 1] = { id, q }; pcall(confirm, id, q) end)
        reponseMarchandise(E, { { 90, 3 }, { 120, 50 } })
        assertEquals("Acheter 3 à ≤ " .. P(90), bouton(E):GetText())
        bouton(E):Click()
        FireEvent("COMMODITY_PRICE_UPDATED", 90, 270)
        bouton(E):Click()
        FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
        local e = dernierAchat(E)
        assertNotNil(e, "au Journal")
        assertEquals(3, e.qty)
        assertEquals(S, e.seance, "l'achat porte la séance")
        assertEquals(500, e.revente)
        assertEquals(100, e.pm, "et le prix max")
        assertEquals("2 / 5", ligne(E).qte:GetText(), "3 achetés sur 5")
        -- le barème change (un /reload) : l'ordre garde le prix max et la revente du lot
        NegoceDonnees.bareme[E].pm, NegoceDonnees.bareme[E].rv = 80, 600
        FireEvent("BAG_UPDATE_DELAYED")
        assertEquals(AzerothCommune.ArgentCourt(100), ligne(E).prix:GetText(), "prix max figé par le lot")
        -- un achat de cette séance inscrit au Journal par un autre chemin (l'HV du jeu) compte aussi : le Journal fait foi
        NegoceDB.ledger[#NegoceDB.ledger + 1] = { t = time(), who = g, kind = "achat_hv", id = E, qty = 1, money = -90, revente = 500, seance = S, pm = 100 }
        FireEvent("BAG_UPDATE_DELAYED")
        assertEquals("1 / 5", ligne(E).qte:GetText(), "lu au Journal")
        hv(false); hv(true)
        assertEquals(S, NegoceDB.marchand[g].seance, "rouverte avant 4 h : la même séance")
        NegoceDB.marchand[g].seance = time() - 4 * 3600 - 1
        hv(false); hv(true)
        assertTrue(NegoceDB.marchand[g].seance >= time() - 5, "plus de 4 h : une séance neuve, à l'heure de l'ouverture")
        assertEquals("5", ligne(E).qte:GetText(), "nouvelle séance : l'ordre repart du barème")
        assertEquals(AzerothCommune.ArgentCourt(80), ligne(E).prix:GetText(), "au prix max du barème du moment")
        mode(false)
        hv(false); hv(true)
        assertTrue(NegoceDB.marchand[g].seance >= time() - 5, "hors perso de négoce : la séance ne bouge pas")
    end)
    NegoceDB.ledger = journal
    finir()
    assertEquals("ok", ok and "ok" or tostring(err))
end)

test("achat pour soi, objet à l'unité : prix max = max(prix fixé, moins cher), la ligne descend puis part, aucun lot (#84)", function()
    local moi, journal = UnitGUID("player"), NegoceDB.ledger
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        NegoceDB.ledger = {}
        NegoceDB.surveillance = { { id = C, qte = 2, pour = moi, prix = 800, ajout = time() } }
        local avant = C_AuctionHouse.PlaceBid -- avec le crochet du socle : l'achat confirmé passe par son rappel
        preparerAchat(("NEGOCE2 A=%d:5:900:1800"):format(C)) -- un ordre d'achat valable du même objet
        bouchon(C_AuctionHouse, "PlaceBid", function(id, montant) bids[#bids + 1] = { id, montant }; avant(id, montant) end)
        NegoceMarchandFrame.Tabs[3]:Click()
        assertEquals(C, requetes[1])
        reponseObjet(C, { { 850, 1, false, 77 }, { 870, 1, false, 78 } })
        assertEquals("Acheter 1 à " .. P(850), survBouton(C):GetText(), "au-dessus du prix fixé : neutre, cliquable")
        survBouton(C):Click()
        assertEquals(1, #bids, "un clic, un appel")
        assertEquals(77, bids[1][1])
        assertEquals(850, bids[1][2], "le moins cher, jamais au-dessus de max(seuil, moins cher)")
        FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 77)
        assertEquals(1, NegoceDB.surveillance[1].qte, "la ligne descend à l'achat confirmé")
        local e = dernierAchat(C)
        assertNotNil(e, "au Journal")
        assertEquals(-850, e.money)
        assertTrue(e.soi, "marqué pour soi")
        assertNil(e.revente, "pas de revente, même avec un ordre valable")
        pret()
        reponseObjet(C, { { 780, 1, false, 79 } })
        assertEquals("|cff40ff40Acheter 1 à " .. P(780) .. "|r", survBouton(C):GetText(), "sous le prix fixé : vert")
        survBouton(C):Click()
        FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 79)
        assertEquals(0, #NegoceDB.surveillance, "à 0, la ligne à la main est retirée")
        assertNil(survLigne(C))
        assertTrue(dernierAchat(C).soi)
        NegoceMarchandFrame.Tabs[2]:Click()
        assertEquals("5", ligne(C).qte:GetText(), "l'ordre d'achat n'a pas bougé")
        NegoceMarchandFrame.Tabs[1]:Click()
        assertEquals(0, #lotsAffiches(), "aucun lot")
    end)
    NegoceDB.ledger, NegoceDB.surveillance = journal, nil
    finir()
    assertEquals("ok", ok and "ok" or tostring(err))
end)

test("achat pour soi, marchandise : seuil calculé, devis contrôlé contre q × prix max, Confirmer, au Journal pour soi (#84)", function()
    local moi, journal = UnitGUID("player"), NegoceDB.ledger
    local ok, err = pcall(function()
        NegoceDB.ledger = {}
        NegoceDB.surveillance = { { id = E, qte = 10, pour = moi, ajout = time() } }
        local start, confirm = C_AuctionHouse.StartCommoditiesPurchase, C_AuctionHouse.ConfirmCommoditiesPurchase
        marchandises(("NEGOCE2 A=%d:10:100:250"):format(E)) -- un ordre d'achat valable du même objet
        -- les crochets du socle (le devis retenu, l'achat compté), sans les appels du simulateur derrière eux
        bouchon(C_AuctionHouse, "StartCommoditiesPurchase", function(id, q) starts[#starts + 1] = { id, q }; pcall(start, id, q) end)
        NegoceDonnees.seuil = { [E] = 100 } -- la copie posée par achats(), rendue par lever()
        NegoceMarchandFrame.Tabs[3]:Click()
        reponseMarchandise(E, COURS)
        -- prix max = max(100, 90) : 4 à 90 et 3 à 100, pas les miennes ni celles à 120 ; sous le seuil : vert
        assertEquals("|cff40ff40Acheter 7 à ≤ " .. P(100) .. "|r", survBouton(E):GetText())
        survBouton(E):Click()
        assertEquals(1, #starts)
        assertEquals(7, starts[1][2])
        FireEvent("COMMODITY_PRICE_UPDATED", 110, 701) -- > 7 × 100
        assertEquals(1, annulations, "devis au-dessus de q × prix max : annulé")
        assertEquals(0, #confirms)
        pret()
        reponseMarchandise(E, COURS)
        survBouton(E):Click()
        FireEvent("COMMODITY_PRICE_UPDATED", 95, 665)
        assertEquals("Confirmer 7 pour " .. P(665), survBouton(E):GetText())
        bouchon(C_AuctionHouse, "ConfirmCommoditiesPurchase", function(id, q) confirms[#confirms + 1] = { id, q }; pcall(confirm, id, q) end)
        survBouton(E):Click()
        assertEquals(1, #confirms)
        FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
        assertEquals(3, NegoceDB.surveillance[1].qte, "la ligne descend")
        local e = dernierAchat(E)
        assertNotNil(e, "au Journal")
        assertEquals(7, e.qty)
        assertTrue(e.soi, "marqué pour soi")
        assertNil(e.revente)
        NegoceMarchandFrame.Tabs[2]:Click()
        assertEquals("10", ligne(E).qte:GetText(), "l'ordre d'achat n'a pas bougé")
        -- sans seuil : prix max = le moins cher du moment, neutre
        NegoceDonnees.seuil = nil
        NegoceMarchandFrame.Tabs[3]:Click()
        pret()
        reponseMarchandise(E, { { 90, 4 }, { 120, 50 } })
        assertEquals("Acheter 3 à ≤ " .. P(90), survBouton(E):GetText())
    end)
    NegoceDB.ledger, NegoceDB.surveillance = journal, nil
    finir()
    assertEquals("ok", ok and "ok" or tostring(err))
end)

---------------------------------------------------------------------------------------------------
-- Les lignes de projet (#87) : ce qui manque aux projets de Composants (Composants.AAcheter, bouchonné ici), relu à chaque
-- rafraîchissement ; origine = le projet, pour = le perso connecté, ni Retirer ni menu ; l'achat pour soi ne la retire
-- pas (elle descend quand Composants compte l'achat) ; la liste du moment dans NegoceDB.surveillanceProjets.
test("lignes de projet : origine le projet, sans Retirer ni menu, l'achat ne la retire pas, elle part avec le besoin (#87)", function()
    local moi, journal = UnitGUID("player"), NegoceDB.ledger
    local ok, err = pcall(function()
        assertNotNil(Composants, "Composants chargé avec le Négoce")
        NegoceDonnees = nil -- rendu par finir()
        NegoceDB.ledger = {}
        NegoceDB.surveillance = { { id = C, qte = 1, pour = moi, ajout = time() } } -- le même objet, aussi à la main
        local besoins = { { projet = "Épée de bronze", id = C, qte = 2 }, { projet = "Épée de bronze", id = A, qte = 5 } }
        local appels = 0
        bouchon(Composants, "AAcheter", function() appels = appels + 1; return besoins end)
        mode(false)
        monde({}, {})
        bouchon(C_Item, "GetItemMaxStackSizeByID", function() return 1 end)
        bouchon(_G, "GetMoney", function() return 1000000 end)
        local bids = {}
        local avant = C_AuctionHouse.PlaceBid
        bouchon(C_AuctionHouse, "PlaceBid", function(id, montant) bids[#bids + 1] = { id, montant }; avant(id, montant) end)
        hv(true)
        local function projet(id)
            for _, r in ipairs(survAffichees()) do if r.item.id == id and r.item.projet then return r end end
        end
        assertEquals(3, #survAffichees(), "deux lignes de projet et la ligne à la main du même objet")
        local r = projet(C)
        assertNotNil(r, "la ligne de projet")
        assertEquals("Épée de bronze", r.cells[3]:GetText(), "origine : le projet")
        assertEquals("2", r.cells[4]:GetText())
        assertEquals(AzerothCommune.Personnage().nom, r.cells[2]:GetText(), "pour le perso connecté")
        assertTrue(not r.cells[7]:IsShown(), "pas de Retirer")
        for _, x in ipairs(survAffichees()) do
            if x.item.id == C and not x.item.projet then assertTrue(x.cells[7]:IsShown(), "la ligne à la main garde Retirer") end
        end
        local menus = 0
        bouchon(MenuUtil, "CreateContextMenu", function() menus = menus + 1 end)
        r:GetScript("OnMouseUp")(r, "RightButton")
        assertEquals(0, menus, "pas de menu de modification")
        local s = NegoceDB.surveillanceProjets
        assertEquals(2, #s, "la liste du moment, pour l'atelier")
        assertEquals("Épée de bronze", s[1].projet)
        assertEquals(C, s[1].id)
        assertEquals(2, s[1].qte)
        -- l'achat pour soi depuis la ligne de projet : au Journal pour soi, ni la table à la main ni la ligne ne bougent
        -- (une recherche du test précédent peut être encore en cours : on y répond, rien en vente)
        for _ = 1, 3 do
            local id = requetes[#requetes]
            if id == C then break end
            if id then reponseObjet(id, {}) else pret() end
        end
        assertEquals(C, requetes[#requetes], "cherché par son id : " .. table.concat(requetes, ","))
        local a0 = appels
        reponseObjet(C, { { 850, 1, false, 77 } })
        assertEquals(a0, appels, "une réponse de recherche ne refait pas les lignes de projet (~300 ms chez Composants)")
        r = projet(C)
        assertEquals("Acheter 1 à " .. P(850), r.cells[6]:GetText())
        r.cells[6]:Click()
        assertEquals(1, #bids, "un clic, un appel")
        FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 77)
        assertTrue(dernierAchat(C) and dernierAchat(C).soi, "au Journal, pour soi")
        assertEquals(1, #NegoceDB.surveillance, "la table à la main intacte")
        assertEquals(1, NegoceDB.surveillance[1].qte)
        assertEquals("2", projet(C).cells[4]:GetText(), "la ligne de projet attend Composants")
        -- Composants l'a compté (réuni) : la ligne part d'elle-même au rafraîchissement suivant
        besoins = { { projet = "Épée de bronze", id = A, qte = 5 } }
        FireEvent("MAIL_INBOX_UPDATE") -- l'achat arrive au courrier : ce qui reste à acheter a pu changer
        reponseObjet(C, {}) -- la recherche relancée après l'achat : un rafraîchissement
        assertNil(projet(C), "réunie : plus de ligne de projet")
        assertEquals(C, NegoceDB.surveillance[1].id, "la ligne à la main reste")
        assertEquals(2, #survAffichees())
        assertEquals(1, #NegoceDB.surveillanceProjets)
    end)
    NegoceDB.ledger, NegoceDB.surveillance, NegoceDB.surveillanceProjets = journal, nil, nil
    finir()
    assertEquals("ok", ok and "ok" or tostring(err))
end)

---------------------------------------------------------------------------------------------------
-- Achat pour un autre perso (#88) : l'achat pour soi confirmé d'une ligne pour Bélégar est retenu « à envoyer », montré à
-- part dans l'onglet ; boîte aux lettres ouverte, le bouton sous la boîte remplit la lettre du jeu (nom entier, quantité
-- exacte : la pile coupée passe par un emplacement libre), sans l'envoyer ; l'envoi confirmé par le socle décompte.
-- Les sacs et les appels du courrier sont ceux du test ; l'envoi passe par le vrai crochet du socle (SendMail).
test("achat pour un autre perso : à envoyer, lettre préparée d'un clic, envoi confirmé qui décompte (#88)", function()
    local BEL, journal = "Player-" .. AzerothCommune.Royaume() .. "-00000BE1", NegoceDB.ledger
    local cases, cur, jointes = {}, nil, {}
    local function champ() local t return { SetText = function(_, x) t = x end, GetText = function() return t end } end
    local G, faux = {}, {
        SendMailNameEditBox = champ(), SendMailSubjectEditBox = champ(), MailFrameTab_OnClick = function() end,
        ClickSendMailItemButton = function(i)
            if cur and cur.from then jointes[i], cases[cur.from], cur = cur.n, nil, nil end
        end,
        GetSendMailItem = function(i) if jointes[i] then return "Minerai", C, 134, jointes[i] end end,
        GetSendMailItemLink = function(i) if jointes[i] then return lien(C) end end,
        ClearCursor = function() cur = nil end,
    }
    local ok, err = pcall(function()
        for n, fn in pairs(faux) do G[n], _G[n] = _G[n], fn end
        NegoceDonnees = nil
        NegoceDB.ledger, NegoceDB.aEnvoyer = {}, nil
        AC.remplir{ personnages = { [BEL] = { nom = "Bélégar Dupont" } } }
        NegoceDB.surveillance = { { id = C, qte = 3, pour = BEL, ajout = time() } }
        mode(false)
        monde({}, {})
        bouchon(C_Item, "GetItemMaxStackSizeByID", function() return 1 end)
        bouchon(_G, "GetMoney", function() return 1000000 end)
        local avant = C_AuctionHouse.PlaceBid
        bouchon(C_AuctionHouse, "PlaceBid", function(id, montant) avant(id, montant) end)
        hv(true)
        for k, auction in ipairs({ 77, 78 }) do
            if k > 1 then pret() end
            reponseObjet(C, { { 850, 1, false, auction } })
            survBouton(C):Click()
            FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", auction)
        end
        local t = NegoceDB.aEnvoyer
        assertEquals(1, #t, "cumulé : une ligne par destinataire et objet")
        assertEquals(2, t[1].qte)
        assertEquals(BEL, t[1].pour)
        assertTrue(dernierAchat(C).soi, "au Journal, pour soi")
        local texte = NegoceMarchandFrame.survEnvoi:GetText() or ""
        assertTrue(texte:find("À envoyer à Bélégar : 2 ", 1, true) ~= nil, texte)
        hv(false)
        -- Les sacs, deux emplacements : vides d'abord (l'achat est encore au courrier).
        bouchon(C_Container, "GetContainerNumSlots", function(sac) return sac == 0 and 2 or 0 end)
        bouchon(C_Container, "GetContainerItemInfo", function(sac, e) return sac == 0 and cases[e] or nil end)
        bouchon(C_Container, "PickupContainerItem", function(_, e)
            if cur and not cur.from then cases[e], cur = { itemID = cur.id, stackCount = cur.n }, nil -- la part posée
            elseif cases[e] then cur = { id = cases[e].itemID, n = cases[e].stackCount, from = e } end
        end)
        bouchon(C_Container, "SplitContainerItem", function(_, e, n)
            cases[e].stackCount, cur = cases[e].stackCount - n, { id = cases[e].itemID, n = n }
        end)
        MailFrame:Show(); FireEvent("MAIL_SHOW")
        local b = NegoceLettreBouton
        assertNotNil(b, "le bouton sous la boîte")
        assertTrue(b:IsShown())
        assertEquals("À envoyer à Bélégar : pas dans les sacs", b:GetText())
        assertTrue(not b:IsEnabled(), "rien dans les sacs : grisé")
        cases[1] = { itemID = C, stackCount = 1 }
        FireEvent("BAG_UPDATE_DELAYED")
        assertEquals("Préparer la lettre pour Bélégar (manque 1)", b:GetText())
        cases[1] = { itemID = C, stackCount = 3 } -- pris au courrier : une pile de 3, il en faut 2
        FireEvent("BAG_UPDATE_DELAYED")
        assertEquals("Préparer la lettre pour Bélégar", b:GetText())
        assertTrue(b:IsEnabled())
        b:Click()
        assertEquals("Lettre en préparation…", b:GetText())
        ecouler(1); ecouler(1) -- la part dans l'emplacement libre, puis la pièce jointe
        assertEquals("Bélégar Dupont", SendMailNameEditBox:GetText(), "« À : » au nom entier")
        assertEquals(2, jointes[1], "la quantité exacte")
        assertNil(jointes[2])
        assertEquals(1, cases[1].stackCount, "la pile coupée : 1 reste dans les sacs")
        assertNil(cases[2], "la part est partie de l'emplacement libre dans la lettre")
        assertEquals("Lettre prête : clique Envoyer", b:GetText())
        assertTrue(not b:IsEnabled(), "lettre prête : grisé")
        assertEquals(2, NegoceDB.aEnvoyer[1].qte, "rien n'est décompté avant l'envoi")
        -- Le joueur clique Envoyer : le socle confirme, à envoyer décompté, la ligne et le bouton partent.
        SendMail(SendMailNameEditBox:GetText(), SendMailSubjectEditBox:GetText(), "")
        FireEvent("MAIL_SEND_SUCCESS")
        jointes = {}
        assertEquals(0, #NegoceDB.aEnvoyer, "à 0, plus rien à envoyer")
        assertTrue(not b:IsShown(), "plus de bouton")
    end)
    MailFrame:Hide(); FireEvent("MAIL_CLOSED")
    for n in pairs(faux) do _G[n] = G[n] end
    NegoceDB.ledger, NegoceDB.surveillance, NegoceDB.aEnvoyer = journal, nil, nil
    finir()
    assertEquals("ok", ok and "ok" or tostring(err))
end)
