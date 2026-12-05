-- Négoce, le Lot et la mise (ADR 0006 de l'atelier ; glossaire : Lot, Repris, Arrêté, Mise, Mis de côté) : un seul calcul,
-- en Lua pur, sans aucune API du jeu. L'add-on le lit en jeu (fichier du TOC, avant le Journal) ; tools/negoce.py exécute
-- ce même fichier avec lua5.4 (dofile). Valide sous Lua 5.1 (le jeu, luajit) et 5.4 : ni //, ni goto, ni opérateurs binaires.
--
--   lots, compte, arrete = Lot.calculer(arrete, journal)
-- arrete : l'état de la mise à un instant passé (NegoceDB.arrete, sinon Lot.PREMIER) ; journal : les opérations qui suivent,
-- dans l'ordre (NegoceDB.ledger, Ledger.lua). Rend :
--   lots    { { cle, id, seance, who, achete, reste, cout, depots, ventes, vendu, retours, revente, t0, fin, misePrix,
--             solde, resultat }, … }, du plus ancien au plus récent : les ouverts, et les soldés depuis moins de GARDE
--             (au-delà, leur résultat est déjà dans la mise) ; reste = ni vendu ni repris (où il est : l'état du jeu le dit)
--   compte  { mise, cote (mis de côté), envoye, engage, disponible, aEnvoyer, horsLot = { ventes HV hors lot de moins de GARDE } }
--   arrete  l'arrêté après ces opérations : Ledger.lua le passe sur les opérations qu'il va oublier et l'enregistre.
-- Règles (glossaire : Lot) :
--   un achat_hv qui porte une revente (et pas soi) fait partie du lot (objet, séance) ; avant la séance dans la ligne, le
--   collage (colle) tient lieu de séance ;
--   les ventes (HV, marchand) du perso qui a acheté le lot le consomment, le plus ancien d'abord, jusqu'à son reste ; un
--   repris aussi : les objets d'un lot ouvert de l'expéditeur, envoyés par courrier à un autre de mes persos, à la valeur à
--   l'unité notée sur la lettre par le Journal (sans valeur : au prix payé, résultat nul) ; une vente HV qui ne va à aucun
--   lot est hors lot ;
--   une mise en vente charge son dépôt aux lots ouverts de l'objet (du même perso), le plus ancien d'abord, à l'unité, jusqu'à
--   leur reste (le reste d'un stock hors lot posé avec n'y est pas compté) ; un retour (courrier lu) compte à ces lots ;
--   résultat d'un lot soldé = ventes − achat − dépôts : un gain va pour moitié à la mise, pour moitié au mis de côté, une
--   perte à la mise seule ; engagé = ce que les lots ouverts n'ont pas encore rendu ; envoyé = l'or que le perso de négoce
--   envoie par courrier à un autre de mes persos, plus les repris.
local _, ns = ...
local Lot = {}

local ENVOI = 100000 -- seuil d'envoi du mis de côté au perso banque (10 po)
-- ponytail: un lot soldé et une vente hors lot restent visibles 2 jours après la dernière opération (ce que lisent l'onglet
-- et `negoce.py lots`/`vendre`), puis le lot passe dans la mise. Un ordre expire 12 h après sa séance : un lot soldé depuis
-- plus de 2 jours ne reçoit plus d'achat, c'est ce qui permet de l'oublier sans changer le résultat.
local GARDE = 2 * 86400
Lot.GARDE = GARDE

-- Le premier arrêté (Negoce#100) : 250 000 de départ ; le résultat figé des 26 lots d'avant Negoce#56 (achats sans revente,
-- tous soldés), calculé une fois par l'ancien calcul des lots de negoce.py le 05/12 (+ 104 153,93 à la mise, 107 057,93 de côté) ;
-- l'envoi manuel de 10 po de mise.json (les deux autres étaient les paiements des repris, rejoués ici, #103) ; les deux repris
-- de repris.jsonl du 04/12 (3 × 279947, 4 × 279952, au moins cher net de la part de l'HV), rejoués à leur place.
Lot.PREMIER = { mise = 354154, cote = 107058, envoye = 100000, rejouer = {
  { kind = "repris", t = 1796419701, id = 279947, qty = 3, money = 26482 },
  { kind = "repris", t = 1796419702, id = 279952, qty = 4, money = 44832 },
} }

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
    local seance = o.seance or o.colle or 0
    local cle, l = o.id .. ":" .. seance, nil
    for _, x in ipairs(e.lots) do if x.cle == cle then l = x end end
    if not l then
      l = { cle = cle, id = o.id, seance = seance, who = o.who, achete = 0, reste = 0, cout = 0, depots = 0, ventes = 0, vendu = 0,
        retours = 0, revente = o.revente, t0 = o.t }
      e.lots[#e.lots + 1] = l
      e.negoce = e.negoce or o.who -- le perso de négoce : celui qui achète les lots
    end
    l.achete, l.reste, l.cout = l.achete + q, l.reste + q, l.cout - argent
  elseif (k == "vente_hv" or k == "vente_marchand") and o.id and q > 0 then
    local pris, hors = consommer(e, o.id, o.who, q, o.t)
    for _, p in ipairs(pris) do p[1].ventes = p[1].ventes + argent * p[2] / q end
    if hors > 0 and k == "vente_hv" then
      e.horsLot[#e.horsLot + 1] = { t = o.t, id = o.id, name = o.name, who = o.who, qty = hors, money = argent * hors / q,
        gross = (o.gross or (o.unit or 0) * q) * hors / q }
    end
  elseif k == "repris" and o.id and q > 0 then -- payé sur le mis de côté : compté dans l'envoyé
    for _, p in ipairs((consommer(e, o.id, nil, q, o.t))) do
      local v = argent * p[2] / q
      p[1].ventes, e.envoye = p[1].ventes + v, e.envoye + v
    end
  elseif k == "mise_hv" and o.id and q > 0 then
    -- ponytail: un lot prend du dépôt jusqu'à tout son reste, même la part déjà en vente (le Journal ne sait pas où elle est)
    for _, p in ipairs((repartir(e, o.id, o.who, q))) do p[1].depots, p[1].misePrix = p[1].depots - argent * p[2] / q, o.unit end
  elseif k == "retour_hv" and o.id then
    for _, p in ipairs((repartir(e, o.id, o.who, q))) do p[1].retours = p[1].retours + 1 end
  elseif k == "courrier_envoye" and o.who and o.pour and o.pour ~= o.who then -- pour : le GUID du destinataire s'il est à moi
    if o.who == e.negoce and argent < 0 then e.envoye = e.envoye - argent end
    for _, x in ipairs(o.objets or {}) do -- repris (Negoce#103)
      if x.id and (x.count or 0) > 0 then
        for _, p in ipairs((consommer(e, x.id, o.who, x.count, o.t))) do
          local v = (x.valeur or p[1].cout / p[1].achete) * p[2]
          p[1].ventes, e.envoye = p[1].ventes + v, e.envoye + v
        end
      end
    end
  end
end

-- Les lots soldés depuis plus de GARDE passent dans la mise ; les ventes hors lot plus vieilles sont oubliées.
local function ranger(e)
  local limite, gardes, hors = e.dernier - GARDE, {}, {}
  for _, l in ipairs(e.lots) do
    if l.reste <= 0 and (l.fin or 0) < limite then realiser(e, l.ventes - l.cout - l.depots) else gardes[#gardes + 1] = l end
  end
  for _, h in ipairs(e.horsLot) do if (h.t or 0) >= limite then hors[#hors + 1] = h end end
  e.lots, e.horsLot = gardes, hors
end

function Lot.calculer(arrete, journal)
  local e = copie(arrete or Lot.PREMIER)
  e.mise, e.cote, e.envoye, e.dernier = e.mise or 0, e.cote or 0, e.envoye or 0, e.dernier or 0
  e.lots, e.horsLot, e.rejouer = e.lots or {}, e.horsLot or {}, e.rejouer or {}
  -- Les opérations à rejouer de l'arrêté (hors du Journal), chacune à sa place dans le temps.
  local r = 1
  for _, o in ipairs(journal or {}) do
    while e.rejouer[r] and e.rejouer[r].t <= (o.t or 0) do appliquer(e, e.rejouer[r]); r = r + 1 end
    appliquer(e, o)
  end
  local suite = {}
  for i = r, #e.rejouer do suite[#suite + 1] = e.rejouer[i] end
  e.rejouer = suite
  -- L'arrêté s'arrête à la dernière opération du Journal ; ce qui reste à rejouer compte quand même dans les lots rendus.
  local etat = e
  if #suite > 0 then
    etat = copie(e)
    for _, o in ipairs(suite) do appliquer(e, o) end
    e.rejouer = {}
    ranger(etat)
  end
  ranger(e)
  local c = { mise = e.mise, cote = e.cote, envoye = e.envoye, engage = 0, horsLot = e.horsLot }
  for _, l in ipairs(e.lots) do
    l.solde, l.resultat = l.reste <= 0, l.ventes - l.cout - l.depots
    if l.solde then realiser(c, l.resultat) else c.engage = c.engage + math.max(0, -l.resultat) end
  end
  c.disponible = math.max(0, c.mise - c.engage)
  c.aEnvoyer = c.cote - c.envoye >= ENVOI and c.cote - c.envoye or 0
  return e.lots, c, etat
end

if ns then ns.Lot = Lot end
return Lot
