-- Négoce, mode marchand (CONTEXT.md) : sur le perso de négoce seulement, à l'HV, les ordres de vente de la séance dans une
-- fenêtre du socle collée à droite de l'HV, ouverte et fermée avec elle. Ailleurs, rien.
-- La séance (tools/negoce.py vendre) imprime la ligne du mode marchand, « NEGOCE1 V=id:quantité:plancher,… » (plancher en
-- cuivre) ; « Coller la séance » la lit : une ligne valide remplace la liste, une ligne invalide est refusée et la liste
-- gardée. Une seule version lue (bêta : l'ancienne est refusée, on relance la séance).
-- Perso de négoce : /negoce marchand, ou la case de la page Négoce des options ; par perso (GUID), gardé dans NegoceDB :
--   NegoceDB.marchand[GUID] = { actif = true, ordres = { { id, qte, plancher, reste }, … } }
local _, ns = ...
local lib = AzerothCommune

local VERSION = "NEGOCE1"

local function perso(creer)
  NegoceDB.marchand = NegoceDB.marchand or {}
  local g = UnitGUID("player")
  if creer and not NegoceDB.marchand[g] then NegoceDB.marchand[g] = {} end
  return NegoceDB.marchand[g]
end
local function actif() local p = perso() return p and p.actif or false end
local function ordres() local p = perso() return p and p.ordres or {} end

-- La ligne de la séance → la liste des ordres, ou nil et la raison du refus.
function ns.lireLigneMarchand(texte)
  texte = strtrim(texte or "")
  local v = texte:match("^NEGOCE(%d+) ")
  if not v then return nil, "ce n'est pas la ligne de la séance (elle commence par " .. VERSION .. ")" end
  if "NEGOCE" .. v ~= VERSION then return nil, ("version %s, seule %s est lue : relance la séance"):format("NEGOCE" .. v, VERSION) end
  local liste = texte:match("^" .. VERSION .. " V=([%d:,]*)$")
  if not liste then return nil, "ligne abîmée (copie-la en entier)" end
  local t = {}
  for triplet in liste:gmatch("[^,]+") do
    local id, q, p = triplet:match("^(%d+):(%d+):(%d+)$")
    id, q, p = tonumber(id), tonumber(q), tonumber(p)
    if not (id and q and p and id > 0 and q > 0 and p > 0) then return nil, "ordre illisible : " .. triplet end
    t[#t + 1] = { id = id, qte = q, plancher = p, reste = q }
  end
  return t
end

---------------------------------------------------------------------------------------------------
-- La fenêtre : une ligne par ordre (objet, quantité, plancher), « Coller la séance » et ⚙ en bas.
local f, hvOuverte
local L_OBJET, L_QTE, L_PLANCHER = 190, 40, 80
local HAUT = 22

local function lienObjet(id)
  return select(2, C_Item.GetItemInfo(id)) or ("|cffffffff|Hitem:%d::::::::::::::::|h[%s]|h|r"):format(id, ns.nomObjet(id))
end

-- Un objet affiché se comporte comme un objet du jeu (skill ui-addon) : la vraie bulle, Maj+clic = lien, etc.
local function bulleObjet(self)
  local o = self:GetParent().ordre
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetItemByID(o.id)
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine(("Ordre de la séance : %d à vendre, jamais sous %s"):format(o.reste, lib.Argent(o.plancher)), 1, 0.82, 0, true)
  GameTooltip:Show()
end

local function nouvelleLigne()
  local l = CreateFrame("Frame", nil, f.contenu)
  l:SetHeight(HAUT)
  l.fond = l:CreateTexture(nil, "BACKGROUND")
  l.fond:SetAllPoints()
  l.objet = CreateFrame("Button", nil, l)
  l.objet:SetPoint("LEFT")
  l.objet:SetSize(L_OBJET, HAUT)
  l.objet:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  l.objet:SetScript("OnClick", function(self) HandleModifiedItemClick(lienObjet(self:GetParent().ordre.id)) end)
  l.objet:SetScript("OnEnter", bulleObjet)
  l.objet:SetScript("OnLeave", function() GameTooltip:Hide() end)
  l.objet:SetHighlightTexture("Interface\\Buttons\\WHITE8x8")
  l.objet:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.08)
  l.icone = l.objet:CreateTexture(nil, "ARTWORK")
  l.icone:SetSize(HAUT - 4, HAUT - 4)
  l.icone:SetPoint("LEFT", 2, 0)
  l.nom = l.objet:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  l.nom:SetPoint("LEFT", l.icone, "RIGHT", 4, 0)
  l.nom:SetPoint("RIGHT", -2, 0)
  l.nom:SetJustifyH("LEFT")
  l.nom:SetWordWrap(false)
  l.qte = l:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  l.qte:SetPoint("LEFT", L_OBJET, 0, 0)
  l.qte:SetWidth(L_QTE)
  l.qte:SetJustifyH("RIGHT")
  l.plancher = l:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  l.plancher:SetPoint("LEFT", L_OBJET + L_QTE, 0, 0)
  l.plancher:SetWidth(L_PLANCHER)
  l.plancher:SetJustifyH("RIGHT")
  return l
end

local function rafraichir()
  if not (f and f:IsShown()) then return end
  local liste = ordres()
  for i, o in ipairs(liste) do
    local l = f.lignes[i] or nouvelleLigne()
    f.lignes[i] = l
    l.ordre, l.id = o, o.id
    l:ClearAllPoints()
    l:SetPoint("TOPLEFT", 0, -(i - 1) * HAUT)
    l:SetPoint("RIGHT", f.contenu)
    l.fond:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0)
    l.icone:SetTexture(C_Item.GetItemIconByID(o.id) or 134400)
    l.nom:SetText(ns.nomObjet(o.id))
    l.qte:SetText(o.reste == o.qte and tostring(o.qte) or ("%d / %d"):format(o.reste, o.qte))
    l.plancher:SetText(lib.ArgentCourt(o.plancher))
    l:Show()
  end
  for i = #liste + 1, #f.lignes do f.lignes[i]:Hide() end
  f.contenu:SetHeight(math.max(1, #liste * HAUT))
  f.vide:SetShown(#liste == 0)
end
ns.rafraichirMarchand = rafraichir

local function remplacer(liste)
  perso(true).ordres = liste
  rafraichir()
end

StaticPopupDialogs.NEGOCE_COLLER = {
  text = "Colle la ligne du mode marchand donnée par la séance (Ctrl+V) :",
  button1 = "Lire", button2 = CANCEL or "Annuler", hasEditBox = true, maxLetters = 4000, editBoxWidth = 350,
  timeout = 0, whileDead = true, hideOnEscape = true,
  OnAccept = function(self)
    local box = self.GetEditBox and self:GetEditBox() or self.editBox
    local liste, pourquoi = ns.lireLigneMarchand(box:GetText())
    if not liste then return print("Négoce : ligne refusée, la liste reste la même — " .. pourquoi .. ".") end
    remplacer(liste)
    print(("Négoce : %d ordre(s) de vente de la séance."):format(#liste))
  end,
  EditBoxOnEnterPressed = function(box)
    local d = box:GetParent()
    while d and not d.which do d = d:GetParent() end -- le dialogue, qui porte which
    if d then StaticPopup_OnClick(d, 1) end
  end,
  EditBoxOnEscapePressed = function(box) box:GetParent():Hide() end,
}

local function construire()
  f = lib.Fenetre("NegoceMarchandFrame", "Mode marchand", L_OBJET + L_QTE + L_PLANCHER + 64, 230)
  local function entete(texte, x, w, align)
    local t = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    t:SetPoint("TOPLEFT", 14 + x, -36)
    t:SetWidth(w)
    t:SetJustifyH(align or "LEFT")
    t:SetText(texte)
  end
  entete("Objet", 4, L_OBJET)
  entete("Qté", L_OBJET, L_QTE, "RIGHT")
  entete("Plancher", L_OBJET + L_QTE, L_PLANCHER, "RIGHT")
  f.defile = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
  f.defile:SetPoint("TOPLEFT", 14, -54)
  f.defile:SetPoint("BOTTOMRIGHT", -30, 40)
  f.contenu = CreateFrame("Frame", nil, f.defile)
  f.contenu:SetSize(1, 1)
  f.defile:SetScrollChild(f.contenu)
  f.defile:SetScript("OnSizeChanged", function(_, w) f.contenu:SetWidth(w) end)
  f.lignes = {}
  f.vide = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  f.vide:SetPoint("TOPLEFT", f.defile, 4, -8)
  f.vide:SetPoint("RIGHT", f.defile)
  f.vide:SetJustifyH("LEFT")
  f.vide:SetText("Pas d'ordre de vente : colle la ligne de la séance.")
  f.coller = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  f.coller:SetSize(140, 22)
  f.coller:SetPoint("BOTTOMLEFT", 12, 10)
  f.coller:SetText("Coller la séance")
  f.coller:SetScript("OnClick", function() StaticPopup_Show("NEGOCE_COLLER") end)
  -- Ce qui sert rarement : le bouton ⚙ du jeu et son menu (skill ui-addon).
  f.reglage = CreateFrame("DropdownButton", nil, f, "UIPanelIconDropdownButtonTemplate")
  f.reglage:SetPoint("LEFT", f.coller, "RIGHT", 8, 0)
  f.reglage:SetupMenu(function(_, root)
    root:CreateButton("Vider la liste", function() remplacer({}) end)
  end)
  f:SetScript("OnShow", rafraichir)
end

-- Montrée à l'HV, sur le perso de négoce seulement ; collée à droite du cadre de l'HV.
local function placer()
  local montrer = hvOuverte and actif()
  if not montrer then
    if f then f:Hide() end
    return
  end
  if not f then construire() end
  if AuctionHouseFrame then
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 4, 0)
  end
  f:Show()
end

local case -- la case de la page Négoce des options, tenue à jour par /negoce marchand
function ns.basculerMarchand()
  local p = perso(true)
  p.actif = not p.actif or nil
  if case then case:SetChecked(actif()) end
  print(actif() and "Négoce : mode marchand activé, ce perso est le perso de négoce (fenêtre des ventes à l'HV)."
    or "Négoce : mode marchand désactivé sur ce perso.")
  placer()
end

-- La case des options (champ reglages de lib.Regrouper, posée une fois à l'entrée en jeu).
function ns.reglagesMarchand(page, ancre)
  case = CreateFrame("CheckButton", "NegoceCaseMarchand", page, "UICheckButtonTemplate")
  case:SetSize(26, 26)
  case:SetPoint("TOPLEFT", ancre, "BOTTOMLEFT", 0, -14)
  local t = case:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  t:SetPoint("LEFT", case, "RIGHT", 4, 0)
  t:SetText("Ce perso fait le négoce (mode marchand)")
  case:SetChecked(actif())
  case:SetScript("OnClick", function(self)
    if (self:GetChecked() and true or false) ~= actif() then ns.basculerMarchand() end
  end)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("AUCTION_HOUSE_SHOW")
ev:RegisterEvent("AUCTION_HOUSE_CLOSED")
ev:SetScript("OnEvent", function(_, event)
  hvOuverte = event == "AUCTION_HOUSE_SHOW"
  placer()
end)
