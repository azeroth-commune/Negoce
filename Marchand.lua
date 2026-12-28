-- Négoce, mode marchand (CONTEXT.md) : sur le perso de négoce seulement, à l'HV, les ordres de la séance (onglet Vendre :
-- les lots puis le hors lot, un seul tableau ; onglet Acheter : les ordres du barème, Negoce#129) dans une fenêtre du socle
-- collée à droite de l'HV, ouverte et fermée avec elle.
-- Ailleurs, la même fenêtre ne montre que l'onglet Acheter, réduit à la Surveillance (Surveillance.lua), qui suit aussi les ordres sur le perso de négoce.
-- Les ordres de vente (Negoce#114) : le conseil de chaque lot en cours et de ce que le perso a hors lot (Conseils.lua).
-- Les ordres d'achat (Negoce#113) sont tirés en jeu du barème (Donnees.lua) et du scan du socle par Ordres.lua ; la séance
-- commence à l'ouverture de l'HV par le perso de négoce quand la précédente a plus de 4 h (son identifiant : l'heure de
-- début). Le prix max, la revente et la séance de l'ordre sont ceux du lot qu'il fait naître : notés sur chaque achat au Journal.
-- Chaque ordre a son bouton, qui joue l'ordre en un clic au bon prix ; un clic = un seul appel du jeu (règle « le joueur
-- clique » : ni envoi en chaîne, ni minuteur qui pose ou achète). Vente (#42) : PostCommodity ou PostItem (ou sa
-- confirmation demandée par le jeu), en 24 h. Achat : PlaceBid au prix d'achat immédiat pour un objet à l'unité (#48) ;
-- StartCommoditiesPurchase puis, au devis, ConfirmCommoditiesPurchase pour une marchandise (#49).
-- Le Journal inscrit les achats au rappel d'achat confirmé du socle (QuandAchatHV), pas à ces appels.
-- Perso de négoce : /negoce marchand, ou la case de la page Négoce des options ; par perso (GUID), gardé dans NegoceDB :
--   NegoceDB.marchand[GUID] = { actif = true, seance = l'heure de début de la séance en cours }
--   (les ordres d'achat se recalculent à chaque fois : achats(), du barème, du scan et des lots du Journal)
local _, ns = ...
local lib = AzerothCommune

local function perso(creer)
  NegoceDB.marchand = NegoceDB.marchand or {}
  local g = UnitGUID("player")
  if creer and not NegoceDB.marchand[g] then NegoceDB.marchand[g] = {} end
  return NegoceDB.marchand[g]
end
local function actif() local p = perso() return p and p.actif or false end
-- Le barème (ADR 0007 : Negoce_Donnees, sinon Donnees.lua de l'atelier de l'auteur) et sa règle ; {} sans barème.
local function bareme() local b = NegoceDonnees and NegoceDonnees.bareme return b or {}, b and b.regle end
-- Une donnée de Donnees.lua (écrit par l'atelier de l'auteur seulement : les autres joueurs ne l'ont pas), ou nil.
local function donnee(cle, id) local t = NegoceDonnees and NegoceDonnees[cle] return t and t[id] end
-- Ce qui reste à acheter d'un ordre (Negoce#102) : sa quantité moins les achats confirmés de cet objet pour sa séance, lus au
-- Journal (un /reload ne perd rien, un clic dont l'achat ne passe pas ne compte pas) ; ceux que
-- le jeu a confirmés pendant la session et que le Journal n'a pas inscrits (socle passé à côté : HV fermée, devis manqué)
-- comptent aussi, au plus grand des deux. o.reste : recalculé à chaque appel, jamais lu ailleurs comme une vérité.
-- ponytail: un achat confirmé que le socle n'a pas inscrit est oublié au /reload : ses unités redeviennent à acheter (au
-- plus la quantité de l'ordre) ; une trace en SavedVariables si ça arrive en jeu.
local comptes = {} -- "séance:id" → quantité confirmée par le jeu depuis le chargement
-- "séance:id" → la quantité de l'ordre au premier clic (13/12) : figée comme son prix max, notée au Journal (qo) avec
-- l'achat, puis tenue par le lot (qteOrdre) ; d'ici là, elle borne l'ordre (Ordres.lua, figees).
local figees = {}
local achats -- plus bas : les ordres d'achat de la séance (Ordres.lua)
local cache -- leur dernier calcul, oublié à chaque événement, rafraîchissement ou achat compté
local DUREE_SEANCE = 4 * 3600 -- une ouverture de l'HV plus de 4 h après le début de la séance en commence une autre
-- Achats envoyés au jeu (PlaceBid, ou Confirmer d'une marchandise) : comptés quand le jeu les confirme, même après une erreur
-- étrangère ou la fermeture de l'HV ; d'ici là (60 s au plus), retirés de ce qui reste à acheter.
local envoyes = {} -- auctionID, ou "marchandise" → { o, q, t, cle = "séance:id" d'un ordre d'achat, lu = le Journal l'a vu }
local soiCompte = {} -- id → GetTime() : achat pour soi compté par nous avant que le Journal ne l'ait lu
-- La revente et la séance de l'ordre d'achat encore valable de cet objet (le Journal les note sur l'achat confirmé :
-- glossaire, lot), ou nil : pas d'ordre, ou expiré. Un achat envoyé depuis la Surveillance : nil, nil, true
-- (achat pour soi, jamais de lot, même avec un ordre valable du même objet).
-- Le rappel du socle (le Journal) et notre compter() entendent le même événement, dans un ordre qu'on ne choisit pas :
-- l'achat pour soi est lu dans envoyes, ou, déjà compté, dans soiCompte (lu une fois).
function ns.ordreAchat(id)
  for _, e in pairs(envoyes) do
    if e.o.soi and e.o.id == id and GetTime() - e.t < 60 then e.lu = true; return nil, nil, true end
  end
  local t = soiCompte[id]
  soiCompte[id] = nil
  if t and GetTime() - t < 60 then return nil, nil, true end
  cache = nil
  for _, o in ipairs(achats()) do
    if o.id == id then return o.revente, perso().seance, nil, o.prixMax, figees[perso().seance .. ":" .. id] end
  end
end
-- Les lots en cours (onglet Vendre, Negoce#57, #129), calculés par Lot.lua à chaque rafraîchissement ; le même objet Lua d'une
-- fois à l'autre pour un même lot (la pose en attente le reconnaît), avec ce qu'un ordre de vente porte : plancher = la
-- revente, reste = ce qui reste du lot. ponytail: le Journal (5 000 opérations au plus) rejoué à chaque fois, sans cache.
-- Où est le reste d'un lot
-- (sacs, en vente, courrier) : l'état du jeu le dit, jamais le Journal (ADR 0006).
-- Ce qui reste à poser d'un lot ôte nos annonces déjà en vente (sinon on se couperait soi-même : un patron posé, le second
-- proposé en dessous) : celles de la dernière recherche de l'HV, sinon celles du dernier relevé de l'onglet Ventes ; elles
-- se partagent entre les lots de l'objet, le plus ancien d'abord. ponytail: nos annonces d'un objet sont toutes prises pour
-- celles de ses lots (une annonce hors lot du même objet réduit aussi ce qui reste à poser).
-- La dernière réponse de l'HV : gardée à sa fermeture (rouverte, les prix sont là tout de suite, puis remplacés par les
-- recherches relancées) ; oubliée à l'ouverture si elle a plus de GARDE secondes.
-- ponytail: en mémoire seulement (perdue au /reload) ; dans NegoceDB si le /reload gêne.
local marche = {} -- id → { bas, aMoi, marchandise, annonces, t = GetTime() de la réponse }
local GARDE = 600
-- Le moins cher lu dans la liste groupée (lireListe) : une seule requête pour tous nos objets, bien avant la recherche de
-- chacun (~0,8 s l'une, 20 à 56 s la file, mesuré le 25/12). Il s'affiche tout de suite ; la réponse gardée d'un prix qui a
-- changé est périmée (marche[id].perime) : poser ou acheter attend le détail.
local apercu = {} -- id → le moins cher de la liste, jusqu'à la recherche de l'objet
local function basHV(id)
  local m = marche[id]
  if m and not m.perime then return m.bas end
  return apercu[id] or m and m.bas
end
-- Le prix du moment pour la carte des prix : toute une pile, sinon le moins cher de la liste.
local function prixCarte(id)
  local m = marche[id]
  if not (m and not m.perime and m.annonces) then return basHV(id) end
  return ns.prixPile(id, function(k) local a = m.annonces[k] if a then return a.prix, a.q end end)
end
local function aNous(m) -- nos unités dans une réponse de recherche
  local n = 0
  for _, a in ipairs(m.annonces or {}) do n = n + (a.miens or (a.aMoi and a.q) or 0) end
  return n
end
local function enVente(id)
  if marche[id] then return aNous(marche[id]) end
  local vu = NegoceDB.owned and NegoceDB.owned[UnitGUID("player")]
  return vu and vu.q and vu.q[id] or 0
end
ns.enVente = enVente
-- Un objet vendu à l'unité (un patron) : pas plus d'exemplaires en vente à la fois que ce qui en part pendant la durée
-- d'une annonce (24 h, le débit par jour du barème, sinon de Donnees.lua), au moins un ; sans débit connu, un seul. Une
-- marchandise : pas de borne. Connu après la recherche de l'objet (marche[id].marchandise).
-- ponytail: le débit des objets à l'unité est une borne haute (annonces longues disparues) : la borne est large.
function ns.enVenteMax(id)
  local l = (bareme())[id]
  local d = l and l.d or donnee("debit", id) or 0
  return math.max(1, math.floor(d))
end
-- Les lots ouverts de ce perso (Lot.lua, rejoué du Journal à chaque appel), du plus ancien au plus récent.
local function lotsOuverts()
  local moi, t = UnitGUID("player"), {}
  for _, l in ipairs((ns.calculerLots())) do if l.reste > 0 and l.who == moi then t[#t + 1] = l end end
  return t
end
-- Les ordres d'achat de la séance (Negoce#113) : Ordres.lua sur le barème (NegoceDonnees.bareme), le scan du socle
-- (lib.Cours), les lots de ce perso, la mise, les cases libres et nos annonces ; un même objet Lua par objet d'une fois à
-- l'autre (l'achat en attente le reconnaît). o.qte = déjà acheté à la séance + o.reste (à acheter maintenant).
-- ponytail: cases libres = emplacements vides des sacs 0 à 4, sacs spéciaux (carquois…) compris.
local ordresVus = {}
local function pile(id) return C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(id) or 1 end
local function libres()
  if not C_Container.GetContainerNumSlots then return nil end
  local n = 0
  for bag = 0, NUM_BAG_SLOTS or 4 do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      if not C_Container.GetContainerItemInfo(bag, slot) then n = n + 1 end
    end
  end
  return n
end
-- Ce qui est en vente (Negoce#137) : la réponse de la recherche de la séance l'emporte sur le scan complet du socle (pris à
-- l'ouverture de l'HV) : une annonce partie avant le clic libère la mise au candidat suivant. Le moins cher et les paliers
-- de la réponse, hors nos annonces ; la quantité en vente du scan reste pour l'afflux et le stock (celle d'une marchandise
-- n'est lue que sur les résultats chargés : une borne basse).
local scan = setmetatable({}, { __index = function(_, id)
  local c, m = lib.Cours(id), marche[id]
  if not m or m.perime then return c end
  local tiers, qty = {}, 0
  for _, x in ipairs(m.annonces) do
    local q = m.marchandise and x.q - (x.miens or 0) or (not x.aMoi and x.q or 0)
    if q > 0 then
      local d = tiers[#tiers]
      if d and d.price == x.prix then d.qty = d.qty + q else tiers[#tiers + 1] = { price = x.prix, qty = q } end
      qty = qty + q
    end
  end
  if not tiers[1] then return nil end
  return { min = tiers[1].price, qty = c and c.qty or qty, tiers = tiers }
end })
local enReserve = {} -- la réserve du dernier calcul (Negoce#137), mêmes objets Lua d'une fois à l'autre
function achats()
  if cache then return cache end
  local p, b = perso(), NegoceDonnees and NegoceDonnees.bareme
  if not (p and p.seance and b) then return {} end
  local moi, mes, enV, deja = UnitGUID("player"), {}, {}, {}
  local tous, compte = ns.calculerLots()
  for _, l in ipairs(tous) do
    if l.who == moi then mes[#mes + 1] = l; if l.reste > 0 then enV[l.id] = enVente(l.id) end end
  end
  local pre, fig = p.seance .. ":", {}
  for k, q in pairs(comptes) do if k:sub(1, #pre) == pre then deja[tonumber(k:sub(#pre + 1))] = q end end
  for k, q in pairs(figees) do if k:sub(1, #pre) == pre then fig[tonumber(k:sub(#pre + 1))] = q end end
  local t, ordres, _, reserve = {}, ns.Ordres.calculer{ bareme = b, scan = scan, lots = mes, seance = p.seance, comptes = deja, figees = fig,
    mise = math.max(0, compte.mise), disponible = compte.disponible, libres = libres(), enVente = enV, pile = pile }
  local function vu(x)
    local o = ordresVus[x.id] or {}
    o.sansPlace, o.reduit, o.reserve = nil, nil, nil
    for k, v in pairs(x) do o[k] = v end
    o.reste, o.qte = x.qte, x.qte + x.pris
    ordresVus[x.id] = o
    return o
  end
  for i, x in ipairs(ordres) do t[i] = vu(x) end
  enReserve = {}
  for i, x in ipairs(reserve) do enReserve[i] = vu(x) end
  cache = t
  return t
end
-- Les conseils de vente (Negoce#114, Conseils.lua) : barème, moins cher du moment (la dernière recherche, sinon le scan du
-- socle), offre du scan, heure et place → genre, plancher de la pose, phrase. Un lot prend le plancher de son conseil
-- (la revente, ou le marchand pour solder) ; garder, au marchand, à juger : pas de pose.
local sacs -- plus bas
ns.Conseils.po = lib.Argent
local function moinsCher(id) local p = basHV(id) if p then return p end local c = lib.Cours(id) return c and c.min end
local function offreDe(id) local c = lib.Cours(id) return c and c.qty end
local MUET = { garder = "garder", marchand = "au marchand", juger = "à juger" }
local function muet(o) local c = o.conseil return c and MUET[c.genre] end
local function conseiller(t)
  local b, regle = bareme()
  local now, cs, ls = time(), {}, {}
  local function un(o, place)
    return ns.Conseils.lot({ achete = o.achete, cout = o.cout, sac = o.sac, vente = o.enVente, retours = o.retours, t0 = o.t0,
      misePrix = o.misePrix, revente = o.revente }, { b = b[o.id], regle = regle, actuel = moinsCher(o.id), now = now,
      offre = offreDe(o.id), place = place })
  end
  for k, o in ipairs(t) do cs[k], ls[k] = un(o), { id = o.id, reste = o.lotReste, vente = o.enVente } end
  for k in pairs(ns.Conseils.pourLaPlace(ls, cs, libres(), pile)) do cs[k] = un(t[k], true) end
  for k, o in ipairs(t) do
    o.conseil = cs[k]
    o.plancher = cs[k].plancher or o.revente
  end
end
local lotsVus = {}
local function lots()
  local t, vus, mis, aPoser, auSac = {}, {}, {}, {}, {}
  for _, l in ipairs(lotsOuverts()) do
    local k = l.cle
    local o = lotsVus[k] or {}
    o.id, o.achete, o.paye, o.revente, o.t0 = l.id, l.achete, l.cout / l.achete, l.revente, l.t0
    o.cout, o.bilan = l.cout, l.ventes - l.cout - l.depots -- la bourse du lot : ventes − achat − dépôts (Lot.lua)
    mis[l.id] = mis[l.id] or enVente(l.id)
    o.enVente = math.min(mis[l.id], l.reste)
    mis[l.id] = mis[l.id] - o.enVente
    -- À lire au courrier (Negoce#156) : les unités d'une annonce finie dont la boîte n'a pas dit le sort ne sont pas à vendre.
    o.aLire = l.aLire or 0
    o.plancher, o.reste, o.qte, o.lotReste = l.revente, math.max(0, l.reste - o.enVente - o.aLire), l.reste, l.reste
    o.retours, o.misePrix = l.retours, l.misePrix
    auSac[l.id] = auSac[l.id] or sacs(l.id) -- les sacs se partagent entre les lots de l'objet, le plus ancien d'abord
    o.sac = math.min(o.reste, auSac[l.id])
    auSac[l.id] = auSac[l.id] - o.sac
    local m = marche[l.id]
    if m and not m.marchandise then
      aPoser[l.id] = aPoser[l.id] or math.max(0, ns.enVenteMax(l.id) - enVente(l.id))
      o.reste = math.min(o.reste, aPoser[l.id])
      aPoser[l.id] = aPoser[l.id] - o.reste
    end
    lotsVus[k], vus[k], t[#t + 1] = o, true, o
  end
  for k in pairs(lotsVus) do if not vus[k] then lotsVus[k] = nil end end
  conseiller(t)
  return t
end
ns.lotsAVendre = lots
-- Le hors lot de l'onglet Vendre : ce que le perso a hors lot dans ses sacs, avec son conseil (les objets du barème, sauf
-- les outils de métier). Sans moins cher connu : pas encore de conseil, l'objet est recherché. Mêmes champs qu'un lot pour
-- les colonnes (reste = ce qu'on tient, revente = le plancher) ; ni payé, ni âge, donc ni marge.
local horsVus = {}
-- L'équipement (armes, armures) non lié (13/12 : le matos reçu de Bélégar n'apparaissait pas) : vendu au moins cher du
-- moment, jamais sous sa revente du barème (pour la vente seulement, Bourselourde#28) ni sous le marchand (Conseils.equipement).
-- ponytail: armes et armures seulement ; d'autres objets hors barème (recettes, sacs) si le besoin se montre.
local function equipementLibre(id, bag, slot)
  local _, _, _, _, _, classe = C_Item.GetItemInfoInstant(id)
  if classe ~= 2 and classe ~= 4 then return false end
  return not (C_Item.IsBound and ItemLocation and C_Item.IsBound(ItemLocation:CreateFromBagAndSlot(bag, slot)))
end
local function prixMarchand(id) return select(11, C_Item.GetItemInfo(id)) or 0 end
local function horsLot()
  local enLot, t, n, hors = {}, {}, {}, {}
  for _, l in ipairs(lotsOuverts()) do enLot[l.id] = true end
  local b, regle = bareme()
  for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
    for slot = 1, C_Container.GetContainerNumSlots and C_Container.GetContainerNumSlots(bag) or 0 do
      local it = C_Container.GetContainerItemInfo(bag, slot)
      local id = it and it.itemID
      if id and not enLot[id] and not ns.Conseils.OUTILS[id] then
        if not it.isBound and equipementLibre(id, bag, slot) then
          n[id], hors[id] = (n[id] or 0) + (it.stackCount or 1), true
        elseif b[id] then n[id] = (n[id] or 0) + (it.stackCount or 1) end
      end
    end
  end
  local ids = {}
  for id in pairs(n) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local actuel = hors[id] and basHV(id) or not hors[id] and moinsCher(id)
    local c
    if hors[id] then
      c = actuel and ns.Conseils.equipement({ tient = n[id] }, { b = b[id], sell = prixMarchand(id), regle = regle, actuel = actuel })
    else
      c = actuel and ns.Conseils.horsLot({ tient = n[id], enVente = enVente(id) },
        { b = b[id], regle = regle, actuel = actuel, now = time(), offre = offreDe(id) })
    end
    if c or not actuel then
      local o = horsVus[id] or { id = id }
      o.conseil, o.qte, o.reste = c, c and c.q or n[id], c and c.q or n[id]
      o.plancher, o.plafond = c and c.plancher or b[id] and b[id].sell or prixMarchand(id) or 1, c and c.plafond
      o.lotReste, o.achete, o.revente = n[id], n[id], o.plancher
      horsVus[id], t[#t + 1] = o, o
    end
  end
  return t
end
-- Ce qui est à vendre (onglet Vendre) : les lots, puis le hors lot. Un lot tout en vente n'y est plus (ses annonces sont
-- dans l'onglet Annonces, Negoce#172) ; posé en partie, il reste pour le reste.
local function aVendre()
  local t = {}
  for _, o in ipairs(lots()) do if o.lotReste > o.enVente then t[#t + 1] = o end end
  for _, o in ipairs(horsLot()) do t[#t + 1] = o end
  return t
end
local function aAcheter(id)
  for _, o in ipairs(achats()) do if o.id == id and o.reste > 0 then return true end end
  return false
end

---------------------------------------------------------------------------------------------------
-- Prix (glossaire : plancher) : prix posé = max(plancher, moins cher du moment aligné) ; aligné = égal au moins cher pour une
-- marchandise (à prix égal, la dernière annonce passe devant), 1 pc dessous pour ce qui se vend à l'unité (statut marchandise
-- donné par le jeu), sans coupe quand le moins cher est à soi ; personne en vente : le plancher. Jamais d'état « attendre » :
-- la séance a décidé de vendre. Le moins cher vient des recherches de l'HV lancées par l'add-on (pas une action protégée),
-- une à la fois, au rythme que le jeu accepte.
local DUREE = 3 -- Forever : 1 = 2 h, 2 = 8 h, 3 = 24 h ; 24 h : une seule séance de vente par jour (étude de cadence du 01/12)
local f, hvOuverte
-- Recherches à faire ; celle envoyée ; la pose envoyée, pas encore faite : { o, q, d, confirmer = le jeu demande une
-- confirmation (avertissement de maintenance), que le clic suivant donne }.
local file, enCours, attente = {}, nil, nil
local rafraichir -- plus bas
local veiller -- plus bas

-- Combien d'exemplaires dans les sacs, et où en prendre un (pas un objet verrouillé : celui d'une pose en cours).
-- Les sacs sont lus une fois par image (GetTime() n'y bouge pas), pas une fois par ligne du tableau : 40 lignes × tous les
-- emplacements faisaient l'essentiel des ~45 ms d'un rafraîchissement de Vendre. Oubliés aussi à chaque événement et clic.
local sacsLus, sacsA
function sacs(id)
  if not sacsLus or sacsA ~= GetTime() then
    sacsLus, sacsA = {}, GetTime()
    for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do -- sac de composants (5) compris
      for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
        local it = C_Container.GetContainerItemInfo(bag, slot)
        if it and it.itemID and not it.isLocked then
          local x = sacsLus[it.itemID] or { n = 0, loc = ItemLocation:CreateFromBagAndSlot(bag, slot) }
          x.n = x.n + (it.stackCount or 1)
          sacsLus[it.itemID] = x
        end
      end
    end
  end
  local x = sacsLus[id]
  return x and x.n or 0, x and x.loc
end

-- Comme l'HV du jeu (ses fenêtres de vente) : une marchandise par son id ; ce qui se vend à l'unité par la clé de l'objet
-- des sacs, l'équipement sans niveau ni suffixe par la recherche de vente. Pas dans les sacs : pas de recherche, sauf pour
-- un ordre d'achat, cherché par son id : la réponse de l'HV dit s'il est une marchandise ou non.
local TRI = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
-- La liste de l'HV du jeu (onglet Acheter) filtrée sur nos objets restant à vendre : le moins cher et la quantité en vente
-- de chacun ; un clic dans la liste montre ses paliers. Même recherche que les favoris du jeu (SearchForItemKeys).
-- ponytail: clé par id (niveau d'objet 0) : un équipement peut ne pas y paraître ; sa clé des sacs si ça se voit en jeu.
local LISTE = "liste"
local function montrerListe()
  local cles = {}
  for _, o in ipairs(aVendre()) do if o.reste > 0 then cles[#cles + 1] = C_AuctionHouse.MakeItemKey(o.id) end end
  for _, o in ipairs(achats()) do if aAcheter(o.id) then cles[#cles + 1] = C_AuctionHouse.MakeItemKey(o.id) end end
  if #cles == 0 or not C_AuctionHouse.SearchForItemKeys then return false end
  if AuctionHouseFrame and AuctionHouseFrame.SetDisplayMode and AuctionHouseFrameDisplayMode then
    AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
  end
  C_AuctionHouse.SearchForItemKeys(cles, TRI)
  return true
end

-- La clé de recherche d'un objet à l'unité des sacs : un équipement au niveau d'objet 0 (AuctionHouseUtil.ConvertItemSellItemKey).
local function cleDe(loc)
  local cle = C_AuctionHouse.GetItemKeyFromItem(loc)
  local info = cle and C_AuctionHouse.GetItemKeyInfo(cle)
  if info and info.isEquipment then cle.itemLevel, cle.itemSuffix = 0, 0 end
  return cle, info and info.isEquipment
end

local function envoyer(id)
  if id == LISTE then return montrerListe() end
  local _, loc = sacs(id)
  if not loc then
    local enLot = false
    for _, o in pairs(lotsVus) do if o.id == id then enLot = true end end
    -- l'objet d'une de mes annonces (onglet Annonces) : tout posé, il n'est plus dans Vendre ni dans les sacs (vu en jeu le
    -- 13/12, scénario lot-13-12-annonces : les marchandises toutes posées restaient à « – »)
    local vu = NegoceDB.owned and NegoceDB.owned[UnitGUID("player")]
    for _, a in pairs(vu and vu.a or {}) do if a.id == id then enLot = true end end
    if not (aAcheter(id) or enLot or ns.voulu(id)) then return false end
    -- ponytail: clé par id (niveau d'objet 0) : un équipement peut ne rien rendre ; sa clé complète si ça se voit en jeu.
    C_AuctionHouse.SendSearchQuery(C_AuctionHouse.MakeItemKey(id), TRI, true)
    return true
  end
  if C_AuctionHouse.GetItemCommodityStatus(loc) == Enum.ItemCommodityStatus.Commodity then
    C_AuctionHouse.SendSearchQuery(C_AuctionHouse.MakeItemKey(id), TRI, true)
    return true
  end
  local cle, equipement = cleDe(loc)
  if equipement then
    C_AuctionHouse.SendSellSearchQuery(cle, TRI, true)
  else
    C_AuctionHouse.SendSearchQuery(cle or C_AuctionHouse.MakeItemKey(id), TRI, true)
  end
  return true
end

local relance -- une relance de la pompe déjà prévue
local depuis, veille -- l'heure d'envoi de la recherche en cours ; une veille déjà prévue
local pompe
-- Une recherche sans réponse au bout de 3 s (bloqué « Recherche... » le 29/11, débloqué par une recherche d'Auctionator) :
-- on la remet en fin de file et on passe à la suivante. Ce qui a bloqué est noté (NegoceDB.blocages) pour trouver la cause.
function veiller()
  if veille then return end
  veille = true
  C_Timer.After(1, function()
    veille = false
    if not (hvOuverte and enCours) then return end
    if GetTime() - (depuis or 0) < 3 then return veiller() end
    NegoceDB.blocages = NegoceDB.blocages or {}
    table.insert(NegoceDB.blocages, 1, { t = time(), id = enCours, file = #file,
      pret = C_AuctionHouse.IsThrottledMessageSystemReady and C_AuctionHouse.IsThrottledMessageSystemReady() or nil })
    NegoceDB.blocages[11] = nil
    local id = enCours
    enCours = nil
    if id ~= LISTE then file[#file + 1] = id end
    pompe()
  end)
end
-- Pendant la synchro de l'HV (le scan complet du socle : arrivée puis lecture, ~20-40 s), les recherches attendent : le
-- serveur en laisse sans réponse pendant l'arrivée, et la lecture prend déjà l'image (13/12, voile de la fenêtre). Pas
-- pendant la demande : le serveur peut mettre jusqu'à 3 min à commencer d'envoyer, la fenêtre reste utilisable.
local function bloque(e) return e and (e.synchro == "arrivee" or e.synchro == "lecture") end
local function enSynchro() return bloque(lib.EtatHV and lib.EtatHV()) end
function pompe()
  if not hvOuverte or enCours then return end
  if enSynchro() then
    if file[1] and not relance then relance = true; C_Timer.After(1, function() relance = false; pompe() end) end
    return
  end
  if C_AuctionHouse.IsThrottledMessageSystemReady and not C_AuctionHouse.IsThrottledMessageSystemReady() then
    -- Bloqué « Recherche... » le 29/11 : AUCTION_HOUSE_THROTTLED_SYSTEM_READY n'arrive pas toujours après la liste (ou
    -- arrive avant sa réponse). On ne dépend plus de lui : on réessaie seul.
    if file[1] and not relance then relance = true; C_Timer.After(0.5, function() relance = false; pompe() end) end
    return
  end
  while file[1] and not enCours do
    local id = table.remove(file, 1)
    if envoyer(id) then enCours, depuis = id, GetTime() end
  end
  if enCours then veiller() end
end

-- Rechercher un objet (devant : avant les autres, celui qu'on vient de poser), ou sans id tous les ordres pas encore posés.
local function rechercher(id, devant)
  if not id then
    rechercher(LISTE, true)
    for _, o in ipairs(aVendre()) do if o.reste > 0 then rechercher(o.id) end end
    for _, l in ipairs(ns.surveillance()) do rechercher(l.id) end
    for _, l in ipairs(ns.lignesProjets()) do rechercher(l.id) end
    -- Les achats en tête de file (vu le 11/12 : 3 achats derrière 40 recherches de Surveillance et de projets, « Recherche... »
    -- pendant que les annonces bon marché partent), dans leur ordre.
    local a = achats()
    for i = #enReserve, 1, -1 do rechercher(enReserve[i].id, true) end -- la réserve, prête à monter (Negoce#137)
    for i = #a, 1, -1 do if aAcheter(a[i].id) then rechercher(a[i].id, true) end end
    if tContains(file, LISTE) then rechercher(LISTE, true) end -- pas encore partie : avant tout, elle a tous les prix
    return
  end
  if id == enCours then return end
  for i = #file, 1, -1 do if file[i] == id then table.remove(file, i) end end
  table.insert(file, devant and 1 or #file + 1, id)
  pompe()
end
ns.rechercher = rechercher
-- La liste de l'HV lue (la nôtre, ou une recherche du joueur) : le moins cher de chaque objet d'un coup.
-- ponytail: première page seulement (nos objets y tiennent). Pas l'équipement : la liste mêle les suffixes et les niveaux.
local function lireListe()
  local vus = {}
  for _, r in ipairs(C_AuctionHouse.GetBrowseResults and C_AuctionHouse.GetBrowseResults() or {}) do
    local id, p = r.itemKey and r.itemKey.itemID, r.minPrice
    if id and p and p > 0 then vus[id] = math.min(p, vus[id] or p) end
  end
  for id, p in pairs(vus) do
    local classe = select(6, C_Item.GetItemInfoInstant(id))
    if classe ~= 2 and classe ~= 4 then
      local m = marche[id]
      if not m or m.perime or m.bas ~= p then apercu[id] = p end
      if m and m.bas ~= p then
        m.perime = true
        if id ~= enCours and not tContains(file, id) then file[#file + 1] = id end
      end
    end
  end
end

-- L'offre d'un objet (CONTEXT : afflux d'offre) : la quantité en vente hors les nôtres, notée à chaque réponse de l'HV
-- (NegoceDB.offre[id] = { { t, q }, ... }, 12 h gardées ; deux réponses à moins de 5 min : la dernière remplace l'autre).
-- ponytail: une marchandise n'est lue que sur les résultats chargés (GetNumCommoditySearchResults) : sur les très gros
-- marchés le haut de la liste peut manquer ; l'évolution reste lisible, la quantité est une borne basse.
local OFFRE_GARDE, OFFRE_PAS, OFFRE_RECUL = 12 * 3600, 300, 1200
-- Un relevé : { t, q = quantité en vente totale (nos annonces comprises, comme Bourselourde), m = la part à nous }.
local function noterOffre(id, rep)
  local q, m = 0, 0
  for _, a in ipairs(rep.annonces) do q, m = q + a.q, m + (a.miens or (a.aMoi and a.q) or 0) end
  NegoceDB.offre = NegoceDB.offre or {}
  local h, now = NegoceDB.offre[id] or {}, time()
  while h[1] and now - h[1].t > OFFRE_GARDE do table.remove(h, 1) end
  if h[#h] and now - h[#h].t < OFFRE_PAS then h[#h] = nil end
  h[#h + 1] = { t = now, q = q, m = m }
  NegoceDB.offre[id] = h
end
-- L'offre du moment et le relevé de référence : le dernier relevé et le plus récent d'au moins 20 min avant lui.
function ns.offre(id)
  local h = NegoceDB.offre and NegoceDB.offre[id]
  local der = h and h[#h]
  if not der then return end
  for i = #h - 1, 1, -1 do
    if der.t - h[i].t >= OFFRE_RECUL then return der, h[i] end
  end
  return der
end
-- L'étiage et la crue habituels (CONTEXT : Étiage / Crue ; Bourselourde, lus au /reload dans Donnees.lua), ou nil.
-- Ceux du barème (e, c, h) d'abord, sinon ceux de Donnees.lua.
local function etiageDe(id)
  local l = (bareme())[id]
  if l and l.e and l.c then return l end
  return donnee("etiage", id)
end
-- La courbe de l'offre d'un objet, { t = la dernière heure, q = { quantités }, p = { prix les plus bas } }, et ses bornes :
-- tout objet du barème (champ cb, « q,q,…;p,p,… », lu à la demande), lot ou pas ; sinon Donnees.lua. Sans étiage habituel
-- connu, les bornes sont le plus bas et le plus haut de la courbe (sans h). Rien sous deux relevés.
local function courbeDe(id)
  local b = bareme()
  local cb, l = donnee("courbe", id), b[id]
  if l and l.cb then
    cb = { t = b.t, q = {}, p = {} }
    local q, p = l.cb:match("^(.-);(.*)$")
    for x in (q or ""):gmatch("%d+") do cb.q[#cb.q + 1] = tonumber(x) end
    for x in (p or ""):gmatch("%d+") do cb.p[#cb.p + 1] = tonumber(x) end
  end
  if not (cb and cb.q and #cb.q >= 2) then return end
  cb.id = id
  return cb, etiageDe(id) or { e = math.min(unpack(cb.q)), c = math.max(unpack(cb.q)) }
end
-- La position d'une quantité entre étiage (0) et crue (1), non bornée.
local function position(e, q) return e.c > e.e and (q - e.e) / (e.c - e.e) or 0 end
-- Clé de tri de la colonne Offre : la position (étiage connu), sinon l'évolution depuis le relevé de référence.
function ns.cleOffre(id)
  local der, ref = ns.offre(id)
  if not der then return end
  local e = etiageDe(id)
  if e then return position(e, der.q) end
  return ref and ref.q > 0 and der.q / ref.q - 1 or 0
end
-- La jauge, en texte (une case de tableau n'a que du texte, d'où les blocs en texture en ligne) : 12 blocs de l'étiage (gauche) à la crue (droite), olive,
-- ambre puis brique, pâles ; notre part en taupe clair, le relevé de référence en taupe, le moment en prune ; « < » vert
-- sous l'étiage, « > » rouge au-dessus de la crue. Sans étiage : la quantité hors les nôtres et son évolution.
local BARRES, FONDS = 12, { "c6cd9a", "c6cd9a", "c6cd9a", "c6cd9a", "e6c894", "e6c894", "e6c894", "e6c894", "e0aaa5", "e0aaa5", "e0aaa5", "e0aaa5" }
-- Un bloc plein teinté (texture en ligne : |T chemin:haut:large:x:y:tw:th:g:d:h:b:R:V:B|t), plus haut pour les traits.
local function bloc(c, trait)
  return ("|TInterface\\Buttons\\WHITE8x8:%d:4:0:0:8:8:0:8:0:8:%d:%d:%d|t"):format(trait and 14 or 9,
    tonumber(c:sub(1, 2), 16), tonumber(c:sub(3, 4), 16), tonumber(c:sub(5, 6), 16))
end
local function barre(p) return math.max(1, math.min(BARRES, math.floor(p * BARRES) + 1)) end
function ns.jaugeOffre(id)
  local der, ref = ns.offre(id)
  if not der then return "–" end
  local e = etiageDe(id)
  if not e then
    local q, rq = der.q - (der.m or 0), ref and ref.q - (ref.m or 0)
    if not rq or rq <= 0 then return tostring(q) end
    local v = math.floor((q / rq - 1) * 100 + 0.5)
    if v == 0 then return ("%d ="):format(q) end
    return ("%d |cff%s%+d %%|r"):format(q, v < 0 and "40ff40" or "ff6060", v)
  end
  local p = position(e, der.q)
  local ici, avant, nous = barre(p), ref and barre(position(e, ref.q)), barre(position(e, der.q - (der.m or 0)))
  local t = { p < 0 and "|cff40ff40<|r" or " " }
  for k = 1, BARRES do
    local c = k == ici and "432d42" or k == avant and "8f7f79" or (k > nous and k < ici) and "b9aca6" or FONDS[k]
    t[#t + 1] = bloc(c, k == ici or k == avant)
  end
  t[#t + 1] = p > 1 and "|cffff6060>|r" or " "
  return table.concat(t)
end
-- Les encres du graphique : sur le papier de la fenêtre du détail (o.papier), sur le fond sombre d'une bulle du jeu.
local PAPIER = { bas = { lib.Couleur("vert") }, milieu = { 0.87, 0.70, 0.32 }, haut = { lib.Couleur("rouge") }, ici = { lib.Couleur("prune") },
  heure = { lib.Couleur("taupe") }, prix = { lib.Couleur("ardoise") }, etiage = { lib.Couleur("olive") }, crue = { lib.Couleur("brique") } }
local NUIT = { bas = { 0.25, 0.78, 0.25 }, milieu = { 0.82, 0.75, 0.24 }, haut = { 0.86, 0.27, 0.27 }, ici = { 1, 1, 1 },
  heure = { 0.7, 0.7, 0.7 }, prix = { 1, 0.85, 0.3 }, etiage = { 0.25, 0.78, 0.25 }, crue = { 0.86, 0.27, 0.27 } }
-- Le graphique de l'offre (#111) dans un cadre : une barre par heure (couleur : position entre étiage et crue), le prix le
-- plus bas en points (o.prix), l'heure sous une barre sur `o.pas`, l'étiage et la crue en traits (o.traits). Hauteur des
-- barres : o.echelle = "quantite" (la plus grande offre vue = plein) ou, par défaut, la position (0 à l'étiage, plein à la crue).
local function etiquette(cadre, k, police)
  cadre.textes = cadre.textes or {}
  local t = cadre.textes[k] or cadre:CreateFontString(nil, "OVERLAY", police)
  cadre.textes[k] = t
  t:Show()
  return t
end
local function texture(cadre, liste, k, couche)
  cadre[liste] = cadre[liste] or {}
  local x = cadre[liste][k] or cadre:CreateTexture(nil, couche or "ARTWORK")
  cadre[liste][k] = x
  x:ClearAllPoints()
  x:Show()
  return x
end
local function cacherDes(t, n) for k = n + 1, #(t or {}) do t[k]:Hide() end end
function ns.grapheOffre(cadre, e, cb, o)
  local L, H, n = o.L, o.H, #cb.q
  local E = o.papier and PAPIER or NUIT
  local haut = 1
  for _, q in ipairs(cb.q) do haut = math.max(haut, q) end
  haut = math.max(haut, e.c) * 1.05
  local function y(q) return o.echelle == "quantite" and q / haut or math.max(0, math.min(1, position(e, q))) end
  for k, q in ipairs(cb.q) do
    local b, x = texture(cadre, "barres", k), math.max(0, math.min(1, position(e, q)))
    b:SetPoint("BOTTOMLEFT", (k - 1) * L, 0)
    b:SetSize(L - 1, 2 + math.floor(y(q) * (H - 2) + 0.5))
    b:SetColorTexture(unpack(x <= 1 / 3 and E.bas or x >= 2 / 3 and E.haut or E.milieu))
  end
  cacherDes(cadre.barres, n)
  -- Maintenant : un trait à l'heure réelle (le dernier relevé de Bourselourde a jusqu'à une heure de retard), et la barre de
  -- l'offre relevée en jeu dans l'heure, s'il y en a une ; blancs dans une bulle, prune sur le papier.
  local xm = (n + math.max(0, math.min(2, (time() - cb.t) / 3600)) - 0.5) * L
  local m = texture(cadre, "maintenant", 1, "OVERLAY")
  m:SetColorTexture(unpack(E.ici))
  m:SetAlpha(0.7)
  m:SetSize(1, H + 4)
  m:SetPoint("BOTTOM", cadre, "BOTTOMLEFT", xm, 0)
  local der = o.id and ns.offre(o.id)
  local bm = texture(cadre, "maintenant", 2)
  if der and time() - der.t < 3600 then
    bm:SetColorTexture(unpack(E.ici))
    bm:SetSize(L - 1, 2 + math.floor(math.min(1, y(der.q)) * (H - 2) + 0.5))
    bm:SetPoint("BOTTOM", cadre, "BOTTOMLEFT", xm, 0)
  else bm:Hide() end
  local nt = 0
  if o.pas then
    for k = 1, n, o.pas do
      nt = nt + 1
      local t = etiquette(cadre, nt, o.police or "GameFontDisableSmall")
      t:ClearAllPoints()
      t:SetPoint("TOP", cadre, "BOTTOMLEFT", (k - 0.5) * L, -1)
      t:SetText(date("%Hh", cb.t - (n - k) * 3600))
      t:SetTextColor(unpack(E.heure))
    end
    if o.prix then -- le détail : l'heure de maintenant sous son trait
      nt = nt + 1
      local t = etiquette(cadre, nt, o.police or "GameFontDisableSmall")
      t:ClearAllPoints()
      t:SetPoint("TOP", cadre, "BOTTOMLEFT", xm, -14)
      t:SetText(date("maintenant %Hh%M"))
      t:SetTextColor(unpack(E.ici))
    end
  end
  local np = 0
  if o.prix and cb.p then
    local pmin, pmax
    for _, v in ipairs(cb.p) do if v > 0 then pmin, pmax = math.min(pmin or v, v), math.max(pmax or v, v) end end
    for k, v in ipairs(cb.p) do
      if v > 0 then
        np = np + 1
        local d = texture(cadre, "points", np, "OVERLAY")
        d:SetColorTexture(unpack(E.prix))
        d:SetSize(4, 4)
        d:SetPoint("CENTER", cadre, "BOTTOMLEFT", (k - 0.5) * L, (pmax > pmin and (v - pmin) / (pmax - pmin) or 0.5) * (H - 6) + 3)
      end
    end
    if pmin then
      for _, v in ipairs({ { pmax, H - 10 }, { pmin, 0 } }) do
        nt = nt + 1
        local t = etiquette(cadre, nt, o.police or "GameFontHighlightSmall")
        t:ClearAllPoints()
        t:SetPoint("BOTTOMLEFT", cadre, "BOTTOMLEFT", (n + 2) * L + 4, v[2])
        t:SetText(lib.ArgentCourt(v[1]))
        t:SetTextColor(unpack(E.prix))
      end
    end
  end
  cacherDes(cadre.points, np)
  local nl = 0
  if o.traits and o.echelle == "quantite" then
    for _, v in ipairs({ { e.e, "étiage %d", E.etiage }, { e.c, "crue %d", E.crue } }) do
      nl = nl + 1
      local h = v[1] / haut * (H - 2)
      local l = texture(cadre, "traits", nl, "OVERLAY")
      l:SetColorTexture(unpack(v[3]))
      l:SetAlpha(0.8)
      l:SetSize(n * L, 1)
      l:SetPoint("BOTTOMLEFT", 0, h)
      nt = nt + 1
      local t = etiquette(cadre, nt, o.police or "GameFontHighlightSmall")
      t:ClearAllPoints()
      t:SetPoint("RIGHT", cadre, "BOTTOMLEFT", -4, h)
      t:SetText(v[2]:format(v[1]))
      t:SetTextColor(unpack(v[3]))
    end
  end
  cacherDes(cadre.traits, nl)
  cacherDes(cadre.textes, nt)
end
-- Dans la bulle : le petit graphique au bas, sur trois lignes réservées, l'heure toutes les 6 barres.
local courbe
function ns.dessinerCourbe(tip, e, cb)
  if not courbe then
    courbe = CreateFrame("Frame", nil, tip)
    tip:HookScript("OnHide", function() courbe:Hide() end)
    tip:HookScript("OnTooltipCleared", function() courbe:Hide() end)
  end
  courbe:SetParent(tip)
  courbe:SetFrameLevel(tip:GetFrameLevel() + 2)
  courbe:ClearAllPoints()
  courbe:SetPoint("BOTTOMLEFT", tip, "BOTTOMLEFT", 10, 22)
  courbe:SetSize((#cb.q + 2) * 5, 26)
  ns.grapheOffre(courbe, e, cb, { L = 5, H = 26, pas = 6, id = cb.id })
  courbe:Show()
end
-- La courbe (#111) : l'offre heure par heure des 24 dernières heures (Bourselourde, au /reload), en histogramme :
-- une barre par heure, haute et rouge vers la crue, basse et verte vers l'étiage. Un vrai cadre posé au bas de la bulle
-- sur deux lignes réservées (des textures en ligne sont centrées sur la ligne : test en jeu du 12/12) ; donc appelée en
-- dernier, une fois toutes les lignes de la bulle écrites.
function ns.courbeOffre(id, tip)
  local cb, e = courbeDe(id)
  if not cb then return end
  tip:AddLine(("Offre heure par heure, %d h jusqu'à %s (vert : étiage, rouge : crue ; clic : le détail) :"):format(#cb.q, date("%Hh", cb.t)), 0.8, 0.8, 0.8)
  tip:AddLine(" ")
  tip:AddLine(" ")
  tip:AddLine(" ")
  ns.dessinerCourbe(tip, e, cb)
end
-- Le détail de l'offre d'un objet (clic sur sa ligne) : le grand graphique des 24 h, offre en barres à l'échelle, prix le
-- plus bas en points, étiage et crue en traits, l'heure toutes les 3 barres.
local detail
function ns.detailOffre(id)
  local cb, e = courbeDe(id)
  if not cb then
    return print(("Négoce : pas de courbe de l'offre pour %s (absent du barème, ou moins de deux relevés en 24 h)."):format(ns.nomObjet(id)))
  end
  if not detail then
    detail = lib.Fenetre("NegoceOffreFrame", "Offre", 560, 286, { redimensionnable = false })
    detail.graphe = CreateFrame("Frame", nil, detail)
    detail.graphe:SetPoint("TOPLEFT", 84, -78)
    detail.graphe:SetSize(24 * 16, 130)
    detail.texte = lib.Texte(detail, "CarnetPetit")
    detail.texte:SetPoint("TOPLEFT", 16, -44)
    detail.texte:SetPoint("RIGHT", -16, 0)
    detail.texte:SetJustifyH("LEFT")
    detail.legende = lib.Texte(detail, "CarnetMentionPetite")
    detail.legende:SetPoint("BOTTOMLEFT", 16, 12)
    detail.legende:SetPoint("RIGHT", -16, 0)
    detail.legende:SetJustifyH("LEFT")
    detail.legende:SetText("Barres : l'offre (vert près de l'étiage, rouge près de la crue). Points bleus : le prix le plus bas. À droite, la dernière heure.")
  end
  detail:SetTitle(ns.nomObjet(id))
  local der = ns.offre(id)
  detail.texte:SetText(("Offre heure par heure jusqu'à %s (Bourselourde) ; %s%s."):format(date("%Hh", cb.t),
    e.h and ("étiage habituel %d vers %dh, crue %d"):format(e.e, e.h, e.c)
      or ("pas encore d'étiage habituel ; sur ces heures, de %d à %d"):format(e.e, e.c), der and (" ; maintenant %d en vente"):format(der.q) or ""))
  local L = math.floor(24 * 16 / #cb.q)
  detail.graphe:SetSize((#cb.q + 2) * L, 130)
  ns.grapheOffre(detail.graphe, e, cb, { L = L, H = 130, pas = 3, prix = true, traits = true, echelle = "quantite", police = "CarnetPetit", papier = true, id = id })
  detail:ClearAllPoints()
  if f and f:IsShown() then detail:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 0, -36) else detail:SetPoint("CENTER") end
  detail:Show()
end
-- Les lignes de bulle de l'offre : quantité, notre part, étiage et crue, relevé de référence.
function ns.bulleOffre(id, tip)
  local der, ref = ns.offre(id)
  if not der then return end
  local e = etiageDe(id)
  tip:AddLine(("Offre : %d en vente, dont %d à nous%s."):format(der.q, der.m or 0,
    ref and (" ; %d à %s"):format(ref.q, date("%Hh%M", ref.t)) or ""), 1, 1, 1, true)
  if e then
    local p = position(e, der.q)
    tip:AddLine(("Étiage habituel %d (vers %dh), crue %d : %s."):format(e.e, e.h, e.c,
      p < 0 and "sous l'étiage, le meilleur moment pour poser" or p > 1 and "au-dessus de la crue : attendre (afflux ?)"
      or p <= 1 / 3 and "près de l'étiage : poser" or p >= 2 / 3 and "près de la crue : attendre l'étiage"
      or "entre les deux : l'évolution dit si l'étiage approche"), 1, 1, 1, true)
  end
end
local function surReponse(id, m)
  m.t = GetTime()
  noterOffre(id, m)
  -- tout objet du barème (Negoce#137) : un ordre sorti faute d'annonce sous son prix max peut revenir ; ce qu'on vend, des
  -- lignes de Vendre déjà calculées (pas aVendre() : 26 ms à chaque réponse, scénario negoce-chrono-3 du 13/12)
  local garder = bareme()[id] or ns.voulu(id) or horsVus[id]
  for _, o in pairs(lotsVus) do if o.id == id then garder = true end end
  local vu = NegoceDB.owned and NegoceDB.owned[UnitGUID("player")] -- l'objet d'une de mes annonces (onglet Annonces, #173)
  for _, a in pairs(vu and vu.a or {}) do if a.id == id then garder = true end end
  -- Nos annonces ont baissé depuis la réponse d'avant : vendues sans doute, la liste du jeu le dira au Journal (16/12 : un
  -- patron vendu HV ouverte restait dans Vendre, « pas dans les sacs » ; la liste n'était demandée qu'à l'ouverture).
  if marche[id] and aNous(m) < aNous(marche[id]) then pcall(C_AuctionHouse.QueryOwnedAuctions, {}) end
  if garder then marche[id], apercu[id] = m, nil end
  if id == enCours then enCours = nil end
  rafraichir()
  pompe() -- la recherche suivante, sans attendre AUCTION_HOUSE_THROTTLED_SYSTEM_READY
  pompe()
end
-- La réponse lue : le moins cher (bas, à moi ou non) et les annonces par prix croissant { prix, q, miens | aMoi, auctionID }.
local function parPrix(a, b) return a.prix < b.prix end
local function lireMarchandise(id)
  local bas, aMoi, annonces = nil, nil, {}
  for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(id) or 0 do
    local r = C_AuctionHouse.GetCommoditySearchResultInfo(id, i)
    if r and r.unitPrice and (not bas or r.unitPrice < bas) then
      bas, aMoi = r.unitPrice, r.containsOwnerItem or (r.numOwnerItems or 0) > 0
    end
    if r and r.unitPrice then annonces[#annonces + 1] = { prix = r.unitPrice, q = r.quantity or 0, miens = r.numOwnerItems or 0 } end
  end
  table.sort(annonces, parPrix)
  return { bas = bas, aMoi = aMoi, marchandise = true, annonces = annonces }
end
-- Annonces fantômes (13/12) : l'HV de Forever en liste qu'on ne peut pas acheter (« Objet introuvable », même dans l'HV
-- du jeu, Négoce désactivé). Une annonce refusée une fois n'est plus proposée : NegoceDB.fantomes[auctionID] = time(),
-- gardé 1 jour ; par identifiant d'annonce : une nouvelle annonce au même prix reste proposée.
local function fantome(auctionID)
  local f = NegoceDB.fantomes
  return f and f[auctionID] and time() - f[auctionID] < 86400
end
local function lireObjet(cle)
  local bas, aMoi, annonces = nil, nil, {}
  for i = 1, C_AuctionHouse.GetNumItemSearchResults(cle) or 0 do
    local r = C_AuctionHouse.GetItemSearchResultInfo(cle, i)
    -- buyoutAmount est déjà le prix d'une unité ; quantity, le nombre en vente à ce prix (diviser : 11 carquois à 39 pa 29
    -- lus 2 pa 31 le 28/11, même constat dans Mastercraft/Prices.lua). Sans buyoutAmount (enchère seule) : pas pour nous.
    local prix = r and r.buyoutAmount
    if prix and (not bas or prix < bas) then bas, aMoi = prix, r.containsOwnerItem end
    if prix and fantome(r.auctionID) then prix = nil end
    if prix then annonces[#annonces + 1] = { prix = prix, q = r.quantity or 1, aMoi = r.containsOwnerItem, auctionID = r.auctionID } end
  end
  table.sort(annonces, parPrix)
  return { bas = bas, aMoi = aMoi, marchandise = false, annonces = annonces }
end

-- Devant nous à la pose (#68), pour le Journal : dans les résultats de recherche présents (mode marchand ou interface du
-- jeu), la quantité moins chère que prix et celle au même prix, nos annonces comprises ; rien sans résultat lisible.
-- ponytail: une recherche vide est prise pour illisible (un marché vraiment vide n'inscrit rien, pas 0).
function ns.devantALaPose(item, prix, marchandise)
  -- La réponse que le mode marchand a gardée pour cet objet d'abord : le jeu ne garde que la dernière recherche, et la
  -- file du mode marchand en a lancé d'autres depuis (patron posé sans relevé, scénario du 30/11).
  local m = marche[C_Item.GetItemID(item)]
  if not (m and m.annonces and m.annonces[1]) then
    if marchandise then m = lireMarchandise(C_Item.GetItemID(item))
    else
      local cle = cleDe(item)
      if not cle then return end
      m = lireObjet(cle)
    end
  end
  if #m.annonces == 0 then return end
  local moins, meme = 0, 0
  for _, a in ipairs(m.annonces) do
    if a.prix < prix then moins = moins + a.q elseif a.prix == prix then meme = meme + a.q end
  end
  return moins, meme
end

-- Le prix posé (glossaire : plancher, plafond) : aligné sur le moins cher, jamais au-dessus du plafond ni sous le plancher.
-- Plafond : celui du barème (pl, en cuivre, Bourselourde), sinon celui de Donnees.lua, sinon celui du conseil (hors lot),
-- sinon 3 × la revente du lot (revente : facultative, sinon le plancher ; un solde
-- abaisse le plancher au marchand, pas le plafond). horsMarche : le moins cher dépasse le plafond, l'annonce est posée en dessous de lui.
function ns.prixPose(id, plancher, aligne, revente, plafondSeance)
  if not aligne then return plancher, false end
  local defaut = plafondSeance or 3 * math.max(plancher, revente or 0)
  local l = (bareme())[id]
  local plafond = math.max(plancher, l and l.pl or donnee("plafond", id) or defaut)
  return math.max(plancher, math.min(aligne, plafond)), aligne > plafond
end

local GRIS = "|cff9d9d9d%s|r"
-- L'état d'une vente ; d (nil : rien à poser) : ce que fera le clic.
local FAIT = "fait |TInterface\\RaidFrame\\ReadyCheck-Ready:0|t"
-- Un libellé tient dans son bouton (104) : ce qu'il ne dit pas est dans la bulle de la ligne.
local CONFIRMER, HORS_SACS = "Confirmer", "hors des sacs"
local function etat(o)
  if attente and attente.confirmer and attente.o == o then return CONFIRMER, attente.d, true end
  if o.reste <= 0 then return FAIT end
  local n, loc = sacs(o.id)
  if n == 0 then return HORS_SACS end
  local m = marche[o.id]
  if not m or m.perime then return "Recherche..." end
  local st, S = C_AuctionHouse.GetItemCommodityStatus(loc), Enum.ItemCommodityStatus
  local marchandise = st == S.Commodity or (st ~= S.Item and m.marchandise)
  local aligne = m.bas and ((marchandise or m.aMoi) and m.bas or m.bas - 1)
  local prix, horsMarche = ns.prixPose(o.id, o.plancher, aligne, o.revente, o.plafond)
  local d = { loc = loc, marchandise = marchandise, prix = prix, horsMarche = horsMarche,
    q = marchandise and math.min(o.reste, n) or 1, auDessus = m.bas ~= nil and m.bas < o.plancher }
  return "Poser", d -- le libellé est fait par etatLot
end

-- L'état d'un lot sur son bouton : celui d'un ordre de vente (ses annonces sont dans l'onglet Annonces). Sans action possible, le bouton est grisé.
-- Avec une pose possible, le bouton dit seulement la quantité : le prix se lit déjà dans les colonnes (au moins cher, ou
-- à la revente quand l'écart est rouge) et dans la bulle de la ligne (ui-addon : pas d'info redite sur le bouton).
-- Combien d'exemplaires dans la boîte aux lettres et à la banque de ce perso, au dernier relevé du socle (la boîte à son
-- ouverture, et l'achat HV confirmé ajouté par le socle : PRD Composants#43 ; la banque à la sienne).
local function horsDesSacs(id)
  local o = lib.Inventaire()[id]
  return o and o.courrier or 0, o and o.banque or 0
end
-- Un lot a de quoi vendre mais rien à poser maintenant (o.reste, lots) : pourquoi, dans sa bulle. Son bouton dit seulement « attend ».
local function attend(o) return o.reste <= 0 and (o.aLire or 0) == 0 and o.lotReste ~= nil and o.lotReste > (o.enVente or 0) end
local function pourquoiAttendre(o)
  local n = enVente(o.id)
  if n >= ns.enVenteMax(o.id) then return ("Attend : %d en vente, pas plus à la fois que ce qui part en un jour."):format(n) end
  return "Attend son tour : un autre lot du même objet est à poser d'abord."
end
local function etatLot(o)
  if muet(o) then return GRIS:format(muet(o)) end
  local texte, d = etat(o)
  if d and texte ~= CONFIRMER then
    local verbe = o.conseil and o.conseil.genre == "solder" and "Solder" or "Poser"
    return d.marchandise and ("%s %d"):format(verbe, d.q) or ("%s 1 / %d"):format(verbe, o.reste), d
  end
  if d then return texte, d end
  if (o.aLire or 0) > 0 then return GRIS:format(("%d à lire"):format(o.aLire)) end
  if attend(o) then return GRIS:format("attend") end
  if texte == HORS_SACS then
    local courrier, banque = horsDesSacs(o.id)
    if courrier > 0 then texte = ("courrier : %d"):format(math.min(courrier, o.qte or o.reste))
    elseif banque > 0 then texte = ("banque : %d"):format(math.min(banque, o.qte or o.reste)) end
  end
  return GRIS:format(texte)
end

-- Le clic : un seul appel, au prix affiché, en 24 h. Si le jeu demande une confirmation (needsConfirmation :
-- l'avertissement de maintenance hebdomadaire ; le dialogue du jeu ne confirme que ses propres poses), le bouton devient
-- « Confirmer » et le clic suivant fait l'appel de confirmation. La quantité restante baisse quand le jeu
-- confirme la pose (AUCTION_HOUSE_AUCTION_CREATED) ; d'ici là, plus de prix : le bouton attend la nouvelle recherche.
local function poser(o)
  sacsLus = nil
  local _, d = etat(o)
  if not d then return end
  if attente then
    if not (attente.confirmer and attente.o == o) then return end
    attente.confirmer = nil
    if d.marchandise then C_AuctionHouse.ConfirmPostCommodity(d.loc, DUREE, d.q, d.prix)
    else C_AuctionHouse.ConfirmPostItem(d.loc, DUREE, 1, nil, d.prix) end
    return rafraichir()
  end
  local confirmer
  if d.marchandise then confirmer = C_AuctionHouse.PostCommodity(d.loc, DUREE, d.q, d.prix)
  else confirmer = C_AuctionHouse.PostItem(d.loc, DUREE, 1, nil, d.prix) end
  attente, marche[o.id] = { o = o, q = d.q, d = d, confirmer = confirmer or nil }, nil
  rafraichir()
end

---------------------------------------------------------------------------------------------------
-- Ordres d'achat (glossaire : prix max) : chaque clic achète au moins cher en vente, jamais au-dessus du prix max.
-- L'état d'un ordre d'achat : texte du bouton, d (nil : rien à acheter), suite (le clic continue l'achat en attente),
-- pourquoi (dit dans la bulle).
local raisons = {} -- ordre → pourquoi le dernier achat n'a pas abouti (devis annulé…), dit dans la bulle jusqu'au clic suivant
local function enVol(o)
  local n = 0
  for _, e in pairs(envoyes) do if e.o == o and GetTime() - e.t < 60 then n = n + e.q end end
  return n
end
local function cleAchat(o) return not o.soi and ((perso().seance or 0) .. ":" .. o.id) or nil end
local function compter(cle)
  local e = envoyes[cle]
  if not e then return end
  envoyes[cle], cache = nil, nil
  if e.cle then comptes[e.cle] = (comptes[e.cle] or 0) + e.q end -- ordre d'achat : ce qui reste se relit (achats())
  -- achat pour soi : la ligne à la main descend ; à 0, retirée. Une ligne de projet, non : elle descend d'elle-même
  -- (Composants compte l'achat au courrier).
  local l = e.o.ligne
  if l then
    if not e.lu then soiCompte[l.id] = GetTime() end
    -- pour un autre perso : à envoyer (Courrier.lua, Negoce#88)
    if l.pour and l.pour ~= UnitGUID("player") then ns.retenirEnvoi(l.pour, l.id, e.q) end
    if not l.projet then
      l.qte = math.max(0, l.qte - e.q)
      if l.qte == 0 then ns.retirerSurveillance(l) end
    end
  end
  rechercher(e.o.id, true)
end
local function etatAchat(o)
  if attente and attente.o == o then
    if attente.devis and not attente.confirme then
      return ("Confirmer %d pour %s"):format(attente.q, lib.Argent(attente.devis)), attente, true
    end
    return attente.marchandise and not attente.devis and "Devis..." or "Achat..."
  end
  if o.reste <= 0 then return FAIT end
  local reste = o.reste - enVol(o)
  if reste <= 0 then return "Achat..." end
  local m = marche[o.id]
  if not m or m.perime then return "Recherche..." end
  if m.marchandise then
    -- Marchandise : N = le plus petit entre le reste, les unités à ≤ prix max hors les miennes et ce que l'or permet
    -- (les moins chères d'abord) ; P, le prix de la dernière unité prise.
    local argent, bas, n, total, P = GetMoney(), nil, 0, 0, nil
    for _, x in ipairs(m.annonces) do
      local dispo = math.min(x.q - x.miens, reste - n)
      if x.q > x.miens then
        bas = bas or x.prix
        if x.prix > o.prixMax or dispo <= 0 then break end
        local peut = math.min(dispo, math.floor((argent - total) / x.prix))
        if peut > 0 then n, total, P = n + peut, total + peut * x.prix, x.prix end
        if peut < dispo then break end
      end
    end
    if not bas or bas > o.prixMax then
      return "rien sous le prix max" .. (bas and (" (moins cher : %s)"):format(lib.ArgentCourt(bas)) or "")
    end
    if n == 0 then return "pas assez d'or", nil, nil, ("Il faut %s pour une, tu as %s."):format(lib.Argent(bas), lib.Argent(argent)) end
    return ("Acheter %d à ≤ %s"):format(n, lib.Argent(P)), { q = n, total = total, marchandise = true }
  end
  -- Objet à l'unité (ne s'empile pas) : la moins chère des annonces ≤ prix max, pas à moi. Une annonce = une unité,
  -- quantity d'une ligne de l'HV étant le nombre d'annonces identiques (11 carquois à 39 pa 29, constaté le 28/11) ;
  -- PlaceBid en achète une, au buyoutAmount, comme le bouton du jeu.
  -- ponytail: une pile hors marchandise (rare) n'est pas achetée d'ici : montant de PlaceBid inconnu (jamais payer trop) ;
  -- à ouvrir si un ordre en tombe là et que le scénario en jeu dit ce que vaut buyoutAmount d'une pile.
  if (C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(o.id) or 1) > 1 then
    return "pile hors marchandise : HV du jeu"
  end
  local bas, a
  for _, x in ipairs(m.annonces) do
    if not x.aMoi then bas = bas or x.prix; if x.prix <= o.prixMax then a = x end; break end
  end
  if not a then
    return "rien sous le prix max" .. (bas and (" (moins cher : %s)"):format(lib.ArgentCourt(bas)) or "")
  end
  local d = { a = a, q = 1, total = a.prix }
  if GetMoney() < d.total then
    return "pas assez d'or", nil, nil, ("Il faut %s, tu as %s."):format(lib.Argent(d.total), lib.Argent(GetMoney()))
  end
  return ("Acheter %d à %s"):format(d.q, lib.Argent(a.prix)) .. (o.soi and "" or (" (%d / %d)"):format(o.reste, o.qte)), d
end

-- Retour au clic 1 : l'achat en attente est abandonné (le devis annulé : n'achète rien), l'objet recherché à nouveau.
local function abandonner(raison)
  local a = attente
  attente, raisons[a.o] = nil, raison
  if a.marchandise then C_AuctionHouse.CancelCommoditiesPurchase() end
  rechercher(a.o.id, true)
  rafraichir()
end
-- Une annonce refusée (ou sans réponse) : retenue fantôme, plus comptée en vol, le bouton se libère, l'objet est relu.
function ns.fantome(a, raison)
  NegoceDB.fantomes = NegoceDB.fantomes or {}
  for k, t in pairs(NegoceDB.fantomes) do if time() - t >= 86400 then NegoceDB.fantomes[k] = nil end end
  NegoceDB.fantomes[a.auctionID], envoyes[a.auctionID] = time(), nil
  abandonner(raison)
end

-- Le clic : un seul appel (règle « le joueur clique »). Objet à l'unité : PlaceBid, au prix d'achat immédiat.
-- Marchandise, en deux clics comme le demande le jeu : StartCommoditiesPurchase, puis, au devis (COMMODITY_PRICE_UPDATED)
-- s'il ne dépasse pas N × prix max (contrôle sur le total, décidé au grill), ConfirmCommoditiesPurchase.
-- Le reste baisse quand le jeu confirme l'achat (AUCTION_HOUSE_PURCHASE_COMPLETED, COMMODITY_PURCHASE_SUCCEEDED), puis
-- l'objet est recherché aussitôt ; une erreur libère le bouton et relance la recherche.
local function acheter(o)
  if o.reserve then return end
  local _, d, suite = etatAchat(o)
  if not d or (attente and not suite) then return end
  local k = cleAchat(o)
  if k and not figees[k] then figees[k] = o.qte end -- la quantité de l'ordre, figée au premier clic
  if suite then -- le devis est là : confirmer, s'il vaut encore
    if C_AuctionHouse.GetQuoteDurationRemaining() <= 0 then return abandonner("Devis expiré : redemande-le.") end
    attente.confirme, envoyes.marchandise = true, { o = o, q = attente.q, t = GetTime(), cle = cleAchat(o) }
    C_AuctionHouse.ConfirmCommoditiesPurchase(o.id, attente.q)
    return rafraichir()
  end
  raisons[o] = nil
  if d.marchandise then
    C_AuctionHouse.StartCommoditiesPurchase(o.id, d.q)
    attente = { o = o, q = d.q, achat = true, marchandise = true }
  else
    envoyes[d.a.auctionID] = { o = o, q = d.q, t = GetTime(), cle = cleAchat(o) }
    C_AuctionHouse.PlaceBid(d.a.auctionID, d.total)
    local a = { o = o, q = d.q, achat = true, auctionID = d.a.auctionID }
    attente = a
    -- Annonce partie entre la recherche et le clic : le jeu ne répond rien, le bouton restait sur « Achat... ».
    -- Sans réponse en 5 s, il revient (une confirmation en retard est comptée quand même : envoyes).
    C_Timer.After(5, function()
      if attente == a then ns.fantome(a, "Pas de réponse du jeu : annonce écartée.") end
    end)
  end
  marche[o.id] = nil
  rafraichir()
end

local function bulleAchat(self, o)
  local texte, d, _, pourquoi = etatAchat(o)
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText(texte)
  if pourquoi or raisons[o] then GameTooltip:AddLine(pourquoi or raisons[o], 1, 0.82, 0, true) end
  if d then GameTooltip:AddLine("Coût : " .. lib.Argent(d.total or d.devis), 1, 1, 1) end
  GameTooltip:AddLine(("Prix max %s ; %d / %d à acheter"):format(lib.Argent(o.prixMax), o.reste, o.qte), 0.8, 0.8, 0.8)
  GameTooltip:Show()
end

local function bulleBouton(self) bulleAchat(self, self:GetParent().ordre) end

---------------------------------------------------------------------------------------------------
-- La fenêtre, onglet Acheter (Negoce#138) : une ligne par ordre d'achat, puis la réserve, puis, sous un intertitre, la
-- Surveillance (achats pour soi) ; mêmes colonnes (objet, quantité, prix max ou seuil, son bouton). Hors perso de négoce :
-- la Surveillance seule.
local L_OBJET, L_QTE, L_PRIX, L_BOUTON = 170, 40, 80, 260
local ordreSoi, etatSurveillance, menuSurveillance, bulleSurveillance, seuil -- plus bas, la Surveillance
local HAUT = 22

local function lienObjet(id)
  return select(2, C_Item.GetItemInfo(id)) or ("|cffffffff|Hitem:%d::::::::::::::::|h[%s]|h|r"):format(id, ns.nomObjet(id))
end

-- Un objet affiché se comporte comme un objet du jeu (skill ui-addon) : la vraie bulle, Maj+clic = lien, etc.
local function bulleObjet(self)
  local o = self:GetParent().ordre
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  if o.soi then
    bulleSurveillance(o.ligne, GameTooltip)
    GameTooltip:AddLine("Clic : sa carte des prix sur 7 jours", 1, 0.82, 0)
    return GameTooltip:Show()
  end
  GameTooltip:SetItemByID(o.id)
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine(("Ordre de la séance : %d à acheter, jamais au-dessus de %s"):format(o.reste, lib.Argent(o.prixMax)), 1, 0.82, 0, true)
  if o.revente then -- ordre du barème (Ordres.lua) : ce que le lot gardera, et pourquoi la quantité
    GameTooltip:AddLine(("Revente %s%s (figés au premier achat)."):format(lib.Argent(o.revente),
      o.reste > 0 and (", gain estimé " .. lib.Argent(o.gain)) or ""), 1, 1, 1, true)
    local notes = {}
    if o.reserve then notes[#notes + 1] = "en réserve : la mise (ou la famille, ou la place) ne le couvre pas encore ; il monte si un ordre tombe" end
    if o.sansPlace then notes[#notes + 1] = "plus de place dans les sacs : attendrait au courrier" end
    if o.reduit then notes[#notes + 1] = "réduit (place, famille ou mise)" end
    if o.dr == "nd" then notes[#notes + 1] = "débit non démontré : une pile au plus" end
    if o.u then notes[#notes + 1] = "se vend à l'unité" end
    if notes[1] then GameTooltip:AddLine(table.concat(notes, " ; "), 0.8, 0.8, 0.8, true) end
  end
  GameTooltip:AddLine("Clic : sa carte des prix sur 7 jours", 1, 0.82, 0)
  GameTooltip:Show()
end

local function nouvelleLigne()
  local l = CreateFrame("Frame", nil, f.contenu)
  l:SetHeight(HAUT)
  local filet = l:CreateTexture(nil, "BACKGROUND") -- une ligne de cahier, comme AC.Tableau
  filet:SetColorTexture(lib.Couleur("trait", 0.6))
  filet:SetPoint("BOTTOMLEFT")
  filet:SetPoint("BOTTOMRIGHT")
  filet:SetHeight(1)
  l.objet = CreateFrame("Button", nil, l)
  l.objet:SetPoint("LEFT")
  l.objet:SetSize(L_OBJET, HAUT)
  l.objet:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  l.objet:SetScript("OnClick", function(self, bouton)
    local o = self:GetParent().ordre
    if HandleModifiedItemClick(lienObjet(o.id)) then return end
    if bouton == "RightButton" then
      if o.soi and not o.ligne.projet then menuSurveillance(o.ligne) end
    elseif not IsModifierKeyDown() and not ns.montrerCarte(o.id, prixCarte(o.id)) then
      print(("Négoce : pas encore de carte des prix pour %s (absent du barème, ou moins de 48 heures relevées)."):format(ns.nomObjet(o.id)))
    end
  end)
  l.objet:SetScript("OnEnter", bulleObjet)
  l.objet:SetScript("OnLeave", function() GameTooltip:Hide() end)
  l.objet:SetHighlightTexture("Interface\\Buttons\\WHITE8x8", "BLEND")
  l.objet:GetHighlightTexture():SetVertexColor(lib.Couleur("rose", 0.3))
  l.icone = lib.Icone(l.objet, HAUT - 4)
  l.icone:SetPoint("LEFT", 2, 0)
  l.nom = lib.Texte(l.objet, "CarnetPetit")
  l.nom:SetPoint("LEFT", l.icone, "RIGHT", 4, 0)
  l.nom:SetPoint("RIGHT", -2, 0)
  l.nom:SetJustifyH("LEFT")
  l.nom:SetWordWrap(false)
  l.qte = lib.Texte(l, "CarnetPetit")
  l.qte:SetPoint("LEFT", L_OBJET, 0, 0)
  l.qte:SetWidth(L_QTE)
  l.qte:SetJustifyH("RIGHT")
  l.prix = lib.Texte(l, "CarnetPetit")
  l.prix:SetPoint("LEFT", L_OBJET + L_QTE, 0, 0)
  l.prix:SetWidth(L_PRIX)
  l.prix:SetJustifyH("RIGHT")
  l.bouton = lib.Bouton(l)
  l.bouton:SetSize(L_BOUTON, HAUT - 2)
  l.bouton:SetPoint("LEFT", L_OBJET + L_QTE + L_PRIX + 8, 0)
  l.bouton:SetScript("OnClick", function(self) acheter(self:GetParent().ordre) end)
  l.bouton:SetScript("OnEnter", bulleBouton)
  l.bouton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  l.bouton:SetMotionScriptsWhileDisabled(true) -- la bulle dit aussi pourquoi un bouton est grisé
  return l
end

-- Le chrono du rafraîchissement, par partie (13/12 : 46 ms par rafraîchissement, un accroc à chaque réponse de recherche) :
-- NegoceChrono[partie] = { n, ms (total), pire, dernier }, en mémoire seulement, lu par un scénario de Diagnostic.
-- ponytail: à retirer avec le scénario qui le lit une fois le coût trouvé.
NegoceChrono = {}
local function chrono(nom, t0)
  local d, c = debugprofilestop() - t0, NegoceChrono[nom] or { n = 0, ms = 0, pire = 0 }
  c.n, c.ms, c.pire, c.dernier, NegoceChrono[nom] = c.n + 1, c.ms + d, math.max(c.pire, d), d, c
  return debugprofilestop()
end
-- Les onglets (Negoce#129, #138, #142, #172) : Acheter (seul hors perso de négoce, la Surveillance seule), Vendre, Annonces,
-- Bilan (Bilan.lua). Le compte de la mise est celui de la séance : pas hors perso de négoce.
local ACHETER, VENDRE, ANNONCES, BILAN = 1, 2, 3, 4
local annonces, texteEnVente, ventes, lignesVendues -- plus bas
function rafraichir()
  cache, sacsLus = nil, nil
  if not (f and f:IsShown()) then return end
  local t0 = debugprofilestop()
  local debut = t0
  t0 = chrono("onglet", t0)
  -- Seul l'onglet affiché se recalcule (scénario negoce-chrono-3, 13/12 : Vendre coûtait 45 ms à chaque réponse de
  -- recherche, onglet Acheter ouvert) ; changer d'onglet rafraîchit.
  local surVendre, surAcheter = f.onglet == VENDRE, f.onglet == ACHETER
  if f.onglet == ANNONCES then
    local a = annonces()
    f.annoncesVide:SetShown(#a == 0)
    local v, debut = ventes()
    f.enVente:SetText(texteEnVente(a, v))
    lignesVendues(a, v, debut)
    f.annonces:SetData(a)
  end
  if surVendre then
    local v = aVendre()
    t0 = chrono("vendre : lots et hors lot", t0)
    f.vendre:SetData(v)
    t0 = chrono("vendre : tableau", t0)
    f.vendreVide:SetShown(#v == 0)
  end
  f.survEnvoi:SetText(ns.texteAEnvoyer() or "")
  local compte = select(2, ns.calculerLots())
  f.compte:SetText(ns.texteCompte(compte))
  t0 = chrono("compte", t0)
  local marchand = actif()
  local liste = {}
  if not surAcheter then chrono("tout", debut) return end
  if marchand then
    for i, o in ipairs(achats()) do liste[i] = o end
    for _, o in ipairs(enReserve) do liste[#liste + 1] = o end -- grisée, sans achat (Negoce#137)
  end
  t0 = chrono("acheter : ordres", t0)
  f.vide:SetText(not marchand and "" or compte.disponible <= 0 and
    "Pas d'ordre : la mise disponible est à zéro (tout est engagé ou mis de côté)."
    or "Pas d'ordre : rien sous le prix max du barème en ce moment.")
  f.vide:SetShown(marchand and #liste == 0)
  -- La Surveillance, sous l'intertitre (une ligne vide de place pour lui, ou celle du « pas d'ordre »).
  local nOrdres, surv = #liste, {}
  for _, l in ipairs(ns.surveillance()) do surv[#surv + 1] = l end
  for _, l in ipairs(ns.lignesProjets()) do surv[#surv + 1] = l end -- relues de Composants à chaque fois
  table.sort(surv, function(a, b) return ns.nomObjet(a.id) < ns.nomObjet(b.id) end)
  t0 = chrono("acheter : surveillance", t0)
  local saut = marchand and 1 + (nOrdres == 0 and 1 or 0) or 0 -- lignes de place avant la Surveillance
  f.intertitre:ClearAllPoints()
  f.intertitre:SetPoint("TOPLEFT", 4, -(nOrdres + saut - 1) * HAUT - 4)
  f.intertitre:SetShown(marchand)
  f.survVide:ClearAllPoints()
  f.survVide:SetPoint("TOPLEFT", 4, -(nOrdres + saut) * HAUT - 4)
  f.survVide:SetPoint("RIGHT", f.contenu)
  f.survVide:SetShown(#surv == 0)
  for _, l in ipairs(surv) do liste[#liste + 1] = ordreSoi(l) end
  for k, o in ipairs(liste) do
    local l = f.lignes[k] or nouvelleLigne()
    f.lignes[k] = l
    l.ordre, l.id = o, o.id
    l:ClearAllPoints()
    l:SetPoint("TOPLEFT", 0, -(k - 1 + (k > nOrdres and saut or 0)) * HAUT)
    l:SetPoint("RIGHT", f.contenu)
    l.icone:SetTexture(C_Item.GetItemIconByID(o.id) or 134400)
    local pour = o.soi and o.ligne.pour ~= UnitGUID("player") and lib.Personnage(o.ligne.pour)
    l.nom:SetText(ns.nomObjet(o.id) .. (pour and (" |cff9d9d9d→ %s|r"):format(pour.nom or "?") or ""))
    l.qte:SetText(o.reste == o.qte and tostring(o.qte) or ("%d / %d"):format(o.reste, o.qte))
    local p = o.soi and seuil(o.ligne) or not o.soi and o.prixMax
    l.prix:SetText(p and lib.ArgentCourt(p) or "–")
    local texte, d, suite = etatAchat(o)
    if o.reserve then texte, d = GRIS:format("en réserve"), nil end
    if o.soi then texte = etatSurveillance(o.ligne) end
    l.nom:SetTextColor(lib.Couleur(o.reserve and "efface" or "encre"))
    l.bouton:SetText(texte)
    l.bouton:SetEnabled(d ~= nil and (not attente or suite))
    l:Show()
  end
  for j = #liste + 1, #f.lignes do f.lignes[j]:Hide() end
  f.contenu:SetHeight(math.max(1, (#liste + saut + (#surv == 0 and 1 or 0)) * HAUT))
  chrono("acheter : lignes", t0)
  chrono("tout", debut)
end
ns.rafraichirMarchand = rafraichir
-- Le compte de la mise (Lot.lua), en bas des onglets Vendre et Acheter : le même que celui de la séance d'origine.
function ns.texteCompte(c)
  local a = lib.ArgentCourt
  if not NegoceDB.arrete then return "|cffff4040Bascule à faire : ouvre la boîte aux lettres|r" end
  if c.mise <= 0 then return "|cffff4040Mise à zéro|r · de côté " .. a(c.cote) end
  return ("Dispo %s%s|r · engagé %s · mise %s · de côté %s"):format(c.disponible <= 0 and "|cffff4040" or "|cffffffff",
    a(c.disponible), a(c.engage), a(c.mise), a(c.cote))
end

local function onglet(i)
  f.onglet = i
  PanelTemplates_SetTab(f, i)
  f.vueVendre:SetShown(i == VENDRE)
  f.vueAcheter:SetShown(i == ACHETER)
  f.vueAnnonces:SetShown(i == ANNONCES)
  f.vueBilan:SetShown(i == BILAN)
  f.compte:SetShown(actif())
  if i == BILAN then ns.Bilan.rafraichir(f.vueBilan) end
  if i == ANNONCES then for _, a in ipairs(annonces()) do rechercher(a.id) end end -- les objets des annonces en file (#173)
end

-- Le tableau de l'onglet Vendre (Negoce#57, #129) : de quoi décider de vendre, trié par en-tête (écart décroissant par
-- défaut ; à égalité, les lots avant le hors lot). Une ligne hors lot : ni payé, ni marge, ni âge.
local function age(t)
  local h = (time() - t) / 3600
  return h < 48 and ("%d h"):format(h) or ("%d j"):format(h / 24)
end
local function bas(o) return basHV(o.id) end
-- Marge du reste : ce que rapporte le reste vendu au moins cher, part de l'HV déduite, moins ce qu'il a coûté.
local function marge(o)
  local b = bas(o)
  return b and o.paye and o.lotReste * (math.floor(b * 0.95) - o.paye)
end
-- Le lot entier, tous frais compris : bourse du lot (ventes − achat − dépôts) + reste au moins cher, part de l'HV déduite.
-- ponytail: le dépôt d'une annonce en cours, rendu à la vente, reste compté perdu (total un peu bas sur ce qui est en vente)
local function totalLot(o)
  local b = bas(o)
  return b and o.bilan and o.bilan + o.lotReste * math.floor(b * 0.95)
end
local COLS_VENDRE = {
  { key = "objet", title = "Objet", w = 114, extensible = true, asc = true, get = function(o) return ns.nomObjet(o.id) end,
    icon = function(o) return C_Item.GetItemIconByID(o.id) or 134400 end },
  { key = "reste", title = "Reste", w = 46, align = "RIGHT", get = function(o) return o.lotReste - (o.enVente or 0) end,
    fmt = function(v, o) return v == o.achete and tostring(v) or ("%d/%d"):format(v, o.achete) end,
    tip = "Ce qui reste du lot hors de l'HV (sacs, courrier), sur ce qui a été acheté ; ce qui est en vente est dans Annonces." },
  { key = "paye", title = "Payé", w = 62, align = "RIGHT", get = function(o) return o.paye end,
    fmt = function(v) return v and lib.ArgentCourt(math.floor(v + 0.5)) or "" end, tip = "Prix d'achat à l'unité (vide hors lot)." },
  { key = "revente", title = "Revente", w = 62, align = "RIGHT", get = function(o) return o.revente end,
    fmt = function(v) return lib.ArgentCourt(v) end, tip = "La revente notée à l'achat : le plancher du lot. Hors lot : le plancher du conseil." },
  { key = "bas", title = "Moins cher", w = 68, align = "RIGHT", get = bas,
    fmt = function(v) return v and lib.ArgentCourt(v) or "–" end, tip = "Le moins cher en vente à l'HV, relevé à l'ouverture." },
  { key = "ecart", title = "Écart", w = 46, align = "RIGHT",
    get = function(o) local b = bas(o) return b and (b / o.revente - 1) end,
    fmt = function(v, o)
      if v == nil then return "–" end
      local c = select(2, ns.prixPose(o.id, o.plancher, bas(o), o.revente, o.plafond)) and "9d9d9d" or v >= 0 and "40ff40"
        or bas(o) >= (o.paye or 0) and "ffd100" or "ff6060"
      return ("|cff%s%s%d %%|r"):format(c, v >= 0 and "+" or "", math.floor(v * 100 + 0.5))
    end,
    tip = "Le moins cher par rapport à la revente (prix payé + marge). Vert : au-dessus, vendre. Ambre : entre le prix payé et la revente, la marge n'y est pas : attendre. Rouge : sous le prix payé, une perte. Gris : au-dessus du plafond (hors marché), pose au plafond." },
  { key = "marge", title = "Marge", w = 54, align = "RIGHT", get = marge, fmt = function(v, o) return o.paye and lib.ArgentSigne(v) or "" end,
    tip = "Ce que gagne ou perd le reste du lot s'il part au moins cher du moment : prix moins la part de l'HV (5 %), moins le prix payé. Vert : gain ; rouge : perte. Le lot entier, ventes faites et dépôts compris : dans la bulle." },
  { key = "offre", title = "Offre", w = 62, align = "RIGHT", get = function(o) return ns.cleOffre(o.id) end,
    fmt = function(_, o) return ns.jaugeOffre(o.id) end,
    tip = "L'offre (quantité en vente) entre son étiage habituel, à gauche, et sa crue habituelle, à droite (Bourselourde, 7 jours). Barre prune : maintenant ; taupe : le relevé d'au moins 20 min avant ; taupe clair : notre part. Près de l'étiage (vert) : poser, le prix est au plus haut. Près de la crue (rouge) : attendre l'étiage. < : sous l'étiage, le meilleur moment ; > : au-dessus de la crue. Sans étiage connu : la quantité hors les nôtres et son évolution. Chiffres dans la bulle ; ⟳ fait un relevé." },
  { key = "age", title = "Âge", w = 32, align = "RIGHT", get = function(o) return o.t0 and time() - o.t0 end,
    fmt = function(_, o) return o.t0 and age(o.t0) or "" end, tip = "Depuis le premier achat (pas de coupe au creux avant 72 h)." },
  { key = "bouton", title = "", w = 104, button = function(o) local texte, d = etatLot(o) return texte, d ~= nil end,
    click = function(o) if select(2, etatLot(o)) then poser(o) end end },
}
local function bulleVente(o, tip)
  -- la ligne survolée passe devant : son bouton est prêt au moment du clic
  if o.reste > 0 and (not marche[o.id] or marche[o.id].perime) then rechercher(o.id, true) end
  tip:SetItemByID(o.id)
  tip:AddLine(" ")
  if o.paye then
    tip:AddLine(("Lot : %d à vendre sur %d achetés à %s, jamais sous %s (la revente)."):format(o.lotReste, o.achete,
      lib.Argent(math.floor(o.paye + 0.5)), lib.Argent(o.revente)), 1, 0.82, 0, true)
  else
    tip:AddLine(("Hors lot : %d dans tes sacs, jamais sous %s."):format(o.lotReste, lib.Argent(o.plancher)), 1, 0.82, 0, true)
  end
  if o.conseil then tip:AddLine("Conseil : " .. o.conseil.texte, 1, 1, 1, true) end
  if attend(o) and not muet(o) then tip:AddLine(pourquoiAttendre(o), 1, 1, 1, true) end
  if (o.aLire or 0) > 0 then
    tip:AddLine(("%d à lire au courrier : une annonce finie, vendue ou revenue ; ouvre ta boîte."):format(o.aLire), 1, 1, 1, true)
  end
  if attente and attente.confirmer and attente.o == o then
    tip:AddLine("Le jeu demande confirmation : la maintenance de la semaine est proche.", 1, 1, 1, true)
  end
  local _, d = etatLot(o)
  if d then
    tip:AddLine(("Clic : pose %d à %s (24 h)%s."):format(d.q, lib.Argent(d.prix),
      d.auDessus and ", au plancher, au-dessus du moins cher" or ""), 1, 1, 1, true)
    if d.horsMarche then tip:AddLine("Moins cher hors marché : posé à " .. lib.Argent(d.prix), 1, 0.82, 0, true) end
  end
  ns.bulleOffre(o.id, tip)
  local m, tot = marge(o), totalLot(o)
  if m then
    tip:AddLine(("Le reste (%d) au moins cher : %s sur ce qu'il a coûté."):format(o.lotReste, lib.ArgentSigne(m)), 1, 1, 1, true)
    tip:AddLine(("Le lot entier, ventes faites et dépôts compris : %s (%+d %% sur %s payés)."):format(lib.ArgentSigne(tot),
      math.floor(tot / o.cout * 100 + 0.5), lib.Argent(o.cout)), 1, 1, 1, true)
  end
  ns.courbeOffre(o.id, tip)
end

-- La Surveillance (Negoce#83, dans l'onglet Acheter depuis #138) : une ligne par objet surveillé, rien des lots ni des ordres.
-- Le bouton d'état fait l'achat pour soi (Negoce#84) ; quantité, perso, prix fixé, Retirer : clic droit.
-- Les lignes de projet (Negoce#87, Surveillance.lua) : ni Retirer ni clic droit, Composants les tient.
local function nomPerso(guid) local p = lib.Personnage(guid) return p and p.nom or "?" end
-- L'achat pour soi passe par le mécanisme des ordres d'achat, sous un « ordre » propre à la ligne (le même objet Lua d'une
-- fois à l'autre : l'achat en attente le reconnaît), soi = true : pas d'expiration, rien au lot. Prix max d'un clic =
-- max(seuil effectif, moins cher du moment hors les miens), figé à la dernière réponse de l'HV (le devis est contrôlé
-- contre lui) ; seuil effectif = le prix fixé, sinon le seuil calculé (Donnees.lua, Negoce#85), sinon aucun.
local soi = setmetatable({}, { __mode = "k" })
function seuil(l) return l.prix or NegoceDonnees and NegoceDonnees.seuil and NegoceDonnees.seuil[l.id] end
function ordreSoi(l)
  local o = soi[l] or { id = l.id, soi = true, ligne = l }
  soi[l], o.qte, o.reste = o, l.qte, l.qte
  local m = marche[l.id]
  if m then
    o.bas = nil
    for _, x in ipairs(m.annonces) do if not x.aMoi and x.q > (x.miens or 0) then o.bas = x.prix; break end end
    o.prixMax = o.bas and math.max(seuil(l) or 0, o.bas)
  end
  return o
end
-- Le bouton : l'état de l'achat ; vert sous le seuil (ou à lui), neutre au-dessus (le seuil alerte, il ne bloque pas),
-- grisé sans achat possible. Sans réponse de l'HV (loin d'elle, ou avant la recherche) : le dernier moins cher relevé par
-- Bourselourde (NegoceDonnees.vu, Negoce#85), « vu à X il y a N min », vert sous le seuil.
local VERT = "|cff40ff40%s|r"
function etatSurveillance(l)
  local o = ordreSoi(l)
  local texte, d, suite = etatAchat(o)
  local s, vu = seuil(l), NegoceDonnees and NegoceDonnees.vu and NegoceDonnees.vu[l.id]
  if texte == "Recherche..." and vu then
    local min = math.max(0, math.floor((time() - vu.t) / 60))
    local vuA = ("vu à %s il y a %s"):format(lib.ArgentCourt(vu.p), min < 120 and min .. " min" or math.floor(min / 60) .. " h")
    return s and vu.p <= s and VERT:format(vuA) or vuA
  end
  if not d then return GRIS:format(texte:find("^rien sous") and "rien en vente" or texte) end
  return not suite and s and o.bas <= s and VERT:format(texte) or texte
end
-- Saisie d'un nombre pour une ligne : quantité (entier ≥ 1) ou prix fixé (en pièces d'or, décimales permises ; vide ou
-- 0 : plus de prix fixé).
StaticPopupDialogs.NEGOCE_SURVEILLANCE = {
  text = "%s", button1 = OKAY or "OK", button2 = CANCEL or "Annuler", hasEditBox = true, maxLetters = 12,
  timeout = 0, whileDead = true, hideOnEscape = true,
  OnShow = function(self, d)
    local box = self.GetEditBox and self:GetEditBox() or self.editBox
    box:SetText(d.champ == "qte" and tostring(d.l.qte) or d.l.prix and tostring(d.l.prix / 10000) or "")
    box:HighlightText()
  end,
  OnAccept = function(self, d)
    local box = self.GetEditBox and self:GetEditBox() or self.editBox
    local v = tonumber((box:GetText():gsub(",", ".")))
    if d.champ == "qte" then
      if v and v >= 1 then d.l.qte = math.floor(v) end
    else
      d.l.prix = v and v > 0 and math.floor(v * 10000 + 0.5) or nil
    end
    rafraichir()
  end,
  EditBoxOnEnterPressed = function(box)
    local p = box:GetParent()
    while p and not p.which do p = p:GetParent() end
    if p then StaticPopup_OnClick(p, 1) end
  end,
  EditBoxOnEscapePressed = function(box) box:GetParent():Hide() end,
}
function menuSurveillance(l)
  lib.MenuContextuel(f, function(_, root)
    root:CreateTitle(ns.nomObjet(l.id))
    root:CreateButton(("Quantité (%d)..."):format(l.qte), function()
      StaticPopup_Show("NEGOCE_SURVEILLANCE", "Combien en veux-tu ?", nil, { l = l, champ = "qte" })
    end)
    local pour = root:CreateButton("Pour")
    for _, p in ipairs(lib.Personnages()) do -- les persos du compte relevés par le socle, le connecté d'abord
      local g = p.guid
      pour:CreateRadio(p.nom or "?", function() return l.pour == g end, function() l.pour = g; rafraichir() end)
    end
    root:CreateButton(l.prix and ("Prix fixé (%s)..."):format(lib.ArgentCourt(l.prix)) or "Fixer un prix...", function()
      StaticPopup_Show("NEGOCE_SURVEILLANCE", "Prix fixé, en pièces d'or (vide : aucun) :", nil, { l = l, champ = "prix" })
    end)
    if l.prix then root:CreateButton("Sans prix fixé", function() l.prix = nil; rafraichir() end) end
    root:CreateButton("Retirer", function() ns.retirerSurveillance(l) end)
  end)
end
function bulleSurveillance(l, tip)
  tip:SetItemByID(l.id)
  tip:AddLine(" ")
  tip:AddLine(("Surveillé pour %s, %d voulu(s)%s."):format(nomPerso(l.pour), l.qte,
    l.prix and (", prix fixé " .. lib.Argent(l.prix)) or seuil(l) and (", seuil calculé " .. lib.Argent(seuil(l))) or ", sans seuil"), 1, 0.82, 0, true)
  local o = ordreSoi(l)
  if o.bas then tip:AddLine(("Moins cher en vente : %s ; prix max d'un clic : %s"):format(lib.Argent(o.bas), lib.Argent(o.prixMax)), 1, 1, 1, true) end
  if raisons[o] then tip:AddLine(raisons[o], 1, 0.82, 0, true) end
  tip:AddLine("Achat pour soi : au Journal, jamais dans un lot.", 0.8, 0.8, 0.8)
  if l.projet then tip:AddLine(("Il manque au projet « %s » de Composants."):format(l.projet), 0.8, 0.8, 0.8, true)
  else tip:AddLine("Clic droit : quantité, perso, prix fixé, retirer.", 0.8, 0.8, 0.8) end
end

-- L'en-tête (13/12, à la place du bouton du socle sous l'HV) : deux boutons, l'état dessus (skill ui-addon).
--   Scan de l'HV : le scan complet du socle (AzerothCommune.EtatHV) : sa synchro, puis Recharger (l'écrire sur le disque),
--     Scanner l'HV quand un nouveau est permis, sinon le décompte des 15 min.
--   Barème : l'âge du barème chargé (Negoce_Donnees, lu au /reload) ; plus d'une heure : Recharger le relit.
-- Le voile, sur la fenêtre seule (pas l'HV du jeu) pendant la synchro : la progression devant, plus de clic derrière, et
-- les recherches attendent (pompe) ; à la fin, tout se rafraîchit.
local ENTETE, BAREME_VIEUX = 32, 3600
local function duree(sec)
  sec = math.max(0, math.floor(sec))
  return sec < 3600 and math.floor(sec / 60) .. " min" or math.floor(sec / 3600) .. " h"
end
-- L'onglet Annonces (Negoce#172, PRD #171) : une ligne par annonce en cours du relevé de mes annonces (onglet Ventes de
-- l'HV, Ledger.lua), lots et hors lot. La quantité posée : celle de la mise_hv de l'annonce au Journal, à défaut le reste.
-- ponytail: le Journal parcouru en entier à chaque rafraîchissement de l'onglet (5 000 opérations au plus).
-- La chance de vente et le conseil (#174, Conseils.chance et Conseils.annonce) : la chance de la dernière unité à
-- l'échéance, à notre prix ; et s'il vaut mieux annuler pour reposer au prix du mode marchand (plancher du lot de l'objet, sinon
-- le marchand). Le dépôt perdu : celui du Journal pour le reste, sinon (0 : une annonce jamais vue à la pose) recalculé. Sans mu au barème ni moments à la règle : rien.
local HEURES = { 2, 8, 24 }
local function chanceEtConseil(l, a, mise, m, lotDe)
  local b, regle = bareme()
  local bo, now = b[a.id], time()
  l.chance = ns.Conseils.chance(l.devant, a.q, bo, regle and regle.moments, now, ((a.terme or now) - now) / 3600, a.unit, m.marchandise)
  if not l.chance then return end
  local o = lotDe[a.id]
  local autre -- le moins cher hors les nôtres
  for _, x in ipairs(m.annonces) do if x.q > (x.miens or (x.aMoi and x.q) or 0) then autre = x.prix; break end end
  l.conseil = ns.Conseils.annonce{ depassee = l.depassee, marche = autre, niveau = bo.n72, q = a.q,
    prix = ns.prixPose(a.id, o and o.plancher or bo.sell or 1, autre and (m.marchandise and autre or autre - 1), o and o.revente, o and o.plafond),
    depot = (mise.deposit or 0) > 0 and mise.deposit * a.q / math.max(1, mise.qty or a.q) or lib.Depot(a.id, a.q, HEURES[mise.duration] or 24) or 0 }
end
function annonces()
  local vu, mises, t = NegoceDB.owned and NegoceDB.owned[UnitGUID("player")], {}, {}
  for _, e in ipairs(NegoceDB.ledger or {}) do if e.kind == "mise_hv" and e.annonce then mises[e.annonce] = e end end
  local lotDe = {} -- le plus ancien lot de chaque objet (son plancher pour la neuve)
  if vu and vu.a and next(vu.a) then for _, o in ipairs(lots()) do lotDe[o.id] = lotDe[o.id] or o end end
  for aid, a in pairs(vu and vu.a or {}) do
    local mise = mises[aid] or {}
    local l = { annonce = aid, id = a.id, q = a.q, posee = math.max(a.q, mise.qty or 0), unit = a.unit, terme = a.terme }
    -- Devant nous, Dépassée, attente (#173) : lus sur la dernière recherche de l'objet (pas de scan), datée de sa réponse.
    local m = marche[a.id]
    if m and m.annonces and a.unit then
      l.devant, l.depassee = ns.Conseils.devant(m.annonces, a.unit, a.q, mise.memePrix)
      l.attente, l.age = ns.Conseils.attente(l.devant, (bareme())[a.id] and (bareme())[a.id].d), GetTime() - m.t
      chanceEtConseil(l, a, mise, m, lotDe)
    end
    t[#t + 1] = l
  end
  return t
end
-- La jauge de l'attente (#173) : 12 blocs pour le temps qui reste avant l'échéance, remplis par l'attente, verts si elle
-- tient, rouges sinon ; grisée au-delà de 15 min de donnée ; « N devant · X h ». Sans débit : « N devant » seul.
local VIEILLE = 15 * 60
local function jaugeAttente(a)
  if not a.devant then return "–" end
  local texte = ("%d devant"):format(a.devant)
  if a.attente then
    local reste = math.max(1, (a.terme or 0) - time()) / 3600
    local tient, plein = a.attente <= reste, math.min(BARRES, math.ceil(a.attente / reste * BARRES))
    local c = a.age > VIEILLE and "9b8a83" or tient and "808c33" or "c2534c"
    local s = ""
    for i = 1, BARRES do s = s .. bloc(i <= plein and c or "e6dfd6") end
    texte = s .. " " .. texte .. " · " .. duree(a.attente * 3600)
  end
  return a.age > VIEILLE and GRIS:format(texte) or texte
end
local function net(a) return a.q * math.floor((a.unit or 0) * 0.95) end
-- Vendu depuis 17 h (#175) : les vente_hv de ce perso au Journal depuis le début de la session (Bilan.debutSession), la
-- plus récente d'abord ; net reçu = ce qui entre moins le dépôt rendu (glossaire : Réalisé). Aucun réalisé ici (Bilan).
function ventes()
  local moi, debut, t = UnitGUID("player"), ns.Bilan.debutSession(time()), {}
  local led = NegoceDB.ledger or {}
  for i = #led, 1, -1 do
    local e = led[i]
    if e.kind == "vente_hv" and e.who == moi and e.id and (e.t or 0) >= debut then
      t[#t + 1] = { id = e.id, q = e.qty or 0, unit = e.unit or (e.gross and e.qty and e.qty > 0 and math.floor(e.gross / e.qty)),
        net = (e.money or 0) - (e.deposit or 0) }
    end
  end
  return t, debut
end
-- Le pied : En vente = annonces, unités, net à mon prix (part de l'HV, 5 %, déduite) ; Vendu = unités, net reçu.
function texteEnVente(t, v)
  local u, n = 0, 0
  for _, a in ipairs(t) do u, n = u + a.q, n + net(a) end
  local uv, nv = 0, 0
  for _, a in ipairs(v or {}) do uv, nv = uv + a.q, nv + a.net end
  return ("En vente : %d annonce%s · %d unité%s · net %s     Vendu : %d unité%s · net %s"):format(#t, #t > 1 and "s" or "",
    u, u > 1 and "s" or "", lib.ArgentCourt(n), uv, uv > 1 and "s" or "", lib.ArgentCourt(nv))
end
-- Les lignes vendues sous les annonces : l'intertitre puis une ligne grisée par vente, jamais triées avec les annonces (toutes
-- leurs valeurs de tri sont vides : le tri du socle les laisse en bas, dans l'ordre donné). vendu = le texte de chaque colonne.
function lignesVendues(t, v, debut)
  if #v == 0 then return end
  if #t == 0 then t[1] = { vendu = {} } end -- la place de « Aucune annonce en cours »
  local d = date("*t", debut)
  t[#t + 1] = { vendu = { objet = "|cffffd100Vendu depuis " .. (d.hour == 17 and d.min == 0 and "17 h"
    or date("%H h %M", debut) .. " (resynchro)") .. "|r" } }
  for _, a in ipairs(v) do
    t[#t + 1] = { id = a.id, vendu = { objet = GRIS:format(ns.nomObjet(a.id)), q = GRIS:format(a.q),
      unit = GRIS:format(a.unit and lib.ArgentCourt(a.unit) or "–"), attente = GRIS:format("net reçu " .. lib.ArgentCourt(a.net)) } }
  end
end
local COLS_ANNONCES = {
  { key = "objet", title = "Objet", w = 150, extensible = true, asc = true, get = function(a) return ns.nomObjet(a.id) end,
    fmt = function(v, a) return a.depassee and v .. " |cffff6060Dépassée|r" or v end,
    icon = function(a) return C_Item.GetItemIconByID(a.id) or 134400 end },
  { key = "q", title = "Reste", w = 60, align = "RIGHT", get = function(a) return a.q end,
    fmt = function(v, a) return v == a.posee and tostring(v) or ("%d/%d"):format(v, a.posee) end,
    tip = "Ce qui reste en vente, sur ce qui a été posé." },
  { key = "unit", title = "Mon prix", w = 70, align = "RIGHT", get = function(a) return a.unit end,
    fmt = function(v) return v and lib.ArgentCourt(v) or "–" end, tip = "Mon prix à l'unité." },
  { key = "attente", title = "Devant nous", w = 150, get = function(a) return a.attente or a.devant end,
    fmt = function(_, a) return jaugeAttente(a) end,
    tip = "Les unités qu'un acheteur prendra avant les miennes, et l'attente (devant ÷ débit) contre le temps qui reste : vert si elle tient avant l'échéance, rouge sinon ; grisé, une donnée de plus de 15 min." },
  { key = "age", title = "Lu", w = 44, align = "RIGHT", asc = true, get = function(a) return a.age end,
    fmt = function(v) return v and duree(v) or "–" end, tip = "L'âge de la recherche de l'objet ; survoler la ligne la refait en tête de file." },
  { key = "terme", title = "Échéance", w = 60, align = "RIGHT", asc = true, get = function(a) return a.terme end,
    fmt = function(v) return v and duree(v - time()) or "–" end, tip = "Le temps qui reste avant que l'annonce revienne au courrier." },
  { key = "chance", title = "Chance", w = 50, align = "RIGHT", asc = true, get = function(a) return a.chance end,
    fmt = function(v) return v and ("%d %%"):format(math.floor(v * 100 + 0.5)) or "–" end,
    tip = "La chance que la dernière unité soit partie à l'échéance : ce qui est devant nous, les ventes à venir, notre prix face à l'habitude, et ceux qui passeront devant." },
  -- Le conseil (#174) : « garder » écrit, sans effet au clic ; « Annuler » annule l'annonce (le Journal suit l'annulation).
  { key = "conseil", title = "", w = 64, button = function(a) return a.conseil and (a.conseil == "annuler" and "Annuler" or GRIS:format("garder")), a.conseil == "annuler" end,
    click = function(a) if a.conseil == "annuler" then C_AuctionHouse.CancelAuction(a.annonce) end end },
}
for _, c in ipairs(COLS_ANNONCES) do -- les lignes vendues (#175) : sans valeur de tri, leur texte tout fait
  local get, fmt, icon = c.get, c.fmt, c.icon
  if get then
    c.get = function(a) if not a.vendu then return get(a) end end
    c.fmt = function(v, a) if a.vendu then return a.vendu[c.key] or "" end return fmt(v, a) end
  end
  if icon then c.icon = function(a) return a.id and icon(a) end end
end
local function decompte(sec) return ("%d:%02d"):format(math.floor(sec / 60), sec % 60) end
local synchroAvant
local function majEntete()
  local e = lib.EtatHV and lib.EtatHV() or {}
  local b, act = f.boutonScan, nil
  if e.synchro == "lecture" then b:SetText(("2/2 Lecture %d %%"):format(e.lecture * 100))
  elseif e.synchro == "arrivee" then b:SetText(("1/2 Arrivée %d"):format(e.recu))
  elseif e.synchro == "demande" then b:SetText(("1/2 Demande… %d s"):format(e.demandeDepuis or 0))
  elseif e.prochain == 0 then b:SetText("Scanner l'HV"); act = "scan"
  elseif e.aEcrire then b:SetText("Recharger · " .. decompte(e.prochain or 0)); act = "reload"
  elseif e.prochain then b:SetText("Scan dans " .. decompte(e.prochain))
  else b:SetText("Scan : socle trop ancien") end
  b.action = act
  b:SetEnabled(act ~= nil)
  local bar = NegoceDonnees and NegoceDonnees.bareme
  local age = bar and bar.t and time() - bar.t
  local r = f.boutonBareme
  if not age then r:SetText("|cffff4040Sans barème|r"); r.action = "reload"
  elseif age > BAREME_VIEUX then r:SetText("Recharger · barème " .. duree(age)); r.action = "reload"
  else r:SetText("Barème " .. duree(age)); r.action = nil end
  r:SetEnabled(r.action ~= nil)
  -- le voile
  local v, voile = f.voile, bloque(e)
  v:SetShown(voile)
  if voile then
    v.detail:SetText(e.synchro == "lecture" and ("Lecture des annonces : %d %%"):format(e.lecture * 100)
      or ("Le serveur envoie les annonces : %d reçues"):format(e.recu))
  elseif synchroAvant then
    rechercher() -- la synchro finie : les cours ont changé, les recherches reprennent
    rafraichir()
  end
  synchroAvant = voile
end
local function bulleEntete(self)
  GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
  GameTooltip:SetText(self.titre)
  GameTooltip:AddLine(self.aide, 1, 1, 1, true)
  GameTooltip:Show()
end
local function construireEntete()
  local function bouton(titre, aide)
    local b = lib.Bouton(f)
    b:SetSize(170, 22)
    b.titre, b.aide = titre, aide
    b:SetMotionScriptsWhileDisabled(true)
    b:SetScript("OnEnter", bulleEntete)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
  end
  f.boutonScan = bouton("Scan complet de l'HV",
    "Un toutes les 15 min, demandé seul à l'ouverture de l'HV : les cours du Négoce en viennent. Pendant sa synchro, la fenêtre attend. Lu : recharger l'interface l'écrit sur le disque.")
  f.boutonScan:SetPoint("TOPLEFT", 14, -42)
  f.boutonScan:SetScript("OnClick", function(b)
    if b.action == "reload" then return ReloadUI() end
    if b.action == "scan" and lib.ScannerHV then lib.ScannerHV(); majEntete() end
  end)
  f.boutonBareme = bouton("Barème", "Les ordres d'achat et les conseils viennent du barème de Bourselourde (Negoce_Donnees, relu au /reload). Plus d'une heure : recharger l'interface le relit.")
  f.boutonBareme:SetPoint("LEFT", f.boutonScan, "RIGHT", 6, 0)
  f.boutonBareme:SetScript("OnClick", function(b) if b.action == "reload" then ReloadUI() end end)
  -- le voile : sous l'en-tête, sur les vues et les onglets du bas ; il prend les clics
  local v = CreateFrame("Frame", nil, f)
  v:SetPoint("TOPLEFT", 4, -(ENTETE + 36))
  v:SetPoint("BOTTOMRIGHT", -4, 4)
  v:SetFrameLevel(f:GetFrameLevel() + 50)
  v:EnableMouse(true)
  v.fond = v:CreateTexture(nil, "BACKGROUND")
  v.fond:SetAllPoints()
  v.fond:SetColorTexture(lib.Couleur("papier", 0.9))
  v.titre = lib.Texte(v, "CarnetTitre")
  v.titre:SetPoint("CENTER", 0, 14)
  v.titre:SetText("Synchronisation de l'HV")
  lib.Surligner(v.titre, "ambre_clair")
  v.detail = lib.Texte(v, "CarnetTexte")
  v.detail:SetPoint("TOP", v.titre, "BOTTOM", 0, -8)
  v.note = lib.Texte(v, "CarnetMentionPetite")
  v.note:SetPoint("TOP", v.detail, "BOTTOM", 0, -6)
  v.note:SetText("Achats et ventes reprennent à la fin.")
  v:Hide()
  f.voile, f.majEntete = v, majEntete
  local acc = 1
  f:HookScript("OnUpdate", function(_, dt) -- chaque seconde, chaque demi-seconde pendant la synchro
    acc = acc + dt
    if acc >= (synchroAvant and 0.5 or 1) then acc = 0; majEntete() end
  end)
end

local function construire()
  f = lib.Fenetre("NegoceMarchandFrame", "Mode marchand", L_OBJET + L_QTE + L_PRIX + L_BOUTON + 64, 340 + ENTETE)
  local function vue()
    local v = CreateFrame("Frame", nil, f)
    v:SetPoint("TOPLEFT", 0, -ENTETE)
    v:SetPoint("BOTTOMRIGHT")
    return v
  end
  f.vueVendre = vue()
  f.vueAcheter = vue()
  f.vueAnnonces = vue()
  f.vueBilan = vue()
  ns.Bilan.construire(f.vueBilan)
  local largeur
  f.vendre, largeur = lib.Tableau(f.vueVendre, COLS_VENDRE, { store = NegoceDB.sort, name = "marchand_lots", sort = "ecart",
    bottom = 40, rowH = 22, tooltip = bulleVente,
    onClick = function(o, bouton)
      if not HandleModifiedItemClick(lienObjet(o.id)) and bouton == "LeftButton" then ns.detailOffre(o.id) end
    end })
  f:SetWidth(math.max(f:GetWidth(), largeur + 50))
  -- ⟳ : relève à nouveau le moins cher de chaque ligne (une recherche par objet, pas le scan de l'HV).
  f.relever = lib.BoutonSigne(f.vueVendre, "tourner", 18)
  f.relever:SetPoint("BOTTOMRIGHT", -28, 12)
  f.relever:SetScript("OnClick", function()
    rechercher(LISTE, true) -- tous les prix d'un coup, puis le détail objet par objet
    for _, o in ipairs(aVendre()) do
      if marche[o.id] then marche[o.id].perime = true end
      rechercher(o.id)
    end
    if tContains(file, LISTE) then rechercher(LISTE, true) end
    rafraichir()
  end)
  f.relever:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Relever le moins cher de chaque ligne")
    GameTooltip:Show()
  end)
  f.relever:SetScript("OnLeave", function() GameTooltip:Hide() end)
  f.vendreVide = lib.Texte(f.vueVendre, "CarnetMention")
  f.vendreVide:SetPoint("TOPLEFT", 18, -66)
  f.vendreVide:SetPoint("RIGHT", -30, 0)
  f.vendreVide:SetJustifyH("LEFT")
  f.vendreVide:SetText("Rien à vendre : ni lot en cours, ni objet du barème dans les sacs.")
  f.annonces, largeur = lib.Tableau(f.vueAnnonces, COLS_ANNONCES, { store = NegoceDB.sort, name = "marchand_annonces", sort = "chance",
    desc = false, bottom = 56, rowH = 22,
    tooltip = function(a, tip) if a.id then tip:SetItemByID(a.id) end; if not a.vendu then rechercher(a.id, true) end end,
    onClick = function(a) if a.id then HandleModifiedItemClick(lienObjet(a.id)) end end })
  f:SetWidth(math.max(f:GetWidth(), largeur + 50))
  f.annoncesVide = lib.Texte(f.vueAnnonces, "CarnetMention")
  f.annoncesVide:SetPoint("TOPLEFT", 18, -66)
  f.annoncesVide:SetPoint("RIGHT", -30, 0)
  f.annoncesVide:SetJustifyH("LEFT")
  f.annoncesVide:SetText("Aucune annonce en cours (relevé de l'onglet Ventes de l'HV).")
  f.enVente = lib.Texte(f.vueAnnonces, "CarnetEtiquette")
  f.enVente:SetPoint("BOTTOMLEFT", 18, 38)
  f.enVente:SetPoint("RIGHT", -30, 0)
  f.enVente:SetJustifyH("LEFT")
  local function entete(texte, x, w, align)
    local t = lib.Texte(f.vueAcheter, "CarnetEtiquette")
    t:SetPoint("TOPLEFT", 14 + x, -36)
    t:SetWidth(w)
    t:SetJustifyH(align or "LEFT")
    t:SetText(texte)
    return t
  end
  entete("Objet", 4, L_OBJET)
  entete("Qté", L_OBJET, L_QTE, "RIGHT")
  entete("Prix", L_OBJET + L_QTE, L_PRIX, "RIGHT")
  f.defile = lib.Defilement(f.vueAcheter)
  f.defile:SetPoint("TOPLEFT", 14, -54)
  f.defile:SetPoint("BOTTOMRIGHT", -30, 56)
  f.contenu = CreateFrame("Frame", nil, f.defile)
  f.contenu:SetSize(1, 1)
  f.defile:SetScrollChild(f.contenu)
  f.defile:SetScript("OnSizeChanged", function(_, w) f.contenu:SetWidth(w) end)
  f.lignes = {}
  f.vide = lib.Texte(f.vueAcheter, "CarnetMention")
  f.vide:SetPoint("TOPLEFT", f.defile, 4, -8)
  f.vide:SetPoint("RIGHT", f.defile)
  f.vide:SetJustifyH("LEFT")
  f.vide:SetText("Pas d'ordre : rien sous le prix max du barème en ce moment.")
  f.intertitre = lib.Texte(f.contenu, "CarnetSousTitre")
  f.intertitre:SetText("Pour soi (Surveillance)")
  f.survVide = lib.Texte(f.contenu, "CarnetMention")
  f.survVide:SetJustifyH("LEFT")
  f.survVide:SetText("Rien de surveillé : Alt + clic sur un objet (sacs, lien du chat, HV) pour l'ajouter.")
  -- Les achats pour soi à envoyer à un autre perso (Courrier.lua, Negoce#88), sous la liste.
  f.survEnvoi = lib.Texte(f.vueAcheter, "CarnetEtiquette")
  f.survEnvoi:SetPoint("BOTTOMLEFT", 18, 38)
  f.survEnvoi:SetPoint("RIGHT", -30, 0)
  f.survEnvoi:SetJustifyH("LEFT")
  lib.Onglets(f, { "Acheter", "Vendre", "Annonces", "Bilan" }, function(i) onglet(i); rafraichir() end)
  f.compte = lib.Texte(f, "CarnetEtiquette")
  f.compte:SetPoint("LEFT", f, "BOTTOMLEFT", 12, 21)
  f.compte:SetPoint("RIGHT", -50, 0)
  f.compte:SetJustifyH("LEFT")
  f.compte:SetWordWrap(false)
  construireEntete()
  onglet(VENDRE)
  f:SetScript("OnShow", function() rafraichir(); majEntete() end)
end

-- Montrée à l'HV, sur tous les persos, collée à droite du cadre de l'HV : les quatre onglets sur le perso de négoce,
-- Acheter seul (la Surveillance seule) ailleurs.
local function placer()
  if not hvOuverte then
    if f then f:Hide() end
    return
  end
  if not f then construire() end
  if AuctionHouseFrame then
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 4, 0)
  end
  local marchand = actif()
  for i = 2, 4 do f.Tabs[i]:SetShown(marchand) end
  if f.SetTitle then f:SetTitle(marchand and "Mode marchand" or "Négoce") end
  if not f:IsShown() then onglet(marchand and VENDRE or ACHETER); f:Show(); rechercher()
  else
    if not marchand then onglet(ACHETER) elseif f.onglet == BILAN then onglet(BILAN) end
    rafraichir() -- seul l'onglet affiché est à jour
  end
end

local case -- la case de la page Négoce des options, tenue à jour par /negoce marchand
function ns.basculerMarchand()
  local p = perso(true)
  p.actif = not p.actif or nil
  if case then case:SetChecked(actif()) end
  print(actif() and "Négoce : mode marchand activé, ce perso est le perso de négoce (fenêtre des ordres à l'HV)."
    or "Négoce : mode marchand désactivé sur ce perso.")
  placer()
end

-- La bascule (Negoce#159, glossaire : Resynchroniser ; Lot.bascule) : l'arrêté neuf pris une fois, sans clic, sur ce que le perso
-- de négoce a vraiment, à la boîte aux lettres ouverte (l'or des lettres compte, vu en jeu le 12/12) et après un relevé de l'HV
-- (ses annonces, NegoceDB.owned). Ce qu'il a compté au moins cher du dernier scan net de la part de l'HV, comme un repris ;
-- revente des lots de reprise : celle du barème. Ensuite le Journal se tient d'accord avec le jeu (ADR 0008 de l'atelier).
local function boiteOuverte() return MailFrame and MailFrame:IsShown() and true or false end
local function orCompte()
  local m = {}
  for i = 1, GetInboxNumItems() do m[i] = select(5, GetInboxHeaderInfo(i)) or 0 end
  return GetMoney() + ns.Lot.orDuCourrier(m)
end
local function enMain()
  local t = {}
  for id, o in pairs(lib.Inventaire()) do
    local n = o.sacs + o.banque + o.courrier
    if n > 0 then t[id] = n end
  end
  return t
end
local dit -- « passe à l'HV » : une fois par ouverture de la boîte
local lue -- cette ouverture de la boîte a déjà été lue, ou a fait la bascule
function ns.basculer()
  if NegoceDB.bascule or not (actif() and boiteOuverte()) then return end
  local moi = UnitGUID("player")
  local vu = NegoceDB.owned and NegoceDB.owned[moi]
  if not (vu and vu.a) then -- pas de relevé de l'HV, ou un relevé d'avant qui n'a pas le détail des annonces
    if not dit then dit = true; print("Négoce : passe à l'HV puis rouvre la boîte, pour la bascule.") end
    return
  end
  -- Une boîte qui ne montre pas toutes ses lettres (plus de 50) : leur or et leurs objets manqueraient à l'arrêté.
  local montrees, total = GetInboxNumItems()
  if (total or montrees) > montrees then
    if not dit then dit = true; print("Négoce : vide un peu la boîte puis rouvre-la, pour la bascule (plus de 50 lettres).") end
    return
  end
  local lots, c = ns.calculerLots()
  lue = true
  NegoceDB.arrete = ns.Lot.bascule(lots, c, time(), orCompte(), enMain(), vu.a, function(id)
    local x = lib.Cours(id)
    return x and x.min and math.floor(x.min * 0.95)
  end, moi, function(id) local l = (bareme())[id] return l and l.rv end)
  NegoceDB.bascule = time()
  print(("Négoce : bascule faite sur ce que tu as vraiment ; mise relevée à %s, dont %d lot(s) de reprise."):format(
    lib.Argent(NegoceDB.arrete.mise), #NegoceDB.arrete.lots))
  if ns.rafraichirMarchand then ns.rafraichirMarchand() end
end
-- La boîte lue (Negoce#156, #157, glossaire : À lire au courrier, Constat ; Lot.lireLaBoite) : après la bascule, une fois par
-- ouverture de la boîte, sur le perso de négoce. Ce qu'il a en main (sacs, banque, lettres) contre le stock rejoué du
-- Journal : les annonces à lire sont tranchées (revenues ou vendues), puis ce qui diffère encore est inscrit en constats.
-- Boîte fermée, les lettres ne sont pas relevées : rien n'est constaté. Une boîte qui ne montre pas toutes ses lettres (plus
-- de 50) non plus : ce qui n'est pas montré passerait pour vendu ou sorti.
function ns.lireLaBoite()
  if lue or not NegoceDB.bascule or not (actif() and boiteOuverte()) then return end
  local montrees, total = GetInboxNumItems()
  if (total or montrees) > montrees then return end
  lue = true
  local _, c = ns.calculerLots()
  for _, o in ipairs(ns.Lot.lireLaBoite(c, enMain(), UnitGUID("player"), time())) do
    local kind, id, qty, money = o.kind, o.id, o.qty, o.money
    o.kind, o.id, o.qty, o.money, o.who = nil, nil, nil, nil, nil
    ns.ledgerLog(kind, id, qty, money, o)
  end
  -- L'or (Negoce#158, glossaire : Constat, Égalité de la mise) : la bourse et les lettres contre l'or rejoué ; la différence est un
  -- constat d'or (apport ou retrait). Pas tant que de l'or est en route : au dernier relevé de l'HV, une ligne « vendu » dont
  -- l'or n'était pas encore arrivé au courrier (enRoute, Ledger.lua). Une vente faite depuis ce relevé n'est ni au Journal ni
  -- au courrier : elle ne fausse rien.
  local moi = UnitGUID("player")
  local vu = NegoceDB.owned and NegoceDB.owned[moi]
  local attente = time() < (vu and vu.enRoute or 0)
  local _, c2 = ns.calculerLots()
  local o = not attente and c2.argent[moi] and ns.Lot.constaterOr(c2.argent[moi], orCompte(), moi)
  if o then ns.ledgerLog("constat", nil, nil, o.money, { name = "Or", src = o.src }) end
  if ns.rafraichirMarchand then ns.rafraichirMarchand() end
end
-- Le courrier relevé d'abord (le socle, sur ce même évènement) : la bascule ou la lecture passe juste après.
local boite = CreateFrame("Frame")
boite:RegisterEvent("MAIL_INBOX_UPDATE")
boite:SetScript("OnEvent", function()
  if not lue then C_Timer.After(0.5, function() if NegoceDB.bascule then ns.lireLaBoite() else ns.basculer() end end) end
end)
if MailFrame then MailFrame:HookScript("OnHide", function() dit, lue = nil, nil end) end

-- Le réglage des options (champ reglages de lib.Regrouper, posé une fois à l'entrée en jeu) : la case du mode marchand.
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
for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED",
  "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_POST_ERROR", "AUCTION_HOUSE_SHOW_ERROR",
  "BAG_UPDATE_DELAYED", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_PURCHASE_COMPLETED", "PLAYER_MONEY",
  "COMMODITY_PRICE_UPDATED", "COMMODITY_PRICE_UNAVAILABLE", "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED",
  "UI_ERROR_MESSAGE" }) do
  ev:RegisterEvent(e)
end
ev:SetScript("OnEvent", function(_, event, a1, a2)
  cache, sacsLus = nil, nil
  if event == "AUCTION_HOUSE_SHOW" or event == "AUCTION_HOUSE_CLOSED" then
    hvOuverte = event == "AUCTION_HOUSE_SHOW"
    if hvOuverte and actif() and time() - (perso().seance or 0) > DUREE_SEANCE then perso().seance = time() end
    if attente and attente.marchandise and not attente.confirme then C_AuctionHouse.CancelCommoditiesPurchase() end
    file, enCours, attente, raisons = {}, nil, nil, {}
    if hvOuverte then
      for id, m in pairs(marche) do if GetTime() - (m.t or 0) > GARDE then marche[id] = nil end end
      wipe(apercu)
    end
    placer()
  elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then surReponse(a1, lireMarchandise(a1))
  elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
    if type(a1) == "table" and a1.itemID then surReponse(a1.itemID, lireObjet(a1)) end
  elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
    lireListe()
    if enCours == LISTE then enCours = nil end -- la liste est montrée : les recherches objet par objet
    pompe()
    rafraichir()
  elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
    enCours = nil -- le jeu accepte la recherche suivante (une réponse en retard est lue quand même)
    pompe()
  elseif event == "AUCTION_HOUSE_AUCTION_CREATED" or event == "AUCTION_HOUSE_POST_ERROR" or event == "AUCTION_HOUSE_SHOW_ERROR"
    or event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
    -- La réponse à la pose ou à l'achat en attente (une erreur libère l'un ou l'autre) ; l'achat d'un autre : rien.
    -- Un achat d'objet envoyé est compté à sa confirmation, même en retard (envoyes).
    local a, achat = attente, event == "AUCTION_HOUSE_PURCHASE_COMPLETED"
    if achat then compter(a1) end
    if a and (event == "AUCTION_HOUSE_SHOW_ERROR" or (achat and a.achat and a.auctionID == a1) or (not achat and not a.achat)) then
      if a.marchandise then -- confirmé : la réponse viendra par COMMODITY_PURCHASE_*
        if not a.confirme then return abandonner("Le jeu a refusé l'achat.") end
        return rafraichir()
      end
      attente = nil
      if event == "AUCTION_HOUSE_AUCTION_CREATED" then
        a.o.reste = math.max(0, a.o.reste - a.q)
      end
      if not achat then rechercher(a.o.id, true) end
    end
    rafraichir()
  elseif event == "UI_ERROR_MESSAGE" then
    -- « Objet introuvable. » après notre PlaceBid : une annonce fantôme ; retenue, le bouton se libère, l'objet est relu
    local a = attente
    if not (a and a.auctionID) or (a1 ~= ERR_ITEM_NOT_FOUND and a2 ~= ERR_ITEM_NOT_FOUND) then return end
    return ns.fantome(a, "Annonce fantôme (l'HV la montre mais ne la vend pas) : écartée.")
  elseif event == "COMMODITY_PRICE_UPDATED" then -- le devis : prix à l'unité, total
    local a = attente
    if not (a and a.marchandise and not a.confirme) then return end
    -- le devis d'un achat lancé dans l'HV du jeu (sa fenêtre d'achat est ouverte) n'est pas le nôtre
    if AuctionHouseFrame and AuctionHouseFrame.BuyDialog and AuctionHouseFrame.BuyDialog:IsShown() then return end
    if type(a2) ~= "number" then return abandonner("Devis illisible : achète dans l'HV du jeu.") end
    if a2 > a.q * a.o.prixMax then
      return abandonner(("Devis de %s pour %d, plus que %d × le prix max : annulé (des annonces sont parties entre-temps).")
        :format(lib.Argent(a2), a.q, a.q))
    end
    a.devis = a2
    -- Le bouton revient au clic 1 quand le devis expire (ce minuteur n'achète rien : il annule le devis).
    C_Timer.After(C_AuctionHouse.GetQuoteDurationRemaining() + 0.1, function()
      if attente == a and not a.confirme and C_AuctionHouse.GetQuoteDurationRemaining() <= 0 then abandonner("Devis expiré : redemande-le.") end
    end)
    rafraichir()
  elseif event == "COMMODITY_PURCHASE_SUCCEEDED" or event == "COMMODITY_PURCHASE_FAILED" or event == "COMMODITY_PRICE_UNAVAILABLE" then
    -- Seul un achat confirmé d'ici est compté (envoyes.marchandise, même HV fermée) ; un succès avant notre Confirmer est
    -- l'achat d'un autre (l'HV du jeu).
    if event == "COMMODITY_PURCHASE_SUCCEEDED" then compter("marchandise")
    elseif event == "COMMODITY_PURCHASE_FAILED" then envoyes.marchandise = nil end
    local a = attente
    if a and a.marchandise and (a.confirme or event ~= "COMMODITY_PURCHASE_SUCCEEDED") then
      if event ~= "COMMODITY_PURCHASE_SUCCEEDED" then
        return abandonner(event == "COMMODITY_PURCHASE_FAILED" and "L'achat a échoué (le prix a changé ?)." or "Le jeu n'a pas de prix (plus assez en vente).")
      end
      attente = nil
    end
    rafraichir()
  else -- sacs (ou bourse) à jour : un ordre sans prix (pile verrouillée pendant sa pose, objet arrivé depuis) est recherché
    if hvOuverte then
      for _, o in ipairs(aVendre()) do if o.reste > 0 and not marche[o.id] then rechercher(o.id) end end
    end
    rafraichir()
  end
end)
