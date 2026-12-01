-- Négoce, la Surveillance (CONTEXT.md, PRD Negoce#82) : les objets que le joueur veut pour lui, une liste pour tout le
-- compte, à part des lots et des ordres de la séance (rien à voir avec l'achat-revente). Ici, les données et l'ajout ;
-- l'onglet est dans Marchand.lua (fenêtre de l'HV, sur tous les persos).
--   Alt + clic sur un objet (sacs, lien du chat, quête, recette… tout ce qui passe par HandleModifiedItemClick, et les
--   résultats de l'HV) : ajouté pour le perso connecté, quantité 1. Chez un marchand, rien : l'Alt+clic y reste l'achat en
--   lot (BulkBuy.lua).
-- NegoceDB.surveillance = { { id, qte, pour = GUID du perso, prix = cuivre ou nil (prix fixé), ajout = time() }, … }
-- (lignes « à la main » ; celles des projets de Composants viendront de Composants, sans être gardées ici : Negoce#85).
local _, ns = ...

function ns.surveillance()
  NegoceDB.surveillance = NegoceDB.surveillance or {}
  return NegoceDB.surveillance
end
function ns.surveille(id)
  for _, l in ipairs(ns.surveillance()) do if l.id == id then return l end end
end

-- Ajoute l'objet (id ou lien) ; dit dans le chat ce qui s'est passé.
function ns.surveiller(objet)
  local id = tonumber(objet) or (type(objet) == "string" and tonumber(objet:match("item:(%d+)")))
  if not id then return end
  if ns.surveille(id) then return print(("Négoce : %s est déjà surveillé."):format(ns.nomObjet(id))) end
  table.insert(ns.surveillance(), { id = id, qte = 1, pour = UnitGUID("player"), ajout = time() })
  print(("Négoce : %s ajouté à la Surveillance (onglet Surveillance à l'HV)."):format(ns.nomObjet(id)))
  if ns.rafraichirMarchand then ns.rafraichirMarchand() end
  if ns.rechercher then ns.rechercher(id) end
end

function ns.retirerSurveillance(ligne)
  local t = ns.surveillance()
  for i = #t, 1, -1 do if t[i] == ligne then table.remove(t, i) end end
  if ns.rafraichirMarchand then ns.rafraichirMarchand() end
end

-- Alt seul ; pas devant un marchand (l'achat en lot y garde l'Alt+clic, et ses articles passent aussi par ici).
-- ponytail: devant un marchand, l'Alt+clic des sacs n'ajoute rien non plus ; à distinguer si ça gêne.
local function altClic(lien)
  if not (IsAltKeyDown() and not IsShiftKeyDown() and not IsControlKeyDown()) then return end
  if MerchantFrame and MerchantFrame:IsShown() then return end
  ns.surveiller(lien)
end
if HandleModifiedItemClick then hooksecurefunc("HandleModifiedItemClick", altClic) end

-- Les résultats de l'HV ne passent pas par HandleModifiedItemClick : le crochet est posé sur la liste de l'onglet Acheter,
-- à la première ouverture de l'HV (son interface se charge à la demande).
local ev = CreateFrame("Frame")
ev:RegisterEvent("AUCTION_HOUSE_SHOW")
ev:SetScript("OnEvent", function(self)
  local r = AuctionHouseFrame and AuctionHouseFrame.BrowseResultsFrame
  if not (r and r.OnBrowseResultSelected) then return end
  hooksecurefunc(r, "OnBrowseResultSelected", function(_, res)
    if res and res.itemKey then altClic(res.itemKey.itemID) end
  end)
  self:UnregisterAllEvents()
end)
