-- Négoce, l'onglet Bilan du mode marchand (Negoce#142, #151) : une petite partie du tableau de bord de l'atelier, en jeu. En
-- tête, le réalisé des sessions de 17 h à 17 h (glossaire : Session, Réalisé ; Lot.sessions), puis le latent du stock au moins
-- cher du scan (glossaire : Latent ; Lot.latent), jamais additionnés ; dessous, la courbe de la mise, du disponible et du mis
-- de côté sur 7 jours. Tout
-- est rejoué par Lot.rejouer sur l'arrêté et le Journal (le jeu fait foi), à l'ouverture de l'onglet seulement. Construit et
-- rafraîchi par Marchand.lua (quatrième onglet).
local _, ns = ...
local lib = AzerothCommune
local Bilan = {}
ns.Bilan = Bilan

local JOURS, PAS = 7, 3 * 3600 -- 7 jours, un point toutes les 3 h (plus maintenant)
local SERIES = { -- clé du compte, libellé, couleur
  { "mise", "Mise", 1, 0.82, 0 },
  { "disponible", "Disponible", 0.35, 0.9, 0.35 },
  { "cote", "Mis de côté", 0.45, 0.7, 1 },
}

local COUPURE, COUPURES = 17, 7 -- les sessions de 17 h à 17 h, sur 7 jours

