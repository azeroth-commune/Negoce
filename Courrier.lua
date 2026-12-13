-- Négoce, le courrier de l'achat pour soi (Negoce#88, PRD #82, story 27) : un achat pour soi confirmé dont la ligne est
-- pour un autre perso que l'acheteur est retenu « à envoyer » jusqu'à ce que le jeu confirme la lettre qui le porte.
-- NegoceDB.aEnvoyer = { { id, qte, pour = GUID }, … }, une ligne par destinataire et objet (cumulée) ; montrée à part dans
-- la Surveillance de l'onglet Acheter (Marchand.lua), jamais avec les lots.
-- Boîte aux lettres ouverte : un bouton sous la boîte, « Préparer la lettre pour X », remplit la lettre du jeu (onglet
-- Envoyer, « À : » au nom entier, pièces jointes en quantités exactes depuis les sacs) ; le joueur clique Envoyer
-- lui-même, jamais SendMail ici. L'envoi confirmé (AzerothCommune:QuandLettreEnvoyee) décompte ; à 0, la ligne part.
-- La pose reprend en court celle de la Lettre du projet de Composants (Lettre.lua, ns.poserLettre), vue en jeu le 30/11 :
-- une part coupée au curseur joint la pile ENTIÈRE, elle passe donc d'abord par un emplacement de sac libre.
local _, ns = ...
local lib = AzerothCommune
local PIECES = 12 -- pièces jointes par lettre (ATTACHMENTS_MAX_SEND)

function ns.aEnvoyer()
  NegoceDB.aEnvoyer = NegoceDB.aEnvoyer or {}
  return NegoceDB.aEnvoyer
end
function ns.retenirEnvoi(pour, id, n)
  for _, e in ipairs(ns.aEnvoyer()) do
    if e.pour == pour and e.id == id then e.qte = e.qte + n; return end
  end
  table.insert(ns.aEnvoyer(), { id = id, qte = n, pour = pour })
