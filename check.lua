-- Vérification hors jeu (non chargée par le TOC) : luajit Negoce/check.lua, depuis le dossier qui contient les add-ons.
-- Simule juste ce qu'il faut de l'API WoW ; GameData (dépôt voisin) est chargé avant, comme dans le jeu.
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

local gd = {}
assert(loadfile("GameData/GameData.lua"))("GameData", gd)
assert(loadfile("GameData/Window.lua"))("GameData", gd)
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