-- Les COUPURES dernières coupures de 17 h à t ou avant (heure locale : le PC est à l'heure de Paris, comme le barème), de la
-- plus ancienne à la plus récente.
function Bilan.coupures(t)
  local d = date("*t", t)
  d.hour, d.min, d.sec = COUPURE, 0, 0
  if time(d) > t then d.day = d.day - 1 end
  local r = {}
  for k = COUPURES - 1, 0, -1 do
    local x = { year = d.year, month = d.month, day = d.day - k, hour = COUPURE, min = 0, sec = 0 }
    r[#r + 1] = time(x)
  end
  return r
end

-- Le début de la session en cours (glossaire : Session) : la dernière coupure de 17 h, ou la resynchronisation si elle est
-- plus récente (onglet Annonces, Negoce#175).
function Bilan.debutSession(maintenant)
  local c, arrete = Bilan.coupures(maintenant), NegoceDB.arrete or ns.Lot.PREMIER
  return math.max(c[#c], arrete.apres or arrete.dernier or 0)
end

-- La phrase du réalisé : dernière session complète, moyenne des complètes, session en cours.
function Bilan.phrase(sessions)
  local a = lib.ArgentSigne
  if #sessions == 0 then return "Rien à compter : la resynchronisation vient d'avoir lieu." end
  local cours = sessions[#sessions]
  local depuis = date("*t", cours.debut)
  -- la session en cours commence à 17 h, ou à la resynchronisation quand elle est plus récente
  local encours = ("En cours depuis %s : %s."):format(depuis.hour == 17 and depuis.min == 0 and "17 h"
    or date("%H h %M", cours.debut) .. " (resynchro)", a(math.floor(cours.gain + 0.5)))
  local n = #sessions - 1
  if n < 1 then return encours end
  local somme = 0
  for i = 1, n do somme = somme + sessions[i].gain end
  return ("Réalisé de la dernière session, de 17 h à 17 h : %s · moyenne %s sur %d. %s"):format(a(math.floor(sessions[n].gain + 0.5)),
    a(math.floor(somme / n + 0.5)), n, encours)
end

-- Les points de la courbe : { { t, compte, lots }, … } depuis l'arrêté en vigueur, au plus 7 jours.
function Bilan.points(maintenant)
  local instants = {}
  for t = maintenant - JOURS * 86400 - (maintenant % PAS) + PAS, maintenant - 1, PAS do instants[#instants + 1] = t end
  instants[#instants + 1] = maintenant
  -- un point à la resynchronisation : la courbe a deux points dès qu'elle est faite, pas au prochain pas de 3 h
  local arrete = NegoceDB.arrete or ns.Lot.PREMIER
  local debut = arrete.apres or arrete.dernier or 0
  if debut > maintenant - JOURS * 86400 and debut < maintenant then
    local i = 1
    while instants[i] < debut do i = i + 1 end
    if instants[i] ~= debut then table.insert(instants, i, debut) end
  end
  return ns.Lot.rejouer(arrete, NegoceDB.ledger or {}, instants)
end

function Bilan.construire(vue)
  vue.phrase = vue:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  vue.phrase:SetPoint("TOPLEFT", 18, -38)
  vue.phrase:SetPoint("RIGHT", -24, 0)
  vue.phrase:SetJustifyH("LEFT")
  vue.latent = vue:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  vue.latent:SetPoint("TOPLEFT", vue.phrase, "BOTTOMLEFT", 0, -4)
  vue.latent:SetPoint("RIGHT", -24, 0)
  vue.latent:SetJustifyH("LEFT")
  vue.graphe = CreateFrame("Frame", nil, vue)
  vue.graphe:SetPoint("TOPLEFT", 70, -98)
  vue.graphe:SetPoint("BOTTOMRIGHT", -24, 64)
  local fond = vue.graphe:CreateTexture(nil, "BACKGROUND")
  fond:SetAllPoints()
  fond:SetColorTexture(0, 0, 0, 0.25)
  vue.legende = {}
  local x = 0
  for i, s in ipairs(SERIES) do
    local l = vue:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    l:SetPoint("BOTTOMLEFT", vue.graphe, "TOPLEFT", x, 6)
    l:SetText(s[2])
    l:SetTextColor(s[3], s[4], s[5])
    x = x + l:GetStringWidth() + 16
    vue.legende[i] = l
  end
  vue.vide = vue:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  vue.vide:SetPoint("CENTER", vue.graphe)
  vue.vide:SetText("Pas encore de point : la courbe commence à la dernière resynchronisation.")
  vue.lignes, vue.etiquettes = {}, {}
  -- Le survol : un trait vertical sur le point le plus proche de la souris, et sa bulle (Bilan.bulle).
  vue.repere = vue.graphe:CreateTexture(nil, "OVERLAY")
  vue.repere:SetColorTexture(1, 1, 1, 0.5)
  vue.repere:SetWidth(1)
  vue.repere:Hide()
  vue.graphe:EnableMouse(true)
  vue.plusProche = function(x) return Bilan.plusProche(vue, x) end -- pour les tests du simulateur
  vue.bulle = function(i) return Bilan.bulle(vue, i) end
  vue.graphe:SetScript("OnEnter", function(self)
    self:SetScript("OnUpdate", function()
      local x = GetCursorPosition() / self:GetEffectiveScale() - self:GetLeft()
      Bilan.bulle(vue, Bilan.plusProche(vue, x))
    end)
  end)
  vue.graphe:SetScript("OnLeave", function(self)
    self:SetScript("OnUpdate", nil)
    vue.repere:Hide()
    GameTooltip:Hide()
  end)
end

-- Le point de la courbe le plus proche de l'abscisse x (en pixels depuis le bord gauche du graphique), nil sans courbe.
function Bilan.plusProche(vue, x)
  local pts, e = vue.points, vue.echelle
  if not (pts and e and #pts >= 2) then return nil end
  local t, best, d = e.t0 + x / math.max(1, e.w) * (e.t1 - e.t0), nil, math.huge
  for i, p in ipairs(pts) do if math.abs(p.t - t) < d then best, d = i, math.abs(p.t - t) end end
  return best
end

-- La bulle du point i : sa date, puis la mise, le disponible et le mis de côté, chacun à sa couleur ; le trait vertical dessus.
function Bilan.bulle(vue, i)
  local p = i and vue.points[i]
  if not p then vue.repere:Hide() GameTooltip:Hide() return end
  local e = vue.echelle
  local x = (p.t - e.t0) / math.max(1, e.t1 - e.t0) * e.w
  vue.repere:ClearAllPoints()
  vue.repere:SetPoint("TOP", vue.graphe, "TOPLEFT", x, 0)
  vue.repere:SetPoint("BOTTOM", vue.graphe, "BOTTOMLEFT", x, 0)
  vue.repere:Show()
  GameTooltip:SetOwner(vue.graphe, "ANCHOR_CURSOR")
  GameTooltip:SetText(date("%d/%m %H h %M", p.t))
  for _, s in ipairs(SERIES) do
    GameTooltip:AddDoubleLine(s[2], lib.Argent(math.floor((p.compte[s[1]] or 0) + 0.5)), s[3], s[4], s[5], 1, 1, 1)
  end
  GameTooltip:AddDoubleLine("Engagé", lib.Argent(math.floor((p.compte.engage or 0) + 0.5)), 0.8, 0.8, 0.8, 1, 1, 1)
  GameTooltip:Show()
end

local function ligne(vue, n, epaisseur)
  local l = vue.lignes[n]
  if not l then
    l = vue.graphe:CreateLine(nil, "ARTWORK")
    vue.lignes[n] = l
  end
  l:SetThickness(epaisseur)
  l:Show()
  return l
end

local function etiquette(vue, n)
  local e = vue.etiquettes[n]
  if not e then
    e = vue:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    vue.etiquettes[n] = e
  end
  e:ClearAllPoints()
  e:Show()
  return e
end

function Bilan.rafraichir(vue, maintenant)
  maintenant = maintenant or time()
  local pts = Bilan.points(maintenant)
  local instants = {}
  local arrete = NegoceDB.arrete or ns.Lot.PREMIER
  local debut = arrete.apres or arrete.dernier or 0
  for _, c in ipairs(Bilan.coupures(maintenant)) do if c < maintenant then instants[#instants + 1] = c end end
  -- Pas encore de coupure depuis la resynchronisation : la session en cours part d'elle (stock au prix payé, celui de la reprise).
  if debut < maintenant and (#instants == 0 or instants[#instants] < debut) then instants[#instants + 1] = debut end
  instants[#instants + 1] = maintenant
  local b = NegoceDonnees and NegoceDonnees.bareme
  local sp = ns.Lot.rejouer(arrete, NegoceDB.ledger or {}, instants)
  vue.sessions = ns.Lot.sessions(sp)
  vue.phrase:SetText(Bilan.phrase(vue.sessions))
  -- le latent, maintenant, au moins cher du scan (un objet sans scan ne compte pas)
  vue.valeurLatent = sp[#sp] and ns.Lot.latent(sp[#sp].lots, function(id) local c = lib.Cours(id) return c and c.min end,
    b and b.regle and b.regle.cut) or 0
  vue.latent:SetText("Latent du stock, au cours du moment : " .. lib.ArgentSigne(math.floor(vue.valeurLatent + 0.5)) ..
    " (pas encore vendu)")
  for _, l in ipairs(vue.lignes) do l:Hide() end
  for _, e in ipairs(vue.etiquettes) do e:Hide() end
  vue.points = pts
  vue.vide:SetShown(#pts < 2)
  if #pts < 2 then return end
  local haut = 1
  for _, p in ipairs(pts) do for _, s in ipairs(SERIES) do haut = math.max(haut, p.compte[s[1]] or 0) end end
  local w, h = vue.graphe:GetWidth(), vue.graphe:GetHeight()
  local t0, t1 = pts[1].t, pts[#pts].t
  vue.echelle = { t0 = t0, t1 = t1, w = w }
  local function X(t) return (t - t0) / math.max(1, t1 - t0) * w end
  local function Y(v) return math.max(0, v) / haut * h end
  local n = 0
  for j = #SERIES, 1, -1 do -- la mise en dernier, par-dessus le disponible quand ils sont égaux
    local s = SERIES[j]
    for i = 2, #pts do
      n = n + 1
      local l = ligne(vue, n, 2)
      l:SetColorTexture(s[3], s[4], s[5], 1)
      l:SetStartPoint("BOTTOMLEFT", vue.graphe, X(pts[i - 1].t), Y(pts[i - 1].compte[s[1]] or 0))
      l:SetEndPoint("BOTTOMLEFT", vue.graphe, X(pts[i].t), Y(pts[i].compte[s[1]] or 0))
    end
  end
  -- L'échelle : le haut et zéro à gauche ; un repère par jour en bas (minuit, heure locale).
  local e = etiquette(vue, 1)
  e:SetPoint("RIGHT", vue.graphe, "TOPLEFT", -6, 0)
  e:SetText(lib.ArgentCourt(math.floor(haut + 0.5)))
  e = etiquette(vue, 2)
  e:SetPoint("RIGHT", vue.graphe, "BOTTOMLEFT", -6, 0)
  e:SetText("0")
  local k, d = 2, date("*t", t0)
  d.hour, d.min, d.sec = 0, 0, 0
  local jour = time(d) + 86400
  while jour <= t1 do
    k = k + 1
    e = etiquette(vue, k)
    e:SetPoint("TOP", vue.graphe, "BOTTOMLEFT", X(jour), -4)
    e:SetText(date("%d/%m", jour))
    n = n + 1
    local l = ligne(vue, n, 1)
    l:SetColorTexture(1, 1, 1, 0.12)
    l:SetStartPoint("BOTTOMLEFT", vue.graphe, X(jour), 0)
    l:SetEndPoint("BOTTOMLEFT", vue.graphe, X(jour), h)
    jour = jour + 86400
  end
end
