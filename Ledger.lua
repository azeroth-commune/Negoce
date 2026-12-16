-- Négoce, journal de tes opérations : pour juger après coup ce qui a rapporté et ce qui n'a pas marché.
--   NegoceDB.ledger = { { t, who, kind, id, name, qty, money, … }, … }   (les 5 000 dernières ; les plus vieilles, oubliées,
--   sont d'abord reportées dans NegoceDB.arrete : l'arrêté de Lot.lua, Negoce#101)
--   who : le GUID du personnage (LibCommune#19) ; une opération d'avant garde son ancien texte « Prénom Nom-Royaume »,
--         affiché tel quel (pas de migration : on ne sait pas retrouver le GUID d'un autre perso).
--   money : ce qui entre (+) ou sort (−) de ta bourse, en cuivre. La somme par objet est donc le vrai bilan.
--   kind :
--     achat_marchand   acheté chez un marchand (BuyMerchantItem)
--     vente_marchand   vendu à un marchand (clic droit sur un objet, marchand ouvert)
--     mise_hv          mis en vente à l'HV : money = −dépôt ; unit, duration, terme (l'instant où elle expire) ; annonce =
--                      identifiant de l'annonce (auctionID, #65 : relie la mise, la vente et les instantanés de Bourselourde ;
--                      Negoce#155 : c'est par lui que Lot.lua suit l'annonce jusqu'à son sort) ; src = "releve" : une pose que
--                      le Journal n'avait pas vue, lue dans la liste de mes annonces (sans dépôt connu)
--                      devant, memePrix (#68) : quantités moins chère et au même prix dans les résultats de recherche
--                      présents à la pose (nos annonces comprises) ; absents sans recherche lisible
--     achat_hv         acheté à l'HV : inscrit au rappel d'achat confirmé du socle (lot ou objet à l'unité), puis marqué
--                      par le courrier « Vente gagnée » (mail = true) ; ce courrier inscrit seul un achat que le socle n'a
--                      pas vu (enchère gagnée, socle absent) ; revente + seance : il fait un lot (Lot.lua), pm : le prix max de l'ordre (Negoce#113) ; soi = true : achat pour soi (Surveillance), jamais de lot
--     vente_hv         vendu à l'HV : inscrit au relevé de mes annonces (src = "releve", Negoce#155 : la quantité d'une
--                      annonce a baissé, ou elle a disparu avant son terme), money = quantité × prix − part de l'HV + dépôt
--                      rendu, calculé de l'annonce ; la facture du courrier corrige ces montants (mail = true) mais
--                      n'inscrit jamais de vente ; src = "boite" : le reste d'une annonce à lire qui n'est pas revenu
--     retour_hv        annonce revenue, avec son identifiant (le dépôt est perdu : déjà compté à la mise) : annulée, inscrite
--                      au geste pour son reste ; expirée, inscrite à la boîte ouverte pour ce qui est revenu (src = "boite",
--                      Negoce#156) ; une lettre de retour n'inscrit rien
--     annonce_finie    une annonce absente de l'HV après son terme (relevé de mes annonces) : ses unités sont « à lire au
--                      courrier » (glossaire) jusqu'à ce que la boîte ouverte tranche (retour_hv, vente_hv) ; qty : son reste
--     constat          le jeu contredit le stock rejoué du perso de négoce (glossaire ; Negoce#157), à la boîte ouverte :
--                      qty signée (apparu, sorti), jamais d'argent ; sorti d'un lot : une perte du lot (Lot.lua) ;
--                      sans objet (name = « Or », Negoce#158) : un constat d'or, money signé = l'or que le jeu montre (bourse +
--                      lettres) en plus ou en moins de l'or rejoué ; un apport ou un retrait de la mise
--     fabrication      objet fabriqué (CONTEXT.md) : money = −(valeur des composants consommés), son coût de revient
--     consommation     composant consommé par une fabrication : money = +sa valeur ; craft = l'objet fabriqué ; own, ownValue :
--                      la part « utilisé par nous » (au-delà du stock à coût connu), au prix d'achat de la lib ; noPrice : sans prix
--                      Les lignes d'une fabrication s'annulent : le total du Journal reste l'argent de la bourse.
--     courrier_envoye  lettre dont le jeu confirme l'envoi (rappel QuandLettreEnvoyee du socle), avec or ou objets (Negoce#94) :
--                      money = −or envoyé ; pour = GUID du destinataire s'il est à moi (nil sinon), dest = nom saisi,
--                      objets = { { id, count, valeur }, … }, cod, sujet ; ni id ni qty (une lettre porte plusieurs objets) ;
--                      valeur : à l'unité, pour un objet d'un lot envoyé à un autre de mes persos (repris, Negoce#103)
--     courrier_recu    courrier d'un de mes persos (ni facture ni retour de l'HV), lu boîte ouverte : money = +or de la lettre,
--                      de = l'expéditeur, objets ; compté dès qu'il est lu, même si l'or n'est pas encore retiré
-- Les courriers ne sont lus que boîte aux lettres ouverte ; chaque courrier n'est compté qu'une fois.
local _, ns = ...
local lib = AzerothCommune -- fenêtres, tableaux, montants, et les questions aux données relevées (ADR 0005)

local MAX = 5000
local CUT = 0.05 -- la part de l'HV sur une vente
-- Les durées d'une annonce (1, 2, 3 pour l'HV de Forever) en heures, pour lib.Depot : 2 h, 8 h, 24 h, aux facteurs 0,5, 1 et 3
-- du dépôt de 8 h (rapports mesurés au Journal, tenus par le socle).
local HEURES = { 2, 8, 24 }

local function log(kind, id, qty, money, extra)
  NegoceDB.ledger = NegoceDB.ledger or {}
  local e = { t = time(), who = UnitGUID("player"), kind = kind, id = id, qty = qty, money = money }
  e.name = id and C_Item.GetItemNameByID(id) or nil
  for k, v in pairs(extra or {}) do e[k] = v end
  local l = NegoceDB.ledger
  l[#l + 1] = e
  ns.journalChange()
  -- Le Journal oublie ses plus vieilles opérations, reportées d'abord dans l'arrêté (Lot.lua, Negoce#101) : la mise ne change
  -- pas. NegoceDB.journalMax : une limite abaissée, pour les tests seulement.
  -- ponytail: la facture d'une vente déjà passée dans l'arrêté (plus de 5 000 opérations avant le courrier) ne la retrouve plus
  -- (matchSale) et l'inscrit une 2e fois ; corriger aussi l'arrêté si un courrier dort aussi longtemps.
  local n = #l - (NegoceDB.journalMax or MAX)
  if n > 0 then
    local vieilles = {}
    for i = 1, n do vieilles[i] = l[i] end
    NegoceDB.arrete = select(3, ns.Lot.calculer(NegoceDB.arrete or ns.Lot.PREMIER, vieilles))
    for _ = 1, n do table.remove(l, 1) end
  end
end
ns.ledgerLog = log

-- Le nom du perso d'une opération : celui que la lib donne pour son GUID, « ? » si elle ne le connaît pas ; l'ancien texte
-- « Prénom Nom-Royaume » d'une opération d'avant le GUID : sa partie avant le royaume.
function ns.nomDuPerso(who)
  if type(who) ~= "string" then return "" end
  if not who:find("^Player%-") then return who:match("^[^-]+") or "" end
  local p = lib.Personnage(who)
  return p and p.nom or "?"
end

-- Revente au marchand (lib.Objet), 0 sans.
local function sellPrice(id) local o = lib.Objet(id) return o and o.prixRevente or 0 end

-- Dépôt selon la règle mesurée, tenue par le socle (lib.Depot : taux et minimum relevés à l'HV) ; une durée inconnue
-- compte pour 8 h.
local function deposit(id, duration, qty) return lib.Depot(id, qty, HEURES[duration] or 8) end

---------------------------------------------------------------------------------------------------
-- Marchands
hooksecurefunc("BuyMerchantItem", function(index, quantity)
  local ok = pcall(function()
    local info = C_MerchantFrame.GetItemInfo(index)
    local id = GetMerchantItemID(index)
    if not (info and id and info.price and info.price > 0) or info.hasExtendedCost then return end
    local stack = math.max(1, info.stackCount or 1)
    local qty = quantity or stack
    log("achat_marchand", id, qty, -math.floor(info.price * qty / stack + 0.5), { unit = info.price / stack })
  end)
  if not ok then NegoceDB.errors.ledger_buy = date("%Y-%m-%d %H:%M:%S") end
end)

hooksecurefunc(C_Container, "UseContainerItem", function(bag, slot)
  if not (MerchantFrame and MerchantFrame:IsShown()) then return end
  pcall(function()
    local it = C_Container.GetContainerItemInfo(bag, slot)
    if not (it and it.itemID) or it.hasNoValue then return end
    local p = sellPrice(it.itemID)
    if p > 0 then log("vente_marchand", it.itemID, it.stackCount or 1, p * (it.stackCount or 1), { unit = p }) end
  end)
end)

---------------------------------------------------------------------------------------------------
-- Hôtel des ventes
-- Une mise en vente n'est inscrite qu'une fois créée par le jeu (AUCTION_HOUSE_AUCTION_CREATED, #44) : en attente d'ici
-- là, oubliée si le jeu la refuse (AUCTION_HOUSE_POST_ERROR), si l'HV ferme, ou si elle attendait une confirmation
-- (AUCTION_HOUSE_POST_WARNING, maintenance) et qu'une nouvelle pose la remplace (le jeu ne garde que la dernière).
-- Un PostItem de plusieurs objets crée une annonce par objet, chacune avec son identifiant (vu au Journal du 12/12 : la vente
-- d'une annonce voisine de celle inscrite) : la pose (parUnite) attend une création par objet et inscrit à chacune une mise_hv
-- d'une unité, avec sa part du dépôt.
-- ponytail: si le jeu n'envoyait qu'une création pour plusieurs objets, la pose entamée est oubliée au bout de 3 s (et à la
-- pose suivante) ; le relevé de mes annonces inscrit alors celles qui manquent (Lot.releverAnnonces).
local poses = {} -- { { id, qty, money, extra, aConfirmer, parUnite, attendues, entamee } }, dans l'ordre des appels
local function oublierEntamees()
  for i = #poses, 1, -1 do if poses[i].entamee and GetTime() - poses[i].entamee > 3 then table.remove(poses, i) end end
end
local function poser(id, qty, dep, extra, parUnite)
  for i = #poses, 1, -1 do if poses[i].aConfirmer or poses[i].entamee then table.remove(poses, i) end end
  poses[#poses + 1] = { id = id, qty = qty, money = -dep, extra = extra, parUnite = parUnite and qty > 1, attendues = qty }
end
-- Le terme d'une annonce posée à l'instant : sa durée (1, 2, 3) en heures.
local function terme(duration) return time() + (HEURES[duration] or 8) * 3600 end

-- Devant nous à la pose (#68), lu par le mode marchand ; une lecture qui échoue n'empêche pas l'inscription.
local function devantDe(item, prix, marchandise)
  if not (prix and ns.devantALaPose) then return end
  local ok, moins, meme = pcall(ns.devantALaPose, item, prix, marchandise)
  if ok then return moins, meme end
end

hooksecurefunc(C_AuctionHouse, "PostCommodity", function(item, duration, quantity, unitPrice)
  pcall(function()
    local id = C_Item.GetItemID(item)
    local dep = C_AuctionHouse.CalculateCommodityDeposit(id, duration, quantity) or deposit(id, duration, quantity)
    local devant, memePrix = devantDe(item, unitPrice, true)
    poser(id, quantity, dep, { unit = unitPrice, duration = duration, terme = terme(duration), deposit = dep, devant = devant, memePrix = memePrix })
  end)
end)

hooksecurefunc(C_AuctionHouse, "PostItem", function(item, duration, quantity, bid, buyout)
  pcall(function()
    local id = C_Item.GetItemID(item)
    local dep = deposit(id, duration, 1) * quantity -- objet non empilable : une annonce par objet
    local devant, memePrix = devantDe(item, buyout, false)
    poser(id, quantity, dep, { unit = buyout or bid, duration = duration, terme = terme(duration), deposit = dep, devant = devant, memePrix = memePrix }, true)
  end)
end)

-- Achat immédiat confirmé (rappel du socle, AzerothCommune#116) : marchandise ou objet à l'unité, au total payé. Le jeu a
-- répondu : un achat raté n'arrive pas ici.
if AzerothCommune.QuandAchatHV then
  AzerothCommune:QuandAchatHV(function(id, quantity, total, guid)
    if not total then return end -- devis manqué par le socle : la facture du courrier l'inscrira
    -- Un achat pour un ordre d'achat de la séance porte sa revente, son prix max et sa séance : il fait naître ou grossir le lot (objet,
    -- séance ; Negoce#102). Un achat lancé depuis la Surveillance est « pour soi » (soi = true) : jamais de revente, donc
    -- jamais de lot (Negoce#84).
    local revente, seance, soi, pm, qo
    if ns.ordreAchat then revente, seance, soi, pm, qo = ns.ordreAchat(id) end
    log("achat_hv", id, quantity, -total, { unit = total / math.max(1, quantity), who = guid, revente = revente, seance = seance, soi = soi,
      pm = pm, qo = qo })
  end)
end

---------------------------------------------------------------------------------------------------
-- Courriers : factures de l'HV (ventes), annonces revenues (expirées, annulées) et courrier entre mes persos.
local function idByName(name)
  if not name then return nil end
  for i = #(NegoceDB.ledger or {}), 1, -1 do -- d'abord ce qu'on a mis en vente
    local e = NegoceDB.ledger[i]
    if e.name == name and e.id then return e.id end
  end
  return lib.TrouverObjet(name) -- le nom d'un objet connu du socle (sans casse), à défaut celui d'une recette (son produit)
end

-- Le relevé de mes annonces (onglet « Ventes » de l'HV, Negoce#155, ADR 0008 de l'atelier) : la liste complète du jeu fait
-- foi. Chaque annonce ouverte du Journal y est relue (Lot.releverAnnonces) : une quantité qui a baissé est une vente, une
-- annonce disparue avant son terme aussi ; une ligne inconnue du Journal est une pose qu'il a ratée. Les lignes « vendu » ne
-- comptent plus (elles ne disaient qu'une fois une marchandise vendue en plusieurs fois : les lots fantômes du 13/12).
local annulees = {} -- { [identifiant] = true } : annulées dans cette session, que la liste peut encore montrer
local function scanOwned()
  local moi, q, vues, enRoute, vendues = UnitGUID("player"), {}, {}, 0, {}
  -- Les annulées des 3 derniers jours, lues au Journal : le jeu peut lister une annonce annulée bien après (vu le 13/12 :
  -- la Broigne en écailles annulée à 20:13, récupérée au courrier, encore dans la liste à 20:16 et après le /reload).
  for i = #NegoceDB.ledger, 1, -1 do
    local e = NegoceDB.ledger[i]
    if e.t < time() - 3 * 86400 then break end
    if e.kind == "retour_hv" and e.cause == "annule" and e.annonce then annulees[e.annonce] = true end
  end
  for i = 1, C_AuctionHouse.GetNumOwnedAuctions() do
    local a = C_AuctionHouse.GetOwnedAuctionInfo(i)
    local id = a and a.itemKey and a.itemKey.itemID
    -- Une ligne « vendu » vit jusqu'à ce que son or arrive au courrier (1 h, vu en jeu le 13/12) : d'ici là, l'or du perso
    -- n'est pas vérifié (enRoute : l'instant où le dernier or en route sera arrivé).
    if a and a.status == Enum.AuctionStatus.Sold and a.auctionID then vendues[a.auctionID] = true end
    if a and a.status == Enum.AuctionStatus.Sold then enRoute = math.max(enRoute, time() + (a.timeLeftSeconds or 3600)) end
    if id and a.status ~= Enum.AuctionStatus.Sold and not annulees[a.auctionID] then
      local n = a.quantity or 1
      q[id] = (q[id] or 0) + n
      -- buyoutAmount : le prix à l'unité (une marchandise à 1 pa 50 : 150, vu en jeu le 13/12)
      vues[a.auctionID] = { q = n, id = id, unit = tonumber(a.buyoutAmount or a.bidAmount), terme = time() + (a.timeLeftSeconds or 0) }
    end
  end
  -- Ce qui est vraiment en vente, par objet (q), et le détail de chaque annonce (a : la bascule compte celles en cours, #159).
  NegoceDB.owned = NegoceDB.owned or {}
  -- Une annonce absente que le relevé d'avant montrait, ou qui a sa ligne « vendu », est vendue (les autres : Lot.releverAnnonces).
  local dejaVues = vendues
  for k in pairs(NegoceDB.owned[moi] and NegoceDB.owned[moi].a or {}) do dejaVues[k] = true end
  NegoceDB.owned[moi] = { t = time(), q = q, a = vues, enRoute = enRoute }
  NegoceDB.ledger_sold = nil -- les lignes « vendu » déjà inscrites : plus tenues
  -- Une liste incomplète ferait prendre pour vendue une annonce pas encore chargée.
  if C_AuctionHouse.HasFullOwnedAuctionResults and not C_AuctionHouse.HasFullOwnedAuctionResults() then return end
  local miennes = {}
  for _, a in ipairs(select(2, ns.calculerLots()).annonces) do if a.who == moi then miennes[#miennes + 1] = a end end
  for _, o in ipairs(ns.Lot.releverAnnonces(miennes, vues, time(), moi, annulees, dejaVues)) do
    local kind, id, qty, money = o.kind, o.id, o.qty, o.money
    o.kind, o.id, o.qty, o.money, o.who = nil, nil, nil, nil, nil
    -- Une pose en attente de sa création : la liste peut la montrer avant l'évènement, qui l'inscrira avec son dépôt.
    -- Une annonce que le Journal a déjà posée (puis fermée : vendue, annulée) n'est jamais adoptée : le jeu sert parfois
    -- une liste plus vieille que la précédente (vu en jeu le 13/12 : une annonce vendue, adoptée la seconde d'après).
    local dejaPosee = false
    if kind == "mise_hv" then
      for i = #NegoceDB.ledger, 1, -1 do
        local e = NegoceDB.ledger[i]
        if e.t < time() - 3 * 86400 then break end
        if e.kind == "mise_hv" and e.annonce == o.annonce then dejaPosee = true break end
      end
    end
    if kind ~= "mise_hv" or (#poses == 0 and not dejaPosee) then log(kind, id, qty, money, o) end
  end
end

-- La facture d'une vente déjà inscrite au relevé de mes annonces : elle corrige ses montants (ceux du relevé sont calculés).
local function matchSale(id, name, qty)
  for i = #(NegoceDB.ledger or {}), 1, -1 do
    local e = NegoceDB.ledger[i]
    if e.kind == "vente_hv" and not e.mail and e.qty == qty and ((id and e.id == id) or e.name == name) then return e end
  end
end

-- Le courrier d'un achat HV (« Vente gagnée ») : l'achat est déjà inscrit au rappel du socle, on le marque seulement ;
-- sans achat connu (enchère gagnée, socle absent), le courrier l'inscrit.
local function matchBuy(id, name, qty)
  for i = #(NegoceDB.ledger or {}), 1, -1 do
    local e = NegoceDB.ledger[i]
    if e.kind == "achat_hv" and not e.mail and e.qty == qty and ((id and e.id == id) or e.name == name) then return e end
  end
end

-- L'expéditeur d'un courrier est-il l'un de mes persos relevés par le socle ? Le jeu donne le nom complet (Forever :
-- « Durgan Bourselourde », vu en jeu le 05/12), le prénom ou « Prénom-Royaume » : lib.MonPersonnage les reconnaît tous.
local function estAMoi(sender) return lib.MonPersonnage(sender) ~= nil end

-- Une lettre envoyée, confirmée par le jeu (rappel du socle, AzerothCommune#124) : inscrite si elle porte de l'or ou des objets.
-- Repris (Negoce#103, glossaire) : à un autre de mes persos, les objets d'un lot ouvert de l'expéditeur portent leur valeur à
-- l'unité, le moins cher du dernier scan (lib.Cours) net de la part de l'HV ; sans prix connu, rien (Lot.lua prend le prix payé).
lib:QuandLettreEnvoyee(function(pour, nom, objets, lettre)
  lettre = lettre or {}
  if (lettre.money or 0) == 0 and #(objets or {}) == 0 then return end
  local moi, enLot, notes = UnitGUID("player"), {}, {}
  if pour and pour ~= moi then
    for _, l in ipairs((ns.calculerLots())) do if l.reste > 0 and l.who == moi then enLot[l.id] = true end end
  end
  for i, o in ipairs(objets or {}) do
    local c = enLot[o.id] and lib.Cours(o.id)
    notes[i] = { id = o.id, count = o.count, valeur = c and c.min and math.floor(c.min * (1 - CUT)) or nil }
  end
  log("courrier_envoye", nil, nil, -(lettre.money or 0), { name = "Courrier → " .. tostring(nom), pour = pour, dest = nom,
    objets = notes, cod = lettre.cod, sujet = lettre.sujet })
end)

local function scanMail()
  NegoceDB.ledger_seen = NegoceDB.ledger_seen or {}
  local seen = NegoceDB.ledger_seen
  local rang = {}
  for i = 1, GetInboxNumItems() do
    local _, _, sender, subject, money, _, daysLeft, itemCount, _, wasReturned = GetInboxHeaderInfo(i)
    -- clé stable d'une session à l'autre : sujet, argent et heure d'expiration du courrier
    local key = ("%s|%.0f|%.0f"):format(subject or "", money or 0, math.floor((time() + (daysLeft or 0) * 86400) / 3600))
    -- courriers identiques (21 objets à l'unité achetés dans l'heure, 27/11/2026) : le n-ième garde un numéro
    -- ponytail: un identique arrivé après en avoir retiré d'autres dans la même heure peut passer inaperçu
    -- courrier d'un de mes persos : clé sans l'or (pris avant les objets, il change la clé de l'HV et doublerait la ligne)
    local perso = ("perso|%s|%s|%.0f"):format(sender or "", subject or "", math.floor((time() + (daysLeft or 0) * 86400) / 3600))
    rang[perso] = (rang[perso] or 0) + 1
    if rang[perso] > 1 then perso = perso .. "#" .. rang[perso] end
    rang[key] = (rang[key] or 0) + 1
    if rang[key] > 1 then key = key .. "#" .. rang[key] end
    if subject and not seen[key] then
      local kind, name, _, bid, _, dep, cut, _, _, _, count = GetInboxInvoiceInfo(i)
      -- facture à 0 : l'or a été pris, elle a déjà été comptée avec son argent (sa clé a changé depuis, #7)
      if kind == "seller" and (money or 0) > 0 then
        seen[key] = time()
        local id = idByName(name)
        local e = matchSale(id, name, count or 1)
        -- Une facture n'inscrit jamais de vente (Negoce#155) : c'est le relevé de mes annonces qui les dit ; des factures
        -- identiques se confondaient (même sujet, même or, même heure), et une vente passait pour déjà vue.
        if e then e.money, e.gross, e.cut, e.deposit, e.mail = money or 0, bid, cut, dep, true; ns.journalChange() end
      elseif kind == "buyer" and (bid or 0) > 0 then
        seen[key] = time()
        local id, qty = idByName(name), count or 1
        local e = matchBuy(id, name, qty)
        if e then e.mail = true
        else log("achat_hv", id, qty, -bid, { name = name, unit = bid / math.max(1, qty), mail = true }) end
      elseif not kind and not wasReturned and estAMoi(sender) then
        -- ponytail: une lettre retournée (envoyée par moi, revenue) n'est pas comptée : son envoi reste au Journal
        if not seen[perso] and ((money or 0) > 0 or (itemCount or 0) > 0) then
          seen[perso], seen[key] = time(), time()
          local objets = {}
          for a = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
            local _, id, _, n = GetInboxItem(i, a)
            if id then objets[#objets + 1] = { id = id, count = n or 1 } end
          end
          log("courrier_recu", nil, nil, money or 0, { name = "Courrier de " .. sender, de = sender, objets = objets, sujet = subject })
        end
      -- Une lettre de retour de l'HV n'inscrit rien (Negoce#156) : une annulation l'est au geste, et le sort d'une annonce
      -- expirée est tranché par ce que le perso a en main à la boîte ouverte (Lot.lireLaBoite), pas par le sujet d'une lettre.
      end
    end
  end
  for k, t in pairs(seen) do if time() - t > 40 * 86400 then seen[k] = nil end end -- un courrier vit 30 jours
end

local f = CreateFrame("Frame")
f:RegisterEvent("MAIL_INBOX_UPDATE")
f:RegisterEvent("OWNED_AUCTIONS_UPDATED")
for _, e in ipairs({ "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_POST_ERROR", "AUCTION_HOUSE_POST_WARNING", "AUCTION_HOUSE_CLOSED",
  "AUCTION_HOUSE_SHOW", "AUCTION_CANCELED" }) do
  f:RegisterEvent(e)
end
-- L'annonce annulée : un retour inscrit au geste, pour son reste ; elle ne sera pas prise pour vendue au relevé suivant.
-- L'identifiant vient de l'appel (C_AuctionHouse.CancelAuction), la confirmation de AUCTION_CANCELED : son argument n'est pas
-- l'identifiant (110 pour une annulation, vu en jeu le 13/12 : sans doute l'HV), et l'évènement arrive aussi sans annulation
-- de notre part. Un AUCTION_CANCELED sans appel juste avant n'inscrit donc rien : le relevé dira le sort de l'annonce.
local enAnnulation -- { id, t } : l'appel en attente de sa confirmation
hooksecurefunc(C_AuctionHouse, "CancelAuction", function(annonce) enAnnulation = { id = annonce, t = GetTime() } end)
local function annuler(annonce)
  if not annonce then return end
  annulees[annonce] = true
  -- elle sort du relevé de mes annonces aussitôt (onglet Annonces) : la liste du jeu peut la garder longtemps (vu en jeu le
  -- 13/12 : la Broigne en écailles annulée, récupérée au courrier, toujours en vente)
  local vu = NegoceDB.owned and NegoceDB.owned[UnitGUID("player")]
  if vu and vu.a and vu.a[annonce] then
    local a = vu.a[annonce]
    vu.a[annonce] = nil
    if vu.q and vu.q[a.id] then vu.q[a.id] = math.max(0, vu.q[a.id] - (a.q or 0)) end
  end
  if ns.rafraichirMarchand then ns.rafraichirMarchand() end
  for _, a in ipairs(select(2, ns.calculerLots()).annonces) do
    if a.annonce == annonce then log("retour_hv", a.id, a.reste, 0, { annonce = annonce, cause = "annule" }) end
  end
end
f:SetScript("OnEvent", function(_, event, a1, a2)
  if event == "AUCTION_HOUSE_AUCTION_CREATED" then
    oublierEntamees()
    local p = poses[1]
    if p and p.parUnite then -- une annonce par objet : une unité, sa part du dépôt
      local extra = {}
      for k, v in pairs(p.extra) do extra[k] = v end
      extra.annonce, extra.deposit = a1, (p.extra.deposit or 0) / p.qty
      log("mise_hv", p.id, 1, p.money / p.qty, extra)
      p.attendues, p.entamee = p.attendues - 1, GetTime()
      if p.attendues <= 0 then table.remove(poses, 1) end
    elseif p then
      table.remove(poses, 1)
      p.extra.annonce = a1 -- l'identifiant de l'annonce créée (#65)
      log("mise_hv", p.id, p.qty, p.money, p.extra)
    end
  elseif event == "AUCTION_CANCELED" then
    local e = enAnnulation
    enAnnulation = nil
    local ok, err = pcall(annuler, e and GetTime() - e.t < 10 and e.id or nil)
    NegoceDB.errors.ledger_annule = (not ok) and tostring(err) or nil
  elseif event == "AUCTION_HOUSE_POST_ERROR" then table.remove(poses, 1)
  elseif event == "AUCTION_HOUSE_POST_WARNING" then
    if poses[#poses] then poses[#poses].aConfirmer = true end
  elseif event == "AUCTION_HOUSE_CLOSED" then poses = {}
  elseif event == "AUCTION_HOUSE_SHOW" then -- l'onglet Ventes sans l'ouvrir : sa réponse arrive en OWNED_AUCTIONS_UPDATED
    pcall(C_AuctionHouse.QueryOwnedAuctions, {})
  elseif event == "OWNED_AUCTIONS_UPDATED" then
    local ok, err = pcall(scanOwned)
    NegoceDB.errors.ledger_owned = (not ok) and tostring(err) or nil
    if ns.rafraichirMarchand then ns.rafraichirMarchand() end -- une vente inscrite sort son lot de Vendre aussitôt
  else
    local ok, err = pcall(scanMail)
    NegoceDB.errors.ledger_mail = (not ok) and tostring(err) or nil
  end
end)

---------------------------------------------------------------------------------------------------
-- Fabrications : le coût de revient remonte sur l'objet fabriqué (Negoce#16, CONTEXT.md).
-- Stock à coût connu, recalculé en rejouant le Journal (rien de sauvegardé) : achats et fabrications l'alimentent, ventes
-- et consommations y puisent au coût moyen. ponytail: moyenne et dérive (courrier, échange) assumées, voir CONTEXT.md.
local function knownStock()
  local st = {}
  for _, e in ipairs(NegoceDB.ledger or {}) do
    if e.id and e.qty then
      local s = st[e.id] or { qty = 0, cost = 0 }
      st[e.id] = s
      if e.kind == "achat_marchand" or e.kind == "achat_hv" or e.kind == "fabrication" then
        s.qty, s.cost = s.qty + e.qty, s.cost - (e.money or 0)
      elseif (e.kind == "vente_hv" or e.kind == "vente_marchand" or e.kind == "consommation") and s.qty > 0 then
        local take = math.min(e.qty, s.qty)
        s.qty, s.cost = s.qty - take, s.cost - s.cost * take / s.qty
      end
    end
  end
  return st
end

-- Les lots et le compte (Lot.lua, ADR 0006 de l'atelier de l'auteur) : l'arrêté enregistré, sinon le premier, puis le Journal, rejoués
-- à chaque appel (rien de calculé n'est gardé). Rend lots, compte (voir Lot.lua).
-- Rejouer le Journal (5 000 opérations) coûte ~10 ms et le mode marchand le demandait plusieurs fois à chaque
-- rafraîchissement, donc à chaque clic d'achat et chaque réponse de recherche (scénario negoce-boutons-achat, 13/12 :
-- 38 ms par rafraîchissement, un accroc de ~77 ms par réponse). Gardé tant que le Journal et l'arrêté sont les mêmes :
-- même table, même longueur, aucune opération corrigée (ns.journalChange, appelé par log() et les corrections en place).
-- ponytail: une opération du Journal modifiée en place ailleurs sans ns.journalChange() garderait un résultat périmé.
local version, memo = 0, {}
function ns.journalChange() version = version + 1 end
function ns.calculerLots()
  local a, j = NegoceDB.arrete or ns.Lot.PREMIER, NegoceDB.ledger or {}
  if memo.a ~= a or memo.j ~= j or memo.n ~= #j or memo.v ~= version then
    memo.a, memo.j, memo.n, memo.v = a, j, #j, version
    memo.lots, memo.compte, memo.arrete = ns.Lot.calculer(a, j)
  end
  return memo.lots, memo.compte, memo.arrete
end

-- Une fabrication : qty × l'objet id, à partir des composants consommés { { id, qty }, … }. Chaque composant puise
-- d'abord dans son stock à coût connu ; le reste est utilisé par nous, au prix d'achat de la lib à cet instant.
function ns.ledgerCraft(id, qty, reagents)
  local st, total = knownStock(), 0
  for _, r in ipairs(reagents) do
    local s = st[r.id] or { qty = 0, cost = 0 }
    local take = math.min(r.qty, s.qty)
    local value = take > 0 and math.floor(s.cost * take / s.qty + 0.5) or 0
    local own, extra = r.qty - take, { craft = id }
    if own > 0 then
      local p = lib.PrixAchat(r.id, own)
      extra.own, extra.ownValue, extra.noPrice = own, math.floor((p or 0) + 0.5), p == nil or nil
      value = value + extra.ownValue
    end
    log("consommation", r.id, r.qty, value, extra)
    total = total + value
  end
  log("fabrication", id, qty, -total, { unit = qty > 0 and total / qty or nil })
end

-- En jeu : le sort de la recette réussi (UNIT_SPELLCAST_SUCCEEDED), puis la quantité réellement faite
-- (TRADE_SKILL_ITEM_CRAFTED_RESULT, qui peut arriver juste avant) ; composants : la recette de la base des recettes du
-- socle (clé : le sort), une fois par fabrication. Même schéma que Mastercraft (écrit pour Forever). Rien d'autre ici :
-- tout est dans ledgerCraft.
local pending, early
local function finish()
  local p = pending
  pending = nil
  if not p then return end
  local reagents = {}
  for _, rg in ipairs(p.recipe.reagents or {}) do
    if rg.id and (rg.qty or 0) > 0 then reagents[#reagents + 1] = { id = rg.id, qty = rg.qty } end
  end
  ns.ledgerCraft(p.recipe.output, p.made or p.recipe.made_min or 1, reagents)
end
local craftFrame = CreateFrame("Frame")
craftFrame:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
pcall(craftFrame.RegisterEvent, craftFrame, "TRADE_SKILL_ITEM_CRAFTED_RESULT")
craftFrame:SetScript("OnEvent", function(_, event, a1, _, spellID)
  local ok, err = pcall(function()
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
      if a1 ~= "player" or type(spellID) ~= "number" then return end
      -- ponytail: le socle garde sa base des recettes (AzerothCommune#129) : une lecture de table à chaque sort ; seul le premier
      -- sort après un relevé qui la change (fenêtre de métier, maître) la refait. Une question par clé, si ça se voit en combat.
      local base = lib.BaseDesRecettes()
      local r = base and base[spellID] -- lecture seule (ADR 0005)
      if not (r and r.output and r.reagents and #r.reagents > 0) then return end
      finish()
      local p = { recipe = r }
      if early and early.id == r.output and GetTime() - early.at < 1 then p.made = early.qty end
      pending, early = p, nil
      C_Timer.After(1.5, function() if pending == p then finish() end end)
    elseif type(a1) == "table" and type(a1.itemID) == "number" and (tonumber(a1.quantity) or 0) > 0 then
      if pending and pending.recipe.output == a1.itemID then pending.made = (pending.made or 0) + a1.quantity
      else early = { id = a1.itemID, qty = a1.quantity, at = GetTime() } end
    end
  end)
  if not ok then NegoceDB.errors.ledger_craft = tostring(err) end
end)

---------------------------------------------------------------------------------------------------
-- Bilan par objet : ce qui est entré et sorti, ce qui est encore en vente.
function ns.ledgerSummary(days)
  local since = days and (time() - days * 86400) or 0
  local by, total = {}, 0
  for _, e in ipairs(NegoceDB.ledger or {}) do
    if e.t >= since and (e.kind == "courrier_envoye" or e.kind == "courrier_recu") then
      total = total + (e.money or 0) -- le courrier : dans le total de la bourse, pas une ligne d'objet
    elseif e.t >= since then
      local key = e.id or e.name or "?"
      local s = by[key] or { key = key, id = e.id, name = e.name, money = 0, bought = 0, spent = 0, sold = 0, earned = 0,
        posted = 0, back = 0, deposits = 0, refunds = 0, postings = 0, sales = 0, made = 0, craftCost = 0, used = 0, own = 0, last = 0 }
      s.money, s.last = s.money + (e.money or 0), math.max(s.last, e.t)
      if e.kind == "achat_marchand" or e.kind == "achat_hv" then s.bought, s.spent = s.bought + e.qty, s.spent - e.money
      elseif e.kind == "vente_hv" or e.kind == "vente_marchand" then
        s.sold, s.earned, s.sales = s.sold + e.qty, s.earned + e.money, s.sales + 1
        if e.kind == "vente_hv" then s.refunds = s.refunds + (e.deposit or 0) end
      elseif e.kind == "mise_hv" then s.posted, s.deposits, s.postings = s.posted + e.qty, s.deposits - e.money, s.postings + 1
      elseif e.kind == "retour_hv" then s.back = s.back + e.qty
      elseif e.kind == "fabrication" then s.made, s.craftCost = s.made + e.qty, s.craftCost - e.money
      elseif e.kind == "consommation" then s.used, s.own = s.used + e.qty, s.own + (e.ownValue or 0) end
      by[key] = s
      total = total + (e.money or 0)
    end
  end
  local list = {}
  for _, s in pairs(by) do
    s.onSale = math.max(0, s.posted - s.back - s.sold) -- grossier : les ventes au marchand comptent aussi
    s.lost = math.max(0, s.deposits - s.refunds) -- dépôts perdus : versés à la mise en vente, pas rendus par une vente
    s.cost = s.spent + s.craftCost -- achats et coût de revient des fabrications
    list[#list + 1] = s
  end
  table.sort(list, function(a, b) return a.last > b.last end)
  return list, total
end

-- Tracé d'un objet (CONTEXT.md) : toutes ses opérations dans l'ordre, sur tout son historique quelle que soit la période
-- choisie, et son bilan (ledgerSummary sans période). key : celle de ledgerSummary (id, sinon nom).
function ns.ledgerTrace(key)
  local entries = {}
  for _, e in ipairs(NegoceDB.ledger or {}) do
    if (e.id or e.name or "?") == key then entries[#entries + 1] = e end
  end
  for _, s in ipairs((ns.ledgerSummary())) do
    if s.key == key then return entries, s end
  end
  return entries
end

local frame, byItem, ops
local PERIODS = { { 1, "24 h" }, { 7, "7 jours" }, { 30, "30 jours" }, { nil, "tout" } }
local KIND = { achat_marchand = "Achat marchand", vente_marchand = "Vente marchand", mise_hv = "Mise en vente",
  achat_hv = "Achat HV", vente_hv = "Vente HV", retour_hv = "Retour HV", fabrication = "Fabrication", consommation = "Consommation",
  courrier_envoye = "Courrier envoyé", courrier_recu = "Courrier reçu",
  apport = "Apport à la mise", annonce_finie = "À lire au courrier", constat = "Constat" }
-- Les constats d'une période (glossaire : la mesure de la divergence) : unités apparues et sorties, nombre de constats, et
-- le total des constats d'or (signé).
function ns.constats(days)
  local since, plus, moins, n, argent = days and (time() - days * 86400) or 0, 0, 0, 0, 0
  for _, e in ipairs(NegoceDB.ledger or {}) do
    if e.kind == "constat" and e.t >= since then
      n = n + 1
      if not e.id then argent = argent + (e.money or 0)
      elseif (e.qty or 0) > 0 then plus = plus + e.qty else moins = moins - (e.qty or 0) end
    end
  end
  return plus, moins, n, argent
end
local function date(t) return t and t > 0 and _G.date("%d/%m %H:%M", t) or "–" end
local function itemName(e) return e.id and (C_Item.GetItemNameByID(e.id) or e.name) or e.name or "" end
local function itemText(_, e) return e.id and ns.nomObjet(e.id) or (e.name or "?") end
local function itemIcon(e) return e.id and C_Item.GetItemIconByID(e.id) or 134400 end
local function count(v) return (v and v > 0) and tostring(v) or "|cff666666–|r" end
local function avg(total, n) if n and n > 0 then return total / n end end

local BY_ITEM = {
  { key = "item", title = "Objet", w = 170, asc = true, extensible = true, get = itemName, fmt = itemText, icon = itemIcon,
    tip = "Clic sur une ligne : le tracé de l'objet, sur tout son historique." },
  { key = "bought", title = "Acheté", w = 46, align = "RIGHT", get = function(s) return s.bought end, fmt = count },
  { key = "buyAvg", title = "Prix moy.", w = 60, align = "RIGHT", get = function(s) return avg(s.spent, s.bought) end,
    fmt = lib.ArgentCourt, tip = "Prix d'achat moyen à l'unité." },
  { key = "made", title = "Fabr.", w = 40, align = "RIGHT", get = function(s) return s.made end, fmt = count,
    tip = "Fabriqué : son coût de revient est la valeur des composants consommés." },
  { key = "sold", title = "Vendu", w = 46, align = "RIGHT", get = function(s) return s.sold end, fmt = count },
  { key = "sellAvg", title = "Prix moy.", w = 60, align = "RIGHT", get = function(s) return avg(s.earned, s.sold) end,
    fmt = lib.ArgentCourt, tip = "Encaissé en moyenne par unité vendue (part de l'HV déduite, dépôt rendu compris)." },
  { key = "deposits", title = "Dépôts", w = 56, align = "RIGHT", get = function(s) return s.deposits end, fmt = lib.ArgentCourt,
    tip = "Dépôts versés à la mise en vente (rendus si l'objet se vend)." },
  { key = "onSale", title = "En vente", w = 50, align = "RIGHT", get = function(s) return s.onSale end, fmt = count,
    tip = "Estimation : mis en vente − revenus − vendus." },
  { key = "money", title = "Bilan", w = 70, align = "RIGHT", get = function(s) return s.money end, fmt = lib.ArgentSigne,
    tip = "Tout ce qui est entré moins tout ce qui est sorti pour cet objet." },
  { key = "yield", title = "Rend.", w = 46, align = "RIGHT", get = function(s) return s.cost > 0 and s.money / s.cost or nil end,
    fmt = function(v) return v and ((v >= 0 and "|cff59cc73" or "|cffe64d4d") .. ("%+d %%|r"):format(math.floor(v * 100 + 0.5))) or "–" end,
    tip = "Bilan rapporté au coût : achats et coût de revient des fabrications." },
  { key = "last", title = "Dernière", w = 74, align = "RIGHT", get = function(s) return s.last end, fmt = date },
}

local OPS = {
  { key = "t", title = "Date", w = 74, get = function(e) return e.t end, fmt = date },
  { key = "who", title = "Perso", w = 90, asc = true, get = function(e) return ns.nomDuPerso(e.who) end,
    fmt = function(v) return v end },
  { key = "kind", title = "Opération", w = 96, asc = true, get = function(e)
      return (KIND[e.kind] or e.kind) .. (e.soi and " (pour soi)" or "") .. (e.kind == "constat" and (not e.id and " : or" or (e.qty or 0) > 0 and " : apparu" or " : sorti") or "")
    end,
    fmt = function(v, e) return (e.money or 0) >= 0 and v or ("|cffcccccc" .. v .. "|r") end },
  { key = "item", title = "Objet", w = 170, asc = true, extensible = true, get = itemName, fmt = itemText,
    icon = itemIcon },
  { key = "qty", title = "Qté", w = 40, align = "RIGHT", get = function(e) return e.qty end },
  { key = "unit", title = "Prix/u", w = 60, align = "RIGHT",
    get = function(e) return (e.qty or 0) > 0 and math.abs(e.money or 0) / e.qty or nil end, fmt = lib.ArgentCourt },
  { key = "money", title = "Montant", w = 70, align = "RIGHT", get = function(e) return e.money end, fmt = lib.ArgentSigne },
  { key = "src", title = "", w = 96, get = function(e)
      if e.kind == "vente_hv" then return e.mail and "facture" or "estimé" end
      if e.kind == "consommation" and e.own then return e.noPrice and "sans prix" or ("utilisé par nous" .. (e.own < e.qty and " (part)" or "")) end
    end,
    fmt = function(v) return v and ("|cff999999" .. v .. "|r") or "" end,
    tip = "Vente HV : « estimé » tant que la facture du courrier n'a pas confirmé le montant. Consommation : « utilisé par nous » "
      .. "= récolté, ramassé ou reçu, compté au prix d'achat du moment ; « sans prix » = ni marchand ni HV, compté 0." },
}

local function refresh()
  if not (frame and frame:IsShown()) then return end
  local days = PERIODS[frame.period][1]
  local list, total = ns.ledgerSummary(days)
  local since, entries = days and (time() - days * 86400) or 0, {}
  for _, e in ipairs(NegoceDB.ledger or {}) do if e.t >= since then entries[#entries + 1] = e end end
  local plus, moins, _, argent = ns.constats(days)
  frame.status:SetText(("Bilan sur %s : %s — %d objet(s), %d opération(s) — constats : %d apparu(s), %d sorti(s), or %s"):format(
    PERIODS[frame.period][2], lib.ArgentSigne(total), #list, #entries, plus, moins, lib.ArgentSigne(argent)))
  if frame.view == 3 then -- tracé : tout l'historique de l'objet, la période ne compte pas
    local s
    entries, s = ns.ledgerTrace(frame.trace)
    s = s or { cost = 0, lost = 0, earned = 0, money = 0, postings = 0, sales = 0 }
    frame.status:SetText(("%s, tout l'historique — coût %s · dépôts perdus %s · encaissé %s · bilan %s · %d mise(s) en vente pour %d vente(s)")
      :format(s.id and ns.nomObjet(s.id) or (s.name or "?"), lib.ArgentCourt(s.cost), lib.ArgentCourt(s.lost),
        lib.ArgentCourt(s.earned), lib.ArgentSigne(s.money), s.postings, s.sales))
  end
  byItem:SetShown(frame.view == 1)
  ops:SetShown(frame.view ~= 1)
  if frame.view == 1 then byItem:SetData(list) else ops:SetData(entries) end
  -- Le tracé d'un objet (vue 3) n'est ni l'une ni l'autre vue : aucun onglet du haut choisi, un clic y ramène.
  if frame.view == 3 then for _, t in ipairs(frame.vues.Tabs) do PanelTemplates_DeselectTab(t) end
  else PanelTemplates_SetTab(frame.vues, frame.view) end
end

local function build()
  frame = lib.Fenetre("NegoceLedgerFrame", "Journal", 600, 300) -- 300 : le tableau défile
  frame.period, frame.view = 2, 1
  -- La période : un menu déroulant, la période choisie écrite dessus (skill ui-addon).
  local period = CreateFrame("DropdownButton", nil, frame, "WowStyle1DropdownTemplate")
  period:SetWidth(110)
  period:SetPoint("TOPLEFT", 14, -38)
  period:SetupMenu(function(_, root)
    for i, p in ipairs(PERIODS) do
      root:CreateRadio(p[2], function(k) return frame.period == k end, function(k) frame.period = k; refresh() end, i)
    end
  end)
  -- Les deux vues : des onglets en haut, après la période.
  frame.vues = CreateFrame("Frame", nil, frame)
  frame.vues:SetAllPoints()
  frame.vues.Tabs = {}
  for i, label in ipairs({ "Par objet", "Opérations" }) do
    local t = CreateFrame("Button", nil, frame.vues, "PanelTopTabButtonTemplate")
    t:SetID(i)
    t:SetText(label)
    t:SetScript("OnClick", function() frame.view = i; refresh() end)
    frame.vues.Tabs[i] = t
  end
  frame.vues.Tabs[1]:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", 140, -66)
  PanelTemplates_SetNumTabs(frame.vues, 2) -- (accroche le 2e à droite du 1er)
  local w1, w2
  byItem, w1 = lib.Tableau(frame, BY_ITEM, { store = NegoceDB.sort, name = "journal_objets", sort = "money", top = 70,
    onClick = function(s) frame.trace, frame.view = s.key, 3; refresh() end }) -- clic : le tracé de l'objet
  ops, w2 = lib.Tableau(frame, OPS, { store = NegoceDB.sort, name = "journal_ops", sort = "t", top = 70 })
  frame:SetWidth(math.max(w1, w2) + 50)
  frame.status = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  frame.status:SetPoint("BOTTOMLEFT", 14, 10)
  frame.status:SetPoint("BOTTOMRIGHT", -26, 10) -- pas sous la poignée
  frame.status:SetJustifyH("LEFT")
  frame:SetScript("OnShow", refresh)
end

function ns.toggleLedgerWindow()
  if not frame then build() end
  frame:SetShown(not frame:IsShown())
end