end
-- Une lettre confirmée pour pour (GUID d'un des miens) : ses objets décomptés, une ligne à 0 retirée.
function ns.lettreEnvoyee(pour, objets)
  local t = ns.aEnvoyer()
  for _, o in ipairs(objets or {}) do
    for i = #t, 1, -1 do
      if t[i].pour == pour and t[i].id == o.id then
        t[i].qte = t[i].qte - o.count
        if t[i].qte <= 0 then table.remove(t, i) end
      end
    end
  end
end

local function nom(guid) local p = lib.Personnage(guid) return p and p.nom end
local function prenom(guid) return (nom(guid) or "?"):match("^%S+") end

-- Le texte sous la Surveillance (onglet Acheter) : « À envoyer à Bélégar : 2 Étoffe de lin, … » par destinataire, ou nil.
function ns.texteAEnvoyer()
  local par, ordre = {}, {}
  for _, e in ipairs(ns.aEnvoyer()) do
    if not par[e.pour] then par[e.pour], ordre[#ordre + 1] = {}, e.pour end
    table.insert(par[e.pour], ("%d %s"):format(e.qte, ns.nomObjet(e.id)))
  end
  if #ordre == 0 then return end
  local t = {}
  for _, g in ipairs(ordre) do t[#t + 1] = ("À envoyer à %s : %s"):format(prenom(g), table.concat(par[g], ", ")) end
  return table.concat(t, "\n") .. "\n(boîte aux lettres : le bouton sous la boîte prépare la lettre)"
end

-- Le premier destinataire qui attend quelque chose, et ses lignes.
-- ponytail: un destinataire à la fois ; le suivant vient après l'envoi.
local function prochain()
  local pour, l = nil, {}
  for _, e in ipairs(ns.aEnvoyer()) do
    pour = pour or e.pour
    if e.pour == pour then l[#l + 1] = e end
  end
  return pour, l
end

-- Les pièces d'une lettre (fonction pure) : pour chaque ligne, ce que les sacs ont, en quantité exacte ; une pièce = une
-- pile d'un emplacement { sac, emplacement, id, n, pile } (n < pile : la pile est à couper), 12 au plus. Rend aussi ce qui
-- manque dans les sacs (encore au courrier, le plus souvent : l'HV y livre l'achat).
-- emplacements = { { sac, emplacement, id, count }, … } (emplacementsDesSacs).
function ns.piecesLettre(lignes, emplacements)
  local pieces, manque = {}, 0
  for _, e in ipairs(lignes) do
    local reste, dans = e.qte, 0
    for _, s in ipairs(emplacements) do
      if s.id == e.id then
        dans = dans + s.count
        if reste > 0 and #pieces < PIECES then
          local n = math.min(reste, s.count)
          reste, pieces[#pieces + 1] = reste - n, { sac = s.sac, emplacement = s.emplacement, id = e.id, n = n, pile = s.count }
        end
      end
    end
    manque = manque + math.max(0, e.qte - dans)
  end
  return pieces, manque
end

-- Les sacs par emplacement, lus à l'instant ; un objet lié ne s'envoie pas.
local function emplacementsDesSacs()
  local out, C = {}, C_Container
  if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return out end
  for sac = 0, NUM_BAG_SLOTS or 4 do
    for e = 1, C.GetContainerNumSlots(sac) or 0 do
      local it = C.GetContainerItemInfo(sac, e)
      if it and it.itemID and not it.isBound then
        out[#out + 1] = { sac = sac, emplacement = e, id = it.itemID, count = it.stackCount or 1 }
      end
    end
  end
  return out
end
local function videDesSacs()
  local C = C_Container
  for sac = 0, NUM_BAG_SLOTS or 4 do
    for e = 1, C.GetContainerNumSlots(sac) or 0 do
      if not C.GetContainerItemInfo(sac, e) then return sac, e end
    end
  end
end

local function boiteOuverte() return MailFrame and MailFrame:IsShown() and true or false end

-- Pose les pièces dans la lettre du jeu, une à une : l'emplacement relu avant d'être pris (les sacs ont pu bouger), la
-- pièce jointe relue après (pas l'objet ou la quantité voulus : retirée). Boîte fermée ou nouvelle pose : arrêt, curseur
-- vidé. fin(nombre de pièces non jointes). N'envoie jamais.
local tour = 0
local function poser(a, pieces, fin)
  local C = C_Container
  tour = tour + 1
  local monTour = tour
  local function vivante() return monTour == tour and boiteOuverte() end
  if MailFrameTab_OnClick then pcall(MailFrameTab_OnClick, nil, 2) end
  if MailFrame.Raise then MailFrame:Raise() end
  SendMailNameEditBox:SetText(a)
  SendMailSubjectEditBox:SetText("Achats du Négoce")
  local rates, k, suivante = 0, 0, nil
  local function rate() rates = rates + 1; ClearCursor(); return suivante() end
  local function joindre(p, sac, e)
    local i
    for j = 1, ATTACHMENTS_MAX_SEND or PIECES do if not i and not GetSendMailItem(j) then i = j end end
    if not i then return rate() end
    local ok, essais = pcall(function() C.PickupContainerItem(sac, e); ClickSendMailItemButton(i) end), 0
    local function voir() -- la pièce jointe regardée toutes les 0,1 s, 1,5 s au plus
      if not vivante() then return ClearCursor() end
      essais = essais + 1
      local n_, id, _, n = GetSendMailItem(i)
      if ok and not n_ and essais < 15 then return C_Timer.After(0.1, voir) end
      if not (ok and n_) then return rate() end
      if (id and id ~= p.id) or (n and n ~= p.n) then pcall(ClickSendMailItemButton, i, true); return rate() end
      ClearCursor()
      suivante()
    end
    C_Timer.After(0.1, voir)
  end
  suivante = function()
    if not vivante() then return ClearCursor() end
    k = k + 1
    local p = pieces[k]
    if not p then return fin(rates) end
    local it = C.GetContainerItemInfo(p.sac, p.emplacement)
    if not (it and it.itemID == p.id and it.stackCount == p.pile and not it.isLocked) then return rate() end
    ClearCursor()
    if p.n == p.pile then return joindre(p, p.sac, p.emplacement) end
    local vs, ve = videDesSacs()
    if not vs then return rate() end
    local pose, essais = pcall(function() C.SplitContainerItem(p.sac, p.emplacement, p.n); C.PickupContainerItem(vs, ve) end), 0
    local function arrivee() -- la part est-elle dans l'emplacement libre ? 2 s au plus
      if not vivante() then return ClearCursor() end
      essais = essais + 1
      local q = C.GetContainerItemInfo(vs, ve)
      if pose and q and q.itemID == p.id and q.stackCount == p.n and not q.isLocked then return joindre(p, vs, ve) end
      if pose and essais < 20 then return C_Timer.After(0.1, arrivee) end
      rate()
    end
    C_Timer.After(0.1, arrivee)
  end
  suivante()
end

-- Le bouton, sous la boîte aux lettres, montré seulement s'il y a quelque chose à envoyer. avis : ce que la dernière pose
-- a à dire (« Lettre prête »), jusqu'à l'envoi ou la fermeture de la boîte (grisé : un second clic reprendrait des piles
-- déjà jointes).
local b, avis
local function maj()
  if not b then return end
  local pour, lignes = prochain()
  b:SetShown(pour ~= nil and boiteOuverte())
  if not pour then return end
  local pieces, manque = ns.piecesLettre(lignes, emplacementsDesSacs())
  b.pour, b.lignes, b.pieces, b.manque = pour, lignes, pieces, manque
  local x = prenom(pour)
  b:SetText(avis or #pieces == 0 and ("À envoyer à %s : pas dans les sacs"):format(x)
    or ("Préparer la lettre pour %s"):format(x) .. (manque > 0 and (" (manque %d)"):format(manque) or ""))
  b:SetEnabled(not avis and #pieces > 0 and nom(pour) ~= nil)
end
ns.majCourrier = maj

local function bulle(self)
  GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
  GameTooltip:SetText(("Achats pour soi à envoyer à %s"):format(nom(self.pour) or "?"))
  for _, e in ipairs(self.lignes or {}) do GameTooltip:AddLine(("%d × %s"):format(e.qte, ns.nomObjet(e.id)), 1, 1, 1) end
  if (self.manque or 0) > 0 then
    GameTooltip:AddLine(("%d pas dans les sacs : encore au courrier ? Prends-les d'abord."):format(self.manque), 1, 0.82, 0, true)
  end
  GameTooltip:AddLine("Clic : remplit la lettre du jeu ; c'est toi qui cliques Envoyer.", 0.6, 0.6, 0.6, true)
  GameTooltip:Show()
end

local function creer()
  if b or not MailFrame then return end
  b = CreateFrame("Button", "NegoceLettreBouton", MailFrame, "UIPanelButtonTemplate")
  b:SetSize(280, 24)
  b:SetPoint("TOPRIGHT", MailFrame, "BOTTOMRIGHT", 0, -2)
  b:SetMotionScriptsWhileDisabled(true)
  b:SetScript("OnEnter", bulle)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:SetScript("OnClick", function(self)
    local pieces = self.pieces
    avis = "Lettre en préparation…"
    maj()
    poser(nom(self.pour), pieces, function(rates)
      avis = rates == 0 and "Lettre prête : clique Envoyer"
        or rates < #pieces and ("%d pièce(s) pas jointe(s) : clique Envoyer"):format(rates) or nil
      if rates == #pieces then print("Négoce : rien n'a pu être joint à la lettre, réessaie.") end
      maj()
    end)
  end)
  MailFrame:HookScript("OnShow", function() avis = nil; maj() end)
  MailFrame:HookScript("OnHide", function() avis, tour = nil, tour + 1; maj() end)
end

lib:QuandLettreEnvoyee(function(pour, _, objets)
  if pour then ns.lettreEnvoyee(pour, objets) end
  avis = nil
  maj()
  if ns.rafraichirMarchand then ns.rafraichirMarchand() end
end)

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("MAIL_SHOW")
ev:RegisterEvent("BAG_UPDATE_DELAYED")
ev:SetScript("OnEvent", function() creer(); maj() end)
