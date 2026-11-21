-- Négoce : exploration privée du négoce à l'hôtel des ventes, jamais publiée telle quelle. Consommateur des données
-- relevées comme n'importe quel add-on : lib:Lire de LibCommune (cours de l'HV et dépôt, marchands, inventaires, objets,
-- prix des vols), jamais les tables de GameData ni d'AuctionDB (Negoce#1). De GameDataAPI, il ne garde que le crochet du
-- scan de l'HV et la clé de personnage ; ses sacs, il les lit par la lib (lib.Conteneurs), ses outils et ses exports sont
-- déclarés à LibCommune (lib.Regrouper).
--   Mécréant (Flip.lua)         acheter chez un marchand ce qu'il vend en illimité, le revendre à l'HV
--   Journal (Ledger.lua)        tes achats, ventes, mises en vente et retours, avec le bilan par objet
--   Alertes HV (Alerts.lua)     une fenêtre à côté de l'HV quand il y a un coup à jouer
--   Achat en lot (BulkBuy.lua)  Alt + clic sur un article du marchand
-- Données propres (NegoceDB) : le journal, les réglages (fond de roulement, notes affichées, marchands absents, alertes
-- coupées, tris des tableaux), où sont ton HV et ta banque.
local _, ns = ...
-- Ce que le Négoce lit : GameData ne relève que les types auxquels un add-on a souscrit (GameData#4).
local lib = LibStub and LibStub("LibCommune-1.0", true)
if lib and lib.Souscrire then for _, t in ipairs({ "inventaires", "cours de l'HV", "objets", "marchands", "prix des vols", "recettes connues" }) do lib:Souscrire(t) end end

-- Les données d'un type (lib:Lire), nil tant qu'il n'est pas relevé.
function ns.lire(t) return lib and lib.Lire and (lib:Lire(t)) or nil end

-- Les cours de l'HV, et le dernier scan de GameData pour ton HV (royaume-faction ; time, scanned), nil sans scan.
function ns.coursHV()
  local hv, faction = ns.lire("cours de l'HV"), UnitFactionGroup("player")
  if not (hv and hv.objet) then return nil end -- LibCommune d'avant les fournisseurs (mineure < 5) : pas de ligne par objet
  return hv, hv.hv and faction and hv.hv[GetRealmName() .. "-" .. faction] or nil
end

-- Revente au marchand et taille de pile : le catalogue des objets, sinon le jeu (s'il a l'objet en cache).
local function infoObjet(id, champ, n)
  local o = ns.lire("objets")
  return o and o[id] and o[id][champ] or select(n, C_Item.GetItemInfo(id))
end
function ns.sellPrice(id) return infoObjet(id, "price", 11) or 0 end
function ns.itemStack(id) return infoObjet(id, "stack", 8) or 1 end
function ns.nomObjet(id) return lib.NomObjet(id, ns.lire("objets")) end

---------------------------------------------------------------------------------------------------
-- Reprise de ce qui vivait dans GameDataDB avant que le Négoce en sorte (GameData#2), puis retrait de GameData.
-- Rejouable sans doublon : le journal fusionne opération par opération, les listes fusionnent clé par clé, un réglage
-- déjà présent dans NegoceDB gagne.
local MAX_LEDGER = 5000
local MAPS = { "ledger_sold", "ledger_seen", "flip_absent" }
local SETTINGS = { "flip_reserve", "flip_grades", "alerts_off", "ah_spot", "bank_spot" }
local SORTS = { "mecreant", "journal_objets", "journal_ops", "alertes" }
local OLD_ERRORS = { "ledger_buy", "ledger_owned", "ledger_mail", "auction_alerts", "auction_spot" }

-- Une vente HV est corrigée par sa facture (montant changé) : le montant n'entre pas dans la clé.
local function opKey(e) return table.concat({ e.t or "", e.who or "", e.kind or "", e.id or e.name or "", e.qty or "" }, "|") end

function ns.migrate(old, new)
  if old.ledger then
    local have, missing = {}, {}
    for _, e in ipairs(new.ledger or {}) do local k = opKey(e) have[k] = (have[k] or 0) + 1 end
    for _, e in ipairs(old.ledger) do
      local k = opKey(e)
      if (have[k] or 0) > 0 then have[k] = have[k] - 1 else missing[#missing + 1] = e end
    end
    -- l'ancien journal est plus vieux que tout ce que le Négoce a inscrit : il passe devant
    for _, e in ipairs(new.ledger or {}) do missing[#missing + 1] = e end
    while #missing > MAX_LEDGER do table.remove(missing, 1) end
    new.ledger, old.ledger = missing, nil
  end
  for _, k in ipairs(MAPS) do
    if old[k] then
      new[k] = new[k] or {}
      for key, v in pairs(old[k]) do if new[k][key] == nil then new[k][key] = v end end
      old[k] = nil
    end
  end
  for _, k in ipairs(SETTINGS) do
    if new[k] == nil then new[k] = old[k] end
    old[k] = nil
  end
  if old.sort then
    for _, k in ipairs(SORTS) do
      if new.sort[k] == nil then new.sort[k] = old.sort[k] end
      old.sort[k] = nil
    end
    if next(old.sort) == nil then old.sort = nil end
  end
  for _, k in ipairs(OLD_ERRORS) do if old.errors then old.errors[k] = nil end end
end

function ns.onLoaded()
  NegoceDB = NegoceDB or {}
  NegoceDB.errors, NegoceDB.sort = NegoceDB.errors or {}, NegoceDB.sort or {}
  if GameDataDB then ns.migrate(GameDataDB, NegoceDB) end
  -- Doublons des ventes HV (#7) : une facture relue après la prise de l'or, à 0. Une vraie vente rapporte toujours
  -- quelque chose (prix − part de l'HV + dépôt rendu), donc une vente facturée à 0 n'est jamais une vraie vente.
  -- ponytail: rejouée à chaque chargement (5 000 lignes au plus) ; à retirer quand plus aucun journal n'en contient
  local l = NegoceDB.ledger or {}
  for i = #l, 1, -1 do
    if l[i].kind == "vente_hv" and l[i].mail and (l[i].money or 0) == 0 then table.remove(l, i) end
  end
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(_, _, name) if name == "Negoce" then ns.onLoaded() end end)

---------------------------------------------------------------------------------------------------
-- Points d'entrée : sa ligne du bouton de minicarte commun d'Azeroth Commune (LibCommune#3), qui ouvre Mécréant, avec
-- ses outils dessous ; ses exports, listés par la fenêtre de GameData (/gdata export journal | mecreant) ; /negoce.
local function exportMecreant() -- ce que la fenêtre Mécréant propose, avec les PNJ et leur faction (diagnostic)
  local list = ns.flipOpportunities()
  local out = { faction = UnitFactionGroup("player"), money = GetMoney(), reserve = NegoceDB.flip_reserve,
    questie = NpcDB ~= nil, spf = ShortestPathForever ~= nil, deals = {} }
  for i, e in ipairs(list) do
    if i > 40 then break end
    local npcs, fromQuestie = ns.vendorFactions(e.id)
    out.deals[i] = { id = e.id, where = e.where, unit = e.unit, qty = e.qty, capped = e.capped, profit = e.profit,
      perHour = e.perHour, base = e.base, travel = e.travel, questieVendors = fromQuestie, npcs = npcs }
  end
  return out
end
if lib and lib.Regrouper then
  lib.Regrouper({ nom = "Négoce", dossier = "Negoce", icone = "Interface\\Icons\\INV_Misc_Coin_02",
    ouvrir = function() ns.toggleFlipWindow() end, store = function() return NegoceDB end,
    outils = {
      { libelle = "Mécréant", ouvrir = function() ns.toggleFlipWindow() end, fenetre = "NegoceFlipFrame" },
      { libelle = "Journal", ouvrir = function() ns.toggleLedgerWindow() end, fenetre = "NegoceLedgerFrame" },
      { libelle = "Alertes HV", ouvrir = function() ns.toggleAlertWindow() end, fenetre = "NegoceAlertFrame" },
    },
    exports = {
      { cle = "mecreant", libelle = "Mécréant", description = "les affaires proposées, avec PNJ, faction et trajet (diagnostic)",
        donnees = exportMecreant },
      { cle = "journal", libelle = "Journal", description = "tes achats, ventes, mises en vente et retours, avec le bilan par objet",
        donnees = function() return { operations = NegoceDB.ledger, bilan = (ns.ledgerSummary()) } end },
    } })
end

SLASH_NEGOCE1 = "/negoce"
SlashCmdList.NEGOCE = function(msg)
  local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)$")
  cmd = cmd:lower()
  if cmd == "mecreant" or cmd == "mécréant" then return ns.toggleFlipWindow() end
  if cmd == "journal" then return ns.toggleLedgerWindow() end
  if cmd == "opportunites" or cmd == "opportunités" then return ns.toggleAlertWindow() end
  if cmd == "stop" then return ns.stopBulkBuy() end
  if cmd == "alertes" then
    NegoceDB.alerts_off = not NegoceDB.alerts_off or nil
    return print("Négoce : alertes de l'HV " .. (NegoceDB.alerts_off and "coupées." or "activées."))
  end
  if cmd == "absents" then -- marchands signalés absents de Forever dans Mécréant
    if rest:lower() == "vider" then NegoceDB.flip_absent = nil; return print("Négoce : liste des marchands absents vidée.") end
    local n = 0
    for npc, where in pairs(NegoceDB.flip_absent or {}) do n = n + 1; print(("  %d  %s"):format(npc, tostring(where))) end
    return print(("Négoce : %d marchand(s) signalé(s) absent(s). /negoce absents vider pour tout reprendre."):format(n))
  end
  print("Négoce : /negoce mecreant | journal | opportunites | alertes (activer / couper) | absents [vider] | stop (achat en lot)")
  print("  Alt + clic sur un article du marchand : achat en lot. Exports : /gdata export mecreant | journal")
  for name, err in pairs(NegoceDB.errors) do print("  erreur", name, err) end
end
