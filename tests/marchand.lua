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

-- Les ordres d'achat viennent du barème et du scan du socle (Ordres.lua, Negoce#113) : achats("id:qté:prix max:revente,…")
-- pose un barème et un scan dont le calcul rend ces ordres-là (scan à 1 pc, autant que la quantité ;
-- la revente doit porter le gain mini de 20 pa), une mise large (l'arrêté ; lui et NegoceDonnees rendus par lever()) et une séance neuve (time() ne
-- suit pas l'horloge avancée des tests : chacune une seconde avant la précédente, jamais la même). "" : plus aucun ordre.
local seances = 0
local function achats(liste)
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
-- Seul l'onglet affiché est à jour (13/12) : les aides passent sur leur onglet avant de lire.
local function surOnglet(i)
    local f = NegoceMarchandFrame
    if f and f:IsShown() and f.onglet ~= i and f.Tabs[i]:IsShown() then f.Tabs[i]:Click() end
end
local function lignes()
    surOnglet(1)
    local t = {}
    for _, l in ipairs(NegoceMarchandFrame.lignes) do if l:IsShown() and not l.ordre.soi then t[#t + 1] = l end end
    return t
end
local function bouton(id)
    for _, l in ipairs(lignes()) do if l.id == id then return l.bouton end end
end
local function ligne(id)
    for _, l in ipairs(lignes()) do if l.id == id then return l end end
end

-- Onglet Vendre (#57, #129) : les lots relus du Journal et le hors lot, un tableau trié, un bouton par ligne.
local function lotsAffiches()
    surOnglet(2)
    local t = {}
    for _, r in ipairs(NegoceMarchandFrame.vendre.rows) do if r:IsShown() then t[#t + 1] = r end end
    table.sort(t, function(a, b) return a:GetTop() > b:GetTop() end)
    return t
end
local function texteBouton(r) return r.cells[#r.cells]:GetText() end
-- La rangée du lot d'un objet, le texte de son bouton, son clic, sa bulle ; vente(id) : ce que fera le clic, « Poser 6 à … »
-- (la quantité sur le bouton, le prix dans la bulle seulement : ui-addon).
local function rangee(id) for _, r in ipairs(lotsAffiches()) do if r.item.id == id then return r end end end
local function texte(id) return texteBouton(rangee(id)) end
local function clic(id) local r = rangee(id); r.cells[#r.cells]:Click() end
local function bulleLot(id)
    local r = rangee(id)
    r:GetScript("OnEnter")(r)
    local t = {}
    for i = 1, GameTooltip:NumLines() do t[#t + 1] = _G["GameTooltipTextLeft" .. i]:GetText() or "" end
    GameTooltip:Hide()
    return table.concat(t, "\n")
end
local function vente(id)
    local prix = bulleLot(id):match("Clic : pose %d+ à (.-) %(24 h%)")
    return texte(id) .. (prix and (" à " .. prix) or "")
end
local function gris(t) return "|cff9d9d9d" .. t .. "|r" end

test("sans mode marchand, l'HV ouvre la fenêtre sur la Surveillance seule (#83)", function()
    mode(false)
    hv(true)
    assertTrue(AuctionHouseFrame:IsShown(), "l'HV du jeu est ouverte")
    assertTrue(visible(), "la fenêtre, pour la Surveillance")
    local f = NegoceMarchandFrame
    assertTrue(not f.Tabs[2]:IsShown(), "pas Vendre")
    assertTrue(f.Tabs[1]:IsShown() and not f.Tabs[3]:IsShown() and not f.Tabs[4]:IsShown(), "Acheter seul (#138), ni Annonces (#172) ni Bilan (#142)")
    assertTrue(f.vueAcheter:IsShown() and not f.vueVendre:IsShown())
    assertTrue(not f.intertitre:IsShown() and not f.vide:IsShown(), "ni intertitre ni « pas d'ordre » : la Surveillance seule")
    assertTrue(not f.compte:IsShown(), "pas le compte de la séance")
    hv(false)
    assertTrue(not visible(), "fermée avec l'HV")
end)

test("/negoce marchand : la fenêtre s'ouvre avec l'HV, à sa droite ; retapée, elle n'y est plus", function()
    local d = mode(true)
    assertTrue(d:find("perso de négoce", 1, true) ~= nil, d)
    hv(true)
    assertTrue(visible(), "ouverte avec l'HV")
    assertEquals(math.floor(AuctionHouseFrame:GetRight() + 0.5), math.floor(NegoceMarchandFrame:GetLeft() + 0.5) - 4)
    local arrete = NegoceDB.arrete
    NegoceDB.arrete = nil -- un nouveau joueur : la bascule pas encore faite
    FireEvent("BAG_UPDATE_DELAYED")
    assertTrue(NegoceMarchandFrame.compte:GetText():find("Bascule à faire", 1, true) ~= nil, "sans arrêté : la bascule à faire")
    NegoceDB.arrete = { mise = 10000, cote = 0, envoye = 0 }
    FireEvent("BAG_UPDATE_DELAYED")
    assertTrue(NegoceMarchandFrame.compte:IsShown() and NegoceMarchandFrame.compte:GetText():find("Dispo", 1, true) ~= nil, "le compte de la mise")
    NegoceDB.arrete = arrete
    hv(false)
    assertTrue(not visible(), "fermée avec l'HV")
    d = mode(false)
    assertTrue(d:find("désactivé", 1, true) ~= nil, d)
    hv(true)
    assertTrue(not NegoceMarchandFrame.Tabs[2]:IsShown(), "plus que la Surveillance")
    mode(true) -- HV ouverte : les onglets du marchand apparaissent tout de suite
    assertTrue(NegoceMarchandFrame.Tabs[2]:IsShown(), "le mode activé HV ouverte montre les lots")
    mode(false)
    assertTrue(not NegoceMarchandFrame.Tabs[2]:IsShown(), "le mode retiré HV ouverte les cache")
    assertTrue(NegoceMarchandFrame.vueAcheter:IsShown(), "et revient à Acheter, la Surveillance seule")
    hv(false)
end)

test("onglet Bilan (#142) : la courbe de la mise, du disponible et du mis de côté depuis l'arrêté", function()
    mode(true)
    local t, moi = time(), UnitGUID("player")
    bouchon(NegoceDB, "arrete", { mise = 100000, cote = 0, envoye = 0, dernier = t - 3 * 86400, apres = t - 3 * 86400 })
    bouchon(NegoceDB, "ledger", {
        { kind = "achat_hv", t = t - 2 * 86400, id = 2589, qty = 10, money = -20000, who = moi, revente = 3000, seance = t - 2 * 86400 },
        { kind = "vente_hv", t = t - 86400, id = 2589, qty = 10, money = 28500, who = moi, unit = 3000 } })
    hv(true)
    local f = NegoceMarchandFrame
    assertTrue(f.Tabs[4]:IsShown(), "l'onglet Bilan sur le perso de négoce")
    f.Tabs[4]:Click()
    assertTrue(f.vueBilan:IsShown() and not f.vueVendre:IsShown() and not f.vueAcheter:IsShown(), "la vue Bilan seule")
    local pts = f.vueBilan.points
    assertTrue(#pts >= 20 and #pts <= 26, "un point toutes les 3 h depuis l'arrêté : " .. #pts)
    assertEquals(pts[#pts].compte.mise, 104250) -- + la moitié du gain de 8 500
    assertTrue(not f.vueBilan.vide:IsShown() and f.vueBilan.lignes[1]:IsShown(), "les lignes tracées")
    -- le survol : le point le plus proche de la souris, sa bulle (date, mise, disponible, mis de côté, engagé), le trait vertical
    local v = f.vueBilan
    assertEquals(v.plusProche(v.echelle.w), #pts)
    assertEquals(v.plusProche(-50), 1)
    v.bulle(#pts)
    assertTrue(GameTooltip:IsShown() and v.repere:IsShown(), "bulle et trait")
    assertEquals(GameTooltip:NumLines(), 6)
    assertEquals(_G["GameTooltipTextLeft6"]:GetText(), "Gain de la session (en cours)")
    assertEquals(_G["GameTooltipTextLeft2"]:GetText(), "Mise")
    assertEquals(_G["GameTooltipTextRight2"]:GetText(), AzerothCommune.Argent(104250))
    v.bulle(nil)
    assertTrue(not GameTooltip:IsShown() and not v.repere:IsShown(), "survol fini")
    -- #144 : les sessions de 17 h à 17 h depuis l'arrêté (3 jours : 2 ou 3 complètes), puis celle en cours ; somme = le gain
    -- depuis la première coupure (le stock au prix payé sans barème ni scan : 10 achetés à 20 pa, vendus 28 po 50 net)
    local ss = f.vueBilan.sessions
    assertTrue(#ss >= 3 and #ss <= 4, "sessions : " .. #ss)
    assertEquals(ss[1].debut, t - 3 * 86400) -- la première session part de la resynchronisation, jamais oubliée (15/12)
    local somme = 0
    for _, s in ipairs(ss) do somme = somme + s.gain end
    assertEquals(somme, 8500)
    assertEquals(f.vueBilan.total, 8500)
    local montrees = 0
    for _, b in ipairs(f.vueBilan.barres) do if b.fond:IsShown() then montrees = montrees + 1 end end
    assertEquals(montrees, #ss) -- une barre par session
    assertEquals(ss[#ss].fin, f.vueBilan.points[#f.vueBilan.points].t)
    local texte = f.vueBilan.phrase:GetText()
    assertTrue(texte:find("Gain réalisé depuis le", 1, true) ~= nil and texte:find("moyenne", 1, true) ~= nil, texte)
    hv(false)
    lever()
end)

test("onglet Bilan : sans coupure de 17 h depuis la resynchronisation, la session en cours part d'elle", function()
    mode(true)
    local t, moi = time(), UnitGUID("player")
    bouchon(NegoceDB, "arrete", { mise = 100000, cote = 0, envoye = 0, dernier = t - 60, apres = t - 60, lots = {
        { cle = "2589:1", id = 2589, seance = t - 60, who = moi, achete = 10, reste = 10, cout = 20000, depots = 0, ventes = 0,
          vendu = 0, retours = 0, revente = 3000, t0 = t - 60 } } })
    bouchon(NegoceDB, "ledger", { { kind = "vente_hv", t = t - 30, id = 2589, qty = 10, money = 28500, who = moi, unit = 3000 } })
    hv(true)
    local f = NegoceMarchandFrame
    f.Tabs[4]:Click()
    local ss = f.vueBilan.sessions
    assertEquals(#ss, 1)
    assertEquals(ss[1].debut, t - 60)
    -- la courbe aussi part de la resynchronisation : deux points tout de suite, donc tracée et survolable
    assertEquals(#f.vueBilan.points, 2)
    assertEquals(f.vueBilan.points[1].t, t - 60)
    assertTrue(f.vueBilan.lignes[1]:IsShown() and not f.vueBilan.vide:IsShown(), "courbe tracée")
    assertEquals(ss[1].gain, 8500) -- le réalisé (#151) : vendu 28 500 contre un coût de 20 000
    assertEquals(f.vueBilan.valeurLatent, 0) -- tout vendu : plus de latent
    assertTrue(f.vueBilan.latent:GetText():find("Latent du stock", 1, true) ~= nil, f.vueBilan.latent:GetText())
    local texte = f.vueBilan.phrase:GetText()
    assertTrue(texte:find("Gain réalisé depuis le", 1, true) ~= nil and texte:find("moyenne", 1, true) == nil, texte)
    assertEquals(f.vueBilan.barres[1].gain:GetText(), AzerothCommune.ArgentSigne(8500))
    hv(false)
    lever()
end)

test("la case des options règle le même mode", function()
    mode(false)
    assertNotNil(NegoceCaseMarchand, "case sur la page Négoce des options")
    assertTrue(not NegoceCaseMarchand:GetChecked())
    NegoceCaseMarchand:Click()
    hv(true)
    assertTrue(visible() and NegoceMarchandFrame.Tabs[2]:IsShown(), "case cochée : le mode marchand à l'HV")
    hv(false)
    mode(false)
    assertTrue(not NegoceCaseMarchand:GetChecked(), "/negoce marchand décoche la case")
end)

test("Bascule (#159) : seule, à la boîte ouverte après un relevé de l'HV, une fois ; plus de Resynchroniser aux options", function()
    assertTrue(NegoceResynchroniser == nil and StaticPopupDialogs.NEGOCE_RESYNCHRONISER == nil, "options sans Resynchroniser ni écarts")
    local moi = UnitGUID("player")
    local avant, arrete, faite, owned = NegoceDB.ledger, NegoceDB.arrete, NegoceDB.bascule, NegoceDB.owned
    local ok, err = pcall(function()
        mode(true)
        -- un lot ouvert de 5 ; en vrai : 3 au courrier, 2 en annonce en cours, 4 dans une annonce au terme passé (pas comptés)
        NegoceDB.ledger = { { t = time() - 60, who = moi, kind = "achat_hv", id = 2589, qty = 5, money = -50, revente = 20, seance = 1 } }
        NegoceDB.arrete, NegoceDB.bascule, NegoceDB.owned = { mise = 1000, cote = 0, envoye = 0 }, nil, nil
        AC.remplir{ cours = { [2589] = { min = 100, qty = 40 } } }
        local lettres, plusTard = { 1200, 350 }, nil
        bouchon(_G, "GetInboxNumItems", function() return #lettres end)
        -- la première lettre porte les 3 objets : le socle relève le courrier sur MAIL_INBOX_UPDATE, avant la bascule
        bouchon(_G, "GetInboxHeaderInfo", function(i) return nil, nil, "Hôtel des ventes", "Enchère réussie", lettres[i], 0, 29, i == 1 and 1 or 0 end)
        bouchon(_G, "GetInboxItemLink", function(i, a) return i == 1 and a == 1 and "|cffffffff|Hitem:2589::::::::1:::::|h[Étoffe de lin]|h|r" or nil end)
        bouchon(_G, "GetInboxItem", function(i, a) if i == 1 and a == 1 then return "Étoffe de lin", 2589, nil, 3 end end)
        bouchon(_G, "GetMoney", function() return 5000 end)
        bouchon(C_Timer, "After", function(_, fn) plusTard = fn end)
        local function boite() plusTard = nil; FireEvent("MAIL_INBOX_UPDATE"); return dits(function() if plusTard then plusTard() end end) end
        MailFrame:Show()
        local d = boite()
        assertTrue(d:find("passe à l'HV", 1, true) ~= nil and NegoceDB.bascule == nil, "sans relevé de l'HV : pas de bascule, un message : " .. d)
        assertEquals("", boite(), "le message une fois par ouverture")
        NegoceDB.owned = { [moi] = { t = time(), q = { [2589] = 6 }, a = {
            [71] = { id = 2589, q = 2, unit = 150, terme = time() + 3600 }, [72] = { id = 2589, q = 4, unit = 150, terme = time() - 10 } } } }
        d = boite()
        assertTrue(d:find("bascule faite", 1, true) ~= nil, d)
        local a = NegoceDB.arrete
        assertNotNil(NegoceDB.bascule, "notée faite")
        assertEquals(1, #a.lots, "un lot de reprise")
        assertEquals(5, a.lots[1].reste, "en main (3) + annonce en cours (2), sans l'annonce au terme passé")
        assertEquals(5000 + 1200 + 350 + a.lots[1].cout, a.mise, "mise = or + lettres + lots de reprise")
        assertEquals(3, a.stock[moi][2589], "stock de référence : ce qu'il a en main")
        NegoceDB.arrete = { mise = 1, cote = 0, envoye = 0 }
        assertEquals("", boite(), "une seule fois")
        assertEquals(1, NegoceDB.arrete.mise, "l'arrêté n'est pas repris")
        MailFrame:Hide()
    end)
    NegoceDB.ledger, NegoceDB.arrete, NegoceDB.bascule, NegoceDB.owned = avant, arrete, faite, owned
    lever()
    AC.remplir{}
    mode(false)
    if not ok then error(err, 0) end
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

test("en-tête : l'âge du barème, Recharger au-delà d'une heure ; le scan de l'HV ; le voile pendant la synchro (13/12)", function()
    mode(true)
    hv(true)
    achats("2771:7:90:1800")
    local f = NegoceMarchandFrame
    f.majEntete()
    assertEquals("Acheter", f.Tabs[1]:GetText(), "plus d'âge sur l'onglet")
    assertEquals("Barème 0 min", f.boutonBareme:GetText())
    assertTrue(not f.boutonBareme:IsEnabled())
    NegoceDonnees.bareme.t = time() - 2 * 3600
    f.majEntete()
    assertEquals("Recharger · barème 2 h", f.boutonBareme:GetText())
    assertTrue(f.boutonBareme:IsEnabled())
    NegoceDonnees.bareme = nil
    FireEvent("BAG_UPDATE_DELAYED")
    assertEquals(0, #lignes(), "sans barème : pas d'ordre d'achat")
    f.majEntete()
    assertTrue(f.boutonBareme:GetText():find("Sans barème", 1, true) ~= nil, f.boutonBareme:GetText())
    -- le scan : son état sur le bouton ; le voile pendant la synchro, et les recherches attendent
    local etat = { prochain = 754 }
    bouchon(AzerothCommune, "EtatHV", function() return etat end)
    local demandes = 0
    bouchon(AzerothCommune, "ScannerHV", function() demandes = demandes + 1; return true end)
    f.majEntete()
    assertEquals("Scan dans 12:34", f.boutonScan:GetText())
    assertTrue(not f.boutonScan:IsEnabled() and not f.voile:IsShown())
    etat = { prochain = 0 }
    f.majEntete()
    assertEquals("Scanner l'HV", f.boutonScan:GetText())
    f.boutonScan:Click()
    assertEquals(1, demandes)
    etat = { synchro = "demande", demandeDepuis = 40, prochain = 900 }
    f.majEntete()
    assertEquals("1/2 Demande… 40 s", f.boutonScan:GetText())
    assertTrue(not f.voile:IsShown(), "pendant la demande (jusqu'à 3 min) : pas de voile")
    etat = { synchro = "arrivee", recu = 12000, prochain = 900 }
    f.majEntete()
    assertEquals("1/2 Arrivée 12000", f.boutonScan:GetText())
    assertTrue(f.voile:IsShown(), "le voile")
    assertTrue(f.voile.detail:GetText():find("12000 reçues", 1, true) ~= nil, f.voile.detail:GetText())
    local envoyees = 0
    bouchon(C_AuctionHouse, "SendSearchQuery", function() envoyees = envoyees + 1 end)
    bouchon(C_AuctionHouse, "SearchForItemKeys", function() envoyees = envoyees + 1 end)
    NegoceDB.surveillance = { { id = 2589, qte = 1, pour = UnitGUID("player"), ajout = time() } }
    hv(false); hv(true) -- rouverte en pleine synchro : tout est en file, rien ne part
    FireEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
    assertEquals(0, envoyees, "pas de recherche pendant la synchro")
    NegoceDB.surveillance = nil
    etat = { synchro = "lecture", lecture = 0.4, prochain = 900 }
    f.majEntete()
    assertEquals("2/2 Lecture 40 %", f.boutonScan:GetText())
    etat = { prochain = 899, aEcrire = true }
    f.majEntete()
    assertTrue(not f.voile:IsShown(), "fini : plus de voile")
    assertEquals("Recharger · 14:59", f.boutonScan:GetText())
    assertTrue(f.boutonScan:IsEnabled())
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
    bouchon(C_AuctionHouse, "GetBrowseResults", function() return {} end)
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
-- Les ventes (#117 : plus de ligne collée) : un lot par objet, posé au plancher de sa revente (payé 1 pc : conseil « revente »,
-- ou « vendre » au-dessus) : A 6 à 100, B_ 5 à 300, C et D 3 à 50 (à l'unité), E 4 à 100, F 2 à 100 (hors des sacs), G 9 à
-- 100 (4 dans les sacs). donnees : le Donnees.lua du test (celui du disque ne joue pas) ; son barème reçoit le débit de C et
-- D (9 par jour : pas borné à un en vente à la fois).
local DONNEES = NegoceDonnees
local function preparer(donnees)
    local moi, journal = UnitGUID("player"), {}
    for _, v in ipairs({ { A, 6, 100 }, { B_, 5, 300 }, { C, 3, 50 }, { D, 3, 50 }, { E, 4, 100 }, { F, 2, 100 }, { G, 9, 100 } }) do
        journal[#journal + 1] = { t = time() - 3600, who = moi, kind = "achat_hv", id = v[1], qty = v[2], money = -v[2], revente = v[3], seance = 1 }
    end
    bouchon(NegoceDB, "ledger", journal)
    bouchon(NegoceDB, "arrete", { mise = 10000000, cote = 0, envoye = 0 })
    bouchon(NegoceDB, "owned", nil)
    -- Les annonces du simulateur ne sont pas les nôtres : sans elles, le relevé de mes annonces (Negoce#155) n'inscrit rien.
    bouchon(C_AuctionHouse, "GetNumOwnedAuctions", function() return 0 end)
    NegoceDonnees = donnees or {}
    local b = NegoceDonnees.bareme or {}
    b[C], b[D], NegoceDonnees.bareme = b[C] or { d = 9 }, b[D] or { d = 9 }, b
    mode(true)
    monde({ { A, 20 }, { B_, 10 }, { C, 3 }, { D, 3 }, { E, 10 }, { G, 4 } }, { [A] = true, [B_] = true, [E] = true, [G] = true }, { [D] = true })
    hv(true)
    assertEquals(0, #requetes, "d'abord la liste de l'HV filtrée sur nos objets")
    assertEquals(table.concat({ A, B_, C, D, E, F, G }, ","), table.concat(liste or {}, ","), "la liste : nos 7 lots")
    FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") -- la liste est montrée : les recherches objet par objet
end
local function finir() hv(false); mode(false); lever(); NegoceDonnees = DONNEES end

test("recherches une à une, puis le prix et l'état sur chaque bouton", function()
    local ok, err = pcall(function()
        preparer()
        assertEquals(1, #requetes, "une recherche à la fois")
        assertEquals(A, requetes[1])
        assertEquals(gris("Recherche..."), texte(A))
        clic(A)
        assertEquals(0, #poses, "pas de prix : pas de pose")
        reponseMarchandise(A, { { 120, 50 }, { 130, 10 } })         -- moins cher au-dessus du plancher : aligné
        assertEquals(B_, requetes[2], "la suivante après la réponse")
        reponseMarchandise(B_, { { 250, 40 } })                     -- sous le plancher : au plancher, au-dessus
        reponseObjet(C, { { 80, 1, true }, { 90, 1 } })             -- l'annonce la moins chère est à moi : pas de coupe
        reponseObjet(D, { { 80, 17 }, { 95, 1 } })                  -- à l'unité : 1 pc dessous (80 = prix d'une, 17 en vente)
        reponseMarchandise(E, {})                                   -- personne : le plancher
        reponseObjet(F, {})                                         -- hors des sacs : le lot est cherché par son id
        reponseMarchandise(G, { { 150, 5 } })                       -- 4 dans les sacs pour 9
        assertEquals(table.concat({ A, B_, C, D, E, F, G }, ","), table.concat(requetes, ","))
        -- Comme l'HV du jeu : marchandise par son id ; à l'unité par la clé de l'objet des sacs, l'équipement par la recherche de vente.
        assertEquals("recherche", comment[A])
        assertEquals("recherche", comment[C])
        assertEquals(7, cles[C].itemLevel, "la clé de l'objet des sacs")
        assertEquals("vente", comment[D])
        assertEquals(0, cles[D].itemLevel, "équipement : sans niveau d'objet, comme le jeu")
        assertEquals("recherche", comment[F])
        assertEquals("Poser 6 à " .. P(120), vente(A))
        assertEquals("Poser 5 à " .. P(300), vente(B_))
        assertTrue(bulleLot(B_):find("au plancher, au-dessus du moins cher", 1, true) ~= nil, bulleLot(B_))
        assertEquals("Poser 1 / 2 à " .. P(80), vente(C), "un des 3 déjà en vente")
        assertEquals("Poser 1 / 3 à " .. P(79), vente(D))
        assertEquals("Poser 4 à " .. P(100), vente(E))
        assertEquals(gris("hors des sacs"), texte(F))
        assertEquals("Poser 4 à " .. P(150), vente(G), "ce qui est dans les sacs")
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("HV fermée puis rouverte : les prix sont là tout de suite, puis remplacés par les recherches relancées", function()
    local ok, err = pcall(function()
        preparer()
        reponseMarchandise(A, { { 120, 50 } })
        assertEquals("Poser 6 à " .. P(120), vente(A))
        FireEvent("AUCTION_HOUSE_CLOSED")
        FireEvent("AUCTION_HOUSE_SHOW")
        assertEquals("Poser 6 à " .. P(120), vente(A), "le prix gardé, sans attendre")
        FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        assertEquals(A, requetes[#requetes], "la recherche relancée")
        reponseMarchandise(A, { { 110, 50 } })
        assertEquals("Poser 6 à " .. P(110), vente(A), "remplacé par la nouvelle réponse")
        FireEvent("AUCTION_HOUSE_CLOSED")
        ecouler(601)
        FireEvent("AUCTION_HOUSE_SHOW")
        assertEquals(gris("Recherche..."), texte(A), "plus de 10 min : oublié")
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("liste groupée (26/12) : tous les prix d'un coup, avant la recherche de chacun ; un prix changé attend son détail", function()
    local ok, err = pcall(function()
        preparer()
        reponseMarchandise(A, { { 120, 50 } })
        reponseMarchandise(B_, { { 310, 5 } })
        assertEquals("Poser 6 à " .. P(120), vente(A))
        local function prix(id)
            for _, l in ipairs(lotsAffiches()) do if l.item.id == id then return l.cells[5]:GetText() end end
        end
        bouchon(C_AuctionHouse, "GetBrowseResults", function() return {
            { itemKey = { itemID = A }, minPrice = 110, totalQuantity = 9 }, { itemKey = { itemID = B_ }, minPrice = 310, totalQuantity = 5 },
            { itemKey = { itemID = E }, minPrice = 140, totalQuantity = 3 } } end)
        FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        assertEquals(AzerothCommune.ArgentCourt(110), prix(A), "le prix changé, affiché tout de suite")
        assertEquals(AzerothCommune.ArgentCourt(140), prix(E), "jamais recherché : son prix est là")
        assertEquals(gris("Recherche..."), texte(A), "pas de pose sur un détail périmé")
        assertEquals("Poser 5 à " .. P(310), vente(B_), "prix inchangé : le bouton reste prêt")
        reponseMarchandise(A, { { 110, 9 } })
        assertEquals("Poser 6 à " .. P(110), vente(A))
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

-- Plafond (#74) : prix posé = max(plancher, min(moins cher aligné, plafond)) ; plafond du barème, sinon de Donnees.lua
-- (l'atelier de l'auteur seulement, #117), sinon 3 × plancher.
test("plafond : aligné dessous, au plafond dessus, 3 × plancher sans données, jamais sous le plancher", function()
    local ok, err = pcall(function()
        preparer({ t = 0, plafond = { [A] = 200, [B_] = 400, [E] = 900, [G] = 50 }, bareme = { [E] = { pl = 250 } } })
        reponseMarchandise(A, { { 150, 50 } })                      -- sous le plafond (200) : aligné
        reponseMarchandise(B_, { { 900, 1 } })                      -- annonce isolée au-dessus du plafond (400) : au plafond
        reponseObjet(C, { { 30, 1 } })                              -- marché sous le plancher (50) : au plancher, au-dessus
        reponseObjet(D, { { 80, 17 } })                             -- sans données, sous 3 × plancher (150) : 1 pc dessous
        reponseMarchandise(E, { { 500, 3 } })                       -- le plafond du barème (250) d'abord, pas celui de Donnees.lua
        reponseMarchandise(G, { { 900, 5 } })                       -- plafond (50) sous le plancher (100) : le plancher
        assertEquals("Poser 6 à " .. P(150), vente(A))
        assertEquals("Poser 5 à " .. P(400), vente(B_))
        assertEquals("Poser 1 / 3 à " .. P(50), vente(C))
        assertEquals("Poser 1 / 3 à " .. P(79), vente(D))
        assertEquals("Poser 4 à " .. P(250), vente(E))
        assertEquals("Poser 4 à " .. P(100), vente(G))
        local b = bulleLot(B_)
        assertTrue(b:find("Moins cher hors marché : posé à " .. P(400), 1, true) ~= nil, b)
        b = bulleLot(A)
        assertTrue(b:find("hors marché", 1, true) == nil, b)
        b = bulleLot(C)
        assertTrue(b:find("au-dessus du moins cher", 1, true) ~= nil and b:find("hors marché", 1, true) == nil, b)
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("clic : un seul PostCommodity (quantité, prix, 24 h), puis en vente et au Journal", function()
    local ok, err = pcall(function()
        preparer()
        reponseMarchandise(A, { { 120, 50 } })
        local n = #NegoceDB.ledger
        clic(A)
        assertEquals(1, #poses, "un clic, un appel")
        local p = poses[1]
        assertEquals("PostCommodity", p[1])
        assertEquals(3, p[3], "24 h (durée 3 de Forever)")
        assertEquals(6, p[4])
        assertEquals(120, p[5])
        assertEquals(A, C_Item.GetItemID(p[2]), "l'objet pris dans les sacs")
        clic(A)
        assertEquals(1, #poses, "en attente de la pose : le clic ne fait rien")
        assertEquals(n, #NegoceDB.ledger, "au Journal seulement une fois créée par le jeu (#44)")
        FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 1)
        local e = NegoceDB.ledger[#NegoceDB.ledger]
        assertEquals(n + 1, #NegoceDB.ledger)
        assertEquals("mise_hv", e.kind)
        assertEquals(A, e.id)
        assertEquals(72, e.deposit)
        pret()
        assertEquals(A, requetes[#requetes], "l'objet recherché à nouveau")
        reponseMarchandise(A, { { 120, 6, true }, { 120, 50 } })
        assertEquals(nil, rangee(A), "tout en vente : le lot quitte Vendre, ses annonces sont dans Annonces (#172)")
        assertEquals(1, #poses, "tout en vente : plus rien à poser")
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("onglet Annonces (#172) : une ligne par annonce du relevé, le pied En vente ; Vendre garde ce qui est hors de l'HV", function()
    local ok, err = pcall(function()
        preparer()
        local moi, f = UnitGUID("player"), NegoceMarchandFrame
        -- A tout posé (6 sur 6), B_ posé en partie (3 posés, 1 vendu : 2 en vente sur 5)
        NegoceDB.ledger[#NegoceDB.ledger + 1] = { t = time() - 60, who = moi, kind = "mise_hv", id = B_, qty = 3, money = -36,
            unit = 300, terme = time() + 630, annonce = 502 }
        NegoceDB.owned = { [moi] = { t = time(), q = { [A] = 6, [B_] = 2 }, a = {
            [501] = { q = 6, id = A, unit = 120, terme = time() + 5 * 3600 + 60 },
            [502] = { q = 2, id = B_, unit = 300, terme = time() + 630 } } } }
        FireEvent("BAG_UPDATE_DELAYED")
        assertEquals(nil, rangee(A), "tout posé : plus dans Vendre")
        assertEquals("3/5", rangee(B_).cells[2]:GetText(), "posé en partie : le reste hors de l'HV")
        assertEquals("Annonces", f.Tabs[3]:GetText())
        assertTrue(f.Tabs[3]:IsShown(), "l'onglet sur le perso de négoce")
        f.Tabs[3]:Click()
        assertTrue(f.vueAnnonces:IsShown() and not f.vueVendre:IsShown())
        local r = {}
        for _, x in ipairs(f.annonces.rows) do if x:IsShown() then r[#r + 1] = x end end
        table.sort(r, function(a, b) return a.item.terme < b.item.terme end) -- sans chance (#174) : l'ordre n'est pas dit
        assertEquals(2, #r, "une ligne par annonce")
        assertEquals(B_, r[1].item.id)
        assertEquals("2/3", r[1].cells[2]:GetText(), "restante / posée (mise_hv du Journal)")
        assertEquals(AzerothCommune.ArgentCourt(300), r[1].cells[3]:GetText())
        assertEquals("10 min", r[1].cells[6]:GetText())
        assertEquals("6", r[2].cells[2]:GetText(), "sans mise_hv au Journal : posée = restante")
        assertEquals("5 h", r[2].cells[6]:GetText())
        assertEquals("En vente : 2 annonces · 8 unités · net " .. AzerothCommune.ArgentCourt(6 * 114 + 2 * 285)
            .. "     Vendu : 0 unité · net " .. AzerothCommune.ArgentCourt(0), f.enVente:GetText())
        assertTrue(not f.annoncesVide:IsShown())
        NegoceDB.owned = nil
        FireEvent("BAG_UPDATE_DELAYED")
        assertTrue(f.annoncesVide:IsShown(), "sans relevé : aucune annonce")
    end)
    finir()
    assertEquals("", ok and "" or tostring(err))
end)

test("onglet Annonces : l'objet d'une annonce toute posée (ni sacs, ni Vendre) est recherché (lot-13-12-annonces)", function()
    local ok, err = pcall(function()
        preparer()
        local moi, f, X = UnitGUID("player"), NegoceMarchandFrame, 424242
        NegoceDB.owned = { [moi] = { t = time(), q = { [X] = 5 }, a = { [601] = { q = 5, id = X, unit = 100, terme = time() + 3600 } } } }
        local enCours = requetes[#requetes] -- la recherche laissée en cours par preparer() : sa réponse libère la file
        while #requetes > 0 do table.remove(requetes) end
        f.Tabs[3]:Click()
        for _ = 1, 10 do if enCours then reponseMarchandise(enCours, {}) end pret() enCours = requetes[#requetes] end
        local vu = false
        for _, r in ipairs(requetes) do if r == X then vu = true end end
        assertTrue(vu, "recherché à l'ouverture de l'onglet : " .. table.concat(requetes, ","))
    end)
    finir()
    assertEquals("", ok and "" or tostring(err))
end)

test("onglet Annonces (#173) : recherches à l'ouverture, devant nous en jauge de l'attente, Dépassée, survol en tête, âge", function()
    local ok, err = pcall(function()
        preparer()
        local moi, f = UnitGUID("player"), NegoceMarchandFrame
        NegoceDonnees.bareme[A] = { d = 48 } -- 2 par heure
        NegoceDB.ledger[#NegoceDB.ledger + 1] = { t = time() - 60, who = moi, kind = "mise_hv", id = A, qty = 6, money = -72,
            unit = 120, terme = time() + 5 * 3600 + 60, annonce = 501, devant = 3, memePrix = 0 }
        NegoceDB.owned = { [moi] = { t = time(), q = { [A] = 14, [B_] = 8 }, a = {
            [501] = { q = 6, id = A, unit = 120, terme = time() + 5 * 3600 + 60 },
            [502] = { q = 2, id = B_, unit = 300, terme = time() + 630 } } } }
        while #requetes > 0 do table.remove(requetes) end
        f.Tabs[3]:Click()
        reponseMarchandise(A, { { 110, 3 }, { 120, 6, true }, { 130, 50 } })
        local function ligne(id)
            for _, x in ipairs(f.annonces.rows) do if x:IsShown() and x.item.id == id then return x end end
        end
        local r = ligne(A)
        local devant = r.cells[4]:GetText()
        assertTrue(devant:find("3 devant · 1 h", 1, true) ~= nil, "3 moins chères, 2 par heure : " .. devant)
        assertTrue(devant:find(":128:140:51|t", 1, true) ~= nil, "l'attente tient avant l'échéance : verte")
        assertTrue(r.cells[1]:GetText():find("Dépassée", 1, true) ~= nil, "un autre moins cher")
        assertEquals("0 min", r.cells[5]:GetText(), "l'âge de la donnée")
        assertEquals("–", ligne(B_).cells[4]:GetText(), "pas encore de recherche")
        -- survol : B_ en tête de file, sa réponse sans débit connu : « N devant » seul ; personne de moins cher
        ligne(B_):GetScript("OnEnter")(ligne(B_))
        GameTooltip:Hide()
        pret()
        assertEquals(B_, requetes[#requetes], "le survol passe l'objet en tête")
        reponseMarchandise(B_, { { 300, 2, true }, { 300, 4 } })
        assertEquals("4 devant", ligne(B_).cells[4]:GetText(), "même prix, posées après (inconnu à la pose : tout compte)")
        assertTrue(ligne(B_).cells[1]:GetText():find("Dépassée", 1, true) == nil)
        -- au-delà de 15 min : grisée
        ecouler(16 * 60)
        FireEvent("BAG_UPDATE_DELAYED")
        devant = ligne(A).cells[4]:GetText()
        assertTrue(devant:find(":155:138:131|t", 1, true) ~= nil and devant:find("|cff9d9d9d", 1, true) ~= nil, "grisée : " .. devant)
        assertEquals("16 min", ligne(A).cells[5]:GetText())
        -- l'attente plus longue que le temps restant : rouge
        reponseMarchandise(A, { { 110, 30 }, { 120, 6, true } })
        assertTrue(ligne(A).cells[4]:GetText():find(":194:83:76|t", 1, true) ~= nil, "15 h d'attente pour 5 h : rouge")
    end)
    finir()
    assertEquals("", ok and "" or tostring(err))
end)

test("onglet Annonces (#174) : chance à l'échéance triée croissante, garder ou Annuler (CancelAuction) ; rien sans mu ni moments", function()
    local ok, err = pcall(function()
        preparer()
        local moi, f = UnitGUID("player"), NegoceMarchandFrame
        -- A : 6 à 120 derrière 300 à 110 (5 par heure, 5 h), le marché à 1,37 fois son niveau : Annuler. B_ : seule, 2 unités
        -- au prix habituel : garder.
        NegoceDonnees.bareme[A] = { d = 120, mu = 5, n72 = 80 }
        NegoceDonnees.bareme[B_] = { d = 120, mu = 5, n72 = 300 }
        NegoceDonnees.bareme.regle = { moments = { 1, 1, 1, 1, 1, 1 } }
        NegoceDB.owned = { [moi] = { t = time(), q = { [A] = 6, [B_] = 2 }, a = {
            [501] = { q = 6, id = A, unit = 120, terme = time() + 5 * 3600 + 60 },
            [502] = { q = 2, id = B_, unit = 300, terme = time() + 5 * 3600 } } } }
        local annule
        bouchon(C_AuctionHouse, "CancelAuction", function(id) annule = id end)
        f.Tabs[3]:Click()
        reponseMarchandise(A, { { 110, 300 }, { 120, 6, true } })
        reponseMarchandise(B_, { { 300, 2, true } })
        local r = {}
        for _, x in ipairs(f.annonces.rows) do if x:IsShown() then r[#r + 1] = x end end
        table.sort(r, function(a, b) return a:GetTop() > b:GetTop() end)
        assertEquals(A, r[1].item.id, "la chance la plus basse d'abord")
        assertEquals("2 %", r[1].cells[7]:GetText())
        assertEquals("75 %", r[2].cells[7]:GetText(), "2 unités sur les 25 à venir : pas gagné, d'autres passeront devant")
        assertEquals("Annuler", r[1].cells[8]:GetText())
        assertEquals("|cff9d9d9dgarder|r", r[2].cells[8]:GetText())
        r[2].cells[8]:Click()
        assertEquals(nil, annule, "garder : le clic ne fait rien")
        r[1].cells[8]:Click()
        assertEquals(501, annule, "Annuler : CancelAuction de l'annonce")
        -- une annonce jamais vue à la pose (dépôt 0 au Journal) : le dépôt est recalculé, trop lourd ici → garder
        bouchon(AzerothCommune, "Depot", function() return 1000 end)
        NegoceDB.ledger[#NegoceDB.ledger + 1] = { t = time(), who = moi, kind = "mise_hv", id = A, qty = 6, money = 0, unit = 120, annonce = 501, deposit = 0 }
        FireEvent("BAG_UPDATE_DELAYED")
        for _, x in ipairs(f.annonces.rows) do
            if x:IsShown() then assertEquals("|cff9d9d9dgarder|r", x.cells[8]:GetText()) end
        end
        -- un vieux Negoce_Donnees (sans moments) : ni chance ni conseil
        NegoceDonnees.bareme.regle = {}
        FireEvent("BAG_UPDATE_DELAYED")
        for _, x in ipairs(f.annonces.rows) do
            if x:IsShown() then
                assertEquals("–", x.cells[7]:GetText())
                assertTrue(not x.cells[8]:IsShown(), "pas de bouton")
            end
        end
    end)
    finir()
    assertEquals("", ok and "" or tostring(err))
end)

test("onglet Annonces (#175) : Vendu depuis 17 h sous les annonces, grisé ; une vente d'avant absente ; pied Vendu", function()
    local ok, err = pcall(function()
        preparer()
        local moi, f = UnitGUID("player"), NegoceMarchandFrame
        -- B_ posé 3, 1 vendu dans la session (reste 2 en vente) ; A vendu 2 avant la coupure : absent
        local L = NegoceDB.ledger
        L[#L + 1] = { t = time() - 60, who = moi, kind = "mise_hv", id = B_, qty = 3, money = -36, unit = 300,
            terme = time() + 3600, annonce = 502, deposit = 36 }
        L[#L + 1] = { t = time(), who = moi, kind = "vente_hv", id = B_, qty = 1, money = 285 + 12, unit = 300, gross = 300,
            cut = 15, deposit = 12, annonce = 502, src = "releve" }
        L[#L + 1] = { t = time() - 2 * 86400, who = moi, kind = "vente_hv", id = A, qty = 2, money = 228, unit = 120, deposit = 0 }
        NegoceDB.owned = { [moi] = { t = time(), q = { [B_] = 2 }, a = {
            [502] = { q = 2, id = B_, unit = 300, terme = time() + 3600 } } } }
        f.Tabs[3]:Click()
        local r = {}
        for _, x in ipairs(f.annonces.rows) do if x:IsShown() then r[#r + 1] = x end end
        table.sort(r, function(a, b) return a:GetTop() > b:GetTop() end)
        assertEquals(3, #r, "l'annonce, l'intertitre, une vente")
        assertEquals("2/3", r[1].cells[2]:GetText(), "le reste en haut")
        assertTrue(r[2].cells[1]:GetText():find("Vendu depuis", 1, true) ~= nil, "l'intertitre : " .. r[2].cells[1]:GetText())
        assertEquals(B_, r[3].item.id, "la part vendue en bas")
        assertEquals("|cff9d9d9d1|r", r[3].cells[2]:GetText())
        assertEquals("|cff9d9d9d" .. AzerothCommune.ArgentCourt(300) .. "|r", r[3].cells[3]:GetText())
        assertEquals("|cff9d9d9dnet reçu " .. AzerothCommune.ArgentCourt(285) .. "|r", r[3].cells[4]:GetText())
        assertTrue(not r[3].cells[8]:IsShown(), "pas de bouton")
        assertTrue(f.enVente:GetText():find("Vendu : 1 unité · net " .. AzerothCommune.ArgentCourt(285), 1, true) ~= nil, f.enVente:GetText())
        -- trié par une autre colonne : les vendues restent dessous
        f.annonces.sort = { key = "q", desc = false }
        f.annonces:Refresh()
        r = {}
        for _, x in ipairs(f.annonces.rows) do if x:IsShown() then r[#r + 1] = x end end
        table.sort(r, function(a, b) return a:GetTop() > b:GetTop() end)
        assertEquals("2/3", r[1].cells[2]:GetText(), "l'annonce reste en tête")
        -- sans annonce en cours : « Aucune annonce » garde sa place, les ventes dessous
        NegoceDB.owned = nil
        FireEvent("BAG_UPDATE_DELAYED")
        assertTrue(f.annoncesVide:IsShown())
        r = {}
        for _, x in ipairs(f.annonces.rows) do if x:IsShown() then r[#r + 1] = x end end
        assertEquals(3, #r, "la place du texte vide, l'intertitre, la vente")
    end)
    finir()
    assertEquals("", ok and "" or tostring(err))
end)

test("à l'unité : un clic pose un exemplaire, 1 / N descend", function()
    local ok, err = pcall(function()
        preparer()
        reponseMarchandise(A, {}); reponseMarchandise(B_, {}); reponseObjet(C, {})
        reponseObjet(D, { { 80, 1 } })
        clic(D)
        assertEquals(1, #poses)
        assertEquals("PostItem", poses[1][1])
        assertEquals(3, poses[1][3])
        assertEquals(1, poses[1][4])
        assertEquals(79, poses[1][5])
        FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 2)
        pret()
        assertEquals(D, requetes[#requetes])
        reponseObjet(D, { { 79, 1, true }, { 80, 1 } }) -- notre annonce est la moins chère : pas de coupe
        assertEquals("Poser 1 / 2 à " .. P(79), vente(D))
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

-- Devant nous à la pose (#68) : le jeu ne garde que la dernière recherche ; le mode marchand, la sienne par objet.
test("à l'unité : la pose relève devant nous dans la réponse gardée, même après une autre recherche", function()
    local ok, err = pcall(function()
        preparer()
        reponseMarchandise(A, {}); reponseMarchandise(B_, {})
        reponseObjet(D, { { 80, 1 }, { 90, 2 } })
        reponseObjet(C, { { 40, 1 } }) -- la dernière recherche du jeu porte maintenant sur un autre objet
        clic(D)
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
        preparer()
        confirmer()
        reponseMarchandise(A, { { 120, 50 } })
        local n = #NegoceDB.ledger
        clic(A)
        FireEvent("AUCTION_HOUSE_POST_WARNING")
        assertEquals(1, #poses)
        assertEquals("Confirmer", texte(A), "le bouton attend le clic de confirmation")
        assertTrue(bulleLot(A):find("maintenance", 1, true) ~= nil, "la bulle dit pourquoi")
        assertEquals(0, #confirmations, "rien de confirmé sans clic")
        clic(A)
        assertEquals(1, #poses, "la confirmation ne repose pas")
        assertEquals(1, #confirmations)
        local c = confirmations[1]
        assertEquals("ConfirmPostCommodity", c[1])
        assertEquals(A, C_Item.GetItemID(c[2]))
        assertEquals(3, c[3])
        assertEquals(6, c[4])
        assertEquals(120, c[5])
        clic(A)
        assertEquals(1, #confirmations, "un seul appel par clic")
        assertEquals(n, #NegoceDB.ledger, "rien au Journal avant la création")
        FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 3)
        assertEquals(n + 1, #NegoceDB.ledger, "une seule mise en vente au Journal")
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("erreur de l'HV après un clic : l'attente se libère, l'objet est recherché à nouveau", function()
    local ok, err = pcall(function()
        preparer()
        reponseMarchandise(A, { { 120, 50 } })
        clic(A)
        clic(A)
        assertEquals(1, #poses, "en attente")
        FireEvent("AUCTION_HOUSE_SHOW_ERROR", 1)
        pret()
        assertEquals(A, requetes[#requetes], "recherché à nouveau")
        reponseMarchandise(A, { { 120, 50 } })
        assertEquals("Poser 6 à " .. P(120), vente(A), "rien de posé")
        clic(A)
        assertEquals(2, #poses, "plus d'attente")
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("pile verrouillée pendant la pose : pas dans les sacs ; libre, elle se pose", function()
    local ok, err = pcall(function()
        preparer()
        reponseMarchandise(A, { { 120, 50 } })
        reponseMarchandise(G, { { 150, 5 } })
        clic(G) -- 4 posés sur 9
        local info = C_Container.GetContainerItemInfo
        bouchon(C_Container, "GetContainerItemInfo", function(bag, slot) -- la pile posée, encore verrouillée
            local it = info(bag, slot)
            if it and it.itemID == G then return { itemID = G, stackCount = 4, isLocked = true } end
            return it
        end)
        FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 1)
        pret()
        assertEquals(G, requetes[#requetes], "le lot recherché par son id")
        assertEquals(gris("hors des sacs"), texte(G), "pile verrouillée : rien à poser")
        bouchon(C_Container, "GetContainerItemInfo", function(bag, slot) -- 5 de plus reçus (courrier), libres
            local it = info(bag, slot)
            if it and it.itemID == G then return { itemID = G, stackCount = 5 } end
            return it
        end)
        FireEvent("BAG_UPDATE_DELAYED")
        reponseMarchandise(G, { { 150, 5 } })
        assertEquals("Poser 5 à " .. P(150), vente(G))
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
        preparerAchat(("%d:2:900:3000"):format(C))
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
        preparerAchat(("%d:20:900:2400"):format(C), 1)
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
        preparerAchat(("%d:3:900:3000,%d:2:500:2500"):format(C, D))
        reponseObjet(C, { { 1200, 1 }, { 800, 1, true } })
        -- la recherche l'emporte sur le scan (#137) : rien sous le prix max hors les miennes, l'ordre sort et libère la mise
        assertNil(ligne(C), "plus d'ordre")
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
        preparerAchat(("%d:3:900:4000"):format(C))
        reponseObjet(C, { { 870, 1, false, 77 }, { 880, 1, false, 78 } }) -- l'ordre : 2, figé au clic
        bouton(C):Click()
        assertEquals(1, #bids)
        FireEvent("AUCTION_HOUSE_SHOW_ERROR", 1)
        pret()
        assertEquals(C, requetes[#requetes], "recherché à nouveau")
        reponseObjet(C, { { 870, 1, false, 79 }, { 880, 1, false, 80 } })
        assertTrue(bouton(C):IsEnabled(), "bouton libéré")
        assertEquals("2", ligne(C).qte:GetText(), "rien compté (2 en vente sous le prix max)")
        -- l'achat envoyé reste retiré de ce qui reste à acheter (une erreur étrangère ne fait pas racheter au-delà)
        assertEquals("Acheter 1 à " .. P(870) .. " (2 / 2)", bouton(C):GetText())
        FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 77) -- en retard : compté quand même
        assertEquals("1 / 2", ligne(C).qte:GetText(), "l'ordre reste à 2 (figé au clic)")
    end)
    finir()
    assertEquals("ok", ok and "ok" or tostring(err))
end)

test("achat d'objet : « Objet introuvable » = annonce fantôme, écartée, le bouton passe à la suivante", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        preparerAchat(("%d:1:900:4000"):format(C))
        reponseObjet(C, { { 450, 1, false, 4242 }, { 492, 1, false, 4243 } })
        bouton(C):Click()
        assertEquals(1, #bids)
        FireEvent("UI_ERROR_MESSAGE", 1, ERR_ITEM_NOT_FOUND)
        pret()
        assertEquals(C, requetes[#requetes], "recherché à nouveau")
        reponseObjet(C, { { 450, 1, false, 4242 }, { 492, 1, false, 4243 } }) -- le serveur la liste toujours
        assertEquals("Acheter 1 à " .. P(492) .. " (1 / 1)", bouton(C):GetText(), "la fantôme écartée, bouton libre")
        assertTrue(NegoceDB.fantomes[4242] ~= nil, "retenue (après /reload aussi)")
        NegoceDB.fantomes = nil
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("achat d'objet : sans réponse du jeu en 5 s, l'annonce est écartée et le bouton libéré (plus « Achat... » 60 s)", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        preparerAchat(("%d:1:900:4000"):format(C))
        local plusTard
        bouchon(C_Timer, "After", function(_, fn) plusTard = fn end)
        reponseObjet(C, { { 450, 1, false, 4252 }, { 492, 1, false, 4253 } })
        bouton(C):Click()
        assertEquals(1, #bids)
        plusTard() -- les 5 s
        pret()
        reponseObjet(C, { { 450, 1, false, 4252 }, { 492, 1, false, 4253 } })
        assertEquals("Acheter 1 à " .. P(492) .. " (1 / 1)", bouton(C):GetText())
        NegoceDB.fantomes = nil
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("achat d'objet : HV fermée avant la réponse du jeu, l'achat est compté quand elle arrive", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        preparerAchat(("%d:1:900:4000"):format(C))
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
        preparerAchat(("%d:5:900:1800"):format(C), 20)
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
        bouchon(NegoceDB, "ledger", { { t = time() - 3600, who = UnitGUID("player"), kind = "achat_hv", id = A, qty = 6, money = -6,
            revente = 100, seance = 1 } }) -- un lot de A à vendre
        achats(("%d:3:900:9000,%d:1:50:2200"):format(C, D)) -- C passe devant D (priorité, puis rendement de la place)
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
        marchandises(("%d:10:100:2500"):format(E))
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
        assertEquals("7", ligne(E).qte:GetText(), "l'ordre figé au clic (7), reste inchangé avant la réponse du jeu")
        FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
        assertEquals("fait", bouton(E):GetText():sub(1, 4), "7 sur 7 à la confirmation du jeu : fini, le scan n'en refait pas 3")
        pret()
        assertEquals(E, requetes[#requetes], "recherché aussitôt")
        reponseMarchandise(E, { { 120, 50 } })
        assertEquals("fait", bouton(E):GetText():sub(1, 4), "plus rien sous le prix max : l'ordre s'arrête à ce qui est acheté (#137)")
        assertEquals("0 / 7", ligne(E).qte:GetText())
    end)
    finir()
    assertEquals("ok", ok and "ok" or tostring(err))
end)

test("marchandise : N limité par l'or ; pas assez d'or ; un échec relance la recherche sans rien compter", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        marchandises(("%d:10:100:2500"):format(E))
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
        assertEquals("7", ligne(E).qte:GetText(), "rien compté (l'ordre figé au clic : 7)")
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
        marchandises(("%d:10:100:2500"):format(E))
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
        marchandises(("%d:10:100:2500"):format(E))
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
        assertEquals("7", ligne(E).qte:GetText())
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

test("marchandise : confirmée, ni une erreur étrangère ni l'HV fermée ne la perdent ; le devis de l'HV du jeu n'est pas le nôtre", function()
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        marchandises(("%d:10:100:2500"):format(E))
        reponseMarchandise(E, COURS)
        bouton(E):Click()
        -- l'HV du jeu a sa fenêtre d'achat ouverte : son devis n'est pas le nôtre
        local dialogue = AuctionHouseFrame and AuctionHouseFrame.BuyDialog
        if dialogue then
            bouchon(dialogue, "IsShown", function() return true end)
            FireEvent("COMMODITY_PRICE_UPDATED", 50, 50)
            assertEquals("Devis...", bouton(E):GetText())
            lever()
            marchandises(("%d:10:100:2500"):format(E))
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
        assertEquals("fait", bouton(E):GetText():sub(1, 4), "7 sur 7, comptés HV fermée")
    end)
    finir()
    assertTrue(ok, tostring(err))
end)

---------------------------------------------------------------------------------------------------

test("lots en cours : onglet d'ouverture, colonnes, tri, bouton qui pose au-dessus de la revente", function()
    local moi, journal = UnitGUID("player"), NegoceDB.ledger
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        mode(true)
        hv(true)
        hv(false)
        NegoceDB.sort = NegoceDB.sort or {}
        NegoceDB.sort.marchand_lots = nil
        NegoceDB.ledger = {
            { t = time() - 3600, who = moi, kind = "achat_hv", id = A, qty = 25, money = -2500, revente = 150, seance = 1 },
            { t = time() - 1800, who = moi, kind = "achat_hv", id = A, qty = 10, money = -1200, revente = 200, seance = 2 },
            { t = time() - 900, who = moi, kind = "achat_hv", id = C, qty = 3, money = -900, revente = 500, seance = 3 },
            { t = time() - 60, who = moi, kind = "achat_hv", id = D, qty = 2, money = -100 }, -- sans ordre : pas un lot
        }
        NegoceDB.owned = { [moi] = { t = time(), q = { [C] = 2 } } } -- C posé en partie : il reste pour le reste (#172)
        monde({ { A, 30 } }, { [A] = true })
        hv(true)
        local f = NegoceMarchandFrame
        assertTrue(f.vueVendre:IsShown() and not f.vueAcheter:IsShown(), "ouverte sur Vendre")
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
        f.vendre:Refresh()
        assertEquals("20 |cff40ff40-50 %|r", lotsAffiches()[1].cells[8]:GetText(), "l'offre fond")
        -- jauge (#108) : étiage 10, crue 50 ; maintenant 20 (barre 4, prune), il y a 1 h 40 (barre 10, taupe)
        local F = { "c6cd9a", "c6cd9a", "c6cd9a", "c6cd9a", "e6c894", "e6c894", "e6c894", "e6c894", "e0aaa5", "e0aaa5", "e0aaa5", "e0aaa5" }
        local function jauge(pre, couleurs, post)
            local x = { pre }
            for k = 1, 12 do
                local c, trait = couleurs[k] or F[k], couleurs[k] == "432d42" or couleurs[k] == "8f7f79"
                x[#x + 1] = ("|TInterface\\Buttons\\WHITE8x8:%d:4:0:0:8:8:0:8:0:8:%d:%d:%d|t"):format(trait and 14 or 9,
                    tonumber(c:sub(1, 2), 16), tonumber(c:sub(3, 4), 16), tonumber(c:sub(5, 6), 16))
            end
            x[#x + 1] = post
            return table.concat(x)
        end
        NegoceDonnees = { etiage = { [A] = { e = 10, c = 50, h = 9 } } }
        f.vendre:Refresh()
        assertEquals(jauge(" ", { [4] = "432d42", [10] = "8f7f79" }, " "), lotsAffiches()[1].cells[8]:GetText(), "jauge")
        -- dont 10 à nous : hors les nôtres, 10 = l'étiage (barre 1) ; barres 2 et 3 en gris
        NegoceDB.offre[A][#NegoceDB.offre[A]].m = 10
        f.vendre:Refresh()
        assertEquals(jauge(" ", { [2] = "b9aca6", [3] = "b9aca6", [4] = "432d42", [10] = "8f7f79" }, " "), lotsAffiches()[1].cells[8]:GetText(), "notre part")
        -- sous l'étiage : la pointe verte, la barre du moment collée au bord
        NegoceDonnees.etiage[A] = { e = 30, c = 90, h = 9 }
        f.vendre:Refresh()
        assertEquals(jauge("|cff40ff40<|r", { [1] = "432d42", [3] = "8f7f79" }, " "), lotsAffiches()[1].cells[8]:GetText(), "sous l'étiage")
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
        -- un objet qui n'est pas un lot et sans étiage habituel (15/12) : la courbe du barème quand même
        NegoceDonnees.etiage, NegoceDonnees.courbe = nil, nil
        NegoceDonnees.bareme = { t = time(), [A] = { cb = "40,20,30;7,8,0" } }
        r1:GetScript("OnMouseUp")(r1, "LeftButton")
        assertTrue(NegoceOffreFrame and NegoceOffreFrame:IsShown(), "le détail s'ouvre")
        local dit = NegoceOffreFrame.texte:GetText()
        assertTrue(dit:find("pas encore d'étiage habituel ; sur ces heures, de 20 à 40", 1, true) ~= nil, dit)
        NegoceOffreFrame:Hide()
        NegoceDonnees = nil
        NegoceDB.offre = nil
        assertEquals("Poser 25", texteBouton(r[1]))
        assertEquals(200, r[2].item.revente)
        assertEquals("Poser 10", texteBouton(r[2]))
        assertEquals(C, r[3].item.id)
        assertEquals("1/3", r[3].cells[2]:GetText(), "posé en partie : le reste hors de l'HV")
        assertEquals(gris("hors des sacs"), texteBouton(r[3]))
        r[3].cells[#r[3].cells]:Click()
        assertEquals(0, #poses, "rien à poser : le clic ne fait rien")
        r[1].cells[#r[1].cells]:Click()
        assertEquals(1, #poses)
        assertEquals("PostCommodity", poses[1][1])
        assertEquals(25, poses[1][4])
        assertEquals(180, poses[1][5])
        -- tri par la colonne Revente (4e en-tête), décroissant
        select(4, f.vendre.header:GetChildren()):Click()
        r = lotsAffiches()
        assertEquals("500,200,150", table.concat({ r[1].item.revente, r[2].item.revente, r[3].item.revente }, ","))
        assertEquals("revente", NegoceDB.sort.marchand_lots.key, "tri gardé")
        -- vendus : le lot le plus ancien se ferme
        NegoceDB.ledger[#NegoceDB.ledger + 1] = { t = time(), who = moi, kind = "vente_hv", id = A, qty = 25, money = 4000 }
        FireEvent("BAG_UPDATE_DELAYED")
        assertEquals(2, #lotsAffiches(), "tout vendu : le lot quitte l'onglet")
        -- des ordres d'achat : l'HV s'ouvre quand même sur Vendre ; ils sont à l'onglet Acheter
        achats(("%d:2:900:1800"):format(C))
        assertTrue(f.vueVendre:IsShown() and not f.vueAcheter:IsShown(), "à l'ouverture : l'onglet Vendre")
        f.Tabs[1]:Click()
        assertTrue(f.vueAcheter:IsShown() and not f.vueVendre:IsShown(), "l'onglet Acheter")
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
        NegoceDB.ledger = { { t = time() - 3600, who = moi, kind = "achat_hv", id = A, qty = 25, money = -2500, revente = 100, seance = 1 } }
        mode(true)
        hv(true)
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
            { t = time() - 3600, who = moi, kind = "achat_hv", id = A, qty = 25, money = -2500, revente = 150, seance = 1 },
            { t = time() - 1800, who = moi, kind = "vente_hv", id = A, qty = 5, money = 700 },
        }
        mode(true)
        monde({ { A, 20 } }, { [A] = true })
        hv(true)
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
        NegoceDB.ledger = { { t = time() - 3600, who = moi, kind = "achat_hv", id = C, qty = 4, money = -200, revente = 50, seance = 1 } } -- payé 50 : vendre au-dessus (conseil)
        NegoceDonnees = { t = 0, plafond = {}, debit = { [C] = 1 } } -- 1 par jour : un seul à la fois
        mode(true)
        hv(true)
        hv(false)
        monde({ { C, 3 } }, {})
        hv(true)
        FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        reponseObjet(C, { { 80, 1, true }, { 90, 1 } }) -- le nôtre, le moins cher
        local r = lotsAffiches()
        assertEquals(1, #r)
        assertEquals(gris("attend"), texteBouton(r[1]))
        assertFalse(r[1].cells[#r[1].cells]:IsEnabled(), "grisé")
        assertTrue(bulleLot(C):find("Attend : 1 en vente, pas plus", 1, true) ~= nil, bulleLot(C))
        r[1].cells[#r[1].cells]:Click()
        assertEquals(0, #poses, "déjà un en vente : rien à poser")
        NegoceDonnees.debit[C] = 15 -- 15 par jour : 15 à la fois, 1 déjà en vente
        FireEvent("BAG_UPDATE_DELAYED")
        assertEquals("Poser 1 / 3", texteBouton(lotsAffiches()[1]))
        assertTrue(lotsAffiches()[1].cells[#r[1].cells]:IsEnabled())
        -- Deux lots du même patron, un seul à la fois, aucun en vente : le second attend son tour derrière le premier.
        table.insert(NegoceDB.ledger, { t = time() - 1800, who = moi, kind = "achat_hv", id = C, qty = 2, money = -100, revente = 50, seance = 2 })
        NegoceDonnees.debit[C] = 1
        monde({ { C, 6 } }, {})
        reponseObjet(C, { { 90, 1 } })
        FireEvent("BAG_UPDATE_DELAYED")
        local textes, attend = {}, nil
        for _, l in ipairs(lotsAffiches()) do textes[#textes + 1] = texteBouton(l); if texteBouton(l) == gris("attend") then attend = l end end
        assertNotNil(attend, table.concat(textes, " ; "))
        attend:GetScript("OnEnter")(attend)
        local bulle = {}
        for i = 1, GameTooltip:NumLines() do bulle[#bulle + 1] = _G["GameTooltipTextLeft" .. i]:GetText() or "" end
        GameTooltip:Hide()
        assertTrue(table.concat(bulle, "\n"):find("Attend son tour : un autre lot du même objet", 1, true) ~= nil, table.concat(bulle, "\n"))
    end)
    NegoceDB.ledger, NegoceDB.owned = journal, nil
    finir()
    assertTrue(ok, tostring(err))
end)

test("lots : rangé à la banque, le bouton le dit", function()
    local moi, journal = UnitGUID("player"), NegoceDB.ledger
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        NegoceDB.ledger = { { t = time() - 900, who = moi, kind = "achat_hv", id = C, qty = 3, money = -900, revente = 500, seance = 3 } }
        AC.remplir{ inventaires = { [moi] = { [C] = { banque = 2 } } } }
        mode(true)
        monde({ { A, 30 } }, { [A] = true })
        hv(true)
        FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        assertEquals(C, lotsAffiches()[1].item.id)
        assertEquals("|cff9d9d9dbanque : 2|r", texteBouton(lotsAffiches()[1]))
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
            { t = time() - 3600, who = moi, kind = "achat_hv", id = A, qty = 25, money = -2500, revente = 150, seance = 1 },
            { t = time() - 900, who = moi, kind = "achat_hv", id = C, qty = 3, money = -900, revente = 500, seance = 3 },
        }
        -- 3 au courrier (l'achat immédiat ajouté par le socle) ; avant monde(), qui pose les sacs du test par-dessus.
        AC.remplir{ inventaires = { [moi] = { [C] = { courrier = 3 } } } }
        mode(true)
        monde({ { A, 30 } }, { [A] = true })
        hv(true)
        FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        reponseMarchandise(A, { { 180, 20 } })
        assertEquals(C, requetes[2], "le lot au courrier est cherché par son id")
        reponseObjet(C, { { 450, 1 } })
        local r = lotsAffiches()
        local lc = r[1].item.id == C and r[1] or r[2]
        assertTrue(texteBouton(lc):find("courrier : 3", 1, true) ~= nil, texteBouton(lc))
        assertEquals(AzerothCommune.ArgentCourt(450), lc.cells[5]:GetText(), "le moins cher du lot hors des sacs")
        local avant = #requetes
        NegoceMarchandFrame.relever:Click()
        r = lotsAffiches()
        local la = r[1].item.id == A and r[1] or r[2]
        assertEquals("|cff9d9d9dRecherche...|r", texteBouton(la), "⟳ : le prix oublié, en attente de la réponse")
        FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        reponseMarchandise(A, { { 170, 20 } })
        assertEquals(avant + 2, #requetes, "⟳ : une recherche par lot")
        assertEquals(C, requetes[#requetes])
    end)
    NegoceDB.ledger = journal
    finir()
    assertEquals("ok", ok and "ok" or tostring(err))
end)

-- Conseils de vente (#114, Conseils.lua) : chaque lot en cours et ce que le perso a hors lot dans
-- ses sacs portent leur conseil, tiré du barème et du moins cher ; le bouton le joue (solder au moins cher, vendre hors lot
-- aligné), ou dit l'état sans agir (garder, au marchand).
test("conseils : lot vieux soldé, lot gardé, hors lot vendu ou au marchand, un clic les joue (#114)", function()
    local moi, journal = UnitGUID("player"), NegoceDB.ledger
    local ok, err = pcall(function()
        -- A : 25 payés 100, revente 150, il y a 5 jours (plus de 4 : solder) ; C (à l'unité) : 3 payés 300, il y a 1 h, sous
        -- le prix d'achat (garder) ; E hors lot (marchand 10, 100 par jour) ; G hors lot (marchand 100 : au marchand).
        NegoceDB.ledger = {
            { t = time() - 5 * 86400, who = moi, kind = "achat_hv", id = A, qty = 25, money = -2500, revente = 150, seance = 1 },
            { t = time() - 3600, who = moi, kind = "achat_hv", id = C, qty = 3, money = -900, revente = 500, seance = 2 },
        }
        NegoceDonnees = { bareme = { t = time(), regle = { cut = 0.05, taux_24h = 0.6 },
            [A] = { sell = 10 }, [C] = { sell = 10, u = true }, [E] = { sell = 10, d = 100 }, [G] = { sell = 100, d = 100 } } }
        mode(true)
        monde({ { A, 25 }, { C, 3 }, { E, 10 }, { G, 4 } }, { [A] = true, [E] = true, [G] = true })
        local cases = C_Container.GetContainerNumSlots
        bouchon(C_Container, "GetContainerNumSlots", function(bag) return bag == 0 and 30 or 0 end) -- 26 cases libres
        hv(true)
        FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        local prix = { [A] = 80, [C] = 200, [E] = 130, [G] = 50 }
        for k = 1, 4 do
            local id = requetes[k]
            if id == C then reponseObjet(C, { { 200, 1 } }) else reponseMarchandise(id, { { prix[id], 20 } }) end
            pret()
        end
        -- l'onglet Vendre : les deux lots et ce qu'on a hors lot (les objets du barème dans les sacs)
        assertEquals(4, #lotsAffiches(), "deux lots, deux hors lot")
        assertEquals(gris("au marchand"), texte(G), "au marchand : l'état sur le bouton " .. table.concat(requetes, ","))
        clic(G)
        assertEquals(0, #poses, "au marchand : le clic ne fait rien")
        assertEquals("Poser 10", texte(E))
        clic(E)
        assertEquals(1, #poses)
        assertEquals(10, poses[1][4])
        assertEquals(130, poses[1][5], "hors lot : aligné sur le moins cher")
        FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 1)
        local la, lc = rangee(A), rangee(C)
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
        lc = rangee(C)
        assertEquals("Solder 1 / 1", texteBouton(lc), "pour la place")
        assertTrue(lc.item.conseil.texte:find("pour la place", 1, true) ~= nil, lc.item.conseil.texte)
    end)
    NegoceDB.ledger, NegoceDB.owned = journal, nil
    finir()
    assertEquals("ok", ok and "ok" or tostring(err))
end)

-- Vendre et Acheter (#129) : une ligne hors lot a les colonnes, la jauge et le bouton d'un lot (payé, marge, âge vides) ;
-- l'onglet Acheter, les ordres du barème seulement.
test("Vendre : une ligne hors lot a la jauge et le bouton comme un lot ; Acheter : les ordres du barème (#129)", function()
    local ok, err = pcall(function()
        mode(true)
        monde({ { E, 10 } }, { [E] = true })
        hv(true)
        achats("2771:7:90:1800,2592:3:30000:60000")
        NegoceDonnees.bareme[E] = { sell = 10, d = 100 } -- hors lot : un objet du barème dans les sacs
        NegoceDonnees.etiage = {} -- sans étiage d'abord, quel que soit le Donnees.lua du disque (réécrit par la veille)
        reponseMarchandise(E, { { 130, 20 } })
        local f, r = NegoceMarchandFrame, rangee(E)
        assertTrue(f.vueVendre:IsShown(), "l'HV s'ouvre sur Vendre")
        assertNotNil(r, "la ligne hors lot dans le tableau des lots")
        assertEquals("10", r.cells[2]:GetText(), "reste : ce qu'on tient")
        assertEquals("", r.cells[3]:GetText(), "payé : vide")
        assertEquals(AzerothCommune.ArgentCourt(15), r.cells[4]:GetText(), "revente : le plancher du conseil, 1,15 × le marchand après part et dépôt")
        assertEquals(AzerothCommune.ArgentCourt(130), r.cells[5]:GetText(), "le moins cher")
        assertTrue(r.cells[6]:GetText():find("|cff40ff40+", 1, true) ~= nil, r.cells[6]:GetText())
        assertEquals("", r.cells[7]:GetText(), "marge : vide")
        assertEquals("", r.cells[9]:GetText(), "âge : vide")
        assertEquals("Poser 10", texte(E), "le bouton du conseil, comme un lot")
        assertTrue(vente(E):find("Poser 10 à " .. P(130), 1, true) ~= nil, vente(E))
        local b = bulleLot(E)
        assertTrue(b:find("Hors lot : 10 dans tes sacs", 1, true) ~= nil, b)
        assertTrue(b:find("mettre en vente 10", 1, true) ~= nil, "la phrase du conseil : " .. b)
        -- la jauge de l'offre : l'évolution sans étiage, les blocs avec
        bouchon(NegoceDB, "offre", { [E] = { { t = time() - 3600, q = 40 }, { t = time(), q = 20 } } })
        FireEvent("BAG_UPDATE_DELAYED")
        assertEquals("20 |cff40ff40-50 %|r", rangee(E).cells[8]:GetText(), "l'offre")
        NegoceDonnees.etiage = { [E] = { e = 10, c = 50, h = 9 } }
        FireEvent("BAG_UPDATE_DELAYED")
        assertTrue(rangee(E).cells[8]:GetText():find("WHITE8x8", 1, true) ~= nil, "la jauge entre étiage et crue")
        -- Acheter : les deux ordres, pas la vente
        f.Tabs[1]:Click()
        assertTrue(f.vueAcheter:IsShown() and not f.vueVendre:IsShown())
        assertEquals(2, #lignes())
        assertNil(ligne(E), "pas de vente à l'onglet Acheter")
        assertEquals("7", ligne(2771).qte:GetText())
        assertEquals(AzerothCommune.ArgentCourt(90), ligne(2771).prix:GetText(), "le prix max")
        achats("")
        FireEvent("BAG_UPDATE_DELAYED")
        assertEquals(0, #lignes())
        assertTrue(f.vide:IsShown(), "sans ordre : le texte seul")
    end)
    finir()
    assertEquals("ok", ok and "ok" or tostring(err))
end)

---------------------------------------------------------------------------------------------------
-- La Surveillance (#83) : Alt+clic par le crochet du jeu, onglet sur tous les persos, lignes à la main.
-- Les lignes de la Surveillance dans l'onglet Acheter (#138) : { item = la ligne surveillée, cells = { [4] = quantité,
-- [5] = seuil, [6] = bouton }, nom, clicDroit(), bulle() }.
local function survAffichees()
    surOnglet(1)
    local t = {}
    for _, l in ipairs(NegoceMarchandFrame.lignes) do
        if l:IsShown() and l.ordre.soi then
            t[#t + 1] = { item = l.ordre.ligne, cells = { [4] = l.qte, [5] = l.prix, [6] = l.bouton }, nom = l.nom, ligne = l,
                GetTop = function() return l:GetTop() end,
                clicDroit = function() l.objet:GetScript("OnClick")(l.objet, "RightButton") end,
                bulle = function()
                    l.objet:GetScript("OnEnter")(l.objet)
                    local b = {}
                    for i = 1, GameTooltip:NumLines() do b[#b + 1] = _G["GameTooltipTextLeft" .. i]:GetText() or "" end
                    GameTooltip:Hide()
                    return table.concat(b, "\n")
                end }
        end
    end
    table.sort(t, function(a, b) return a:GetTop() > b:GetTop() end)
    return t
end
local function survLigne(id) for _, r in ipairs(survAffichees()) do if r.item.id == id then return r end end end
-- Choisir une entrée du menu du clic droit d'une ligne (son générateur, joué sur une racine factice).
local function menuChoisir(r, texte)
    local gen
    bouchon(MenuUtil, "CreateContextMenu", function(_, g) gen = g end)
    r.clicDroit()
    lever()
    assertNotNil(gen, "un menu au clic droit")
    local choix = {}
    local racine = {}
    function racine:CreateTitle() end
    function racine:CreateButton(t, fn) choix[t] = fn; return racine end
    function racine:CreateRadio() end
    function racine:EnumerateElementDescriptions() return ipairs({}) end -- (le socle y met ses encres)
    gen(nil, racine)
    assertNotNil(choix[texte], texte)
    choix[texte]()
end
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
        assertTrue(NegoceMarchandFrame.vueAcheter:IsShown(), "l'onglet Acheter, la Surveillance seule")
        assertEquals(C, requetes[1], "cherché par son id")
        assertEquals("|cff9d9d9dRecherche...|r", survLigne(C).cells[6]:GetText())
        reponseObjet(C, { { 870, 1, false, 77 }, { 950, 1 } })
        assertEquals("Acheter 1 à " .. P(870), survLigne(C).cells[6]:GetText(), "sans seuil : au moins cher, neutre (#84)")
        pret()
        assertEquals(A, requetes[2])
        reponseMarchandise(A, {})
        assertEquals("|cff9d9d9drien en vente|r", survLigne(A).cells[6]:GetText())
        local r = survLigne(C)
        assertEquals("1", r.cells[4]:GetText())
        assertTrue(not r.nom:GetText():find("→", 1, true), "pour le perso connecté : pas de destinataire")
        -- le menu de la ligne (clic droit) s'ouvre ; ses saisies : quantité, prix fixé (po), vide = aucun
        local menus = 0
        bouchon(MenuUtil, "CreateContextMenu", function() menus = menus + 1 end)
        r.clicDroit()
        lever()
        assertEquals(1, menus, "le menu de la ligne")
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
        menuChoisir(survLigne(A), "Retirer")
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

test("Surveillance : sur le perso de négoce, dans l'onglet Acheter sous les ordres, sous un intertitre (#138)", function()
    mode(true)
    hv(true)
    local f = NegoceMarchandFrame
    assertTrue(f.Tabs[2]:IsShown() and f.Tabs[1]:IsShown() and f.Tabs[4]:IsShown(), "Acheter, Vendre, Bilan (#142)")
    f.Tabs[1]:Click()
    assertTrue(f.vueAcheter:IsShown() and not f.vueVendre:IsShown())
    assertTrue(f.compte:IsShown() and f.intertitre:IsShown(), "le compte de la séance, l'intertitre de la Surveillance")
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
        marchandises(("%d:5:100:5000"):format(E))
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
        assertEquals(5000, e.revente)
        assertEquals(100, e.pm, "et le prix max")
        assertEquals(3, e.qo, "la quantité de l'ordre, figée au premier clic (13/12)")
        assertEquals("fait", bouton(E):GetText():sub(1, 4), "3 achetés sur 3 : fini, même si le scan (aveugle à nos achats) en propose encore")
        -- le barème change (un /reload) : l'ordre garde le prix max et la revente du lot
        NegoceDonnees.bareme[E].pm, NegoceDonnees.bareme[E].rv = 80, 6000
        FireEvent("BAG_UPDATE_DELAYED")
        assertEquals(AzerothCommune.ArgentCourt(100), ligne(E).prix:GetText(), "prix max figé par le lot")
        -- un achat de cette séance inscrit au Journal par un autre chemin (l'HV du jeu) compte aussi : le Journal fait foi
        NegoceDB.ledger[#NegoceDB.ledger + 1] = { t = time(), who = g, kind = "achat_hv", id = E, qty = 1, money = -90, revente = 5000, seance = S, pm = 100 }
        FireEvent("BAG_UPDATE_DELAYED")
        assertEquals("fait", bouton(E):GetText():sub(1, 4), "lu au Journal : toujours fini")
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
        preparerAchat(("%d:5:900:1800"):format(C)) -- un ordre d'achat valable du même objet
        bouchon(C_AuctionHouse, "PlaceBid", function(id, montant) bids[#bids + 1] = { id, montant }; avant(id, montant) end)
        NegoceMarchandFrame.Tabs[1]:Click()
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
        NegoceMarchandFrame.Tabs[1]:Click()
        assertEquals("5", ligne(C).qte:GetText(), "l'ordre d'achat n'a pas bougé")
        NegoceMarchandFrame.Tabs[2]:Click()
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
        marchandises(("%d:10:100:2500"):format(E)) -- un ordre d'achat valable du même objet
        -- les crochets du socle (le devis retenu, l'achat compté), sans les appels du simulateur derrière eux
        bouchon(C_AuctionHouse, "StartCommoditiesPurchase", function(id, q) starts[#starts + 1] = { id, q }; pcall(start, id, q) end)
        NegoceDonnees.seuil = { [E] = 100 } -- la copie posée par achats(), rendue par lever()
        NegoceMarchandFrame.Tabs[1]:Click()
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
        NegoceMarchandFrame.Tabs[1]:Click()
        assertEquals("10", ligne(E).qte:GetText(), "l'ordre d'achat n'a pas bougé")
        -- sans seuil : prix max = le moins cher du moment, neutre
        NegoceDonnees.seuil = nil
        NegoceMarchandFrame.Tabs[1]:Click()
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
        assertTrue(r.bulle():find("Épée de bronze", 1, true) ~= nil, "origine : le projet, dans la bulle")
        assertEquals("2", r.cells[4]:GetText())
        local menus = 0
        bouchon(MenuUtil, "CreateContextMenu", function() menus = menus + 1 end)
        r.clicDroit()
        assertEquals(0, menus, "pas de menu : ni modification ni Retirer")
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

test("Boîte lue (#156, #157) : l'annonce finie est à lire, la boîte tranche et constate, une fois par ouverture", function()
    local moi = UnitGUID("player")
    local avant, arrete, faite, owned = NegoceDB.ledger, NegoceDB.arrete, NegoceDB.bascule, NegoceDB.owned
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        local t0 = time() - 1000
        -- Après la bascule : un lot de reprise de 10 A (4 en main, 6 dans l'annonce 81 au terme passé) et 2 B_ hors lot en main.
        NegoceDB.ledger, NegoceDB.bascule, NegoceDB.owned = {}, t0, nil
        NegoceDB.arrete = { mise = 5000, cote = 0, envoye = 0, apport = 0, dernier = t0, apres = t0, negoce = moi,
            stock = { [moi] = { [A] = 4, [B_] = 2 } },
            lots = { { cle = A .. ":1", id = A, seance = 1, who = moi, achete = 10, reste = 10, enVente = 6, cout = 500, depots = 0, ventes = 0,
                vendu = 0, retours = 0, revente = 150, t0 = t0 } },
            annonces = { [81] = { annonce = 81, id = A, who = moi, reste = 6, q0 = 6, unit = 100, depot = 0, t = t0, terme = time() - 500,
                parts = { { A .. ":1", 6 } }, hors = 0 } } }
        local function ops(kind)
            local r = {}
            for _, e in ipairs(NegoceDB.ledger) do if e.kind == kind and (e.id == A or e.id == B_) then r[#r + 1] = e end end
            return r
        end
        -- Le relevé de l'HV : l'annonce 81 n'y est plus, après son terme → à lire au courrier
        bouchon(C_AuctionHouse, "GetNumOwnedAuctions", function() return 0 end)
        bouchon(C_AuctionHouse, "HasFullOwnedAuctionResults", function() return true end)
        mode(true)
        monde({}, {}) -- rien dans les sacs
        hv(true)
        FireEvent("OWNED_AUCTIONS_UPDATED")
        assertEquals(1, #ops("annonce_finie"), "absente après son terme : une annonce finie")
        assertEquals(0, #ops("vente_hv") + #ops("retour_hv"), "ni vendue ni revenue : rien de supposé")
        FireEvent("OWNED_AUCTIONS_UPDATED")
        assertEquals(1, #ops("annonce_finie"), "marquée une fois")
        FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        reponseMarchandise(A, { { 180, 20 } })
        assertEquals(gris("6 à lire"), texte(A), "l'onglet Vendre ne propose pas de les vendre")
        assertTrue(bulleLot(A):find("6 à lire au courrier", 1, true) ~= nil, bulleLot(A))
        hv(false)
        -- La boîte : une lettre porte 6 A (les 4 attendus + 2 revenus) ; les 2 B_ ne sont plus nulle part
        local plusTard
        bouchon(_G, "GetInboxNumItems", function() return 1, 1 end)
        bouchon(_G, "GetInboxHeaderInfo", function() return nil, nil, "Hôtel des ventes", "Vente expirée", 0, 0, 29, 1 end)
        bouchon(_G, "GetInboxItemLink", function(_, a) return a == 1 and "|cffffffff|Hitem:" .. A .. "::::::::1:::::|h[Étoffe de lin]|h|r" or nil end)
        bouchon(_G, "GetInboxItem", function(_, a) if a == 1 then return "Étoffe de lin", A, nil, 6 end end)
        bouchon(C_Timer, "After", function(_, fn) plusTard = fn end)
        local function boite() plusTard = nil; FireEvent("MAIL_INBOX_UPDATE"); if plusTard then plusTard() end end
        boite()
        assertEquals(0, #ops("constat") + #ops("retour_hv"), "boîte fermée : rien n'est lu ni constaté")
        MailFrame:Show()
        boite()
        local r, v, c = ops("retour_hv"), ops("vente_hv"), ops("constat")
        assertEquals(1, #r, "un retour")
        assertEquals(2, r[1].qty, "2 revenues")
        assertEquals(81, r[1].annonce)
        assertEquals(1, #v, "le reste de l'annonce à lire : vendu")
        assertEquals(4, v[1].qty)
        assertEquals(400 - 20, v[1].money, "au prix de l'annonce, moins la part de l'HV")
        assertEquals(1, #c, "un constat")
        assertEquals(B_, c[1].id)
        assertEquals(-2, c[1].qty, "2 B_ sortis")
        local n = #NegoceDB.ledger
        boite()
        assertEquals(n, #NegoceDB.ledger, "une fois par ouverture")
        MailFrame:Hide(); MailFrame:Show()
        boite()
        assertEquals(n, #NegoceDB.ledger, "rouverte : le stock rejoué égale ce que le jeu montre, plus de constat")
        MailFrame:Hide()
    end)
    NegoceDB.ledger, NegoceDB.arrete, NegoceDB.bascule, NegoceDB.owned = avant, arrete, faite, owned
    AC.remplir{}
    finir()
    if not ok then error(err, 0) end
end)

test("Vendu HV ouverte (16/12) : notre annonce partie, la liste du jeu est redemandée, le lot sort de Vendre aussitôt", function()
    local moi = UnitGUID("player")
    local avant, arrete, faite, owned = NegoceDB.ledger, NegoceDB.arrete, NegoceDB.bascule, NegoceDB.owned
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        local t0, terme = time() - 1000, time() + 80000
        -- un lot d'un patron C, tout en vente (annonce 81)
        NegoceDB.ledger, NegoceDB.bascule = {}, t0
        NegoceDB.owned = { [moi] = { t = t0, q = { [C] = 1 }, a = { [81] = { q = 1, id = C, unit = 80, terme = terme } }, enRoute = 0 } }
        NegoceDB.arrete = { mise = 5000, cote = 0, envoye = 0, apport = 0, dernier = t0, apres = t0, negoce = moi, stock = { [moi] = {} },
            lots = { { cle = C .. ":1", id = C, seance = 1, who = moi, achete = 1, reste = 1, enVente = 1, cout = 50, depots = 0, ventes = 0,
                vendu = 0, retours = 0, revente = 80, t0 = t0 } },
            annonces = { [81] = { annonce = 81, id = C, who = moi, reste = 1, q0 = 1, unit = 80, depot = 0, t = t0, terme = terme,
                parts = { { C .. ":1", 1 } }, hors = 0 } } }
        local demandes, statut = 0, Enum.AuctionStatus.Active
        bouchon(C_AuctionHouse, "QueryOwnedAuctions", function() demandes = demandes + 1 end)
        bouchon(C_AuctionHouse, "GetNumOwnedAuctions", function() return 1 end)
        bouchon(C_AuctionHouse, "GetOwnedAuctionInfo", function()
            return { auctionID = 81, itemKey = { itemID = C }, quantity = 1, buyoutAmount = 80, status = statut, timeLeftSeconds = 3600 }
        end)
        bouchon(C_AuctionHouse, "HasFullOwnedAuctionResults", function() return true end)
        mode(true)
        monde({}, {}) -- rien dans les sacs
        hv(true)
        FireEvent("OWNED_AUCTIONS_UPDATED")
        FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        reponseObjet(C, { { 80, 1, true } })
        assertTrue(rangee(C) == nil, "tout en vente : pas dans Vendre")
        demandes = 0
        reponseObjet(C, { { 80, 1, true } })
        assertEquals(0, demandes, "toujours en vente : rien à demander")
        statut = Enum.AuctionStatus.Sold
        reponseObjet(C, { { 90, 1 } })
        assertEquals(1, demandes, "notre annonce partie : la liste du jeu est redemandée")
        FireEvent("OWNED_AUCTIONS_UPDATED") -- sa réponse, sans autre évènement après
        assertEquals("vente_hv", NegoceDB.ledger[#NegoceDB.ledger].kind)
        assertTrue(rangee(C) == nil, "vendu : le lot n'est plus dans Vendre")
        reponseObjet(C, { { 90, 1 } })
        assertEquals(1, demandes, "demandée une fois")
    end)
    NegoceDB.ledger, NegoceDB.arrete, NegoceDB.bascule, NegoceDB.owned = avant, arrete, faite, owned
    finir()
    if not ok then error(err, 0) end
end)

test("Or vérifié (#158) : à la boîte ouverte, l'or du jeu contre l'or rejoué, un constat d'or une fois ; pas tant que de l'or est en route", function()
    local moi = UnitGUID("player")
    local avant, arrete, faite, owned = NegoceDB.ledger, NegoceDB.arrete, NegoceDB.bascule, NegoceDB.owned
    local ok, err = pcall(function()
        NegoceDonnees = nil -- rendu par finir()
        local t0 = time() - 10000
        local function depart(journal)
            NegoceDB.ledger, NegoceDB.bascule, NegoceDB.owned = journal, t0, nil
            NegoceDB.arrete = { mise = 1000, cote = 0, envoye = 0, apport = 0, dernier = t0, apres = t0, negoce = moi,
                stock = { [moi] = {} }, argent = { [moi] = 1000 }, lots = {} }
        end
        local function dOr()
            local r = {}
            for _, e in ipairs(NegoceDB.ledger) do if e.kind == "constat" and not e.id then r[#r + 1] = e end end
            return r
        end
        mode(true)
        monde({}, {})
        -- La bourse a 900, une lettre porte 50 : 950 en tout, 50 de moins que l'or rejoué (une réparation)
        local plusTard
        bouchon(_G, "GetMoney", function() return 900 end)
        bouchon(_G, "GetInboxNumItems", function() return 1, 1 end)
        bouchon(_G, "GetInboxHeaderInfo", function() return nil, nil, "Hôtel des ventes", "Vente réussie", 50, 0, 29, 0 end)
        bouchon(_G, "GetInboxItemLink", function() return nil end)
        bouchon(_G, "GetInboxItem", function() return nil end)
        bouchon(_G, "GetInboxInvoiceInfo", function() return nil end)
        bouchon(C_Timer, "After", function(_, fn) plusTard = fn end)
        local function boite() plusTard = nil; FireEvent("MAIL_INBOX_UPDATE"); if plusTard then plusTard() end end
        -- de l'or en route (une ligne « vendu » au dernier relevé de l'HV) : rien n'est vérifié
        depart({})
        NegoceDB.owned = { [moi] = { t = time(), q = {}, a = {}, enRoute = time() + 600 } } -- une ligne « vendu » au dernier relevé
        MailFrame:Show()
        boite()
        assertEquals(0, #dOr(), "de l'or en route : pas de constat d'or")
        MailFrame:Hide()
        -- sans vente récente : un constat d'or de la différence, un retrait de la mise
        depart({})
        MailFrame:Show()
        boite()
        local c = dOr()
        assertEquals(1, #c, "un constat d'or")
        assertEquals(-50, c[1].money, "l'or du jeu (bourse + lettres) moins l'or rejoué")
        boite()
        assertEquals(1, #dOr(), "une fois par ouverture")
        MailFrame:Hide(); MailFrame:Show()
        boite()
        assertEquals(1, #dOr(), "rouverte : l'or rejoué égale l'or du jeu, plus de constat")
        MailFrame:Hide()
    end)
    NegoceDB.ledger, NegoceDB.arrete, NegoceDB.bascule, NegoceDB.owned = avant, arrete, faite, owned
    AC.remplir{}
    finir()
    if not ok then error(err, 0) end
end)
