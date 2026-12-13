-- Négoce, l'onglet Bilan du mode marchand (Negoce#142) : une petite partie du tableau de bord de l'atelier, en jeu. La courbe
-- de la mise, du disponible et du mis de côté sur 7 jours, rejouée par Lot.rejouer sur l'arrêté et le Journal (le jeu fait
-- foi) ; calculée à l'ouverture de l'onglet seulement. Construit et rafraîchi par Marchand.lua (troisième onglet).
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

-- Les points de la courbe : { { t, compte, lots }, … } depuis l'arrêté en vigueur, au plus 7 jours.
function Bilan.points(maintenant)
  local instants = {}
  for t = maintenant - JOURS * 86400 - (maintenant % PAS) + PAS, maintenant - 1, PAS do instants[#instants + 1] = t end
  instants[#instants + 1] = maintenant
  return ns.Lot.rejouer(NegoceDB.arrete or ns.Lot.PREMIER, NegoceDB.ledger or {}, instants)
end

function Bilan.construire(vue)
  vue.graphe = CreateFrame("Frame", nil, vue)
  vue.graphe:SetPoint("TOPLEFT", 70, -78)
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
  for _, l in ipairs(vue.lignes) do l:Hide() end
  for _, e in ipairs(vue.etiquettes) do e:Hide() end
  vue.points = pts
  vue.vide:SetShown(#pts < 2)
  if #pts < 2 then return end
  local haut = 1
  for _, p in ipairs(pts) do for _, s in ipairs(SERIES) do haut = math.max(haut, p.compte[s[1]] or 0) end end
  local w, h = vue.graphe:GetWidth(), vue.graphe:GetHeight()
  local t0, t1 = pts[1].t, pts[#pts].t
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
