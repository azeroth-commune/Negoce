-- Négoce, la carte des prix (CONTEXT.md : Carte des prix) : pour un objet du barème, le moins cher heure par heure sur 7 jours,
-- comme un agenda (un jour par colonne, une heure par ligne), bleu sous son habitude, rouge au-dessus ; au-dessus, la
-- réponse : acheter maintenant, ou attendre.
-- Ouverte par un clic sur une ligne de l'onglet Acheter, et d'elle-même quand on choisit une marchandise à l'HV (l'achat du
-- jeu ou celui d'Auctionator) ; elle se ferme alors avec lui.
-- Les relevés viennent du barème (champ carte, Bourselourde) : 168 heures, deux signes par heure en base 62, le niveau
-- n = 1 + ln(prix) / 0,005, « 00 » sans relevé ; la dernière est l'heure du barème.
local _, ns = ...
local lib = AzerothCommune
local HEURES, PAS = 168, 0.005
local JOURS = { "dim", "lun", "mar", "mer", "jeu", "ven", "sam" }

local function chiffre(o) return o < 58 and o - 48 or o < 91 and o - 55 or o - 61 end -- 0-9, A-Z, a-z
-- { t = l'heure de la dernière case, p = { [1..168] = prix ou nil }, habitude = la médiane, dernier = le dernier prix }, ou nil.
function ns.lireCarte(id)
  local b = NegoceDonnees and NegoceDonnees.bareme
  local s = b and b[id] and b[id].carte
  if not s or #s ~= 2 * HEURES then return end
  local c, tries = { t = math.floor(b.t / 3600) * 3600, p = {}, cor = b[id].cor }, {}
  for k = 1, HEURES do
    local n = chiffre(s:byte(2 * k - 1)) * 62 + chiffre(s:byte(2 * k))
    if n > 0 then
      c.p[k] = math.floor(math.exp((n - 1) * PAS) + 0.5)
      c.dernier = c.p[k]
      tries[#tries + 1] = c.p[k]
    end
  end
  if #tries == 0 then return end
  table.sort(tries)
  c.habitude = (tries[math.floor((#tries + 1) / 2)] + tries[math.ceil((#tries + 1) / 2)]) / 2
  return c
end

-- Le conseil, d'après le prix du moment face à l'habitude. Les chiffres : 614 marchandises, 33 jours de relevés (28/12/2026),
-- le prix 24 h plus tard ; l'heure de la journée, elle, ne compte que pour 1 à 2 %. Tranches fixées d'avance (la page « Quand poser »).
-- { jusqu'à prix / habitude, mot, encre, feutre, ce qui s'est passé le lendemain }
local AVIS = {
  { 0.9, "Achète", "olive", "olive_clair", "À ce prix, moins cher le lendemain seulement 1 fois sur 3." },
  { 1.1, "Achète, rien à attendre", "olive", "olive_pale", "À ce prix, attendre le lendemain ne faisait rien gagner." },
  { 1.25, "Attends, si rien ne presse", "ambre", "ambre_pale", "À ce prix, moins cher le lendemain 6 fois sur 10, d'environ 6 %." },
  { math.huge, "Attends demain", "ambre", "ambre_clair", "À ce prix, moins cher le lendemain 8 fois sur 10, d'environ 27 %." },
}
local CORRECTIF = 7 * 86400
-- Rend mot, encre, feutre, explication ; prudence après un correctif récent (l'habitude ne vaut plus rien).
function ns.avisAchat(c, prix)
  if c.cor and time() - c.cor < CORRECTIF then
    return "Prudence", "brique", "brique_pale", "Correctif de moins de 7 jours : son prix se cherche encore."
  end
  for _, a in ipairs(AVIS) do
    if prix / c.habitude <= a[1] then return a[2], a[3], a[4], a[5] end
  end
end

-- La couleur d'une case : du papier au bleu (40 % sous l'habitude) ou au rouge (40 % au-dessus).
local function couleur(rapport)
  local x = math.max(-1, math.min(1, (rapport - 1) / 0.4))
  local r, v, b = lib.Couleur("carte")
  local r2, v2, b2 = lib.Couleur(x < 0 and "bleu" or "rouge")
  x = math.abs(x)
  return r + (r2 - r) * x, v + (v2 - v) * x, b + (b2 - b) * x
end

local L, H, GAUCHE, HAUT = 42, 9, 44, 122 -- une case ; le coin de la grille
local f
local function bulle(self)
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText(date("%d/%m, %Hh", self.t))
  if self.prix then
    GameTooltip:AddLine("Le moins cher : " .. lib.Argent(self.prix), 1, 1, 1)
    GameTooltip:AddLine(("%+d %% face à son habitude"):format(math.floor((self.prix / f.habitude - 1) * 100 + 0.5)), 0.8, 0.8, 0.8)
  else GameTooltip:AddLine("Pas de relevé", 0.8, 0.8, 0.8) end
  GameTooltip:Show()
end
local function cacherBulle() GameTooltip:Hide() end
local function construire()
  -- Sous l'HV, près de l'achat : sous la fenêtre du Négoce, agrandie, elle ne tenait pas et les deux se recouvraient (test en
  -- jeu du 28/12). Déplacée par le joueur, elle garde sa place (socle).
  f = lib.Fenetre("NegoceCartePrixFrame", "Carte des prix", GAUCHE + 8 * L + 16, HAUT + 24 * H + 34, { redimensionnable = false,
    place = AuctionHouseFrame and { "TOPLEFT", AuctionHouseFrame, "BOTTOMLEFT", 0, -36 } or nil })
  f.verdict = lib.Texte(f, "CarnetTitre")
  f.verdict:SetPoint("TOPLEFT", 22, -42)
  f.texte = lib.Texte(f, "CarnetPetit")
  f.texte:SetPoint("TOPLEFT", 16, -66)
  f.texte:SetPoint("RIGHT", -16, 0)
  f.texte:SetJustifyH("LEFT")
  f.jours, f.cases = {}, {}
  for j = 1, 8 do
    f.jours[j] = lib.Texte(f, "CarnetPetit")
    f.jours[j]:SetPoint("BOTTOM", f, "TOPLEFT", GAUCHE + (j - 0.5) * L, -HAUT + 3)
  end
  for h = 0, 21, 3 do
    local t = lib.Texte(f, "CarnetPetit")
    t:SetPoint("RIGHT", f, "TOPLEFT", GAUCHE - 5, -HAUT - (h + 0.5) * H)
    t:SetText(h .. " h")
  end
  for k = 1, HEURES do
    local c = CreateFrame("Frame", nil, f)
    c:SetSize(L - 2, H - 1)
    c.fond = c:CreateTexture(nil, "ARTWORK")
    c.fond:SetAllPoints()
    c:SetScript("OnEnter", bulle)
    c:SetScript("OnLeave", cacherBulle)
    f.cases[k] = c
  end
  -- La dernière heure relevée, cernée de prune.
  f.ici = f:CreateTexture(nil, "BORDER", nil, 2)
  f.ici:SetColorTexture(lib.Couleur("prune"))
  f.ici:SetPoint("TOPLEFT", f.cases[HEURES], -2, 2)
  f.ici:SetPoint("BOTTOMRIGHT", f.cases[HEURES], 2, -2)
  -- La légende : le dégradé entre ses deux bouts.
  local moins, plus = lib.Texte(f, "CarnetMentionPetite"), lib.Texte(f, "CarnetMentionPetite")
  moins:SetPoint("BOTTOMLEFT", GAUCHE, 13)
  moins:SetText("−40 %")
  local avant = moins
  for i = -4, 4 do
    local t = f:CreateTexture(nil, "ARTWORK")
    t:SetSize(12, H - 1)
    t:SetPoint("LEFT", avant, "RIGHT", avant == moins and 6 or 0, 0)
    t:SetColorTexture(couleur(1 + i / 10))
    avant = t
  end
  plus:SetPoint("LEFT", avant, "RIGHT", 6, 0)
  plus:SetText("+40 % face à son habitude")
end

-- Le prix où l'on aurait toute une pile : une unité bradée ne fait pas une affaire (test en jeu du 28/12 : une étoffe de laine à
-- 1 pa 08, les suivantes à 1 pa 40). lire(k) rend le prix et la quantité de la k-ième annonce, de la moins chère à la plus
-- chère ; moins d'une pile en vente : la dernière annonce. nil sans annonce.
function ns.prixPile(id, lire)
  local reste, prix = C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(id) or 1, nil
  local k = 1
  while reste > 0 do
    local p, q = lire(k)
    if not p then break end
    prix, reste, k = p, reste - q, k + 1
  end
  return prix
end

-- Montre la carte de l'objet ; prix : le moins cher du moment (sinon le dernier relevé). Faux sans relevés pour lui.
function ns.montrerCarte(id, prix)
  local c = ns.lireCarte(id)
  if not c then return false end
  if not f then construire() end
  local vu = prix and prix > 0 and prix or c.dernier
  f.id, f.habitude = id, c.habitude
  f:SetTitle(ns.nomObjet(id))
  local mot, encre, feutre, pourquoi = ns.avisAchat(c, vu)
  f.verdict:SetText(mot)
  f.verdict:SetTextColor(lib.Couleur(encre))
  lib.Surligner(f.verdict, feutre)
  local e = math.floor((vu / c.habitude - 1) * 100 + 0.5)
  f.texte:SetText(("%s %s, %s (%s sur 7 jours).\n%s"):format(lib.ArgentCourt(vu), vu == prix and "en ce moment" or "au dernier relevé",
    e == 0 and "à son prix habituel" or ("%d %% %s son habitude"):format(math.abs(e), e < 0 and "sous" or "au-dessus de"),
    lib.ArgentCourt(math.floor(c.habitude + 0.5)), pourquoi))
  local colonne, jour = 0, nil
  for k = 1, HEURES do
    local t, case = c.t - (HEURES - k) * 3600, f.cases[k]
    local d = date("*t", t)
    if d.yday ~= jour then
      colonne, jour = colonne + 1, d.yday
      if f.jours[colonne] then f.jours[colonne]:SetText(JOURS[d.wday] .. " " .. d.day) end
    end
    case.t, case.prix = t, c.p[k]
    case:ClearAllPoints()
    case:SetPoint("TOPLEFT", GAUCHE + (colonne - 1) * L + 1, -HAUT - d.hour * H)
    if c.p[k] then case.fond:SetColorTexture(couleur(c.p[k] / c.habitude)) else case.fond:SetColorTexture(lib.Couleur("trait", 0.35)) end
  end
  for j = colonne + 1, 8 do f.jours[j]:SetText("") end
  f:Show()
  return true
end

-- L'achat ouvert à l'HV et son objet : celui d'Auctionator, ou celui du jeu.
local function achatOuvert()
  local a = AuctionatorBuyCommodityFrame
  if a and a:IsVisible() then return a, a.expectedItemID end
  local b = AuctionHouseFrame and AuctionHouseFrame.CommoditiesBuyFrame
  if b and b:IsVisible() then return b, b:GetItemID() end
end
local suivis, montree = {}, nil -- les cadres d'achat déjà accrochés ; l'objet dont la carte s'est ouverte (fermée à la main, elle le reste)
local ev = CreateFrame("Frame")
ev:RegisterEvent("COMMODITY_SEARCH_RESULTS_UPDATED")
ev:RegisterEvent("AUCTION_HOUSE_CLOSED")
ev:SetScript("OnEvent", function(_, quoi, id)
  if quoi == "AUCTION_HOUSE_CLOSED" then
    montree = nil
    if f then f:Hide() end
    return
  end
  local cadre, objet = achatOuvert() -- le Négoce cherche aussi ses propres objets : seul celui qu'on regarde compte
  if not cadre or objet ~= id or montree == id then return end
  if not suivis[cadre] then
    suivis[cadre] = true
    cadre:HookScript("OnHide", function()
      if f and montree and f.id == montree then f:Hide() end
      montree = nil
    end)
  end
  montree = id
  local prix = ns.prixPile(id, function(k)
    local r = C_AuctionHouse.GetCommoditySearchResultInfo(id, k)
    if r then return r.unitPrice, r.quantity end
  end)
  if not ns.montrerCarte(id, prix) and f then f:Hide() end -- pas la carte d'un autre objet
end)
