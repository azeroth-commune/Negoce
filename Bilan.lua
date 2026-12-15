-- Négoce, l'onglet Bilan du mode marchand (Negoce#142, #151) : une petite partie du tableau de bord de l'atelier, en jeu. En
-- tête, le gain réalisé total depuis la resynchronisation, celui de chaque session de 17 h à 17 h, une barre
-- chacune derrière la courbe, comme au tableau de bord (glossaire : Session, Réalisé ; Lot.sessions), puis le latent du stock au moins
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
local PART_BARRE = 0.45 -- la plus haute barre de session, en part de la hauteur de la courbe (comme au tableau de bord)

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

-- La phrase du réalisé : le total depuis la resynchronisation, la moyenne des sessions complètes (la dernière est en cours).
function Bilan.phrase(sessions, total, debut)
  local a = lib.ArgentSigne
  local texte = ("Gain réalisé depuis le %s : %s"):format(date("%d/%m", debut), a(math.floor(total + 0.5)))
  local n, somme = #sessions - 1, 0
  if n < 1 then return texte end
  for i = 1, n do somme = somme + sessions[i].gain end
  return ("%s · moyenne par session : %s"):format(texte, a(math.floor(somme / n + 0.5)))
end

-- Le nom d'une session : ses deux jours (« 13-14/12 »), « en cours » pour la dernière.
function Bilan.nomSession(s, enCours)
  if enCours then return "en cours" end
  local d, f = date("%d", s.debut), date("%d/%m", s.fin)
  return d == f:sub(1, 2) and f or d .. "-" .. f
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
  local gain = vue:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  gain:SetPoint("BOTTOMLEFT", vue.graphe, "TOPLEFT", x, 6)
  gain:SetText("Barres : gain réalisé de chaque session, de 17 h à 17 h")
  gain:SetTextColor(0.6, 0.6, 0.6)
  vue.vide = vue:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  vue.vide:SetPoint("CENTER", vue.graphe)
  vue.vide:SetText("Pas encore de point : la courbe commence à la dernière resynchronisation.")
  vue.lignes, vue.etiquettes, vue.barres = {}, {}, {}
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
  for k, s in ipairs(vue.sessions) do
    if p.t > s.debut and p.t <= s.fin then
      GameTooltip:AddDoubleLine(("Gain de la session (%s)"):format(Bilan.nomSession(s, k == #vue.sessions)),
        lib.ArgentSigne(math.floor(s.gain + 0.5)), 0.8, 0.8, 0.8, 1, 1, 1)
    end
  end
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

-- La barre k : son rectangle (sous les courbes) et son montant.
local function barre(vue, k)
  local b = vue.barres[k]
  if not b then
    b = { fond = vue.graphe:CreateTexture(nil, "BORDER"), gain = vue.graphe:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall") }
    vue.barres[k] = b
  end
  b.fond:ClearAllPoints()
  b.gain:ClearAllPoints()
  b.fond:Show()
  b.gain:Show()
  return b
end

-- Une barre par session, sur son temps : verte ou rouge, plus pâle pour celle en cours, son montant au bout. Y0 : la hauteur du
-- zéro ; parGain : pixels par cuivre de gain. Un montant qui toucherait le précédent (session en cours étroite) passe au-dessus.
local function barres(vue, X, Y0, parGain, w)
  local droite, niveau = -math.huge, 0 -- le bord droit et la hauteur du montant précédent
  for k, s in ipairs(vue.sessions) do
    local b, x0, x1 = barre(vue, k), math.max(0, X(s.debut)), math.min(w, X(s.fin))
    local h, plus = math.max(1, math.abs(s.gain) * parGain), s.gain >= 0
    b.fond:SetPoint(plus and "BOTTOMLEFT" or "TOPLEFT", vue.graphe, "BOTTOMLEFT", x0 + 2, Y0)
    b.fond:SetSize(math.max(1, x1 - x0 - 4), h)
    b.fond:SetColorTexture(plus and 0.35 or 0.9, plus and 0.8 or 0.3, plus and 0.45 or 0.3, k == #vue.sessions and 0.2 or 0.4)
    b.gain:SetText(lib.ArgentSigne(math.floor(s.gain + 0.5)))
    local l = b.gain:GetStringWidth()
    local x = math.min(w - l, math.max(0, (x0 + x1 - l) / 2))
    local y = plus and Y0 + h + 3 or Y0 - h - 13
    if x < droite + 4 and math.abs(y - niveau) < 12 then y = niveau + 12 end
    b.gain:SetPoint("BOTTOMLEFT", vue.graphe, "BOTTOMLEFT", x, y)
    droite, niveau = x + l, y
  end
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
  -- La resynchronisation, puis chaque coupure d'après : la première session part d'elle (stock au prix payé, celui de la
  -- reprise). Plus vieille que la première coupure, elle n'est pas un point : 7 sessions au plus.
  local coupures = Bilan.coupures(maintenant)
  if debut >= coupures[1] and debut < maintenant then instants[1] = debut end
  for _, c in ipairs(coupures) do if c > debut and c < maintenant then instants[#instants + 1] = c end end
  instants[#instants + 1] = maintenant
  local b = NegoceDonnees and NegoceDonnees.bareme
  local sp = ns.Lot.rejouer(arrete, NegoceDB.ledger or {}, instants)
  vue.sessions = ns.Lot.sessions(sp)
  -- le total : compte.realise est cumulé depuis la resynchronisation, aussi au-delà des 7 jours montrés
  vue.total = sp[#sp] and sp[#sp].compte.realise or 0
  vue.phrase:SetText(Bilan.phrase(vue.sessions, vue.total, debut))
  -- le latent, maintenant, au moins cher du scan (un objet sans scan ne compte pas)
  vue.valeurLatent = sp[#sp] and ns.Lot.latent(sp[#sp].lots, function(id) local c = lib.Cours(id) return c and c.min end,
    b and b.regle and b.regle.cut) or 0
  vue.latent:SetText("Latent du stock, au cours du moment : " .. lib.ArgentSigne(math.floor(vue.valeurLatent + 0.5)) ..
    " (pas encore vendu)")
  for _, l in ipairs(vue.lignes) do l:Hide() end
  for _, e in ipairs(vue.etiquettes) do e:Hide() end
  for _, b in ipairs(vue.barres) do b.fond:Hide() b.gain:Hide() end
  vue.points = pts
  vue.vide:SetShown(#pts < 2)
  if #pts < 2 then return end
  local haut = 1
  for _, p in ipairs(pts) do for _, s in ipairs(SERIES) do haut = math.max(haut, p.compte[s[1]] or 0) end end
  local w, h = vue.graphe:GetWidth(), vue.graphe:GetHeight()
  local t0, t1 = pts[1].t, pts[#pts].t
  vue.echelle = { t0 = t0, t1 = t1, w = w }
  local function X(t) return (t - t0) / math.max(1, t1 - t0) * w end
  -- Les barres ont leur échelle, au même zéro : la plus haute à PART_BARRE de la courbe. Une session perdante descend sous le
  -- zéro, qui remonte d'autant (et de la place de son montant).
  local gainMax, perteMax = 1, 0
  for _, s in ipairs(vue.sessions) do gainMax, perteMax = math.max(gainMax, math.abs(s.gain)), math.max(perteMax, -s.gain) end
  local sous = perteMax / gainMax * PART_BARRE -- la part sous le zéro, pour 1 au-dessus
  local marge = perteMax > 0 and 14 or 0
  local dessus = (h - marge) / (1 + sous)
  local Y0 = h - dessus
  local function Y(v) return Y0 + math.max(0, v) / haut * dessus end
  barres(vue, X, Y0, PART_BARRE * dessus / gainMax, w)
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
  e:SetPoint("RIGHT", vue.graphe, "BOTTOMLEFT", -6, Y0)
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
