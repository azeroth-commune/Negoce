-- Négoce : le négoce à l'hôtel des ventes. Consommateur des données
-- relevées comme n'importe quel add-on : les questions du socle Azeroth Commune (ADR 0005 de l'atelier de l'auteur : Depot, Objet,
-- PrixAchat, BaseDesRecettes, Inventaire, MonPersonnage…), jamais les tables du socle ni d'AuctionDB (Negoce#1, #98). Ses
-- outils et ses exports sont déclarés au socle (lib.Regrouper).
--   Journal (Ledger.lua)        tes achats, ventes, mises en vente et retours, avec le bilan par objet
--   Achat en lot (BulkBuy.lua)  Alt + clic sur un article du marchand
--   Mode marchand (Marchand.lua) sur le perso de négoce : les ordres de la séance (achats, ventes), dans une fenêtre à l'HV
--   Surveillance (Surveillance.lua) Alt + clic sur un objet : les objets voulus pour soi, dans l'onglet Acheter à l'HV, sur tous les persos
-- Données propres (NegoceDB) : le journal, les tris des tableaux, le mode marchand de chaque perso.
local _, ns = ...
-- Poser une question au socle y souscrit (ADR 0005) : plus de liste de types à déclarer ici.
local lib = AzerothCommune

-- Le lien d'un objet, à défaut son nom (lib.Objet), à défaut « objet <id> ».
function ns.nomObjet(id) return lib.NomObjet(id) end

