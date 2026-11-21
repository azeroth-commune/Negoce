-- Vérification hors jeu (non chargée par le TOC) : luajit Negoce/check.lua, depuis le dossier qui contient les add-ons.
-- Simule juste ce qu'il faut de l'API WoW ; LibCommune et GameData (dépôts voisins) sont chargés avant, comme dans le jeu.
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

-- La lib commune (dépôt voisin, chargée avant comme dans le jeu) : fenêtres, tableaux, montants, noms d'objets.
for f in io.open("LibCommune/LibCommune.toc"):read("*a"):gmatch("([%w_]+%.lua)") do assert(loadfile("LibCommune/" .. f))() end
local fake = {}
LibStub("LibCommune-1.0").Lire = function(_, t)
  if fake[t] then return fake[t][1], fake[t][2] end
  return nil, "pas encore relevé"
end
local gd = {}
assert(loadfile("GameData/GameData.lua"))("GameData", gd)
assert(loadfile("GameData/Commerce.lua"))("GameData", gd)
local ns = {}
local function load(file) assert(loadfile("Negoce/" .. file .. ".lua"))("Negoce", ns) end
load("Negoce")

-- Migration : ce qui vivait dans GameDataDB passe dans NegoceDB, une seule fois ; rejouée, elle ne duplique rien.
local function op(t, kind, qty, money) return { t = t, who = "Belegard-Test", kind = kind, id = 3857, qty = qty, money = money } end
GameDataDB = { chars = {}, vendors = { [1] = {} }, deposit = { rate24 = 0.2 }, taxi = {},
  ledger = { op(1, "achat_marchand", 20, -900), op(1, "achat_marchand", 20, -900), op(2, "mise_hv", 40, -100) },
  ledger_sold = { [77] = 5 }, ledger_seen = { a = 5 }, flip_reserve = 50000, flip_absent = { [15011] = "Wagner" },
  flip_grades = { C = false }, alerts_off = true, ah_spot = { map = 1453 }, bank_spot = { map = 1453 },
  sort = { mecreant = { key = "gain" }, journal_objets = { key = "money" }, journal_ops = { key = "t" }, alertes = { key = "gain" } },
  errors = { ledger_mail = "x", auction_alerts = "y", recipes = "garde" } }
