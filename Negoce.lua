-- Négoce : exploration privée du négoce à l'hôtel des ventes, jamais publiée telle quelle. Consommateur des données
-- relevées comme n'importe quel add-on : lib:Lire du socle Azeroth Commune (dépôt de l'HV, objets, marchands, recettes
-- connues), jamais les tables du socle ni d'AuctionDB (Negoce#1). Ses outils et ses exports sont déclarés au socle (lib.Regrouper).
--   Journal (Ledger.lua)        tes achats, ventes, mises en vente et retours, avec le bilan par objet
--   Achat en lot (BulkBuy.lua)  Alt + clic sur un article du marchand
--   Mode marchand (Marchand.lua) sur le perso de négoce : les ordres de la séance (achats, ventes), dans une fenêtre à l'HV
--   Surveillance (Surveillance.lua) Alt + clic sur un objet : les objets voulus pour soi, onglet à l'HV sur tous les persos
-- Données propres (NegoceDB) : le journal, les tris des tableaux, le mode marchand de chaque perso.
local _, ns = ...
-- Ce que le Négoce lit : le socle ne relève que les types auxquels un add-on a souscrit (GameData#4).
local lib = AzerothCommune
for _, t in ipairs({ "cours de l'HV", "objets", "marchands", "recettes connues" }) do lib:Souscrire(t) end

-- Les données d'un type (lib:Lire), nil tant qu'il n'est pas relevé.
function ns.lire(t) return (lib:Lire(t)) end

-- Revente au marchand : le catalogue des objets, sinon le jeu (s'il a l'objet en cache).
local function infoObjet(id, champ, n)
  local o = ns.lire("objets")
  return o and o[id] and o[id][champ] or select(n, C_Item.GetItemInfo(id))
end
function ns.sellPrice(id) return infoObjet(id, "price", 11) or 0 end
function ns.nomObjet(id) return lib.NomObjet(id, ns.lire("objets")) end

---------------------------------------------------------------------------------------------------
function ns.onLoaded()
  NegoceDB = NegoceDB or {}
  NegoceDB.errors, NegoceDB.sort = NegoceDB.errors or {}, NegoceDB.sort or {}
  -- Mécréant et les Alertes HV retirés (#31) : leurs réglages et leurs données ne servent plus.
  for _, k in ipairs({ "flip_reserve", "flip_absent", "flip_grades", "alerts_off", "ah_spot", "bank_spot" }) do NegoceDB[k] = nil end
  NegoceDB.sort.mecreant, NegoceDB.sort.alertes = nil, nil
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
-- Points d'entrée : sa ligne du bouton de minicarte commun d'Azeroth Commune (LibCommune#3), qui ouvre le Journal ; son
-- export, déclaré au socle (Diagnostic le liste ; /ac export journal) ; /negoce.
lib.Regrouper({ nom = "Négoce", dossier = "Negoce", icone = "Interface\\Icons\\INV_Misc_Coin_02",
  ouvrir = function() ns.toggleLedgerWindow() end, store = function() return NegoceDB end,
  reglages = function(page, ancre) ns.reglagesMarchand(page, ancre) end,
  outils = {
    { libelle = "Journal", ouvrir = function() ns.toggleLedgerWindow() end, fenetre = "NegoceLedgerFrame" },
  },
  exports = {
    { cle = "journal", libelle = "Journal", description = "tes achats, ventes, mises en vente et retours, avec le bilan par objet",
      donnees = function() return { operations = NegoceDB.ledger, bilan = (ns.ledgerSummary()) } end },
  } })

SLASH_NEGOCE1 = "/negoce"
SlashCmdList.NEGOCE = function(msg)
  local cmd = (msg or ""):match("^%s*(%S*)"):lower()
  if cmd == "journal" then return ns.toggleLedgerWindow() end
  if cmd == "stop" then return ns.stopBulkBuy() end
  if cmd == "marchand" then return ns.basculerMarchand() end
  print("Négoce : /negoce journal | stop (achat en lot) | marchand (ce perso fait le négoce : ses achats et ventes à l'HV)")
  print("  Alt + clic sur un article du marchand : achat en lot ; ailleurs, sur un objet : Surveillance. Export : /ac export journal")
  for name, err in pairs(NegoceDB.errors) do print("  erreur", name, err) end
end
