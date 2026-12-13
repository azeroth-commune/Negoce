-- Négoce, le Lot et la mise (ADR 0006 de l'atelier de l'auteur ; glossaire : Lot, Repris, Arrêté, Mise, Mis de côté) : un seul calcul,
-- en Lua pur, sans aucune API du jeu. L'add-on le lit en jeu (fichier du TOC, avant le Journal) ; le script de séance de
-- l'atelier de l'auteur exécute ce même fichier avec lua5.4 (dofile). Valide sous Lua 5.1 (le jeu, luajit) et 5.4 : ni //, ni goto, ni opérateurs binaires.
--
--   lots, compte, arrete = Lot.calculer(arrete, journal, options)
-- arrete : l'état de la mise à un instant passé (NegoceDB.arrete, sinon Lot.PREMIER) ; journal : les opérations qui suivent,
-- dans l'ordre (NegoceDB.ledger, Ledger.lua) ; options = { tout = true } : l'historique (tous les lots de l'appel). Rend :
--   lots    { { cle, id, seance, who, achete, reste, cout, depots, ventes, vendu, retours, revente, prixMax, t0, fin, misePrix,
--             solde, resultat }, … }, du plus ancien au plus récent : les ouverts, et les soldés depuis moins de GARDE
--             (au-delà, leur résultat est déjà dans la mise), ou avec tout, aussi tous les soldés pendant l'appel ;
--             reste = ni vendu ni repris (où il est : l'état du jeu le dit)
--   compte  { mise, cote (mis de côté), envoye, engage, disponible, aEnvoyer, apport, horsLot = { ventes HV hors lot de moins de GARDE } }
--   arrete  l'arrêté après ces opérations : Ledger.lua le passe sur les opérations qu'il va oublier et l'enregistre.
--   Lot.rejouer, Lot.bilan, Lot.sessions : le compte à une suite d'instants, le bilan et le gain des sessions (onglet Bilan, Negoce#142).
--   Lot.ecarts et Lot.resynchroniser : les écarts et l'arrêté neuf de l'option Resynchroniser (Negoce#115, en fin de fichier).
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
--   pour un lot) ; un retour (courrier lu) compte à ces lots ;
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

-- L'arrêté par défaut, tant que le joueur n'a pas resynchronisé (options du Négoce) : mise à zéro, rien de côté, aucun lot.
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

-- q unités de l'objet réparties sur les lots ouverts du perso who (de n'importe quel perso si who est nil), le plus ancien
-- d'abord, chacun jusqu'à son reste : { { lot, n }, … } et ce qui n'a trouvé aucun lot.
local function repartir(e, id, who, q)
  local pris = {}
  for _, l in ipairs(e.lots) do
    if q <= 0 then break end
    if l.id == id and l.reste > 0 and (who == nil or l.who == who) then
      local n = math.min(q, l.reste)
      pris[#pris + 1], q = { l, n }, q - n
    end
  end
  return pris, q
end

-- Les unités qui sortent (vendues, reprises) : elles quittent le reste de leur lot.
local function consommer(e, id, who, q, t)
  local pris, hors = repartir(e, id, who, q)
  for _, p in ipairs(pris) do p[1].reste, p[1].vendu, p[1].fin = p[1].reste - p[2], p[1].vendu + p[2], t end
  return pris, hors
end

local function appliquer(e, o)
  local k, q, argent = o.kind, o.qty or 0, o.money or 0
  if (o.t or 0) > e.dernier then e.dernier = o.t end
  if k == "achat_hv" and o.revente and not o.soi and o.id then
    local seance = o.seance or 0
    local cle, l = o.id .. ":" .. seance, nil
    for _, x in ipairs(e.lots) do if x.cle == cle then l = x end end
    if not l then
      l = { cle = cle, id = o.id, seance = seance, who = o.who, achete = 0, reste = 0, cout = 0, depots = 0, ventes = 0, vendu = 0,
        retours = 0, revente = o.revente, prixMax = o.pm, t0 = o.t }
      e.lots[#e.lots + 1] = l
      if e.tous then e.tous[#e.tous + 1] = l end
      e.negoce = e.negoce or o.who -- le perso de négoce : celui qui achète les lots
    end
    l.achete, l.reste, l.cout = l.achete + q, l.reste + q, l.cout - argent
  elseif (k == "vente_hv" or k == "vente_marchand") and o.id and q > 0 then
    local pris, hors = consommer(e, o.id, o.who, q, o.t)
    for _, p in ipairs(pris) do p[1].ventes = p[1].ventes + argent * p[2] / q end
    if hors > 0 and o.who == e.negoce then e.mise, e.apport = e.mise + argent * hors / q, e.apport + argent * hors / q end
    if hors > 0 and k == "vente_hv" then
      e.horsLot[#e.horsLot + 1] = { t = o.t, id = o.id, name = o.name, who = o.who, qty = hors, money = argent * hors / q,
        gross = (o.gross or (o.unit or 0) * q) * hors / q }
    end
  elseif k == "repris" and o.id and q > 0 then -- payé sur le mis de côté : compté dans l'envoyé
    for _, p in ipairs((consommer(e, o.id, nil, q, o.t))) do
      local v = argent * p[2] / q
      p[1].ventes, e.envoye = p[1].ventes + v, e.envoye + v
    end
  elseif k == "apport" then
    e.mise, e.cote, e.apport = e.mise + argent, e.cote - argent, e.apport + argent
  elseif k == "mise_hv" and o.id and q > 0 then
    -- ponytail: un lot prend du dépôt jusqu'à tout son reste, même la part déjà en vente (le Journal ne sait pas où elle est)
    local pris, hors = repartir(e, o.id, o.who, q)
    for _, p in ipairs(pris) do p[1].depots, p[1].misePrix = p[1].depots - argent * p[2] / q, o.unit end
    if hors > 0 and o.who == e.negoce then e.mise, e.apport = e.mise + argent * hors / q, e.apport + argent * hors / q end
  elseif k == "retour_hv" and o.id then
    -- ponytail: le retour va aux plus anciens lots ouverts de l'objet, pas forcément à celui dont l'annonce revient
    for _, p in ipairs((repartir(e, o.id, o.who, q))) do p[1].retours = p[1].retours + 1 end
  elseif k == "courrier_envoye" and o.who and o.pour and o.pour ~= o.who then -- pour : le GUID du destinataire s'il est à moi
    if o.who == e.negoce and argent < 0 then
      -- au-delà du mis de côté en attente (les gains des lots soldés pas encore rangés compris), c'est un retrait (12/12)
      local attente = e.cote - e.envoye
      for _, l in ipairs(e.lots) do
        local r = l.ventes - l.cout - l.depots
        if l.reste <= 0 and r > 0 then attente = attente + r / 2 end
      end
      local retrait = math.max(0, -argent - math.max(0, attente))
      e.envoye, e.mise, e.apport = e.envoye - argent - retrait, e.mise - retrait, e.apport - retrait
    end
    for _, x in ipairs((o.cod or 0) > 0 and {} or o.objets or {}) do -- repris (Negoce#103), pas contre remboursement
      if x.id and (x.count or 0) > 0 then
        for _, p in ipairs((consommer(e, x.id, o.who, x.count, o.t))) do
          local u = x.valeur or p[1].cout / p[1].achete
          p[1].ventes, e.envoye = p[1].ventes + u * p[2], e.envoye + u * p[2]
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
              r.n, q = r.n - n, q - n
            end
          end
        end
      end
    end
  end
end

-- Les lots soldés depuis plus de GARDE passent dans la mise ; les ventes hors lot et les repris plus vieux sont oubliés (un
-- repris plus récent que son lot est toujours là : le lot ne passe dans la mise qu'après).
local function ranger(e)
  local limite, gardes, hors, repris = e.dernier - GARDE, {}, {}, {}
  for _, l in ipairs(e.lots) do
    if l.reste <= 0 and (l.fin or 0) < limite then realiser(e, l.ventes - l.cout - l.depots) else gardes[#gardes + 1] = l end
  end
  for _, h in ipairs(e.horsLot) do if (h.t or 0) >= limite then hors[#hors + 1] = h end end
  for _, r in ipairs(e.repris) do if r.n > 0 and r.t >= limite then repris[#repris + 1] = r end end
  e.lots, e.horsLot, e.repris = gardes, hors, repris
end

function Lot.calculer(arrete, journal, options)
  local e = copie(arrete or Lot.PREMIER)
  e.mise, e.cote, e.envoye, e.dernier, e.apport = e.mise or 0, e.cote or 0, e.envoye or 0, e.dernier or 0, e.apport or 0
  e.lots, e.horsLot, e.rejouer, e.repris = e.lots or {}, e.horsLot or {}, e.rejouer or {}, e.repris or {}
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
  local c = { mise = e.mise, cote = e.cote, envoye = e.envoye, apport = e.apport, engage = 0, horsLot = e.horsLot }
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

-- Le bilan à un instant (onglet Bilan, Negoce#142 ; celui du tableau de bord de l'atelier) : le réalisé (mise + mis de côté −
-- apports, les lots soldés y sont) plus les lots ouverts, leur résultat et leur reste au cours (cours(id), nil : le prix
-- payé), plafonné à la revente, moins la part de l'HV (cut). À une constante près (la mise de l'arrêté) : seule sa marche compte.
function Lot.bilan(compte, lots, cours, cut)
  local b = compte.mise + compte.cote - compte.apport
  for _, l in ipairs(lots) do
    if not l.solde then
      local paye = l.achete > 0 and l.cout / l.achete or 0
      b = b + l.resultat + l.reste * math.min(cours(l.id) or paye, l.revente or paye) * (1 - (cut or 0.05))
    end
  end
  return b
end

-- Les sessions (17 h → 17 h, onglet Bilan) : entre deux points consécutifs de Lot.rejouer, la marche du bilan ;
-- cours(id, t) le moins cher à l'instant t. { { debut, fin, gain }, … }.
function Lot.sessions(points, cours, cut)
  local r, avant = {}, nil
  for _, p in ipairs(points) do
    local b = Lot.bilan(p.compte, p.lots, function(id) return cours(id, p.t) end, cut)
    if avant then r[#r + 1] = { debut = avant.t, fin = p.t, gain = b - avant.b } end
    avant = { t = p.t, b = b }
  end
  return r
end

-- Les écarts (glossaire : Écart) : pour chaque objet des lots ouverts du perso who, ce qu'ils disent qu'il reste (lots) contre
-- ce qu'il a vraiment (possede : id → sacs + banque + courrier + annonces en cours) ; { { id, lots, a }, … }, par id.
-- ponytail: un objet sans lot ouvert n'est jamais un écart (ce qu'on a hors lot, récolte ou fabrication, est normal).
function Lot.ecarts(lots, possede, who)
  local reste, t = {}, {}
  for _, l in ipairs(lots) do if l.reste > 0 and l.who == who then reste[l.id] = (reste[l.id] or 0) + l.reste end end
  for id, n in pairs(reste) do
    if (possede[id] or 0) ~= n then t[#t + 1] = { id = id, lots = n, a = possede[id] or 0 } end
  end
  table.sort(t, function(x, y) return x.id < y.id end)
  return t
end

-- Resynchroniser (glossaire) : l'arrêté neuf à l'instant t ; la mise relevée : l'or du perso (argent), plus ce qu'il a
-- (possede) au prix de valeur(id) (le moins cher du moment net de la part de l'HV, nil : 0), moins le mis de côté pas encore
-- envoyé (il est dans l'or), au cuivre inférieur ; mis de côté, envoyé et apports repris du compte. Ce qu'il a d'un objet qui
-- a un lot ouvert de who dans lots devient un lot de reprise (un par objet qui a une valeur, séance t) : coût = quantité ×
-- valeur, revente = revente(id) (celle du barème) sinon la valeur ; engagés comme tout lot, l'or seul reste disponible (vu en
-- jeu le 12/12). Le reste (jamais acheté pour le négoce : un plan gardé, la nourriture…) reste hors lot et hors mise (12/12).
function Lot.resynchroniser(lots, compte, t, argent, possede, valeur, who, revente)
  local ouverts = {}
  for _, l in ipairs(lots) do if l.reste > 0 and l.who == who then ouverts[l.id] = true end end
  -- Le mis de côté pas encore envoyé est effacé (décidé le 12/12 : on repart de zéro, l'or présent est la mise libre).
  local mise, reprise = argent, {}
  for id, n in pairs(possede) do
    local v = ouverts[id] and valeur(id)
    if v and v > 0 and n > 0 then
      local cout = math.floor(n * v)
      mise = mise + cout
      reprise[#reprise + 1] = { cle = id .. ":" .. t, id = id, seance = t, who = who, achete = n, reste = n, cout = cout, depots = 0,
        ventes = 0, vendu = 0, retours = 0, revente = revente and revente(id) or v, t0 = t }
    end
  end
  table.sort(reprise, function(a, b) return a.id < b.id end)
  return { mise = math.floor(mise), cote = compte.envoye, envoye = compte.envoye, apport = compte.apport, dernier = t, apres = t,
    lots = reprise, negoce = who }
end

-- L'or qui attend dans la boîte aux lettres (ventes de l'HV pas encore prises) : la somme des montants des lettres,
-- compté par Resynchroniser avec l'or du perso (12/12).
function Lot.orDuCourrier(montants)
  local s = 0
  for _, m in ipairs(montants) do s = s + m end
  return s
end

if ns then ns.Lot = Lot end
return Lot
