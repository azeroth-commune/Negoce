-- Vérification hors jeu (non chargée par le TOC) : luajit Negoce/check.lua, depuis le dossier qui contient les add-ons.
-- Simule juste ce qu'il faut de l'API WoW ; le socle Azeroth Commune (dépôt voisin) est chargé avant, comme dans le jeu.
-- Les données relevées viennent d'un faux lib:Lire (fake[type] = { données, lot }) : le Négoce n'en lit pas d'autres.
local noop = function() end
CreateFrame = function() return { RegisterEvent = noop, SetScript = noop } end
SlashCmdList, StaticPopupDialogs, UISpecialFrames = {}, {}, {}
C_Timer = { After = noop, NewTicker = noop }
InCombatLockdown = function() return false end
GetTime = function() return 100 end
date, time = os.date, os.time
hooksecurefunc = function(t, name, fn)
  if type(t) == "string" then return end -- crochets sur les fonctions globales du jeu : pas simulés
  local orig = t[name]
  t[name] = function(...) local r = orig(...) fn(...) return r end
end
Enum = { BagIndex = {} }
C_Container, C_AuctionHouse, C_Item, C_Map = {}, {}, {}, {}
C_Item.GetItemInfo = noop -- pas en cache : le catalogue des objets (faux lib:Lire) répond
GetRealmName, UnitFactionGroup = function() return "Belegard" end, function() return "Alliance" end
GetNormalizedRealmName = function() return "Belegard" end
GetBuildInfo = function() return "1.16.1", "64000", "Nov 1 2026", 11601 end
local MOI = "Player-1-0000BE1E"
UnitGUID = function(u) if u == "player" then return MOI end end
UnitName = function() return "Belegard", "Marteaudefer" end

-- Le socle (dépôt voisin, chargé avant comme dans le jeu), fichiers dans l'ordre de sa TOC avec son espace de noms privé
-- (acns) : fenêtres, tableaux, montants, noms d'objets, /ac.
-- ponytail: VendorData.lua (généré) est sauté : les marchands viennent du faux lib:Lire.
local acns = {}
for f in io.open("AzerothCommune/AzerothCommune.toc"):read("*a"):gmatch("([%w_]+)%.lua") do
  if f ~= "VendorData" then assert(loadfile("AzerothCommune/" .. f .. ".lua"))("AzerothCommune", acns) end
end
local fake = {}
AzerothCommune.Lire = function(_, t)
  if fake[t] then return fake[t][1], fake[t][2] end
  return nil, "pas encore relevé"
end
-- La base du socle est chargée avant le Négoce, comme dans le jeu (ADDON_LOADED du socle, même forme vide).
AzerothCommuneDB = { chars = {}, recipes = {}, trainers = {}, vendors = {}, errors = {}, lots = {} }
local ns = {}
local function load(file) assert(loadfile("Negoce/" .. file .. ".lua"))("Negoce", ns) end
load("Negoce")
NegoceDB = nil
ns.onLoaded()

