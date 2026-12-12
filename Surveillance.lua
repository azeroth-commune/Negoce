-- Négoce, la Surveillance (CONTEXT.md, PRD Negoce#82) : les objets que le joueur veut pour lui, une liste pour tout le
-- compte, à part des lots et des ordres de la séance (rien à voir avec l'achat-revente). Ici, les données et l'ajout ;
-- l'onglet est dans Marchand.lua (fenêtre de l'HV, sur tous les persos).
--   Alt + clic sur un objet (sacs, lien du chat, quête, recette… tout ce qui passe par HandleModifiedItemClick, et les
--   résultats de l'HV) : ajouté pour le perso connecté, quantité 1. Chez un marchand, rien : l'Alt+clic y reste l'achat en
--   lot (BulkBuy.lua).
-- NegoceDB.surveillance = { { id, qte, pour = GUID du perso, prix = cuivre ou nil (prix fixé), ajout = time() }, … }
-- (lignes « à la main »). Les lignes de projet (Negoce#87) viennent de Composants, relues à chaque fois, jamais gardées ici.
local _, ns = ...

function ns.surveillance()
  NegoceDB.surveillance = NegoceDB.surveillance or {}
  return NegoceDB.surveillance
end
function ns.surveille(id)
  for _, l in ipairs(ns.surveillance()) do if l.id == id then return l end end
end

-- Les lignes de projet : ce qui reste à acheter pour les projets de Composants pas finis (Composants.AAcheter, s'il est
-- là), { id, qte, pour = le perso connecté, projet = son nom }, sans retrait ni modification ; une ligne réunie, passée en
-- Récolte ou d'un projet fini disparaît d'elle-même, et un achat pour soi la fait descendre quand Composants le compte au
-- courrier. Le même objet Lua d'un appel à l'autre pour un même projet et un même objet (l'achat en attente le
-- reconnaît). La liste du moment va dans NegoceDB.surveillanceProjets = { { projet, id, qte }, … }, pour l'atelier de l'auteur.
-- Gardées entre deux appels : Composants.AAcheter refait l'arbre de chaque projet (~300 ms, mesuré le 02/12/2026 par le
-- scénario negoce-chrono : un gel à chaque réponse de recherche de l'HV, qui redessine le mode marchand). Recalculées
-- seulement quand ce qui reste à acheter peut avoir changé : sacs, courrier, un projet de Composants, ou après 60 s.
local projets = {} -- projet \0 id → ligne, au dernier appel
local derniere, quand, perime = nil, 0, true
local function perimer() perime = true end
local veille = CreateFrame("Frame")
for _, e in ipairs({ "BAG_UPDATE_DELAYED", "MAIL_INBOX_UPDATE", "AUCTION_HOUSE_SHOW" }) do veille:RegisterEvent(e) end
veille:SetScript("OnEvent", perimer)
local abonne = false
function ns.lignesProjets()
  local api = Composants and Composants.AAcheter
  if not api then return {} end
  if not abonne and Composants.QuandChange then abonne = true; Composants.QuandChange(perimer) end
  if derniere and not perime and GetTime() - quand < 60 then return derniere end
  perime, quand = false, GetTime()
  local t, nouveaux, sauve = {}, {}, {}
  for _, a in ipairs(api()) do
    local k = a.projet .. "\0" .. a.id
    local l = nouveaux[k]
    if l then l.qte = l.qte + a.qte -- deux projets du même nom : une ligne
    else
      l = projets[k] or { id = a.id, projet = a.projet }
      l.qte, l.pour, nouveaux[k] = a.qte, UnitGUID("player"), l
      t[#t + 1] = l
    end
  end
  projets = nouveaux
  for i, l in ipairs(t) do sauve[i] = { projet = l.projet, id = l.id, qte = l.qte } end
  NegoceDB.surveillanceProjets = sauve
  derniere = t
  return t
end
-- Voulu pour soi : surveillé à la main, ou dans une ligne de projet du dernier appel (de quoi chercher l'objet à l'HV).
function ns.voulu(id)
  if ns.surveille(id) then return true end
  for _, l in pairs(projets) do if l.id == id then return true end end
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
-- À la déconnexion (et au /reload) : la liste des lignes de projet à jour dans la sauvegarde, même sans passer à l'HV.
local sortie = CreateFrame("Frame")
sortie:RegisterEvent("PLAYER_LOGOUT")
sortie:SetScript("OnEvent", function() pcall(ns.lignesProjets) end)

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