local saved = {} -- copie de ce qu'il y avait, pour rejouer la migration comme si GameDataDB n'avait pas été sauvé
for k, v in pairs(GameDataDB) do saved[k] = v end
NegoceDB = nil
ns.onLoaded()
assert(#NegoceDB.ledger == 3 and NegoceDB.ledger[3].kind == "mise_hv", "journal repris, dans l'ordre")
assert(NegoceDB.flip_reserve == 50000 and NegoceDB.flip_absent[15011] and NegoceDB.alerts_off and NegoceDB.ah_spot and NegoceDB.bank_spot)
assert(NegoceDB.ledger_sold[77] and NegoceDB.ledger_seen.a and NegoceDB.flip_grades.C == false)
assert(NegoceDB.sort.mecreant.key == "gain" and NegoceDB.sort.journal_ops.key == "t", "tris des tableaux du négoce repris")
for _, k in ipairs({ "ledger", "ledger_sold", "ledger_seen", "flip_reserve", "flip_absent", "flip_grades", "alerts_off",
  "ah_spot", "bank_spot", "sort" }) do
  assert(GameDataDB[k] == nil, "retiré de GameDataDB : " .. k)
end
assert(GameDataDB.errors.ledger_mail == nil and GameDataDB.errors.auction_alerts == nil and GameDataDB.errors.recipes == "garde")
assert(GameDataDB.vendors[1] and GameDataDB.deposit and GameDataDB.taxi, "les données relevées restent dans GameData")
-- Une nouvelle opération, puis la migration rejouée sur l'ancien GameDataDB : rien en double, l'ordre tient.
NegoceDB.ledger[#NegoceDB.ledger + 1] = op(9, "vente_hv", 40, 3000)
NegoceDB.flip_reserve = 70000
GameDataDB = saved
ns.onLoaded()
assert(#NegoceDB.ledger == 4 and NegoceDB.ledger[4].kind == "vente_hv", "rejouée : pas de doublon (" .. #NegoceDB.ledger .. ")")
assert(NegoceDB.flip_reserve == 70000, "un réglage déjà dans NegoceDB gagne")
-- Une opération de l'ancien journal qui manquait (sauvegarde partielle) est reprise, avant les nouvelles.
GameDataDB = { ledger = { op(1, "achat_marchand", 20, -900), op(1, "achat_marchand", 20, -900), op(1, "achat_marchand", 20, -900) } }
ns.onLoaded()
assert(#NegoceDB.ledger == 5 and NegoceDB.ledger[1].kind == "achat_marchand" and NegoceDB.ledger[5].kind == "vente_hv",
  "3e achat identique repris, en tête")
print("Négoce : migration depuis GameData OK")

-- Points d'entrée : /negoce, ses outils et ses exports déclarés à LibCommune (LibCommune#21), sans rien écrire dans GameData.
assert(SLASH_NEGOCE1 == "/negoce" and type(SlashCmdList.NEGOCE) == "function", "/negoce")
local lib = LibStub("LibCommune-1.0")
local moi
for _, r in ipairs(lib.regroupes) do if r.nom == "Négoce" then moi = r end end
local tools = {}
for _, t in ipairs(moi.outils) do tools[#tools + 1] = t.libelle .. ":" .. t.fenetre end
assert(table.concat(tools, ",") == "Mécréant:NegoceFlipFrame,Journal:NegoceLedgerFrame,Alertes HV:NegoceAlertFrame", table.concat(tools, ","))
local cles = {}
for _, e in ipairs(lib.Exports()) do if e.addon == "Négoce" then cles[#cles + 1] = e.cle end end
assert(table.concat(cles, ",") == "mecreant,journal", "exports du Négoce dans la lib : " .. table.concat(cles, ","))
assert(gd.hubTools == nil and gd.exports == nil and gd.exportList == nil, "plus rien du Négoce dans GameData")
assert(not io.open("Negoce/Negoce.lua"):read("*a"):find("GameDataAPI%s*[%.%[]"), "Negoce.lua n'écrit plus dans GameDataAPI")
print("Négoce : points d'entrée OK")

-- Mécréant : le plan d'achat d'un objet (prix sûr, débit, quantité).
load("Flip")
local H = 3600
local hist = { { 0, 1000, 2000 }, { 16 * H, 1100, 1500 }, { 32 * H, 1200, 1800 }, { 48 * H, 1300, 1200 } } -- 1 100 partis en 48 h
local plan = ns.flipPlan(450, 1, { min = 1400, qty = 1285 }, hist)
assert(plan and math.abs(plan.safe - 1075) < 0.01, "prix sûr = 1er quartile des minimums")
assert(math.abs(plan.perDay - 550) < 0.01 and math.abs(plan.net - (1075 * 0.95 - 450)) < 0.01)
assert(plan.qty == 293 and plan.grade == "B", "moitié de 2 jours de débit, réduite par le stock (" .. tostring(plan.qty) .. ")")
assert(ns.flipPlan(450, 20, { min = 1400, qty = 1285 }, hist).qty == 280, "arrondi aux lots du marchand")
assert(ns.flipPlan(450, 1, { min = 900, qty = 1285 }, hist).safe == 899, "creux actuel : un cuivre sous le moins cher")
assert(ns.flipPlan(450, 1, { min = 1400, qty = 5000 }, hist) == nil, "plus de 5 jours de stock : saturé")
assert(ns.flipPlan(1000, 1, { min = 1400, qty = 100 }, hist) == nil, "marge sous 15 %")
local alone = ns.flipPlan(450, 1, { min = 1400, qty = 100 }, nil)
assert(alone and not alone.qty and alone.grade == "C", "sans historique : marge seulement, pas de quantité")
print("Négoce : Mécréant OK")

-- Trajet : le marchand le plus rapide parmi les plus proches, vols au prix noté chez le maître de vol.
CreateVector2D = function(x, y) return { GetXY = function() return x, y end } end
C_Map = C_Map or {}
C_Map.GetWorldPosFromMapPos = function(map, v) local x, y = v:GetXY() return 0, CreateVector2D(x * 1000, y * 1000) end
fake["prix des vols"] = { { ["Forgefer"] = { ["Hurlevent"] = 1500 } }, { provenance = "relevé direct" } }
ShortestPathForever = { API = { EstimateDetail = function(_, _, _, map, x)
  if x > 0.5 then return { seconds = 900, legs = { { mode = "walk" } } } end                         -- loin, à pied
  return { seconds = 300, legs = { { mode = "walk" }, { mode = "flight", to = "Hurlevent" } } }      -- proche, un vol
end } }
local t = ns.travelFor({ point = { 1, 0.2, 0.2, "Garyl" } }, { 1, 0.1, 0.1 })
assert(t and t.seconds == 2 * 300 + 120 and t.flights == 2 and t.flightCost == 3000 and not t.guessed, "aller-retour, 2 vols notés")
fake["prix des vols"] = nil
assert(ns.travelFor({ point = { 1, 0.2, 0.2 } }, { 1, 0.1, 0.1 }).guessed, "prix de vol inconnu : estimé")
-- Emplacement d'un PNJ sans Questie : zone QuestieDB (1519) -> carte 1453, table décodée depuis QuestieDB.
LibQuestieDB = { Support = { Get = function() return { private = {
  areaIdToUiMapId = "return { [1519] = 1453, [2257] = 7 }", areaIdToUiMapIdOverride = "return { [2257] = 0 }" } } end } }
NpcDB = { spawns = function(npc) return npc == 1286 and { [1519] = { { 64.6, 71.3 } }, [2257] = { { 1, 1 } } } or nil end }
local viaNpc = ns.travelFor({ npcs = { 1286 } }, { 1453, 0.6, 0.7 })
assert(viaNpc and viaNpc.point[1] == 1453 and math.abs(viaNpc.point[2] - 0.646) < 1e-9, "marchand placé sans Questie (tram ignoré)")
print("Négoce : trajet OK")

-- Budget : 293 charbons à 4 pa 50 = 13 po 18 ; avec 5 po on en prend 111, gain recalculé ; un lot hors de prix : écarté.
local deal = ns.flipPlan(450, 1, { min = 1400, qty = 1285 }, hist)
assert(ns.capToBudget(deal, 50000) and deal.qty == 111 and deal.capped and deal.cost == 111 * 450, "ramené à ton or")
assert(math.abs(deal.profit - 111 * deal.net) < 0.01)
local lotDeal = ns.flipPlan(450, 20, { min = 1400, qty = 1285 }, hist)
assert(not ns.capToBudget(lotDeal, 5000), "un lot de 20 à 90 pa avec 50 pa : hors de portée")
print("Négoce : budget OK")
-- Dépôt : charbon (revente 125, pile de 10) = 30 % de 125 = 37,5 par unité, minimum 1 pa pour l'annonce entière ;
-- pioche (revente 16, non empilable) = une annonce par pioche, donc 1 pa chacune.
local withDep = ns.flipPlan(450, 1, { min = 1400, qty = 1285 }, hist, { sell = 125, stack = 10, rate = 0.30, min = 100 })
assert(math.abs(withDep.net - (1075 * 0.95 - 450 - 37.5)) < 0.01, "dépôt au taux")
assert(math.abs(ns.profitOf(withDep, 2) - (2 * (withDep.net + 37.5) - 100)) < 0.01, "2 charbons : une annonce au minimum 1 pa")
assert(math.abs(ns.profitOf(withDep, 100) - 100 * withDep.net) < 0.01, "100 charbons : le taux dépasse le minimum")
local pick = ns.flipPlan(9, 1, { min = 300, qty = 50 }, hist, { sell = 16, stack = 1, rate = 0.30, min = 100 })
assert(pick and pick.deposit == 100, "non empilable : 1 pa par objet")
print("Négoce : dépôt OK")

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
local libC = LibStub("LibCommune-1.0")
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

-- Charbon réel (18/11/2026) : couche bon marché à 4-4,6 pa, l'étage haut à 13,5 pa ne part pas -> écarté (4 pa < achat).
local coalHist = { { 0, 440, 3000, 1349 }, { 12 * 3600, 450, 2500, 1349 }, { 24 * 3600, 400, 2030, 1349 } }
local coalNow = { min = 400, qty = 2179, tiers = { { price = 400, qty = 14 }, { price = 465, qty = 300 }, { price = 1349, qty = 800 } } }
assert(ns.flipPlan(450, 1, coalNow, coalHist, { sell = 125, stack = 10, rate = 0.20, min = 1 }) == nil, "charbon écarté")
print("Négoce : charbon écarté OK")

-- Ventes vues dans l'onglet « Ventes » de l'HV : 26 charbons à 4 pa 63 (total 12 038), inscrits tout de suite.
Enum = Enum or {}
Enum.AuctionStatus = { Active = 0, Sold = 1 }
C_AuctionHouse.GetNumOwnedAuctions = function() return 1 end
C_AuctionHouse.GetOwnedAuctionInfo = function() return { auctionID = 77, status = 1, quantity = 26, buyoutAmount = 12038, itemKey = { itemID = 3857 } } end
NegoceDB.ledger, NegoceDB.ledger_sold = { { t = time(), kind = "mise_hv", id = 3857, qty = 26, money = -650, deposit = 650 } }, {}
local frames2 = {}
C_AuctionHouse.PostCommodity, C_AuctionHouse.CalculateCommodityDeposit = noop, noop
C_Item.GetItemID = function(item) return item end
CreateFrame = function() local fr = { RegisterEvent = function(self, e) self[e] = true end }; fr.SetScript = function(self, _, fn) self.fn = fn end; frames2[#frames2 + 1] = fr; return fr end
load("Ledger")
local lf
for _, fr in ipairs(frames2) do if fr.OWNED_AUCTIONS_UPDATED then lf = fr end end -- le cadre des ventes et du courrier
lf.fn(lf, "OWNED_AUCTIONS_UPDATED")
lf.fn(lf, "OWNED_AUCTIONS_UPDATED") -- deuxième passage : pas de doublon
local sales = {}
for _, e in ipairs(NegoceDB.ledger) do if e.kind == "vente_hv" then sales[#sales + 1] = e end end
assert(#sales == 1 and sales[1].money == math.floor(12038 * 0.95) + 650 and sales[1].unit == 463, "vente inscrite une fois")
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
C_AuctionHouse.PostCommodity(3857, 2, 10, 500)
local posted = NegoceDB.ledger[#NegoceDB.ledger]
assert(posted.kind == "mise_hv" and posted.deposit == 250, "dépôt : 20 % de 125 × 10 (" .. tostring(posted.deposit) .. ")")
print("Négoce : dépôt du journal par la lib OK")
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

-- Marchand signalé absent (clic droit dans Mécréant) : écarté des PNJ proposés.
UnitFactionGroup = function() return "Alliance" end
ItemDB = { vendors = function() return { 15011, 1286 } end }
NpcDB.friendlyToFaction = function() return "AH" end
NegoceDB.flip_absent = { [15011] = "Wagner Hammerstrike" }
local vend = ns.questieVendors(3857)
assert(#vend == 1 and vend[1] == 1286, "Wagner écarté")
print("Négoce : marchands absents OK")

-- Alertes HV : charbon habituellement à ~4 pa 60, 40 en sac.
CreateFrame = function() return { RegisterEvent = noop, SetScript = noop } end
load("Alerts")
local H = 3600
local coalUsual = { { 0, 460, 2000 }, { 6 * H, 450, 1900 }, { 12 * H, 470, 1800 }, { 18 * H, 455, 1700 }, { 24 * H, 700, 300 } }
local s = ns.sellSignal({ min = 700, qty = 300 }, coalUsual, 125, 40, 0.20, 24 * H)
assert(s and s.price == 699 and s.usual == 457.5 and s.owned == 40, "charbon à 7 pa : alerte")
assert(not ns.sellSignal({ min = 500, qty = 300 }, coalUsual, 125, 40, 0.20, 24 * H), "4 pa 99 : pas assez au-dessus")
assert(not ns.sellSignal({ min = 700, qty = 300 }, coalUsual, 125, 5, 0.20, 24 * H), "5 charbons : moins de 50 pa, pas d'alerte")
assert(not ns.sellSignal({ min = 700, qty = 300 }, { coalUsual[1], coalUsual[2], coalUsual[5] }, 125, 40, 0.20, 24 * H), "2 scans : habituel inconnu")
print("Négoce : alertes HV OK")
-- Scan de l'HV lu par GameData : ses alertes partent (crochet sur GameDataAPI.marketScanned).
local realAlerts, fired = ns.ahAlerts, 0
ns.ahAlerts = function() fired = fired + 1 end
gd.marketScanned()
ns.ahAlerts = realAlerts
assert(fired == 1, "HV lu par GameData : alertes du Négoce")
print("Négoce : alertes au scan de l'HV OK")

-- Alertes HV, de bout en bout par la lib : 30 charbons en sac (lus en direct), 10 à la banque (inventaires), cours
-- et historique (cours de l'HV), revente au marchand (objets).
local commune = LibStub("LibCommune-1.0")
local vraisConteneurs = commune.Conteneurs
commune.Conteneurs = function(garder) return garder("Backpack") and { Backpack = { items = { { id = 3857, count = 30 } } } } or {} end
fake.inventaires = { { persos = { ["Moi-Belegard"] = { bank = { Bank = { items = { { id = 3857, count = 10 } } } } } } }, {} }
local function cours(lignes, scan)
  return { { objet = function(id) return lignes[id] end, depot = { rate24 = 0.2, checked = "x" },
    hv = { [commune.MaisonHV()] = scan } }, { provenance = "relevé direct" } }
end
fake["cours de l'HV"] = cours({ [3857] = { min = 700, qty = 300, hist = coalUsual, sources = { min = "GameData", hist = "GameData" } },
  [2678] = { qty = 0, hist = coalUsual, sources = { hist = "GameData" } } }, -- plus en vente : pas d'alerte
  { time = 24 * H, scanned = "2026-11-19 12:00:00", items = {} })
local rows = ns.sellRows()
assert(#rows == 1 and rows[1].id == 3857 and rows[1].price == 699 and rows[1].usual == 457.5, "alerte charbon par la lib")
assert(rows[1].bags == 30 and rows[1].bank == 10 and rows[1].owned == 40, "sacs + banque")
fake["cours de l'HV"] = cours({}, nil)
assert(#ns.sellRows() == 0, "sans scan de GameData pour ton HV : pas d'alerte")
-- La maison de l'HV vient de la lib (lib.MaisonHV, sondée), plus d'un appel direct au royaume (Negoce#19).
fake["cours de l'HV"] = cours({ [3857] = { min = 700, qty = 300, hist = coalUsual, sources = { min = "GameData", hist = "GameData" } } },
  { time = 24 * H, scanned = "2026-11-19 12:00:00", items = {} })
local vraieMaison = commune.MaisonHV
commune.MaisonHV = function() return "Belegard-Horde" end
assert(#ns.sellRows() == 0, "maison de la lib : pas le scan d'une autre maison")
commune.MaisonHV = vraieMaison
assert(not io.open("Negoce/Negoce.lua"):read("*a"):find("GetRealmName", 1, true), "Negoce.lua : appel direct au royaume")
commune.Conteneurs = vraisConteneurs
print("Négoce : alertes HV par la lib OK")

-- Sacs et date : plus pris dans GameData (LibCommune#20) ; les sacs passent par lib.Conteneurs / lib.EstSac.
assert(gd.containers == nil and gd.isBag == nil and gd.isBank == nil, "GameData n'expose plus sa lecture des sacs")
for f in io.open("Negoce/Negoce.toc"):read("*a"):gmatch("([%w_]+)%.lua") do
  local src = io.open("Negoce/" .. f .. ".lua"):read("*a")
  for _, nom in ipairs({ "containers", "isBag", "isBank", "now" }) do
    assert(not src:find("G%." .. nom .. "%f[^%w_]"), f .. ".lua lit encore " .. nom .. " dans GameData")
  end
end
print("Négoce : sacs par la lib, plus par GameData OK")

-- Mécréant, de bout en bout par la lib : un marchand vu en jeu (charbon) et la base VendorData (épices, PNJ 1286) du lot
-- mixte des marchands ; chaque affaire est celle que donne flipPlan sur les mêmes cours.
local spiceHist = { { 0, 60, 500 }, { 16 * H, 55, 400 }, { 32 * H, 65, 450 }, { 48 * H, 60, 300 } }
fake.marchands = { {
  [5001] = { name = "Garyl", zone = "Elwynn", subzone = "Comté-de-l'Or", map = 1429, x = 40, y = 60,
    items = { { id = 3857, price = 450, stack = 1 }, { id = 2678, price = 99, stack = 5, limited = true } } },
  [1286] = { provenance = "source externe", items = { { id = 2678, price = 10, stack = 5 } } },
}, {} } -- lot sans provenance (GameData d'avant les lots) : les marchands vus en jeu
fake["cours de l'HV"] = cours({
  [3857] = { min = 1400, qty = 1285, hist = hist, sources = { min = "GameData", hist = "AuctionDB" } },
  [2678] = { min = 60, qty = 300, hist = spiceHist, sources = { min = "GameData", hist = "GameData" } } },
  { time = 48 * H, scanned = "2026-11-19 12:00:00", items = {} })
ItemDB, C_Map.GetBestMapForUnit = nil, noop -- sans Questie : les PNJ de la base ; position inconnue : pas de trajet
C_Container.GetContainerNumFreeSlots = function() return 100, 0 end
NegoceDB.flip_reserve = 0
local deals, m, ahdb, _, money, waiting = ns.flipOpportunities()
local by = {}
for _, e in ipairs(deals) do by[e.id] = e end
assert(#deals == 2 and m.scanned == "2026-11-19 12:00:00" and ahdb and money == 1000000 and waiting == 0, #deals .. " affaire(s)")
local coal = ns.flipPlan(450, 1, { min = 1400, qty = 1285 }, hist, { sell = 125, stack = 10, rate = 0.2, min = 1 })
assert(by[3857].where == "Garyl, Comté-de-l'Or" and not by[3857].base and by[3857].point[1] == 1429, "charbon : vu en jeu")
assert(by[3857].qty == coal.qty and math.abs(by[3857].profit - coal.profit) < 0.01, "charbon : le plan de flipPlan")
local spice = ns.flipPlan(2, 5, { min = 60, qty = 300 }, spiceHist, { sell = 1, stack = 20, rate = 0.2, min = 1 })
assert(by[2678].base and by[2678].npcs[1] == 1286 and by[2678].where == "PNJ 1286", "épices : base, le PNJ de la base")
assert(by[2678].unit == 2 and by[2678].qty == spice.qty and math.abs(by[2678].profit - spice.profit) < 0.01, "épices : le plan de flipPlan")
print("Négoce : Mécréant par la lib OK")

-- /gdata export journal | mecreant : la commande de GameData trouve les exports déclarés par le Négoce (LibCommune#21).
local exporte = {}
local exporter = lib.Exporter
lib.Exporter = function(data, nom) exporte[#exporte + 1] = { data, nom } end
NegoceDB.ledger = NegoceDB.ledger or {}
SlashCmdList.GAMEDATA("export journal")
SlashCmdList.GAMEDATA("export mecreant")
lib.Exporter = exporter
assert(exporte[2] and exporte[2][2] == "gamedata-mecreant" and type(exporte[2][1].deals) == "table", "/gdata export mecreant")
assert(exporte[1] and exporte[1][2] == "gamedata-journal" and exporte[1][1].operations == NegoceDB.ledger, "/gdata export journal, nom de l'image comme avant")
print("Négoce : exports par /gdata export OK")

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
