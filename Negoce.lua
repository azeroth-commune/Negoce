-- Négoce : exploration privée du négoce à l'hôtel des ventes, jamais publiée telle quelle. Consommateur des données
-- relevées comme n'importe quel add-on : lib:Lire du socle Azeroth Commune (cours de l'HV et dépôt, marchands,
-- inventaires, objets, prix des vols), jamais les tables du socle ni d'AuctionDB (Negoce#1). Le scan de l'HV, il
-- l'apprend par lib:QuandReleve ; ses sacs, il les lit par le socle (lib.Conteneurs), ses outils et ses exports sont
-- déclarés au socle (lib.Regrouper).
--   Mécréant (Flip.lua)         acheter chez un marchand ce qu'il vend en illimité, le revendre à l'HV
--   Journal (Ledger.lua)        tes achats, ventes, mises en vente et retours, avec le bilan par objet
--   Alertes HV (Alerts.lua)     une fenêtre à côté de l'HV quand il y a un coup à jouer
--   Achat en lot (BulkBuy.lua)  Alt + clic sur un article du marchand
-- Données propres (NegoceDB) : le journal, les réglages (fond de roulement, notes affichées, marchands absents, alertes
-- coupées, tris des tableaux), où sont ton HV et ta banque.
local _, ns = ...
-- Ce que le Négoce lit : le socle ne relève que les types auxquels un add-on a souscrit (GameData#4).
local lib = AzerothCommune
for _, t in ipairs({ "inventaires", "cours de l'HV", "objets", "marchands", "prix des vols", "recettes connues" }) do lib:Souscrire(t) end

-- Mécréant, Journal et Alertes HV : une seule fenêtre pour le joueur, avec des onglets en bas (skill ui-addon). Un onglet
-- ouvre sa fenêtre à la place de celle-ci, qui se ferme. ns.onglets(fenetre, n) : n = le rang de cette fenêtre.
local ONGLETS = { { "Mécréant", "NegoceFlipFrame", "toggleFlipWindow" }, { "Journal", "NegoceLedgerFrame", "toggleLedgerWindow" },
  { "Alertes HV", "NegoceAlertFrame", "toggleAlertWindow" } }
function ns.onglets(frame, n)
  frame.Tabs = {}
  for i, o in ipairs(ONGLETS) do
    local t = CreateFrame("Button", nil, frame, "PanelTabButtonTemplate")
    t:SetID(i)
    t:SetText(o[1])
    t:SetScript("OnClick", function()
      if i == n then return end
      local x, y = frame:GetLeft(), frame:GetTop()
      local autre = _G[o[2]]
      if not (autre and autre:IsShown()) then ns[o[3]]() end
      autre = _G[o[2]]
      autre:ClearAllPoints()
      autre:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
      frame:Hide()
    end)
    frame.Tabs[i] = t
  end
  frame.Tabs[1]:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 10, 2)
  PanelTemplates_SetNumTabs(frame, #ONGLETS)
  PanelTemplates_SetTab(frame, n)
end

-- Les données d'un type (lib:Lire), nil tant qu'il n'est pas relevé.
function ns.lire(t) return (lib:Lire(t)) end

-- Les cours de l'HV, et le dernier scan du socle pour ton HV (lib.MaisonHV, sondée ; time, scanned), nil sans scan.
function ns.coursHV()
  local hv = ns.lire("cours de l'HV")
  if not hv then return nil end
  return hv, hv.hv and hv.hv[lib.MaisonHV()] or nil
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
function ns.onLoaded()
  NegoceDB = NegoceDB or {}
  NegoceDB.errors, NegoceDB.sort = NegoceDB.errors or {}, NegoceDB.sort or {}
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
-- ses outils dessous ; ses exports, déclarés au socle (Diagnostic les liste ; /ac export journal | mecreant) ; /negoce.
local function exportMecreant() -- ce que la fenêtre Mécréant propose, avec les PNJ et leur faction (diagnostic)
  local list = ns.flipOpportunities()
  local out = { faction = lib.Faction(), money = GetMoney(), reserve = NegoceDB.flip_reserve,
    questie = NpcDB ~= nil, spf = ShortestPathForever ~= nil, deals = {} }
  for i, e in ipairs(list) do
    if i > 40 then break end
    local npcs, fromQuestie = ns.vendorFactions(e.id)
    out.deals[i] = { id = e.id, where = e.where, unit = e.unit, qty = e.qty, capped = e.capped, profit = e.profit,
      perHour = e.perHour, base = e.base, travel = e.travel, questieVendors = fromQuestie, npcs = npcs }
  end
  return out
end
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
  print("  Alt + clic sur un article du marchand : achat en lot. Exports : /ac export mecreant | journal")
  for name, err in pairs(NegoceDB.errors) do print("  erreur", name, err) end
end
