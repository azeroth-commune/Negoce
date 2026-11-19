-- Négoce : exploration privée du négoce à l'hôtel des ventes, jamais publiée telle quelle. Consommateur de GameData :
-- lit ses données relevées (marchands, HV, objets, inventaires, prix des vols, dépôt) par GameDataAPI et ses tables.
--   Mécréant (Flip.lua)         acheter chez un marchand ce qu'il vend en illimité, le revendre à l'HV
--   Journal (Ledger.lua)        tes achats, ventes, mises en vente et retours, avec le bilan par objet
--   Alertes HV (Alerts.lua)     une fenêtre à côté de l'HV quand il y a un coup à jouer
--   Achat en lot (BulkBuy.lua)  Alt + clic sur un article du marchand
-- Données propres (NegoceDB) : le journal, les réglages (fond de roulement, notes affichées, marchands absents, alertes
-- coupées, tris des tableaux), où sont ton HV et ta banque.
local _, ns = ...
local G = GameDataAPI

---------------------------------------------------------------------------------------------------
-- Reprise de ce qui vivait dans GameDataDB avant que le Négoce en sorte (GameData#2), puis retrait de GameData.
-- Rejouable sans doublon : le journal fusionne opération par opération, les listes fusionnent clé par clé, un réglage
-- déjà présent dans NegoceDB gagne.
local MAX_LEDGER = 5000
local MAPS = { "ledger_sold", "ledger_seen", "flip_absent" }
local SETTINGS = { "flip_reserve", "flip_grades", "alerts_off", "ah_spot", "bank_spot" }
local SORTS = { "mecreant", "journal_objets", "journal_ops", "alertes" }
local OLD_ERRORS = { "ledger_buy", "ledger_owned", "ledger_mail", "auction_alerts" }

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
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(_, _, name) if name == "Negoce" then ns.onLoaded() end end)
