-- Négoce, le Lot et la mise (ADR 0006 de l'atelier de l'auteur ; glossaire : Lot, Repris, Arrêté, Mise, Mis de côté) : un seul calcul,
-- en Lua pur, sans aucune API du jeu. L'add-on le lit en jeu (fichier du TOC, avant le Journal) ; le script de séance de
-- l'atelier de l'auteur exécute ce même fichier avec lua5.4 (dofile). Valide sous Lua 5.1 (le jeu, luajit) et 5.4 : ni //, ni goto, ni opérateurs binaires.
--
--   lots, compte, arrete = Lot.calculer(arrete, journal, options)
-- arrete : l'état de la mise à un instant passé (NegoceDB.arrete, sinon Lot.PREMIER) ; journal : les opérations qui suivent,
-- dans l'ordre (NegoceDB.ledger, Ledger.lua) ; options = { tout = true } : l'historique (tous les lots de l'appel). Rend :
--   lots    { { cle, id, seance, who, achete, reste, enVente, cout, depots, ventes, vendu, retours, revente, prixMax, qteOrdre (la quantité de l'ordre, figée au premier clic : qo), t0, fin,
--             misePrix, solde, resultat }, … }, du plus ancien au plus récent : les ouverts, et les soldés depuis moins de GARDE
--             (au-delà, leur résultat est déjà dans la mise), ou avec tout, aussi tous les soldés pendant l'appel ;
--             reste = ni vendu ni repris (où il est : l'état du jeu le dit)
--   compte  { mise, cote (mis de côté), envoye, engage, disponible, aEnvoyer, apport, horsLot = { ventes HV hors lot de moins de GARDE },
--             annonces = { les annonces ouvertes, de la plus ancienne à la plus récente (Negoce#155) }, stock, argent = { [who] =
--             l'or rejoué }, ecartMise = l'écart de l'égalité de la mise (0 attendu ; nil sans or de référence) }
--   arrete  l'arrêté après ces opérations : Ledger.lua le passe sur les opérations qu'il va oublier et l'enregistre.
--   Lot.rejouer, Lot.sessions, Lot.latent : le compte à une suite d'instants, le réalisé des sessions et le latent du stock (onglet
--   Bilan, Negoce#142, #151). compte.realise : le réalisé cumulé depuis l'arrêté (glossaire : Réalisé).
--   Lot.bascule : l'arrêté neuf de la bascule sur l'état réel (Negoce#159, en fin de fichier) ; Lot.reparerCouts : ses lots de
--   reprise au prix moyen réellement payé (13/12).
--   Lot.releverAnnonces : les opérations que dit le relevé de mes annonces à l'HV (ventes, poses qu'on n'avait pas vues, à lire).
--   Lot.lireLaBoite, Lot.constater : à la boîte ouverte, le sort des annonces à lire et les constats (Negoce#156, #157).
-- Le stock rejoué (glossaire : Nature, Constat ; ADR 0008 de l'atelier, Negoce#157) : pour un perso qui a un stock de référence
--   (stock[who], posé par la bascule), ce qu'il a EN MAIN de chaque objet (sacs + banque + lettres), rejoué nature par nature :
--   achat (HV, marchand), fabrication : + ; vente au marchand, consommation : − ; pose : − (les unités partent en annonce) ;
--   retour d'une annonce : + (dans les lettres) ; vente d'une annonce : rien ; lettre envoyée : − pour l'expéditeur, + pour le
--   destinataire s'il est à moi (reçue : rien, déjà comptée) ; constat : sa quantité signée. Rendu dans compte.stock.
--   Le constat (inscrit par le Négoce quand le jeu contredit ce stock) ne crée jamais de valeur : apparu, le stock seulement
--   (coût nul, hors lot) ; sorti, d'abord le hors lot en main, puis une perte du plus ancien lot ouvert (reste baisse, perdu monte :
--   son résultat porte le coût, sans autre écriture). Des objets de lot envoyés à un autre joueur : une perte aussi (contre
--   remboursement : sa recette, au prorata des unités de la lettre).
--   À lire au courrier (glossaire, Negoce#156) : annonce_finie marque une annonce absente de l'HV après son terme (aLire) ; ses
--   unités restent en annonce (enVente) et sont comptées par lot (aLire) jusqu'à ce que la boîte tranche (retour_hv, vente_hv).
-- L'or rejoué et l'égalité de la mise (glossaire ; Negoce#158) : pour un perso qui a un or de référence (argent[who], posé par
--   la bascule : bourse + lettres), chaque opération y ajoute son money (ce qui entre ou sort de la bourse ; pas un apport, une
--   fabrication, une consommation ni un repris, qui ne bougent pas d'or ; l'or d'une lettre d'un de mes persos : à l'envoi).
--   L'égalité, toujours vraie pour le perso de négoce : son or = mise + mis de côté pas envoyé + ce que les lots pas encore rangés
--   ont rendu moins ce qu'ils ont coûté. Elle est tenue à chaque opération : l'or qui bouge sans qu'une règle l'ait porté à un lot
--   ou à la mise est hors lot : une entrée est un apport (l'or reçu d'un de mes persos…) ; une sortie (achat hors ordre ou pour
--   soi, achat au marchand, or envoyé) prend sur le mis de côté en attente, puis sur la mise (un retrait).
--   Le constat d'or (constat sans objet, money signé : le jeu contredit l'or rejoué, à la boîte ouverte) : un apport ou un
--   retrait, à la mise seule ; jamais un résultat de lot, jamais le mis de côté.
-- L'annonce (glossaire, ADR 0008 de l'atelier, Negoce#155) : une mise_hv qui porte l'identifiant que le jeu lui donne (annonce)
--   ouvre une annonce { annonce, id, who, reste, q0, unit, depot, t, terme, parts = { { cle du lot, n }, … }, hors } : ses unités
--   viennent des lots ouverts du perso, le plus ancien d'abord, chacun jusqu'à ce qu'il n'a pas déjà en annonce (reste − enVente),
--   le reste hors lot ; c'est figé : la vente_hv et le retour_hv qui portent cet identifiant vont à ces lots-là, pas « au plus
--   ancien ». Une vente_hv sans identifiant connu (une ancienne opération) prend la plus ancienne annonce ouverte de l'objet ;
--   une vente au marchand, un repris : seulement ce qui n'est pas en annonce (c'est dans les sacs).
-- Règles (glossaire : Lot) :
--   un achat_hv qui porte une revente (et pas soi) fait partie du lot (objet, séance) ;
--   les ventes (HV, marchand) du perso qui a acheté le lot le consomment, le plus ancien d'abord, jusqu'à son reste ; un
--   repris aussi : les objets d'un lot ouvert de l'expéditeur, envoyés par courrier à un autre de mes persos, à la valeur à
--   l'unité notée sur la lettre par le Journal (sans valeur : au prix payé, résultat nul), pas contre remboursement ; un
--   courrier reçu de mes persos par l'acheteur, avec des objets repris, annule ces repris (le plus récent d'abord : un
--   aller-retour) ; une vente HV qui ne va à aucun lot est hors lot ; la part hors lot d'une vente (HV, marchand) du perso
--   de négoce est un apport, aussitôt (12/12 : fabrications, récoltes) ;
--   une mise en vente charge son dépôt aux lots ouverts de l'objet (du même perso), le plus ancien d'abord, à l'unité, jusqu'à
--   leur reste ; la part hors lot, posée par le perso de négoce, à la mise (apport négatif : la vente rend le dépôt, comme
--   pour un lot) ; un retour compte aux lots de son annonce ;
--   résultat d'un lot soldé = ventes − achat − dépôts : un gain va pour moitié à la mise, pour moitié au mis de côté, une
--   perte à la mise seule ; engagé = ce que les lots ouverts n'ont pas encore rendu ; envoyé = l'or que le perso de négoce
--   envoie par courrier à un autre de mes persos, plus les repris ; ce qu'un envoi d'or prend au-delà du mis de côté en
--   attente (cote − envoyé) est un retrait : la mise baisse d'autant (apport négatif), l'envoyé non ;
--   un apport (/negoce apport) passe de l'or du mis de côté à la mise (money < 0 : de la mise au mis de côté) ; apport = leur
--   somme (avec les ventes hors lot), ce que la mise doit au joueur et pas aux gains.
local _, ns = ...
local Lot = {}

local ENVOI = 100000 -- seuil d'envoi du mis de côté au perso banque (10 po)
-- ponytail: un lot soldé et une vente hors lot restent visibles 2 jours après la dernière opération (ce que lisent l'onglet
-- et la séance d'origine), puis le lot passe dans la mise. Un ordre expire 12 h après sa séance : un lot soldé depuis
-- plus de 2 jours ne reçoit plus d'achat, c'est ce qui permet de l'oublier sans changer le résultat.
local GARDE = 2 * 86400
Lot.GARDE = GARDE

-- L'arrêté par défaut, tant que la bascule n'a pas eu lieu (Lot.bascule) : mise à zéro, rien de côté, aucun lot.
Lot.PREMIER = { mise = 0, cote = 0, envoye = 0 }

local function copie(t)
  if type(t) ~= "table" then return t end
  local c = {}
  for k, v in pairs(t) do c[k] = copie(v) end
  return c
end

-- Un résultat réalisé : gain moitié mise, moitié mis de côté ; perte, la mise seule.
local function realiser(e, r)
  if r > 0 then e.mise, e.cote = e.mise + r / 2, e.cote + r / 2 else e.mise = e.mise + r end
end

-- De l'or qui sort hors lot (envoyé à un de mes persos, achat hors ordre…) : pris sur le mis de côté en attente (les gains des
-- lots soldés pas encore rangés compris), compté envoyé ; au-delà c'est un retrait : la mise baisse d'autant (apport négatif).
local function sortir(e, montant)
  local attente = e.cote - e.envoye
  for _, l in ipairs(e.lots) do
    local r = l.ventes - l.cout - l.depots
    if l.reste <= 0 and r > 0 then attente = attente + r / 2 end
  end
  local retrait = math.max(0, montant - math.max(0, attente))
  e.envoye, e.mise, e.apport = e.envoye + montant - retrait, e.mise - retrait, e.apport - retrait
end

-- Le coût moyen à l'unité d'un lot (ce qu'ont coûté ses unités : achat, ou valeur de reprise).
local function cmu(l) return l.achete > 0 and l.cout / l.achete or 0 end

-- L'égalité de la mise : ce que l'or du perso de négoce doit valoir, d'après la mise et les lots (rangés ou non).
local function orDu(e)
  local s = e.mise + e.cote - e.envoye
  for _, l in ipairs(e.lots) do s = s + l.ventes - l.cout - l.depots end
  return s
end

-- q unités de l'objet réparties sur les lots ouverts du perso who (de n'importe quel perso si who est nil), le plus ancien
-- d'abord, chacun jusqu'à son reste (libre : jusqu'à ce qu'il n'a pas en annonce) : { { lot, n }, … } et ce qui n'a trouvé aucun lot.
local function repartir(e, id, who, q, libre)
  local pris = {}
  for _, l in ipairs(e.lots) do
    if q <= 0 then break end
    local dispo = l.reste - (libre and l.enVente or 0)
    if l.id == id and dispo > 0 and (who == nil or l.who == who) then
      local n = math.min(q, dispo)
      pris[#pris + 1], q = { l, n }, q - n
    end
  end
  return pris, q
end

-- Les unités qui sortent des sacs (vendues au marchand, reprises) : elles quittent le reste de leur lot, jamais sa part en annonce.
local function consommer(e, id, who, q, t)
  local pris, hors = repartir(e, id, who, q, true)
  for _, p in ipairs(pris) do p[1].reste, p[1].vendu, p[1].fin = p[1].reste - p[2], p[1].vendu + p[2], t end
  return pris, hors
end

-- Les unités d'un lot qui sortent sans recette (constat « sorti », envoi à un autre joueur) : une perte du lot, le plus ancien
-- d'abord, jamais sa part en annonce.
local function perdre(e, id, who, q, t)
  local pris, hors = repartir(e, id, who, q, true)
  for _, p in ipairs(pris) do
    p[1].reste, p[1].perdu, p[1].fin = p[1].reste - p[2], (p[1].perdu or 0) + p[2], t
    e.realise = e.realise - cmu(p[1]) * p[2]
  end
  return pris, hors
end

-- Le stock rejoué : n unités de plus (ou de moins) en main, pour un perso qui a un stock de référence.
local function bouger(e, who, id, n)
  local s = who and e.stock[who]
  if s and id and n ~= 0 then s[id] = (s[id] or 0) + n end
end

local function lotDeCle(e, cle)
  for _, l in ipairs(e.lots) do if l.cle == cle then return l end end
end

-- Les annonces ouvertes de l'objet pour ce perso, de la plus ancienne à la plus récente.
local function annoncesDe(e, id, who)
  local t = {}
  for _, a in pairs(e.annonces) do if a.id == id and a.who == who then t[#t + 1] = a end end
  table.sort(t, function(x, y) if x.t ~= y.t then return x.t < y.t end return x.annonce < y.annonce end)
  return t
end

-- n unités de l'annonce a vendues pour argent (o : la vente) : aux lots de ses parts, dans l'ordre, puis à sa part hors lot
-- (un apport si c'est le perso de négoce, et notée hors lot). L'annonce vide se ferme.
local function vendreAnnonce(e, a, n, argent, o)
  local u, r = argent / n, n
  local rendu = (a.depot or 0) / a.q0 -- le dépôt rendu à l'unité : payé à la pose, rendu à la vente, il ne compte pas au réalisé
  for _, p in ipairs(a.parts) do
    local m, l = math.min(r, p[2]), lotDeCle(e, p[1])
    if m > 0 and l then
      e.realise = e.realise + (u - rendu - cmu(l)) * m
      l.reste, l.vendu, l.enVente, l.fin, l.ventes = l.reste - m, l.vendu + m, l.enVente - m, o.t, l.ventes + u * m
      p[2], r = p[2] - m, r - m
    end
  end
  local hors = math.min(r, a.hors)
  if hors > 0 then
    a.hors = a.hors - hors
    if a.who == e.negoce then e.mise, e.apport = e.mise + u * hors, e.apport + u * hors end
    e.horsLot[#e.horsLot + 1] = { t = o.t, id = a.id, name = o.name, who = a.who, qty = hors, money = u * hors,
      gross = (o.gross or (o.unit or a.unit or 0) * n) * hors / n }
  end
  a.reste = a.reste - n
  if a.reste <= 0 then e.annonces[a.annonce] = nil end
end

-- n unités de l'annonce revenues (annulée, expirée ; toutes sans n) : elles ne sont plus en annonce mais en main (dans les
-- lettres), un retour compté à leurs lots ; l'annonce vide se ferme (une part peut être revenue, le reste vendu).
local function revenirAnnonce(e, a, n)
  n = math.min(n or a.reste, a.reste)
  local r = n
  for _, p in ipairs(a.parts) do
    local m, l = math.min(r, p[2]), lotDeCle(e, p[1])
    if m > 0 and l then
      e.realise = e.realise - (a.depot or 0) * m / a.q0 -- le dépôt de ces unités est perdu
      l.enVente, l.retours, p[2], r = l.enVente - m, l.retours + 1, p[2] - m, r - m
    end
  end
  a.hors, a.reste = a.hors - math.min(r, a.hors), a.reste - n
  bouger(e, a.who, a.id, n)
  if a.reste <= 0 then e.annonces[a.annonce] = nil end
end

local HEURES = { 2, 8, 24 } -- les durées d'une annonce de Forever (1, 2, 3), quand la mise_hv ne porte pas son terme

local SANS_OR = { apport = true, fabrication = true, consommation = true, repris = true, courrier_recu = true }

local function nature(e, o)
  local k, q, argent = o.kind, o.qty or 0, o.money or 0
  if (o.t or 0) > e.dernier then e.dernier = o.t end
  if o.who and e.argent[o.who] and not SANS_OR[k] then e.argent[o.who] = e.argent[o.who] + argent end
  if k == "achat_hv" and o.revente and not o.soi and o.id then
    local seance = o.seance or 0
    local cle, l = o.id .. ":" .. seance, nil
    for _, x in ipairs(e.lots) do if x.cle == cle then l = x end end
    if not l then
      l = { cle = cle, id = o.id, seance = seance, who = o.who, achete = 0, reste = 0, enVente = 0, cout = 0, depots = 0, ventes = 0,
        vendu = 0, retours = 0, revente = o.revente, prixMax = o.pm, qteOrdre = o.qo, t0 = o.t }
      e.lots[#e.lots + 1] = l
      if e.tous then e.tous[#e.tous + 1] = l end
      e.negoce = e.negoce or o.who -- le perso de négoce : celui qui achète les lots
    end
    l.achete, l.reste, l.cout = l.achete + q, l.reste + q, l.cout - argent
    bouger(e, o.who, o.id, q)
  elseif k == "achat_hv" or k == "achat_marchand" or k == "fabrication" then -- hors lot : le stock seulement
    bouger(e, o.who, o.id, q)
  elseif k == "consommation" then
    bouger(e, o.who, o.id, -q)
  elseif k == "annonce_finie" then -- absente de l'HV après son terme : à lire au courrier
    if e.annonces[o.annonce] then e.annonces[o.annonce].aLire = true end
  elseif k == "constat" and not o.id then -- d'or : un apport ou un retrait, à la mise seule
    if o.who == e.negoce then e.mise, e.apport = e.mise + argent, e.apport + argent end
  elseif k == "constat" and o.id and o.who then
    if q < 0 then
      local enLot = 0 -- ce que les lots ouverts du perso ont en main ; le reste du stock est hors lot, et sort d'abord
      for _, l in ipairs(e.lots) do if l.id == o.id and l.who == o.who then enLot = enLot + l.reste - l.enVente end end
      local horsLot = math.max(0, (e.stock[o.who] and e.stock[o.who][o.id] or 0) - enLot)
      perdre(e, o.id, o.who, -q - horsLot, o.t)
    end
    bouger(e, o.who, o.id, q)
  elseif (k == "vente_hv" or k == "vente_marchand") and o.id and q > 0 then
    -- Une vente à l'HV vient d'une annonce : la sienne (o.annonce), sinon les plus anciennes ouvertes de l'objet (une ancienne
    -- opération, sans identifiant) ; ce qui dépasse suit la règle d'avant, comme une vente au marchand.
    if k == "vente_hv" then
      local a = o.annonce and e.annonces[o.annonce]
      for _, x in ipairs(a and { a } or o.annonce and {} or annoncesDe(e, o.id, o.who)) do
        local n = math.min(q, x.reste)
        if n > 0 then
          vendreAnnonce(e, x, n, argent * n / q, o)
          argent, q = argent - argent * n / q, q - n
        end
      end
      if q <= 0 then return end
    end
    -- Ce qui ne vient d'aucune annonce sort des sacs (une vente au marchand, une ancienne vente HV sans identifiant).
    if not o.annonce then bouger(e, o.who, o.id, -q) end
    local pris, hors = consommer(e, o.id, o.who, q, o.t)
    for _, p in ipairs(pris) do
      p[1].ventes, e.realise = p[1].ventes + argent * p[2] / q, e.realise + (argent / q - cmu(p[1])) * p[2]
    end
    if hors > 0 and o.who == e.negoce then e.mise, e.apport = e.mise + argent * hors / q, e.apport + argent * hors / q end
    if hors > 0 and k == "vente_hv" then
      e.horsLot[#e.horsLot + 1] = { t = o.t, id = o.id, name = o.name, who = o.who, qty = hors, money = argent * hors / q,
        gross = (o.gross or (o.unit or 0) * q) * hors / q }
    end
  elseif k == "repris" and o.id and q > 0 then -- payé sur le mis de côté : compté dans l'envoyé
    for _, p in ipairs((consommer(e, o.id, nil, q, o.t))) do
      local v = argent * p[2] / q
      p[1].ventes, e.envoye, e.realise = p[1].ventes + v, e.envoye + v, e.realise + v - cmu(p[1]) * p[2]
    end
  elseif k == "apport" then
    e.mise, e.cote, e.apport = e.mise + argent, e.cote - argent, e.apport + argent
  elseif k == "mise_hv" and o.id and q > 0 then
    -- Avec son identifiant (o.annonce), la pose ouvre une annonce et ne prend aux lots que ce qu'ils n'ont pas déjà en annonce
    -- (une annonce expirée garde ses unités jusqu'à ce que la boîte dise leur sort : ce qu'on repose avant est hors lot).
    if o.annonce and e.annonces[o.annonce] then return end -- déjà ouverte (inscrite deux fois : au relevé et à sa création)
    bouger(e, o.who, o.id, -q)
    -- Sans identifiant (une ancienne opération) : la règle d'avant, le dépôt jusqu'à tout le reste du lot.
    local pris, hors = repartir(e, o.id, o.who, q, o.annonce ~= nil)
    for _, p in ipairs(pris) do p[1].depots, p[1].misePrix = p[1].depots - argent * p[2] / q, o.unit end
    if hors > 0 and o.who == e.negoce then e.mise, e.apport = e.mise + argent * hors / q, e.apport + argent * hors / q end
    if o.annonce then
      local a = { annonce = o.annonce, id = o.id, who = o.who, reste = q, q0 = q, unit = o.unit, depot = -argent, t = o.t,
        terme = o.terme or o.t + (HEURES[o.duration or 3] or 24) * 3600, parts = {}, hors = hors }
      for i, p in ipairs(pris) do p[1].enVente, a.parts[i] = p[1].enVente + p[2], { p[1].cle, p[2] } end
      e.annonces[o.annonce] = a
    end
  elseif k == "retour_hv" and o.annonce then
    if e.annonces[o.annonce] then revenirAnnonce(e, e.annonces[o.annonce], q > 0 and q or nil) end
  elseif k == "retour_hv" and o.id then
    -- Sans identifiant : une ancienne opération (un retour lu au courrier, avant Negoce#156), comptée aux plus anciens lots ouverts.
    for _, p in ipairs((repartir(e, o.id, o.who, q))) do p[1].retours = p[1].retours + 1 end
  elseif k == "courrier_envoye" and o.who and not (o.pour and o.pour ~= o.who) then
    -- À un autre joueur (pour : le GUID du destinataire s'il est à moi) : ce qui vient d'un lot en sort, une perte ; contre
    -- remboursement, sa recette, au prorata des unités de la lettre.
    -- ponytail: le remboursement est compté à l'envoi ; une lettre refusée revient sans que le lot le sache (le constat le dira).
    local total = 0
    for _, x in ipairs(o.objets or {}) do total = total + (x.id and x.count or 0) end
    for _, x in ipairs(o.pour and {} or o.objets or {}) do
      if x.id and (x.count or 0) > 0 then
        bouger(e, o.who, x.id, -x.count)
        for _, p in ipairs((perdre(e, x.id, o.who, x.count, o.t))) do
          p[1].ventes, e.realise = p[1].ventes + (o.cod or 0) * p[2] / total, e.realise + (o.cod or 0) * p[2] / total
        end
      end
    end
  elseif k == "courrier_envoye" and o.who then -- à un autre de mes persos
    for _, x in ipairs(o.objets or {}) do
      if x.id and (x.count or 0) > 0 then bouger(e, o.who, x.id, -x.count); bouger(e, o.pour, x.id, x.count) end
    end
    if e.argent[o.pour] then e.argent[o.pour] = e.argent[o.pour] - argent end -- l'or de la lettre, compté dès l'envoi
    -- au-delà du mis de côté en attente, c'est un retrait (12/12)
    if o.who == e.negoce and argent < 0 then sortir(e, -argent) end
    for _, x in ipairs((o.cod or 0) > 0 and {} or o.objets or {}) do -- repris (Negoce#103), pas contre remboursement
      if x.id and (x.count or 0) > 0 then
        for _, p in ipairs((consommer(e, x.id, o.who, x.count, o.t))) do
          local u = x.valeur or p[1].cout / p[1].achete
          p[1].ventes, e.envoye, e.realise = p[1].ventes + u * p[2], e.envoye + u * p[2], e.realise + (u - cmu(p[1])) * p[2]
          e.repris[#e.repris + 1] = { cle = p[1].cle, id = x.id, who = o.who, n = p[2], u = u, t = o.t }
        end
      end
    end
  elseif k == "courrier_recu" and o.who then -- de mes persos seulement (Ledger.lua) : le retour d'un repris l'annule
    for _, x in ipairs(o.objets or {}) do
      local q = x.count or 0
      for i = #e.repris, 1, -1 do
        local r = e.repris[i]
        if q <= 0 then break end
        if r.id == x.id and r.who == o.who and r.n > 0 then
          for _, l in ipairs(e.lots) do
            if l.cle == r.cle then
              local n = math.min(q, r.n)
              l.reste, l.vendu, l.ventes, e.envoye = l.reste + n, l.vendu - n, l.ventes - r.u * n, e.envoye - r.u * n
              e.realise = e.realise - (r.u - cmu(l)) * n
              r.n, q = r.n - n, q - n
            end
          end
        end
      end
    end
  end
end

-- Une opération, puis l'égalité de la mise tenue (Negoce#158) : l'or du perso de négoce qui a bougé sans que la règle de la
-- nature l'ait porté à un lot ou à la mise est hors lot : une entrée est un apport, une sortie prend sur le mis de côté en
-- attente puis sur la mise. Seulement avec un or de référence (après la bascule).
-- ponytail: un envoi contre remboursement compte sa recette au lot à l'envoi, l'or n'arrive qu'au paiement : d'ici là c'est
-- une sortie (retrait), et le constat d'or du paiement la rend (apport).
local function appliquer(e, o)
  local n = e.negoce
  local avant = n and e.argent[n] and e.argent[n] - orDu(e)
  nature(e, o)
  if not avant then return end
  local d = e.argent[n] - orDu(e) - avant
  if d > 1e-6 then e.mise, e.apport = e.mise + d, e.apport + d elseif d < -1e-6 then sortir(e, -d) end
end

-- Les lots soldés depuis plus de GARDE passent dans la mise ; les ventes hors lot et les repris plus vieux sont oubliés (un
-- repris plus récent que son lot est toujours là : le lot ne passe dans la mise qu'après).
local function ranger(e)
  local limite, gardes, hors, repris = e.dernier - GARDE, {}, {}, {}
  for _, l in ipairs(e.lots) do
    if l.reste <= 0 and l.enVente <= 0 and (l.fin or 0) < limite then realiser(e, l.ventes - l.cout - l.depots) else gardes[#gardes + 1] = l end
  end
  for _, h in ipairs(e.horsLot) do if (h.t or 0) >= limite then hors[#hors + 1] = h end end
  for _, r in ipairs(e.repris) do if r.n > 0 and r.t >= limite then repris[#repris + 1] = r end end
  e.lots, e.horsLot, e.repris = gardes, hors, repris
end

function Lot.calculer(arrete, journal, options)
  local e = copie(arrete or Lot.PREMIER)
  e.mise, e.cote, e.envoye, e.dernier, e.apport = e.mise or 0, e.cote or 0, e.envoye or 0, e.dernier or 0, e.apport or 0
  e.lots, e.horsLot, e.rejouer, e.repris, e.annonces = e.lots or {}, e.horsLot or {}, e.rejouer or {}, e.repris or {}, e.annonces or {}
  e.stock, e.argent, e.realise = e.stock or {}, e.argent or {}, e.realise or 0
  for _, l in ipairs(e.lots) do l.enVente = l.enVente or 0 end -- un arrêté d'avant les annonces
  if options and options.tout then
    e.tous = {}
    for i, l in ipairs(e.lots) do e.tous[i] = l end
  end
  -- Les opérations à rejouer de l'arrêté (hors du Journal), chacune à sa place dans le temps.
  -- Un arrêté pris en resynchronisant (apres) ignore les opérations du Journal jusqu'à son instant : elles y sont déjà.
  local r = 1
  for _, o in ipairs(journal or {}) do
    if not e.apres or (o.t or 0) > e.apres then
      while e.rejouer[r] and e.rejouer[r].t <= (o.t or 0) do appliquer(e, e.rejouer[r]); r = r + 1 end
      appliquer(e, o)
    end
  end
  local suite = {}
  for i = r, #e.rejouer do suite[#suite + 1] = e.rejouer[i] end
  e.rejouer = suite
  -- L'arrêté s'arrête à la dernière opération du Journal ; ce qui reste à rejouer compte quand même dans les lots rendus.
  local etat, tous = e, e.tous
  e.tous = nil -- ni dans l'arrêté, ni copié
  if #suite > 0 then
    etat = copie(e)
    e.tous = tous
    for _, o in ipairs(suite) do appliquer(e, o) end
    e.rejouer = {}
    ranger(etat)
  end
  ranger(e)
  e.tous = nil
  local c = { mise = e.mise, cote = e.cote, envoye = e.envoye, apport = e.apport, engage = 0, horsLot = e.horsLot, annonces = {},
    stock = e.stock, argent = e.argent, realise = e.realise }
  if e.negoce and e.argent[e.negoce] then c.ecartMise = e.argent[e.negoce] - orDu(e) end
  for _, l in ipairs(e.lots) do l.aLire = 0 end
  for _, l in ipairs(tous or {}) do l.aLire = 0 end
  for _, a in pairs(e.annonces) do
    c.annonces[#c.annonces + 1] = a
    for _, p in ipairs(a.aLire and a.parts or {}) do
      local l = lotDeCle(e, p[1])
      if l then l.aLire = l.aLire + p[2] end
    end
  end
  table.sort(c.annonces, function(x, y) if x.t ~= y.t then return x.t < y.t end return x.annonce < y.annonce end)
  for _, l in ipairs(e.lots) do
    l.solde, l.resultat = l.reste <= 0, l.ventes - l.cout - l.depots
    if l.solde then realiser(c, l.resultat) else c.engage = c.engage + math.max(0, -l.resultat) end
  end
  for _, l in ipairs(tous or {}) do l.solde, l.resultat = l.reste <= 0, l.ventes - l.cout - l.depots end
  c.disponible = math.max(0, c.mise - c.engage)
  c.aEnvoyer = c.cote - c.envoye >= ENVOI and c.cote - c.envoye or 0
  return tous or e.lots, c, etat
end

-- Le compte rejoué à chaque instant (onglet Bilan, Negoce#142) : { { t, compte, lots }, … }, un par instant de instants
-- (croissants) qui n'est pas avant l'arrêté ; calculer enchaîné, l'arrêté rendu repassé avec les opérations suivantes (le
-- Journal n'est parcouru qu'une fois). Les opérations à rejouer de l'arrêté postérieures à un instant attendent le suivant.
-- ponytail: le rangement (GARDE) se fait à chaque instant et non une fois à la fin : seul un repris annulé par un courrier
-- reçu plus de 2 jours après lui différerait d'un calcul sur le Journal coupé.
function Lot.rejouer(arrete, journal, instants)
  local e, i, r = arrete or Lot.PREMIER, 1, {}
  local debut = e.apres or e.dernier or 0
  for _, t in ipairs(instants) do
    local ops = {}
    while journal[i] and (journal[i].t or 0) <= t do ops[#ops + 1] = journal[i]; i = i + 1 end
    if t >= debut then
      local avant, apres = {}, {}
      for _, o in ipairs(e.rejouer or {}) do if o.t <= t then avant[#avant + 1] = o else apres[#apres + 1] = o end end
      local a = copie(e)
      a.rejouer = avant
      local lots, c, suite = Lot.calculer(a, ops)
      for _, o in ipairs(apres) do suite.rejouer[#suite.rejouer + 1] = o end
      r[#r + 1] = { t = t, compte = c, lots = lots }
      e = suite
    end
  end
  return r
end

-- Le latent (glossaire ; onglet Bilan, Negoce#151) : ce que vaut le stock des lots ouverts au cours (cours(id)), moins la
-- part de l'HV (cut), moins ce qu'il a coûté ; un gain ou une perte pas encore vendus. Sans cours connu (nil), l'objet ne
-- compte pas : on ne sait rien de sa valeur. Pas de plafond à la revente (13/12 : il faisait perdre au stock repris à la
-- bascule, coûté au cours, dès qu'elle était sous le cours).
function Lot.latent(lots, cours, cut)
  local v = 0
  for _, l in ipairs(lots) do
    local c = not l.solde and l.reste > 0 and cours(l.id)
    if c then v = v + l.reste * (c * (1 - (cut or 0.05)) - cmu(l)) end
  end
  return v
end

-- Les sessions (glossaire : Session, Réalisé ; onglet Bilan) : entre deux points consécutifs de Lot.rejouer, le réalisé
-- (compte.realise, cumulé par Lot.calculer : à chaque vente d'un lot, le net reçu sans le dépôt rendu moins le coût moyen des
-- unités ; un dépôt perdu ; une perte au coût). { { debut, fin, gain }, … }.
function Lot.sessions(points)
  local r = {}
  for i = 2, #points do
    r[#r + 1] = { debut = points[i - 1].t, fin = points[i].t, gain = points[i].compte.realise - points[i - 1].compte.realise }
  end
  return r
end

-- La réparation des coûts de la bascule (13/12, Negoce#142) : la bascule a coûté chaque lot de reprise au moins cher du moment,
-- ce qui effaçait la marge de tout le stock d'avant elle. Chaque lot de reprise (t0 = l'instant de la bascule) dont l'objet a
-- des achats HV au Journal avant la bascule (pas pour soi) prend leur prix moyen ; la mise bouge d'autant (elle compte le stock
-- à son coût), l'égalité de la mise tient. Rend le nombre de lots réparés. Les autres gardent le cours de la bascule.
-- ponytail: prix moyen de tous les achats connus de l'objet, pas ceux des seules unités restantes (FIFO) : un ordre de grandeur.
function Lot.reparerCouts(arrete, journal)
  local t, q, c, n = arrete.apres or arrete.dernier or 0, {}, {}, 0
  for _, o in ipairs(journal) do
    if o.kind == "achat_hv" and o.id and (o.qty or 0) > 0 and not o.soi and (o.t or 0) < t then
      q[o.id], c[o.id] = (q[o.id] or 0) + o.qty, (c[o.id] or 0) - (o.money or 0)
    end
  end
  for _, l in ipairs(arrete.lots or {}) do
    if l.t0 == t and q[l.id] and l.achete > 0 then
      local cout = math.floor(c[l.id] / q[l.id] * l.achete + 0.5)
      arrete.mise, l.cout, n = arrete.mise + cout - l.cout, cout, n + 1
    end
  end
  return n
end

-- Le relevé de mes annonces à l'HV (Negoce#155, glossaire : Annonce) : ce que la liste complète du jeu dit, en opérations à
-- inscrire au Journal. annonces : les annonces ouvertes du perso (compte.annonces) ; vues : { [identifiant] = { q, id, unit,
-- terme } } pour chaque ligne encore en vente de la liste (pas les lignes « vendu ») ; ignorees : { [identifiant] = true }, celles
-- qu'on vient d'annuler (la liste peut encore les montrer).
--   une annonce dont la quantité a baissé : la différence est vendue (une marchandise part en plusieurs fois sous le même
--   identifiant, vu en jeu le 13/12) ; absente avant son terme : vendue pour son reste (une annulation est inscrite au geste) ;
--   absente après son terme : une annonce_finie, elle est à lire au courrier (vendue ou revenue : Lot.lireLaBoite, Negoce#156) ;
--   une ligne que le Journal ne connaît pas (une pose qu'il a ratée, les annonces d'avant un arrêté) : une mise_hv, sans dépôt.
-- La recette se calcule de l'annonce : quantité × prix, moins la part de l'HV, plus le dépôt rendu au prorata.
-- dejaVues : les identifiants du relevé précédent ({ [identifiant] = … }).
local RETARD = 1800 -- une liste du jeu n'est jamais en retard d'autant (quelques minutes au pire, vu le 13/12)
local function vente(a, n, src)
  local gross = n * (a.unit or 0)
  local cut, depot = math.floor(gross * 0.05), math.floor((a.depot or 0) * n / a.q0)
  return { kind = "vente_hv", who = a.who, id = a.id, qty = n, money = gross - cut + depot, annonce = a.annonce, unit = a.unit,
    gross = gross, cut = cut, deposit = depot, src = src }
end

function Lot.releverAnnonces(annonces, vues, maintenant, who, ignorees, dejaVues)
  local ops, connues, derniere = {}, {}, 0
  for annonce in pairs(vues) do derniere = math.max(derniere, annonce) end
  for _, a in ipairs(annonces) do
    connues[a.annonce] = true
    local vu, n = vues[a.annonce], 0
    if vu then n = a.reste - vu.q
    elseif maintenant < a.terme then
      -- Absente avant son terme : vendue, sauf si la liste peut dater d'avant la pose. Juste après une pose, le jeu sert
      -- d'abord sa liste d'avant (vu en jeu le 13/12 : une potion et un boudin posés, pris pour vendus 72 s et 10 s après).
      -- La liste est plus récente que la pose si le relevé d'avant montrait l'annonce, si elle montre une annonce posée
      -- après (les identifiants croissent), ou si la pose est ancienne. Le relevé d'avant ne suffisait pas (15/12 : 14
      -- annonces vendues, factures reçues, gardées « en vente » par le Journal : des lots « pas dans les sacs »).
      if dejaVues and dejaVues[a.annonce] or derniere > a.annonce or maintenant - (a.t or 0) > RETARD then n = a.reste end
    elseif not a.aLire then -- absente après son terme : vendue ou revenue, la boîte le dira (Negoce#156)
      ops[#ops + 1] = { kind = "annonce_finie", who = a.who, id = a.id, qty = a.reste, money = 0, annonce = a.annonce, src = "releve" }
    end
    if n > 0 then ops[#ops + 1] = vente(a, n, "releve") end
  end
  local inconnues = {}
  for annonce in pairs(vues) do if not connues[annonce] and not (ignorees and ignorees[annonce]) then inconnues[#inconnues + 1] = annonce end end
  table.sort(inconnues)
  for _, annonce in ipairs(inconnues) do
    local v = vues[annonce]
    if v.id and (v.q or 0) > 0 then
      ops[#ops + 1] = { kind = "mise_hv", who = who, id = v.id, qty = v.q, money = 0, annonce = annonce, unit = v.unit, terme = v.terme, deposit = 0,
        src = "releve" }
    end
  end
  return ops
end

-- La bascule (glossaire : Resynchroniser ; Negoce#159, ADR 0008 de l'atelier) : l'arrêté neuf à l'instant t, pris une fois sur
-- l'état réel du perso who. La mise relevée : son or (argent, lettres comprises) plus la valeur des lots de reprise, au cuivre
-- inférieur ; le mis de côté pas encore envoyé est effacé (décidé le 12/12 : on repart de zéro), envoyé et apports repris du compte.
--   enMain   { [id] = n } : ce qu'il a en main (sacs, banque, lettres), tous objets ; gardé tel quel dans l'arrêté comme stock de
--            référence (stock[who], que Lot.calculer porte d'arrêté en arrêté sans y toucher : le constat de Negoce#157 partira de lui)
--   annonces { [identifiant] = { id, q, terme } } : ses annonces au dernier relevé de l'HV ; une annonce dont le terme est passé
--            n'est pas comptée (ses unités sont déjà en main, revenues, ou vendues)
-- Ce qu'il a (en main + annonces en cours) d'un objet qui a un lot ouvert de who dans lots devient un lot de reprise (un par
-- objet qui a une valeur, séance t) : coût = quantité × valeur(id) (le moins cher du moment net de la part de l'HV), revente =
-- revente(id) (celle du barème) sinon la valeur ; engagés comme tout lot, l'or seul reste disponible (vu en jeu le 12/12). Le
-- reste (jamais acheté pour le négoce : un plan gardé, la nourriture…) reste hors lot et hors mise. Les annonces en cours
-- entrent dans l'arrêté, ouvertes (sans dépôt), rattachées au lot de reprise de leur objet, sinon hors lot : adoptées au relevé
-- suivant, elles auraient retiré du stock en main des unités qui n'y ont jamais été comptées (Negoce#157).
function Lot.bascule(lots, compte, t, argent, enMain, annonces, valeur, who, revente)
  local ouverts, possede, stock = {}, {}, {}
  for _, l in ipairs(lots) do if l.reste > 0 and l.who == who then ouverts[l.id] = true end end
  for id, n in pairs(enMain) do possede[id], stock[id] = n, n end
  for _, a in pairs(annonces or {}) do
    if a.id and (a.terme or 0) > t then possede[a.id] = (possede[a.id] or 0) + (a.q or 0) end
  end
  local mise, reprise = argent, {}
  for id, n in pairs(possede) do
    local v = ouverts[id] and valeur(id)
    if v and v > 0 and n > 0 then
      local cout = math.floor(n * v)
      mise = mise + cout
      reprise[#reprise + 1] = { cle = id .. ":" .. t, id = id, seance = t, who = who, achete = n, reste = n, enVente = 0, cout = cout, depots = 0,
        ventes = 0, vendu = 0, retours = 0, revente = revente and revente(id) or v, t0 = t }
    end
  end
  table.sort(reprise, function(a, b) return a.id < b.id end)
  local parObjet, ouvertes = {}, {}
  for _, l in ipairs(reprise) do parObjet[l.id] = l end
  for annonce, a in pairs(annonces or {}) do
    if a.id and (a.terme or 0) > t and (a.q or 0) > 0 then
      local l = parObjet[a.id]
      if l then l.enVente = l.enVente + a.q end
      ouvertes[annonce] = { annonce = annonce, id = a.id, who = who, reste = a.q, q0 = a.q, unit = a.unit, depot = 0, t = t, terme = a.terme,
        parts = l and { { l.cle, a.q } } or {}, hors = l and 0 or a.q }
    end
  end
  return { mise = math.floor(mise), cote = compte.envoye, envoye = compte.envoye, apport = compte.apport, dernier = t, apres = t,
    lots = reprise, negoce = who, stock = { [who] = stock }, argent = { [who] = argent }, annonces = ouvertes }
end

-- Les constats (glossaire ; Negoce#157) : pour chaque objet dont le stock rejoué (attendu : { [id] = n }) diffère de ce que le
-- jeu montre (observe), l'opération qui les remet d'accord (qty signée : apparu, sorti), par objet.
function Lot.constater(attendu, observe, who, t)
  local ids, vus, ops = {}, {}, {}
  for _, tab in ipairs({ attendu, observe }) do
    for id in pairs(tab) do if not vus[id] then vus[id], ids[#ids + 1] = true, id end end
  end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local d = (observe[id] or 0) - (attendu[id] or 0)
    if d ~= 0 then ops[#ops + 1] = { kind = "constat", who = who, id = id, qty = d, money = 0, t = t } end
  end
  return ops
end

-- Le constat d'or (glossaire ; Negoce#158) : l'or rejoué du perso (attendu) contre celui que le jeu montre (observe : bourse +
-- lettres) ; l'opération qui les remet d'accord, ou rien.
function Lot.constaterOr(attendu, observe, who)
  local d = math.floor(observe - attendu + 0.5)
  if d ~= 0 then return { kind = "constat", who = who, money = d, src = "boite" } end
end

-- La boîte aux lettres ouverte (glossaire : À lire au courrier, Constat ; Negoce#156, #157) : observe = ce que le perso who a en
-- main par objet (sacs + banque + lettres), compte = celui de Lot.calculer. Rend les opérations à inscrire, dans l'ordre. Par
-- objet, l'équation du stock tranche : ce qu'il a en main au-delà de ce que le Journal attend est revenu de ses annonces à lire
-- (les plus anciennes d'abord), puis de celles dont le terme est passé sans que l'HV les ait relues (retour_hv, en tout ou en
-- partie) ; le reste des annonces à lire est vendu (au prix de l'annonce) ; une annonce au terme passé pas relue et pas revenue
-- reste ouverte (l'HV la marquera) ; ce qui diffère encore est un constat. Rejoué avec ces opérations, le stock égale observe.
function Lot.lireLaBoite(compte, observe, who, t)
  local attendu, ops, par = {}, {}, {}
  if not (compte.stock and compte.stock[who]) then return ops end -- pas de stock de référence (avant la bascule) : tout serait « apparu »
  for id, n in pairs(compte.stock[who]) do attendu[id] = n end
  for _, a in ipairs(compte.annonces) do -- de la plus ancienne à la plus récente
    if a.who == who and (a.aLire or a.terme <= t) then
      par[a.id] = par[a.id] or { {}, {} }
      local l = par[a.id][a.aLire and 1 or 2]
      l[#l + 1] = a
    end
  end
  local ids = {}
  for id in pairs(par) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local r = math.max(0, (observe[id] or 0) - (attendu[id] or 0))
    for i, liste in ipairs(par[id]) do
      for _, a in ipairs(liste) do
        local n = math.min(r, a.reste)
        if n > 0 then
          ops[#ops + 1] = { kind = "retour_hv", who = who, id = id, qty = n, money = 0, annonce = a.annonce, cause = "expire", src = "boite" }
          r, attendu[id] = r - n, (attendu[id] or 0) + n
        end
        if i == 1 and a.reste > n then ops[#ops + 1] = vente(a, a.reste - n, "boite") end
      end
    end
  end
  for _, o in ipairs(Lot.constater(attendu, observe, who, t)) do o.t, o.src, ops[#ops + 1] = nil, "boite", o end
  return ops
end

-- L'or qui attend dans la boîte aux lettres (ventes de l'HV pas encore prises) : la somme des montants des lettres,
-- compté par la bascule avec l'or du perso (12/12).
function Lot.orDuCourrier(montants)
  local s = 0
  for _, m in ipairs(montants) do s = s + m end
  return s
end

if ns then ns.Lot = Lot end
return Lot
