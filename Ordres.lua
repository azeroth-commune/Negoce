-- Négoce, les ordres d'achat de la séance (Negoce#113, ADR 0007 de l'atelier de l'auteur ; glossaire : Barème, Ordre, Prix max, Famille,
-- Place, Rendement de la place, Afflux d'offre) : en Lua pur, sans aucune API du jeu, comme Lot.lua. Le barème (Donnees.lua,
-- publié par Bourselourde) dit ce que vaut chaque marchandise pour tout le monde ; ici s'applique ce qui est personnel : la
-- mise, les lots, les sacs. La règle est la seconde moitié de candidat() de la séance d'origine, puis priorite(), rendement(),
-- budget_place(), ranger(), plafond_familles() et le total ≤ mise disponible de retenir(), mais en réduisant au lieu de refuser.
--
--   ordres, refus = Ordres.calculer(e)
-- e = { bareme   NegoceDonnees.bareme ({ t, regle = { cut, depot_perdu, taux_24h }, [id] = { pm, rv, d, pd, fam, u, sell,
--                aff, q7, … } } ; un objet sans pm ne s'achète pas),
--       scan     { [id] = { min, qty, tiers = { { price, qty }, … } } } : le scan du moment (lib.Cours, paliers croissants),
--       lots     les lots du perso de négoce (Lot.calculer) : { id, seance, reste, achete, cout, depots, ventes, revente, prixMax },
--       seance   la séance en cours (son heure de début) : son lot d'un objet fige prix max et revente, et ce qu'il a déjà
--                acheté s'ôte de la quantité,
--       comptes  { [id] = quantité } achetée pendant la séance et confirmée par le jeu, pas encore au Journal (facultatif),
--       figees   { [id] = quantité } de l'ordre au premier clic de la séance, pas encore au Journal (facultatif) : comme le
--                lot (qteOrdre), elle borne ce que la séance achète de l'objet (13/12 : sinon l'ordre se recalculait sur le
--                scan, aveugle à nos achats, et reproposait la même quantité à chaque achat),
--       mise, disponible   compte de Lot.calculer (mise, disponible),
--       libres   cases de sac libres du perso de négoce (nil : pas de place comptée),
--       enVente  { [id] = quantité } de nos annonces en cours (un tiers revient : retiré de la place),
--       pile     function(id) → taille de pile (1 sans elle) }
-- Rend les ordres classés { { id, qte (à acheter maintenant), pris (déjà acheté à la séance), prixMax, revente, cout, gain,
-- cases, fam, u, dr, sansPlace, reduit }, … } (ceux de la séance tout achetés au bout, qte = 0), refus = { [id] = motif },
-- et la réserve (Negoce#137) : jusqu'à RESERVE candidats suivants, dans l'ordre, que la mise, la famille ou la place ne
-- couvrent pas encore (même forme, reserve = true) ; ils montent quand un ordre tombe (plus rien sous son prix max).
local _, ns = ...
local Ordres = {}

-- Constantes de la séance d'origine : part max de la mise par objet, plafond par objet, gain mini d'un ordre, part
-- max de la mise par famille (lots compris), part du front, ordres montrés au plus.
-- PLAFOND_OBJET (30 po) et PART comptent tous les lots ouverts de l'objet, au coût de ce qui leur reste (26/12 : 20 po par séance
-- laissaient empiler 52 po d'un élixir en rachetant). Rejeu de nos achats du 13 au 25/12 : 10 → 20 po, +138 po ; 20 → 40, +18.
-- GAIN_CASE : gain mini par case de sac (10 pa, demandé le 15/12 : 134 fusées prenaient 28 cases pour 91 pa). Rejeu
-- (atelier, etude-rejeu/reglages.py) avec deux jours de ventes par objet (barème, pd) : ~25 à 45 % de cases en moins qu'avant
-- le 15/12, et plus de gain.
local GAIN_CASE = 1000
local PART, PLAFOND_OBJET, GAIN_MIN, FAMILLE, F_FRONT, TOP, RESERVE = 0.20, 300000, 2000, 0.40, 0.44, 25, 5
Ordres.GAIN_MIN = GAIN_MIN

-- La marge (gain / coût), pénalisée par un stock au-dessus de l'habituel et une longue couverture (rejeu du 04/12).
local function priorite(c) return c.gain / c.cout / (math.max(c.stock, 0.3) * math.sqrt(math.max(c.couverture, 1))) end
-- Le rendement de la place : gain attendu par case et par jour.
local function rendement(c) return c.gain / c.cases / c.jours end
-- Réduit un ordre à q unités : coût et gain au prorata (les annonces les moins chères d'abord, côté prudent).
local function reduire(c, q)
  local r = q / c.qte
  c.qte, c.cout, c.gain, c.cases, c.reduit = q, math.floor(c.cout * r), math.floor(c.gain * r), math.ceil(q / c.pile), true
end
local function trier(t, f) table.sort(t, function(a, b) local x, y = f(a), f(b) if x ~= y then return x > y end return a.id < b.id end) end

function Ordres.calculer(e)
  local b = e.bareme or {}
  local R = b.regle or {}
  local cut, dep24 = R.cut or 0.05, (R.depot_perdu or 0.25) * (R.taux_24h or 0.6)
  local lotDe, tenu = {}, {} -- par objet : le lot de la séance en cours ; ce qu'ont coûté les unités encore là, tous lots ouverts
  for _, l in ipairs(e.lots or {}) do
    if l.seance == e.seance then lotDe[l.id] = l end
    if l.reste > 0 and l.achete > 0 then tenu[l.id] = (tenu[l.id] or 0) + l.cout * l.reste / l.achete end
  end
  local cands, faits, refus = {}, {}, {}
  for id, c in pairs(b) do
    if type(id) == "number" and c.pm then
      local lot, cur = lotDe[id], e.scan[id]
      local pris = math.max(lot and lot.achete or 0, e.comptes and e.comptes[id] or 0)
      local o = { id = id, pris = pris, prixMax = lot and lot.prixMax or c.pm, revente = lot and lot.revente or c.rv,
        fam = c.fam, u = c.u, dr = c.dr, pile = c.u and 1 or e.pile and e.pile(id) or 1, qte = 0, cout = 0, gain = 0 }
      local motif
      if not (cur and cur.min) then motif = "pas en vente"
      elseif c.aff and (cur.qty or 0) >= c.aff then motif = "afflux"
      elseif cur.min > o.prixMax then motif = "pas sous le prix max" end
      if not motif then
        -- Paliers du scan sous le prix max, bornés par le plafond de débit (deux journées à notre part du front, une pile si
        -- débit non démontré : Bourselourde) et par le budget de l'objet, moins ce que la séance en a déjà acheté.
        local fige = lot and lot.qteOrdre or e.figees and e.figees[id]
        local plafond = math.min(c.pd or 0, fige or math.huge) - pris
        local budget = math.min(PART * e.mise, PLAFOND_OBJET) - (tenu[id] or 0)
        for _, t in ipairs(cur.tiers or { { price = cur.min, qty = cur.qty or 1 } }) do
          if t.price > o.prixMax then break end
          local q = math.min(t.qty, plafond - o.qte, math.floor((budget - o.cout) / t.price))
          if q <= 0 then break end
          o.qte, o.cout = o.qte + q, o.cout + q * t.price
        end
        local unite = o.revente * (1 - cut) - dep24 * (c.sell or 0)
        o.gain = math.floor(o.qte * unite - o.cout)
        if o.qte < 1 then motif = budget < cur.min and "plafond par objet" or "débit ou mise"
        elseif pris == 0 and o.gain < GAIN_MIN then motif = "gain trop petit" -- un lot commencé s'achète jusqu'au bout
        elseif pris == 0 and e.libres and o.gain < GAIN_CASE * math.ceil(o.qte / o.pile) then motif = "trop encombrant" end
      end
      if not motif then
        local qty = cur.qty or 0
        o.stock = c.q7 and c.q7 > 0 and qty / c.q7 or 1
        o.couverture = c.d and c.d > 0 and qty / c.d or 1
        o.cases = math.ceil(o.qte / o.pile)
        o.jours = c.d and c.d > 0 and math.max(1, o.qte / (F_FRONT * c.d)) or 1
        cands[#cands + 1] = o
      elseif pris > 0 then
        o.qte, o.cout, o.gain = 0, 0, 0
        faits[#faits + 1] = o
      else
        refus[id] = motif
      end
    end
  end
  trier(cands, priorite)
  -- La place (budget_place, ranger) : les cases libres moins un tiers de ce qui est en vente (une annonce sur trois revient) ;
  -- quand les premiers ne tiennent pas, tout est reclassé par rendement de la place et celui qui déborde réduit ; ce qui
  -- n'a plus de case reste proposé, marqué (il attendrait au courrier), après les autres.
  if e.libres then
    local enVente = 0
    for id, q in pairs(e.enVente or {}) do enVente = enVente + math.ceil(q / (e.pile and e.pile(id) or 1)) end
    local place, total = e.libres - math.ceil(enVente / 3), 0
    for i = 1, math.min(TOP, #cands) do total = total + cands[i].cases end
    if total > place then
      trier(cands, rendement)
      local reste, avec, sans = place, {}, {}
      for _, c in ipairs(cands) do
        local k = math.min(c.cases, math.max(reste, 0))
        if k == 0 then c.sansPlace = true; sans[#sans + 1] = c
        else
          if k < c.cases then reduire(c, math.min(c.qte, k * c.pile)) end
          reste, avec[#avec + 1] = reste - k, c
        end
      end
      for _, c in ipairs(sans) do avec[#avec + 1] = c end
      cands = avec
    end
  end
  -- Une famille n'engage pas plus de FAMILLE × la mise, lots en cours compris (ce qu'ils n'ont pas encore rendu) ; le total au
  -- prix max ne dépasse pas la mise disponible. L'ordre qui déborde est réduit, ceux d'après aussi.
  local fam, total, ordres, reserve = {}, 0, {}, {}
  for _, l in ipairs(e.lots or {}) do
    local f = b[l.id] and b[l.id].fam
    if f and l.reste > 0 then fam[f] = (fam[f] or 0) + math.max(0, l.cout + (l.depots or 0) - (l.ventes or 0)) end
  end
  for _, c in ipairs(cands) do
    local libre = (e.disponible or 0) - total
    if c.fam then libre = math.min(libre, FAMILLE * e.mise - (fam[c.fam] or 0)) end
    local q = math.min(c.qte, math.floor(libre / c.prixMax))
    if q < c.qte and q >= 1 then reduire(c, q) end
    if c.pris > 0 and (q < 1 or #ordres >= TOP) then -- un lot commencé : fini pour la séance, jamais en réserve (vu le 13/12)
      c.qte, c.cout, c.gain = 0, 0, 0
      faits[#faits + 1] = c
    elseif q < 1 or (c.gain < GAIN_MIN and c.pris == 0) or #ordres >= TOP then
      refus[c.id] = "trop réduit (place, famille ou mise)"
      if #reserve < RESERVE then c.reserve, reserve[#reserve + 1] = true, c end
    else
      ordres[#ordres + 1], total = c, total + c.prixMax * c.qte
      if c.fam then fam[c.fam] = (fam[c.fam] or 0) + c.prixMax * c.qte end
    end
  end
  trier(faits, function(o) return -o.id end)
  for _, o in ipairs(faits) do ordres[#ordres + 1] = o end
  return ordres, refus, reserve
end

if ns then ns.Ordres = Ordres end
return Ordres