-- Points d'entrée : /negoce, ses outils et ses exports déclarés au socle (LibCommune#21), sans rien écrire dans sa base.
assert(SLASH_NEGOCE1 == "/negoce" and type(SlashCmdList.NEGOCE) == "function", "/negoce")
local lib = AzerothCommune
local moi
for _, r in ipairs(lib.regroupes) do if r.nom == "Négoce" then moi = r end end
local tools = {}
for _, t in ipairs(moi.outils) do tools[#tools + 1] = t.libelle .. ":" .. t.fenetre end
assert(table.concat(tools, ",") == "Journal:NegoceLedgerFrame", table.concat(tools, ","))
local cles = {}
for _, e in ipairs(lib.Exports()) do if e.addon == "Négoce" then cles[#cles + 1] = e.cle end end
assert(table.concat(cles, ",") == "journal", "exports du Négoce dans la lib : " .. table.concat(cles, ","))
assert(acns.hubTools == nil and acns.exports == nil and acns.exportList == nil, "plus rien du Négoce dans la base du socle")
print("Négoce : points d'entrée OK")
-- Mécréant et les Alertes HV retirés (#31) : leurs données sauvegardées sont purgées au chargement.
NegoceDB.flip_reserve, NegoceDB.ah_spot, NegoceDB.alerts_off, NegoceDB.sort.mecreant = 50000, { 1, 0.5, 0.5 }, true, { key = "profit" }
ns.onLoaded()
assert(NegoceDB.flip_reserve == nil and NegoceDB.ah_spot == nil and NegoceDB.alerts_off == nil and NegoceDB.sort.mecreant == nil, "purge")
print("Négoce : données de Mécréant et des Alertes purgées OK")

-- Journal : bilan par objet (achat chez le marchand, mise en vente, vente lue dans le courrier).
C_Container, C_AuctionHouse = C_Container or {}, C_AuctionHouse or {}
load("Ledger")
time = os.time
NegoceDB.ledger = {
  { t = time(), kind = "achat_marchand", id = 3857, qty = 100, money = -45000 },
  { t = time(), kind = "mise_hv", id = 3857, qty = 100, money = -3750 },
  { t = time(), kind = "vente_hv", id = 3857, qty = 60, money = 79800 + 3750 }, -- 60 × 14 pa − 5 % + dépôt rendu
  { t = time(), kind = "retour_hv", id = 3857, qty = 10, money = 0 },
}
local sum, total = ns.ledgerSummary()
assert(#sum == 1 and sum[1].bought == 100 and sum[1].sold == 60 and sum[1].onSale == 30, "quantités")
assert(total == -45000 - 3750 + 83550 and sum[1].money == total, "bilan = entrées − sorties")
print("Négoce : journal OK")

-- Tracé d'un objet (#15) : tout l'historique, même hors de la période ; dépôts perdus, mises en vente par vente.
NegoceDB.ledger = {
  { t = time() - 10 * 86400, kind = "achat_marchand", id = 2589, qty = 4, money = -400 },
  { t = time() - 10 * 86400, kind = "mise_hv", id = 2589, qty = 4, money = -40, deposit = 40 },
  { t = time() - 8 * 86400, kind = "retour_hv", id = 2589, qty = 4, money = 0 },
  { t = time() - 8 * 86400, kind = "mise_hv", id = 2589, qty = 4, money = -40, deposit = 40 },
  { t = time() - 2 * 86400, kind = "vente_hv", id = 2589, qty = 4, money = 950 + 40, deposit = 40 },
  { t = time(), kind = "achat_marchand", id = 999, qty = 1, money = -5 },
}
local recent = ns.ledgerSummary(7)
for _, s in ipairs(recent) do if s.key == 2589 then assert(s.spent == 0, "sur 7 jours, l'achat d'il y a 10 jours n'y est pas") end end
local trace, s = ns.ledgerTrace(2589)
assert(#trace == 5 and trace[1].kind == "achat_marchand" and trace[5].kind == "vente_hv", "tout l'historique, dans l'ordre")
assert(s.spent == 400 and s.deposits == 80 and s.lost == 40 and s.earned == 990, "coût, dépôts perdus, encaissé")
assert(s.money == -400 - 80 + 990 and s.postings == 2 and s.sales == 1, "bilan ; 2 mises en vente pour 1 vente")
assert(#ns.ledgerTrace(12345) == 0 and select(2, ns.ledgerTrace(12345)) == nil, "objet absent : tracé vide")
print("Négoce : tracé OK")

-- Fabrications (#16) : coût de revient. Minerai miné → barres ; 2 barres achetées en complément ; armure forgée, remise en
-- vente une fois, vendue. Prix d'achat de la lib bouchonné : minerai 10 pc, barre 40 pc, rien pour l'objet 5.
C_Item = C_Item or {}
C_Item.GetItemNameByID = C_Item.GetItemNameByID or function() end
local libC = AzerothCommune
local vraiPrix, vraisMarchands = libC.PrixAchat, libC.PrixMarchands
local PA = { [2770] = 10, [3577] = 40 }
libC.PrixAchat = function(_, id, q) return PA[id] and PA[id] * q end
libC.PrixMarchands = function() return {} end
local MIN, BAR, ARM = 2770, 3577, 2852
local function bilan(id) for _, s in ipairs((ns.ledgerSummary())) do if s.key == id then return s end end end
NegoceDB.ledger = {}
ns.ledgerCraft(BAR, 10, { { id = MIN, qty = 20 } }) -- 20 minerais minés : utilisé par nous, 200
ns.ledgerLog("achat_hv", BAR, 2, -60)
ns.ledgerCraft(ARM, 1, { { id = BAR, qty = 12 } }) -- 12 barres : 10 à 200 + 2 à 60, toutes du stock à coût connu
ns.ledgerLog("mise_hv", ARM, 1, -50, { deposit = 50 })
ns.ledgerLog("retour_hv", ARM, 1, 0)
ns.ledgerLog("mise_hv", ARM, 1, -50, { deposit = 50 })
ns.ledgerLog("vente_hv", ARM, 1, 950 + 50, { deposit = 50 })
local mi, ba, ar = bilan(MIN), bilan(BAR), bilan(ARM)
assert(mi.money == 200 and mi.own == 200, "minerai : sa valeur utilisé par nous (" .. mi.money .. ")")
assert(ba.money == 0 and ba.made == 10 and ba.used == 12, "barres : simple passage, bilan 0 (" .. ba.money .. ")")
assert(ar.craftCost == 260 and ar.cost == 260 and ar.lost == 50, "armure : coût de revient 260, dépôts perdus 50")
assert(ar.money == 1000 - 100 - 260, "armure : encaissé − dépôts − coût de revient (" .. ar.money .. ")")
local _, total = ns.ledgerSummary()
assert(total == -60 - 100 + 1000, "total = l'argent réel : vente − dépôts − achats (" .. total .. ")")
local conso = NegoceDB.ledger[1]
assert(conso.kind == "consommation" and conso.own == 20 and conso.ownValue == 200 and conso.craft == BAR, "ligne utilisé par nous")
-- Composant à la fois acheté et récolté : le stock à coût connu d'abord, le reste utilisé par nous.
NegoceDB.ledger = {}
ns.ledgerLog("achat_marchand", MIN, 5, -40)
ns.ledgerCraft(BAR, 4, { { id = MIN, qty = 8 } })
conso = NegoceDB.ledger[2]
assert(conso.money == 40 + 30 and conso.own == 3 and conso.ownValue == 30, "5 achetés à 40 + 3 utilisés par nous à 30")
assert(bilan(MIN).money == 30 and bilan(BAR).craftCost == 70, "le minerai acheté n'est pas compté comme récolté")
-- Une vente puise dans le stock à coût connu ; plusieurs exemplaires d'un coup ; composant sans prix.
NegoceDB.ledger = {}
ns.ledgerLog("achat_marchand", BAR, 4, -400)
ns.ledgerLog("vente_marchand", BAR, 2, 20)
ns.ledgerCraft(ARM, 3, { { id = BAR, qty = 3 }, { id = 5, qty = 1 } })
local c1, c2, fab = NegoceDB.ledger[3], NegoceDB.ledger[4], NegoceDB.ledger[5]
assert(c1.money == 200 + 40 and c1.own == 1, "2 barres restantes à 100 + 1 utilisée par nous à 40")
assert(c2.money == 0 and c2.noPrice and c2.own == 1, "sans prix : 0, signalé")
assert(fab.kind == "fabrication" and fab.qty == 3 and fab.money == -240, "3 exemplaires, coût 240")
local somme = 0
for i = 3, 5 do somme = somme + NegoceDB.ledger[i].money end
assert(somme == 0, "une fabrication ne touche pas la bourse")
libC.PrixAchat, libC.PrixMarchands = vraiPrix, vraisMarchands
print("Négoce : fabrications au coût de revient OK")

-- Achat en gros : épices par lots de 5, 20 par appel, 3 cases libres ; on en veut 100 -> 3 piles puis « sacs pleins ».
local calls, free, tick = {}, 3, nil
MerchantFrame = { IsShown = function() return true end }
GetMerchantNumItems = function() return 1 end
GetMerchantItemID = function() return 2678 end
C_MerchantFrame = { GetItemInfo = function() return { price = 9, stackCount = 5 } end }
GetMerchantItemMaxStack = function() return 20 end
GetMoney = function() return 1000000 end
NUM_BAG_SLOTS = 0
C_Container.GetContainerNumFreeSlots = function() return free, 0 end
C_Container.GetContainerNumSlots = function() return 0 end
BuyMerchantItem = function(_, q) calls[#calls + 1] = q; free = free - 1 end
C_Timer.NewTicker = function(_, fn) tick = fn return { Cancel = function() tick = nil end } end
C_Item.GetItemNameByID = function() return "Epices douces" end
StaticPopupDialogs = {}
local printed = {}
local realPrint = print
print = function(s) printed[#printed + 1] = s end
load("BulkBuy")
local clock = 1000
GetTime = function() clock = clock + 1 return clock end -- chaque tick avance d'une seconde : l'attente des sacs passe
ns.bulkBuy(2678, 100)
for _ = 1, 10 do if tick then tick() end end
print = realPrint
assert(#calls == 3 and calls[1] == 20 and calls[3] == 20, "3 piles de 20")
assert(printed[#printed]:find("60 acheté") and printed[#printed]:find("sacs pleins"), printed[#printed])
print("Négoce : achat en gros OK")

-- Mode marchand (#41, #47) : la ligne de la séance à sections (V= ventes, A= achats), une seule version lue (le reste
-- passe par le simulateur, tests/marchand.lua).
strtrim = strtrim or function(t) return (t:gsub("^%s+", ""):gsub("%s+$", "")) end
Enum.AuctionHouseSortOrder = Enum.AuctionHouseSortOrder or { Price = 0 }
load("Marchand")
local s = ns.lireLigneMarchand(" NEGOCE2 V=2589:20:150,2592:5:30000 ")
local o = s.V
assert(s.A == nil, "pas de section A= : les achats ne sont pas touchés")
assert(#o == 2 and o[1].id == 2589 and o[1].qte == 20 and o[1].plancher == 150 and o[1].reste == 20 and o[2].plancher == 30000)
assert(#ns.lireLigneMarchand("NEGOCE2 V=").V == 0, "liste vide : la séance n'a rien à vendre")
s = ns.lireLigneMarchand("NEGOCE2 A=2771:7:90:130")
assert(s.V == nil and #s.A == 1 and s.A[1].id == 2771 and s.A[1].qte == 7 and s.A[1].prixMax == 90 and s.A[1].revente == 130
  and s.A[1].reste == 7, "achat : prix max et revente du lot à venir")
s = ns.lireLigneMarchand("NEGOCE2 V=2589:1:150 A=2771:7:90:130,2592:3:400:520")
assert(#s.V == 1 and #s.A == 2 and s.A[2].prixMax == 400 and s.A[2].revente == 520, "les deux sections")
s = ns.lireLigneMarchand("NEGOCE2 A= V=2589:1:150")
assert(#s.A == 0 and #s.V == 1, "A= vide : vide les achats ; ordre des sections libre")
for _, l in ipairs({ "NEGOCE0 V=1:1:1", "NEGOCE1 V=1:1:1", "NEGOCE1 A=1:1:1", "V=1:1:1", "NEGOCE2 V=1:1", "NEGOCE2 V=1:0:5", "NEGOCE2",
  "NEGOCE2 A=1:1:1", "NEGOCE2 V=1:1:1:1", "NEGOCE2 A=1:1:1:0", "NEGOCE2 V=1:1:1 A=1:0:1:1", "NEGOCE2 A=1:1:1:1 A=2:2:2:2",
  "NEGOCE2 X=1:1:1", "NEGOCE2 V=1:1:1 tralala" }) do
  local r, pourquoi = ns.lireLigneMarchand(l)
  assert(r == nil and pourquoi, l)
end
print("Négoce : ligne du mode marchand OK")

-- Surveillance (#83) : l'ajout par id ou par lien, une fois par objet, pour le perso connecté ; le retrait.
load("Surveillance")
do
  local dits, vrai = {}, print
  print = function(t) dits[#dits + 1] = t end
  ns.surveiller("|cffffffff|Hitem:2589::::::::::::::::|h[Étoffe de lin]|h|r")
  ns.surveiller(2589)
  ns.surveiller(2592)
  print = vrai
  local t = NegoceDB.surveillance
  assert(#t == 2 and t[1].id == 2589 and t[1].qte == 1 and t[1].pour == MOI and t[1].prix == nil and t[1].ajout, "ajout")
  assert(dits[1]:find("ajouté") and dits[2]:find("déjà surveillé"), table.concat(dits, " | "))
  ns.retirerSurveillance(t[1])
  assert(#t == 1 and t[1].id == 2592 and ns.surveille(2592) and not ns.surveille(2589), "retrait")
  NegoceDB.surveillance = nil
end
print("Négoce : Surveillance OK")

-- Achat pour un autre perso (#88) : retenu « à envoyer », cumulé par destinataire et objet ; les pièces de la lettre en
-- quantités exactes (pile coupée, ce qui manque dans les sacs) ; l'envoi confirmé par le socle décompte.
load("Courrier")
do
  local BEL, LYR = "Player-1-00000BE1", "Player-1-00000LY1"
  ns.retenirEnvoi(BEL, 2589, 3)
  ns.retenirEnvoi(BEL, 2589, 2)
  ns.retenirEnvoi(BEL, 2592, 1)
  ns.retenirEnvoi(LYR, 2589, 1)
  local t = NegoceDB.aEnvoyer
  assert(#t == 3 and t[1].qte == 5 and t[1].pour == BEL, "cumul par destinataire et objet")
  local p, manque = ns.piecesLettre({ t[1], t[2] }, {
    { sac = 0, emplacement = 1, id = 2589, count = 4 }, { sac = 0, emplacement = 2, id = 2589, count = 20 },
    { sac = 1, emplacement = 3, id = 9999, count = 1 } })
  assert(#p == 2 and p[1].n == 4 and p[1].pile == 4 and p[2].n == 1 and p[2].pile == 20 and p[2].emplacement == 2,
    "la pile entière, puis une part coupée")
  assert(manque == 1, "l'étoffe de laine pas dans les sacs : " .. manque)
  assert(ns.texteAEnvoyer():find("À envoyer à", 1, true), "texte de l'onglet")
  -- la lettre confirmée, par le rappel du socle (fn(GUID, nom saisi, objets)) : 4 étoffes de lin parties chez Bélégar
  acns.rappelsLettre[#acns.rappelsLettre](BEL, "Bel Dupont", { { id = 2589, count = 4 } })
  assert(#t == 3 and t[1].qte == 1, "décompté")
  acns.rappelsLettre[#acns.rappelsLettre](BEL, "Bel Dupont", { { id = 2589, count = 1 }, { id = 2592, count = 1 } })
  assert(#t == 1 and t[1].pour == LYR, "à 0, la ligne part ; celles de Lyra restent")
  acns.rappelsLettre[#acns.rappelsLettre](nil, "Inconnu", { { id = 2589, count = 1 } })
  assert(#t == 1, "une lettre à un autre que les miens : rien")
  NegoceDB.aEnvoyer = nil
end
print("Négoce : à envoyer, pièces de la lettre OK")

-- Le prix posé (#74) : aligné sous le plafond, au plafond au-dessus, 3 × plancher sans données, jamais sous le plancher.
NegoceDonnees = nil
assert(select(1, ns.prixPose(1, 100, nil)) == 100, "personne : le plancher")
local p, hors = ns.prixPose(1, 100, 150)
assert(p == 150 and not hors, "sans données, sous 3 × plancher : aligné")
p, hors = ns.prixPose(1, 928, 17900)
assert(p == 2784 and hors, "sans données : 3 × plancher (potion de sauvageonne)")
NegoceDonnees = { t = 0, plafond = { [1] = 1200 } }
p, hors = ns.prixPose(1, 928, 1100)
assert(p == 1100 and not hors, "sous le plafond : aligné")
p, hors = ns.prixPose(1, 928, 17900)
assert(p == 1200 and hors, "au-dessus : le plafond")
NegoceDonnees.plafond[1] = 500
p, hors = ns.prixPose(1, 928, 17900)
assert(p == 928 and hors, "plafond sous le plancher : le plancher")
-- Un solde (plancher au marchand, 1422) ne baisse pas le plafond de secours : 3 × la revente du lot (9560).
p, hors = ns.prixPose(10321, 1422, 29999, 9560)
assert(p == 28680 and hors, "solde : plafond de secours sur la revente, pas sur le plancher abaissé")
assert(select(1, ns.prixPose(1, 928, 300)) == 928, "marché sous le plancher : au plancher (au-dessus)")
NegoceDonnees = nil
print("Négoce : prix posé (plafond) OK")


-- Ventes vues dans l'onglet « Ventes » de l'HV : 26 charbons à 4 pa 63 (total 12 038), inscrits tout de suite.
Enum = Enum or {}
Enum.AuctionStatus = { Active = 0, Sold = 1 }
C_AuctionHouse.GetNumOwnedAuctions = function() return 1 end
C_AuctionHouse.GetOwnedAuctionInfo = function() return { auctionID = 77, status = 1, quantity = 26, buyoutAmount = 12038, itemKey = { itemID = 3857 } } end
NegoceDB.ledger, NegoceDB.ledger_sold = { { t = time(), kind = "mise_hv", id = 3857, qty = 26, money = -650, deposit = 650 } }, {}
local frames2 = {}
C_AuctionHouse.PostCommodity, C_AuctionHouse.CalculateCommodityDeposit = noop, noop
C_AuctionHouse.StartCommoditiesPurchase, C_AuctionHouse.ConfirmCommoditiesPurchase = noop, noop -- crochetables par le Journal
C_Item.GetItemID = function(item) return item end
CreateFrame = function() local fr = { RegisterEvent = function(self, e) self[e] = true end }; fr.SetScript = function(self, _, fn) self.fn = fn end; frames2[#frames2 + 1] = fr; return fr end
load("Ledger")
local lf
for _, fr in ipairs(frames2) do if fr.OWNED_AUCTIONS_UPDATED then lf = fr end end -- le cadre des ventes et du courrier
lf.fn(lf, "OWNED_AUCTIONS_UPDATED")
lf.fn(lf, "OWNED_AUCTIONS_UPDATED") -- deuxième passage : pas de doublon
local vu = NegoceDB.owned and NegoceDB.owned[UnitGUID("player")]
assert(vu and next(vu.q) == nil, "relevé de l'onglet Ventes : une vendue n'est plus en vente")
local sales = {}
for _, e in ipairs(NegoceDB.ledger) do if e.kind == "vente_hv" then sales[#sales + 1] = e end end
assert(#sales == 1 and sales[1].money == math.floor(12038 * 0.95) + 650 and sales[1].unit == 463, "vente inscrite une fois")
assert(sales[1].annonce == 77, "la vente porte l'identifiant de l'annonce (#65)")
print("Négoce : ventes de l'onglet HV OK")
-- Le perso d'une opération (LibCommune#19) : son GUID, affiché par son nom ; une opération d'avant garde son ancien texte.
assert(sales[1].who == MOI, "opération inscrite sous le GUID du perso")
assert(ns.nomDuPerso(MOI) == "Belegard Marteaudefer", "affiché par son nom (lib.Personnage)")
assert(ns.nomDuPerso("Belegard Marteaudefer-Kerys") == "Belegard Marteaudefer", "ancien texte : avant le royaume")
assert(ns.nomDuPerso("Player-1-0000DEAD") == "?" and ns.nomDuPerso(nil) == "", "GUID inconnu, rien")
print("Négoce : perso du journal par GUID OK")
-- Dépôt d'une mise en vente que le jeu ne chiffre pas : taux du dépôt relevé (cours de l'HV) × revente (objets).
fake.objets = { { [3857] = { name = "Charbon", price = 125, stack = 10 }, [2678] = { name = "Epices douces", price = 1, stack = 20 } }, {} }
fake["cours de l'HV"] = { { objet = function() end, depot = { rate24 = 0.2, checked = "x" }, hv = {} }, {} }
local n0 = #NegoceDB.ledger
C_AuctionHouse.PostCommodity(3857, 2, 10, 500)
assert(#NegoceDB.ledger == n0, "pas inscrite avant que le jeu ne la crée")
lf.fn(lf, "AUCTION_HOUSE_AUCTION_CREATED", 4242)
local posted = NegoceDB.ledger[#NegoceDB.ledger]
assert(posted.kind == "mise_hv" and posted.deposit == 250, "dépôt : 20 % de 125 × 10 (" .. tostring(posted.deposit) .. ")")
assert(posted.annonce == 4242, "la mise en vente porte l'identifiant de l'annonce créée (#65)")
print("Négoce : dépôt du journal par la lib OK")
-- Mise en vente inscrite à sa création (#44) : refusée, abandonnée à la confirmation ou HV fermée, rien au Journal.
n0 = #NegoceDB.ledger
C_AuctionHouse.PostCommodity(3857, 2, 3, 500); lf.fn(lf, "AUCTION_HOUSE_POST_ERROR"); lf.fn(lf, "AUCTION_HOUSE_AUCTION_CREATED")
assert(#NegoceDB.ledger == n0, "refusée : rien")
C_AuctionHouse.PostCommodity(3857, 2, 4, 500); lf.fn(lf, "AUCTION_HOUSE_POST_WARNING") -- confirmation abandonnée…
C_AuctionHouse.PostCommodity(3857, 2, 5, 500); lf.fn(lf, "AUCTION_HOUSE_AUCTION_CREATED") -- … une autre pose la remplace
assert(#NegoceDB.ledger == n0 + 1 and NegoceDB.ledger[#NegoceDB.ledger].qty == 5, "seule la pose créée")
C_AuctionHouse.PostCommodity(3857, 2, 6, 500); lf.fn(lf, "AUCTION_HOUSE_CLOSED"); lf.fn(lf, "AUCTION_HOUSE_AUCTION_CREATED")
assert(#NegoceDB.ledger == n0 + 1, "HV fermée : oubliée")
print("Négoce : mise en vente inscrite à sa création OK")
-- Facture du courrier (#7) : elle confirme la vente de l'onglet HV ; or pris, l'argent du courrier passe à 0 et sa clé
-- change : relue, elle ne doit pas inscrire une deuxième vente à 0.
local mailMoney = 11986
GetInboxNumItems = function() return 1 end
GetInboxHeaderInfo = function() return nil, nil, "Hôtel des ventes", "Enchère réussie : Charbon (26)", mailMoney, 0, 29.5, 0 end
GetInboxInvoiceInfo = function() return "seller", "Charbon", "Acheteur", 12038, 0, 650, 602, nil, nil, nil, 26 end
lf.fn(lf, "MAIL_INBOX_UPDATE")
mailMoney = 0
lf.fn(lf, "MAIL_INBOX_UPDATE")
sales = {}
for _, e in ipairs(NegoceDB.ledger) do if e.kind == "vente_hv" then sales[#sales + 1] = e end end
assert(#sales == 1 and sales[1].mail and sales[1].money == 11986, "facture relue après prise de l'or : " .. #sales .. " vente(s)")
-- Les doublons déjà inscrits (facture à 0, une vraie vente rapporte toujours quelque chose) sont purgés au chargement.
NegoceDB.ledger[#NegoceDB.ledger + 1] = { t = time(), kind = "vente_hv", name = "Charbon", qty = 26, money = 0, mail = true }
ns.onLoaded()
sales = {}
for _, e in ipairs(NegoceDB.ledger) do if e.kind == "vente_hv" then sales[#sales + 1] = e end end
assert(#sales == 1 and sales[1].money == 11986, "doublon à 0 purgé")
print("Négoce : facture relue après prise de l'or OK")
-- Courrier entre mes persos (Negoce#94). Reçu : un courrier de Durgan (relevé par le socle) avec or et objets, inscrit une
-- fois même relu ; une lettre d'un inconnu, rien. Envoyé : le rappel du socle (4e argument : la lettre) inscrit l'or sortant.
AzerothCommuneDB.chars["Player-1-0000D06A"] = { nom = "Durgan Bourselourde" }
GetInboxHeaderInfo = function() return nil, nil, "Durgan", "pour toi", 5000, 0, 29.5, 1 end
GetInboxInvoiceInfo = function() return nil end
GetInboxItem = function(_, a) if a == 1 then return "Cuir épais", 4304, 134, 20 end end
local n1 = #NegoceDB.ledger
lf.fn(lf, "MAIL_INBOX_UPDATE"); lf.fn(lf, "MAIL_INBOX_UPDATE")
local r = NegoceDB.ledger[#NegoceDB.ledger]
assert(#NegoceDB.ledger == n1 + 1 and r.kind == "courrier_recu" and r.money == 5000 and r.de == "Durgan", "courrier de Durgan : une ligne")
assert(r.objets[1].id == 4304 and r.objets[1].count == 20 and r.id == nil, "ses objets, sans id de ligne")
-- l'or pris avant les objets : relu à 0 or, toujours une seule ligne (relecture du #96)
GetInboxHeaderInfo = function() return nil, nil, "Durgan", "pour toi", 0, 0, 29.5, 1 end
lf.fn(lf, "MAIL_INBOX_UPDATE")
assert(#NegoceDB.ledger == n1 + 1, "or pris avant les objets : pas de deuxième ligne")
-- une lettre retournée (wasReturned) n'est pas un courrier reçu
GetInboxHeaderInfo = function() return nil, nil, "Durgan", "revenue", 300, 0, 27.5, 0, nil, true end
lf.fn(lf, "MAIL_INBOX_UPDATE")
assert(#NegoceDB.ledger == n1 + 1, "lettre retournée : rien")
-- Forever : l'expéditeur au nom complet (vu en jeu le 05/12, scénario lot-05-12-courrier)
GetInboxHeaderInfo = function() return nil, nil, "Durgan Bourselourde", "Résidu lumineux (20)", 100, 0, 29.9, 1 end
lf.fn(lf, "MAIL_INBOX_UPDATE")
assert(#NegoceDB.ledger == n1 + 2 and NegoceDB.ledger[#NegoceDB.ledger].de == "Durgan Bourselourde", "expéditeur au nom complet : reconnu")
n1 = n1 + 1
GetInboxHeaderInfo = function() return nil, nil, "Inconnu", "salut", 100, 0, 28.5, 0 end
lf.fn(lf, "MAIL_INBOX_UPDATE")
assert(#NegoceDB.ledger == n1 + 1, "courrier d'un joueur qui n'est pas à moi : rien")
for _, fn in ipairs(acns.rappelsLettre) do fn("Player-1-0000FAE1", "Faelith", {}, { money = 100000, cod = 0, sujet = "or" }) end
local env = NegoceDB.ledger[#NegoceDB.ledger]
assert(env.kind == "courrier_envoye" and env.money == -100000 and env.dest == "Faelith" and env.pour == "Player-1-0000FAE1", "10 po envoyés")
local n2 = #NegoceDB.ledger
for _, fn in ipairs(acns.rappelsLettre) do fn(nil, "Quelquun", {}, { money = 0, cod = 0, sujet = "texte" }) end
assert(#NegoceDB.ledger == n2, "lettre sans or ni objet : rien")
for _, fn in ipairs(acns.rappelsLettre) do fn(nil, "Quelquun", { { id = 4304, count = 3 } }, { money = 0, cod = 0, sujet = "" }) end
assert(NegoceDB.ledger[#NegoceDB.ledger].kind == "courrier_envoye" and NegoceDB.ledger[#NegoceDB.ledger].money == 0, "objets seuls : inscrite")
local lignes, total = ns.ledgerSummary(nil)
for _, l in ipairs(lignes) do assert(not tostring(l.key):find("^Courrier"), "pas de ligne d'objet pour le courrier") end
print("Négoce : courrier envoyé et reçu entre mes persos OK")
-- Achat HV d'un objet à l'unité : seul le courrier « Vente gagnée » le voit (0 or, l'objet joint, prix dans la facture).
GetInboxHeaderInfo = function() return nil, nil, "Hôtel des ventes", "Vente gagnée : Arc court lourd", 0, 0, 29.5, 1 end
GetInboxInvoiceInfo = function() return "buyer", "Arc court lourd", "Vendeur", 1500, 1500, 0, 0, nil, nil, nil, 1 end
lf.fn(lf, "MAIL_INBOX_UPDATE")
lf.fn(lf, "MAIL_INBOX_UPDATE")
local buys = {}
for _, e in ipairs(NegoceDB.ledger) do if e.kind == "achat_hv" and e.name == "Arc court lourd" then buys[#buys + 1] = e end end
assert(#buys == 1 and buys[1].money == -1500 and buys[1].mail, "achat à l'unité inscrit une fois par son courrier")
-- Trois courriers identiques (même objet à l'unité, même heure) : trois achats, et toujours trois une fois relus.
GetInboxNumItems = function() return 3 end
GetInboxHeaderInfo = function() return nil, nil, "Hôtel des ventes", "Vente gagnée : Carquois", 0, 0, 29.5, 1 end
GetInboxInvoiceInfo = function() return "buyer", "Carquois", "Vendeur", 3000, 3000, 0, 0, nil, nil, nil, 1 end
lf.fn(lf, "MAIL_INBOX_UPDATE")
lf.fn(lf, "MAIL_INBOX_UPDATE")
buys = {}
for _, e in ipairs(NegoceDB.ledger) do if e.kind == "achat_hv" and e.name == "Carquois" then buys[#buys + 1] = e end end
assert(#buys == 3, "courriers identiques : un achat chacun, " .. #buys)
GetInboxNumItems = function() return 1 end
-- Annonce revenue (#7) : le sujet suit AUCTION_EXPIRED_MAIL_SUBJECT, pas de facture, l'objet joint ; inscrite une fois.
AUCTION_EXPIRED_MAIL_SUBJECT = "Vente aux enchères expirée : %s"
GetInboxHeaderInfo = function() return nil, nil, "Hôtel des ventes", "Vente aux enchères expirée : Charbon", 0, 0, 29.6, 1 end
GetInboxInvoiceInfo = function() return nil end
GetInboxItem = function() return "Charbon", 3857, nil, 7 end
lf.fn(lf, "MAIL_INBOX_UPDATE")
lf.fn(lf, "MAIL_INBOX_UPDATE")
local rets = {}
for _, e in ipairs(NegoceDB.ledger) do if e.kind == "retour_hv" and e.name == "Charbon" then rets[#rets + 1] = e end end
assert(#rets == 1 and rets[1].qty == 7, "annonce revenue inscrite une fois : " .. #rets)
assert(rets[1].cause == "expire", "retour d'une annonce expirée : cause notée (#65)")
AUCTION_REMOVED_MAIL_SUBJECT = "Vente aux enchères annulée : %s"
GetInboxHeaderInfo = function() return nil, nil, "Hôtel des ventes", "Vente aux enchères annulée : Charbon", 0, 0, 29.5, 1 end
lf.fn(lf, "MAIL_INBOX_UPDATE")
assert(NegoceDB.ledger[#NegoceDB.ledger].kind == "retour_hv" and NegoceDB.ledger[#NegoceDB.ledger].cause == "annule", "retour d'une annonce annulée : cause notée (#65)")
GetInboxHeaderInfo = function() return nil, nil, "Hôtel des ventes", "Vente aux enchères expirée : Charbon", 0, 0, 29.6, 1 end
print("Négoce : annonce revenue inscrite OK")
-- Objet en lot : déjà inscrit à la confirmation d'achat, son courrier le confirme sans doublon.
NegoceDB.ledger[#NegoceDB.ledger + 1] = { t = time(), kind = "achat_hv", id = 3857, name = "Charbon", qty = 20, money = -900 }
GetInboxHeaderInfo = function() return nil, nil, "Hôtel des ventes", "Vente gagnée : Charbon", 0, 0, 29.4, 1 end
GetInboxInvoiceInfo = function() return "buyer", "Charbon", "Vendeur", 900, 900, 0, 0, nil, nil, nil, 20 end
lf.fn(lf, "MAIL_INBOX_UPDATE")
buys = {}
for _, e in ipairs(NegoceDB.ledger) do if e.kind == "achat_hv" and e.name == "Charbon" then buys[#buys + 1] = e end end
assert(#buys == 1 and buys[1].mail and buys[1].money == -900, "achat en lot confirmé, pas doublé : " .. #buys)
print("Négoce : achats HV par le courrier OK")

-- Achat HV au rappel du socle (#52) : marchandise puis objet à l'unité, inscrits à la confirmation, au prix du rappel.
-- (le Journal est chargé deux fois par ce fichier : seul le dernier rappel est le vivant)
local function achatSocle(id, qte, prix) acns.rappelsAchat[#acns.rappelsAchat](id, qte, prix, MOI) end
local function achats(id)
  local r = {}
  for _, e in ipairs(NegoceDB.ledger) do if e.kind == "achat_hv" and e.id == id then r[#r + 1] = e end end
  return r
end
achatSocle(4306, 10, 700)
buys = achats(4306)
assert(#buys == 1 and buys[1].qty == 10 and buys[1].money == -700 and buys[1].unit == 70 and buys[1].who == MOI and not buys[1].mail,
  "achat en lot inscrit au rappel du socle : " .. #buys)
achatSocle(2592, 1, 1500)
buys = achats(2592)
assert(#buys == 1 and buys[1].money == -1500 and buys[1].unit == 1500, "objet à l'unité inscrit au rappel du socle")
-- La facture « Vente gagnée » qui suit marque l'achat sans le doubler.
GetInboxNumItems = function() return 1 end
GetInboxHeaderInfo = function() return nil, nil, "Hôtel des ventes", "Vente gagnée : Drap de laine", 0, 0, 29.3, 1 end
GetInboxInvoiceInfo = function() return "buyer", "Drap de laine", "Vendeur", 1500, 1500, 0, 0, nil, nil, nil, 1 end
C_Item.GetItemNameByID = function(id) return id == 2592 and "Drap de laine" or nil end
for _, e in ipairs(NegoceDB.ledger) do if e.id == 2592 then e.name = "Drap de laine" end end
lf.fn(lf, "MAIL_INBOX_UPDATE")
buys = achats(2592)
assert(#buys == 1 and buys[1].mail, "facture : marque sans doubler, " .. #buys)
-- Devis puis ConfirmCommoditiesPurchase seul (échec : le socle ne compte rien) n'inscrit plus rien.
C_AuctionHouse.StartCommoditiesPurchase(3000)
lf.fn(lf, "COMMODITY_PRICE_UPDATED", 100, 500)
C_AuctionHouse.ConfirmCommoditiesPurchase(3000, 5)
assert(#achats(3000) == 0, "Confirm sans réussite : rien")
achatSocle(3001, 2, nil) -- devis manqué par le socle : rien ici, la facture l'inscrira
assert(#achats(3001) == 0, "rappel sans prix : rien")
print("Négoce : achats HV au rappel du socle OK")

-- Lots en cours (#56) : un achat confirmé pour un ordre collé encore valable porte sa revente ; les achats d'un même ordre
-- forment un lot ; les ventes de l'objet qui suivent le consomment, le plus ancien d'abord.
local LOT1, LOT2 = 7001, 7002
local function collerAchats(ligne, depuis)
  NegoceDB.marchand = NegoceDB.marchand or {}
  NegoceDB.marchand[MOI] = { actif = true, achats = ns.lireLigneMarchand(ligne).A, achatsColles = time() - (depuis or 0) }
end
local function lot(id)
  local r = {}
  for _, l in ipairs(ns.lotsEnCours()) do if l.id == id then r[#r + 1] = l end end
  return r
end
local function vente(kind, id, q) ns.ledgerLog(kind, id, q, 100 * q) end
collerAchats(("NEGOCE2 A=%d:40:90:130"):format(LOT1))
achatSocle(LOT1, 25, 2000)
local l = lot(LOT1)
assert(#l == 1 and l[1].achete == 25 and l[1].reste == 25 and l[1].revente == 130 and l[1].paye == 80 and l[1].t0, "premier achat : un lot")
achatSocle(LOT1, 10, 900)
l = lot(LOT1)
assert(#l == 1 and l[1].achete == 35 and l[1].reste == 35 and math.abs(l[1].paye - 2900 / 35) < 1e-9, "même ordre : même lot, grossi")
achatSocle(LOT2, 5, 500)
assert(#lot(LOT2) == 0, "objet sans ordre : pas de lot")
-- Deuxième collage, une autre revente : un deuxième lot du même objet.
collerAchats(("NEGOCE2 A=%d:10:95:150"):format(LOT1), 60)
achatSocle(LOT1, 10, 950)
l = lot(LOT1)
assert(#l == 2 and l[1].revente == 130 and l[2].revente == 150 and l[2].reste == 10, "deux lots, deux reventes")
vente("vente_hv", LOT1, 30)
l = lot(LOT1)
assert(#l == 2 and l[1].reste == 5 and l[2].reste == 10, "la vente consomme le plus ancien d'abord")
vente("vente_marchand", LOT1, 8)
l = lot(LOT1)
assert(#l == 1 and l[1].revente == 150 and l[1].reste == 7, "tout vendu : fermé ; une vente au marchand consomme aussi")
vente("vente_hv", LOT1, 20)
assert(#lot(LOT1) == 0, "plus rien : aucun lot")
-- Ordre expiré (12 h) : l'achat n'est plus d'aucun lot.
collerAchats(("NEGOCE2 A=%d:10:90:130"):format(LOT2), 13 * 3600)
achatSocle(LOT2, 5, 450)
assert(#lot(LOT2) == 0, "ordre expiré : pas de lot")
-- La séance remplace le plancher d'un lot (#58) : un V= sur son objet, avec sa quantité, partagée du plus ancien au plus récent.
local LOT3 = 7003
collerAchats(("NEGOCE2 A=%d:20:90:130"):format(LOT3))
achatSocle(LOT3, 20, 1800)
collerAchats(("NEGOCE2 A=%d:20:95:150"):format(LOT3), 60)
achatSocle(LOT3, 20, 1900)
local function aVendre(id)
  local r = {}
  for _, x in ipairs(ns.lotsAVendre()) do if x.id == id then r[#r + 1] = x end end
  return r
end
l = aVendre(LOT3)
assert(#l == 2 and l[1].plancher == 130 and l[2].plancher == 150 and not l[1].seance and l[1].reste == 20, "sans V= : la revente")
NegoceDB.marchand[MOI].ordres = ns.lireLigneMarchand(("NEGOCE2 V=%d:25:100,%d:5:300"):format(LOT3, LOT2)).V
l = aVendre(LOT3)
assert(l[1].plancher == 100 and l[1].seance == 100 and l[2].plancher == 100, "V= sur l'objet : plancher remplacé pour ses lots")
assert(l[1].reste == 20 and l[2].reste == 5 and l[2].lotReste == 20, "la quantité de la séance, du plus ancien au plus récent")
assert(l[1].revente == 130 and l[2].revente == 150, "la revente notée à l'achat n'est pas touchée")
NegoceDB.marchand[MOI].ordres = ns.lireLigneMarchand(("NEGOCE2 V=%d:5:300"):format(LOT2)).V
l = aVendre(LOT3)
assert(l[1].plancher == 130 and l[2].plancher == 150 and not l[1].seance and l[1].reste == 20, "recollé sans l'objet : la revente")
-- Nos annonces déjà en vente (relevé de l'onglet Ventes) ôtées de ce qui reste à poser, le plus ancien lot d'abord.
NegoceDB.owned = { [UnitGUID("player")] = { t = 0, q = { [LOT3] = 25 } } }
l = aVendre(LOT3)
assert(l[1].reste == 0 and l[1].enVente == 20 and l[2].reste == 15 and l[2].enVente == 5, "en vente : pas reproposé")
NegoceDB.owned = nil
NegoceDB.marchand[MOI] = nil
print("Négoce : lots en cours OK")

-- Tout relevé passe par le socle : plus de UnitFactionGroup dans le code chargé (#27).
-- Le source d'un fichier de la TOC ; Donnees.lua (généré hors du jeu, #74) peut manquer : vide.
local function source(f) local h = io.open("Negoce/" .. f .. ".lua") return h and h:read("*a") or "" end
for f in io.open("Negoce/Negoce.toc"):read("*a"):gmatch("([%w_]+)%.lua") do
  assert(not source(f):find("UnitFactionGroup", 1, true), f .. ".lua lit UnitFactionGroup")
end
assert(not io.open("Negoce/Negoce.lua"):read("*a"):find("GetRealmName", 1, true), "Negoce.lua : appel direct au royaume")
print("Négoce : faction lue par le socle seulement OK")

-- Sacs et date : plus pris dans la base (LibCommune#20) ; les sacs passent par lib.Conteneurs / lib.EstSac.
assert(acns.containers == nil and acns.isBag == nil and acns.isBank == nil, "la base n'expose plus sa lecture des sacs")
for f in io.open("Negoce/Negoce.toc"):read("*a"):gmatch("([%w_]+)%.lua") do
  local src = source(f)
  for _, nom in ipairs({ "containers", "isBag", "isBank", "now" }) do
    assert(not src:find("G%." .. nom .. "%f[^%w_]"), f .. ".lua lit encore " .. nom .. " dans la base")
  end
end
print("Négoce : sacs par le socle, plus par la base OK")

-- /ac export journal : la commande du socle trouve les exports déclarés par le Négoce (LibCommune#21).
local exporte = {}
local exporter = lib.Exporter
lib.Exporter = function(data, nom) exporte[#exporte + 1] = { data, nom } end
NegoceDB.ledger = NegoceDB.ledger or {}
SlashCmdList.AZEROTHCOMMUNE("export journal")
lib.Exporter = exporter
assert(exporte[1] and exporte[1][2] == "ac-journal" and exporte[1][1].operations == NegoceDB.ledger, "/ac export journal, image « ac-journal »")
print("Négoce : exports par /ac export OK")

-- Détection d'une fabrication (#16) : sort de la recette réussi, puis quantité faite → ledgerCraft avec les composants
-- de la recette relevée par la lib. (L'événement réel se vérifie en jeu.)
do
  local cf
  for _, fr in ipairs(frames2) do if fr.UNIT_SPELLCAST_SUCCEEDED then cf = fr end end
  local later
  local vraiAfter, vraiLire, vraiCraft = C_Timer.After, ns.lire, ns.ledgerCraft
  C_Timer.After = function(_, fn) later = fn end
  ns.lire = function(t) if t == "recettes connues" then
    return { recettes = { [3307] = { output = 3575, reagents = { { id = 2772, qty = 2 }, { currency = 1, qty = 3 } } } } } end end
  local appel
  ns.ledgerCraft = function(id, qty, rg) appel = { id = id, qty = qty, rg = rg } end
  cf.fn(cf, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 3307)
  cf.fn(cf, "TRADE_SKILL_ITEM_CRAFTED_RESULT", { itemID = 3575, quantity = 2 })
  later()
  assert(appel and appel.id == 3575 and appel.qty == 2, "objet et quantité faite")
  assert(#appel.rg == 1 and appel.rg[1].id == 2772 and appel.rg[1].qty == 2, "composants de la recette, sans les monnaies")
  appel = nil
  cf.fn(cf, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 9999) -- pas une recette : rien
  cf.fn(cf, "UNIT_SPELLCAST_SUCCEEDED", "target", "cast", 3307) -- pas moi : rien
  assert(appel == nil, "ni sort inconnu ni autre unité")
  C_Timer.After, ns.lire, ns.ledgerCraft = vraiAfter, vraiLire, vraiCraft
  print("Négoce : détection d'une fabrication OK")
end