---------------------------------------------------------------------------------------------------
function ns.onLoaded()
  -- La séance d'origine (l'atelier de l'auteur) lit le scan de l'HV et les inventaires du socle : on y souscrit à chaque chargement, même
  -- sans fabrication ni dépôt à chiffrer (sinon le socle cesse de scanner après 30 jours sans question).
  lib.EtatHV(); lib.Inventaire()
  -- Le barème (ADR 0007) : celui de l'add-on Negoce_Donnees (écrit par l'exécutable du dossier client/, Negoce#116) s'il est
  -- chargé, sinon celui de Donnees.lua (écrit par l'atelier de l'auteur ; les autres joueurs ne l'ont pas).
  if NegoceDonnees_Bareme then
    NegoceDonnees = NegoceDonnees or {}
    NegoceDonnees.bareme = NegoceDonnees_Bareme
  end
  NegoceDB = NegoceDB or {}
  NegoceDB.errors, NegoceDB.sort = NegoceDB.errors or {}, NegoceDB.sort or {}
  -- Mécréant et les Alertes HV retirés (#31) : leurs réglages et leurs données ne servent plus.
  for _, k in ipairs({ "flip_reserve", "flip_absent", "flip_grades", "alerts_off", "ah_spot", "bank_spot" }) do NegoceDB[k] = nil end
  NegoceDB.sort.mecreant, NegoceDB.sort.alertes = nil, nil
  -- La ligne collée de la séance retirée (#117) : ses ordres de vente ne servent plus.
  for _, p in pairs(NegoceDB.marchand or {}) do p.ordres = nil end
  -- Doublons des ventes HV (#7) : une facture relue après la prise de l'or, à 0. Une vraie vente rapporte toujours
  -- quelque chose (prix − part de l'HV + dépôt rendu), donc une vente facturée à 0 n'est jamais une vraie vente.
  -- ponytail: rejouée à chaque chargement (5 000 lignes au plus) ; à retirer quand plus aucun journal n'en contient
  local l = NegoceDB.ledger or {}
  for i = #l, 1, -1 do
    if l[i].kind == "vente_hv" and l[i].mail and (l[i].money or 0) == 0 then table.remove(l, i) end
  end  -- Une fois (13/12, Negoce#142) : les lots de reprise de la bascule au prix réellement payé (Lot.reparerCouts).
  if NegoceDB.arrete and NegoceDB.bascule and not NegoceDB.coutsRepares then
    local r = ns.Lot.reparerCouts(NegoceDB.arrete, l)
    NegoceDB.coutsRepares = time()
    print(("Négoce : %d lot(s) de la bascule remis au prix réellement payé ; mise %s."):format(r, lib.Argent(math.floor(NegoceDB.arrete.mise))))
  end
end

-- La clé du barème (Negoce#122) : saisie dans les options, gardée pour le compte (NegoceDB.cleBareme), lue par l'exécutable
-- dans les SavedVariables (écrits au /reload). Son état : absente, refusée (NegoceDonnees_Etat, écrit par l'exécutable sur
-- un 401), sinon l'âge du barème.
function ns.etatCle()
  if not (NegoceDB and NegoceDB.cleBareme) then return "absente" end
  if NegoceDonnees_Etat and NegoceDonnees_Etat.refus then return "refusée par le serveur" end
  local b = NegoceDonnees and NegoceDonnees.bareme
  if not (b and b.t) then return "pas encore de barème" end
  return ("barème de %d min"):format(math.floor((time() - b.t) / 60))
end

-- Le champ, sous le bouton Ouvrir de la page des options ; rend l'ancre des réglages suivants. La clé n'est jamais
-- réaffichée : « …abcd » (ses 4 derniers caractères) hors saisie ; l'état est juste à droite.
local saisie -- une clé tapée pendant cette session : pas encore vue par l'exécutable
function ns.reglagesCle(page, ancre)
  local t = page:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  t:SetPoint("TOPLEFT", ancre, "BOTTOMLEFT", 0, -18)
  t:SetText("Clé du barème")
  local e = CreateFrame("EditBox", "NegoceCleBareme", page, "InputBoxTemplate")
  e:SetSize(120, 20)
  e:SetPoint("LEFT", t, "RIGHT", 12, 0)
  e:SetAutoFocus(false)
  e.etat = page:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  e.etat:SetPoint("LEFT", e, "RIGHT", 10, 0)
  local function maj()
    local k = NegoceDB.cleBareme
    e:SetText(k and ("…" .. k:sub(-4)) or "")
    e.etat:SetText(saisie and "gardée : /reload pour que l'exécutable la voie" or ns.etatCle())
  end
  e:SetScript("OnShow", maj)
  e:SetScript("OnEditFocusGained", function(self) self:SetText("") end)
  e:SetScript("OnEditFocusLost", maj)
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEnterPressed", function(self)
    local k = self:GetText():gsub("%s", ""):lower()
    if k:match("^" .. ("%x"):rep(64) .. "$") then NegoceDB.cleBareme, saisie = k, true
    elseif k ~= "" then return self.etat:SetText("64 caractères (0-9, a-f) attendus") end
    self:ClearFocus()
  end)
  maj()
  -- D'où vient le barème : le jeu n'ouvre pas de lien, l'adresse est à copier (sélectionnée au clic ; lecture seule).
  local u = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  u:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -12)
  u:SetText("Le barème arrive par l'exécutable negoce-donnees :")
  local url = "github.com/azeroth-commune/Negoce/releases"
  local l = CreateFrame("EditBox", "NegoceLienExecutable", page, "InputBoxTemplate")
  l:SetSize(340, 20)
  l:SetPoint("LEFT", u, "RIGHT", 12, 0)
  l:SetAutoFocus(false)
  l:SetText(url)
  l:SetScript("OnShow", function(self) self:SetCursorPosition(0) end) -- le début de l'adresse, pas sa fin
  l:SetScript("OnEditFocusLost", function(self) self:SetCursorPosition(0) end)
  l:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
  l:SetScript("OnTextChanged", function(self, parJoueur) if parJoueur then self:SetText(url) self:HighlightText() end end)
  l:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  l:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  -- Ce que l'exécutable envoie en retour (Negoce#188) : dit là où la clé se colle.
  local v = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  v:SetPoint("TOPLEFT", u, "BOTTOMLEFT", 0, -12)
  v:SetWidth(560)
  v:SetJustifyH("LEFT")
  v:SetText("Il envoie en retour tes lots et tes annonces (objets, quantités, prix, dates) pour améliorer le barème. Jamais tes courriers, tes noms ni ton or.")
  return v
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(_, _, name) if name == "Negoce" then ns.onLoaded() end end)

---------------------------------------------------------------------------------------------------
-- Points d'entrée : sa ligne du bouton de minicarte commun d'Azeroth Commune (LibCommune#3), qui ouvre le Journal ; son
-- export, déclaré au socle (Diagnostic le liste ; /ac export journal) ; /negoce.
lib.Regrouper({ nom = "Négoce", dossier = "Negoce", icone = "Interface\\Icons\\INV_Misc_Coin_02",
  ouvrir = function() ns.toggleLedgerWindow() end, store = function() return NegoceDB end,
  reglages = function(page, ancre) ns.reglagesMarchand(page, ns.reglagesCle(page, ancre)) end,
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
  if cmd == "apport" then -- du mis de côté à la mise (négatif : l'inverse), compté au Journal et rejoué par Lot.lua
    local po = tonumber(((msg:match("^%s*%S+%s+(%S+)") or ""):gsub(",", ".")))
    if not po or po == 0 then return print("Négoce : /negoce apport 50 (po du mis de côté à la mise ; -10 : l'inverse)") end
    ns.ledgerLog("apport", nil, nil, math.floor(po * 10000 + 0.5), { name = "Apport à la mise" })
    local _, c = ns.calculerLots()
    return print(("Négoce : apport de %s po noté ; mise %s, disponible %s."):format(po, GetMoneyString(c.mise), GetMoneyString(c.disponible)))
  end
  print("Négoce : /negoce journal | stop (achat en lot) | marchand (ce perso fait le négoce : ses achats et ventes à l'HV) | apport 50")
  print("  Alt + clic sur un article du marchand : achat en lot ; ailleurs, sur un objet : Surveillance. Export : /ac export journal")
  for name, err in pairs(NegoceDB.errors) do print("  erreur", name, err) end
end
