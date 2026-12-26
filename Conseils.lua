-- Négoce, les conseils de vente (Negoce#114 ; glossaire : Lot, Solder, Plancher, Correctif, Étiage / Crue, Débit, Place) :
-- en Lua pur, sans aucune API du jeu, comme Ordres.lua. Port de conseil(), vendre() (ce qu'on a hors lot, perso de
-- négoce), solder_pour_la_place(), prix_pose(), quand_poser() et plancher_vente() du script de séance d'origine (l'atelier de l'auteur).
--
--   c = Conseils.lot(l, e)       l = { achete, cout, sac, vente, retours, t0, misePrix, revente }
--   c = Conseils.horsLot(h, e)   h = { tient (dans les sacs), enVente (nos annonces) }
-- e = { b = la ligne du barème (NegoceDonnees.bareme[id], ou {}), regle = bareme.regle, actuel = le moins cher du moment,
--       now = time(), offre = la quantité en vente (quand poser), niveau = niveau 72 h (sinon celui du barème, b.n72),
--       place = la séance n'a plus de cases et ce lot encombre (Conseils.pourLaPlace) }
-- Rend { genre, q, plancher, texte } ; genre : « marchand », « solder », « vendre », « revente », « garder », « juger »
-- (ces trois-là sans pose : garder, au marchand, à juger), « enVente », « ailleurs » (rien dans les sacs).
-- plancher : celui de la pose (la revente pour vendre et revente ; le marchand après part et dépôt pour solder).
local _, ns = ...
local Conseils = {}

-- Constantes de la séance d'origine : retours avant de solder par nature, lot trop vieux, garde des 72 h, marge du
-- hors lot sur le marchand, gain mini d'une vente hors lot, cases à retrouver pour la place, outils de métier jamais vendus.
local SOLDER = { marchandise = 3, unite = 1 }
local VIEUX, GARDE, MARGE, VAUT, CIBLE_PLACE = 4 * 86400, 72 * 3600, 0.15, 100, 16
local OUTILS = { [2901] = true, [5956] = true, [7005] = true, [6219] = true, [6256] = true, [4471] = true }
Conseils.OUTILS, Conseils.CIBLE_PLACE = OUTILS, CIBLE_PLACE

-- Les montants, comme po() de la séance d'origine ; l'add-on le remplace par celui du socle.
function Conseils.po(c)
  c = math.floor(c + 0.5)
  local s = (c >= 10000 and math.floor(c / 10000) .. " po " or "") .. (c >= 100 and math.floor(c / 100) % 100 .. " pa " or "")
  return s .. c % 100 .. " pc"
end
local date = date or os.date

-- Aligné sur le moins cher pour une marchandise, 1 pc dessous pour ce qui se vend à l'unité.
local function prixPose(a, b) return a - (b.u and 1 or 0) end
-- Le plus petit prix qui rapporte (1 + marge) fois le marchand après part et dépôt ; nil sans prix marchand.
local function plancherVente(sell, r24, cut, marge)
  if not sell or sell <= 0 then return nil end
  return math.max(1, math.ceil(((1 + marge) * sell + r24 * sell) / (1 - cut) - 1e-9))
end

-- Quand poser, d'après l'offre entre l'étiage et la crue habituels (barème e, c, h) ; sans eux, les heures de vente.
function Conseils.quandPoser(b, q, now)
  if not (b.e and b.c and q) or (b.cor or 0) > (now or 0) - 4 * 86400 then return "aux heures de vente, 12-16h" end
  local bas, haut = b.e, b.c
  local pos = haut > bas and (q - bas) / (haut - bas) or 0
  if pos < 0 then return ("maintenant : l'offre (%d) est sous son étiage (%d), le meilleur moment"):format(q, bas) end
  if pos <= 1 / 3 then return ("maintenant : l'offre (%d) est près de son étiage (%d)"):format(q, bas) end
  if pos >= 2 / 3 then return ("pas maintenant : l'offre (%d) est près de sa crue (%d), attendre l'étiage (vers %sh)"):format(q, haut, b.h or "?") end
  return ("quand l'offre baisse : %d, entre étiage (%d) et crue (%d), étiage vers %sh"):format(q, bas, haut, b.h or "?")
end

function Conseils.lot(l, e)
  local b, R, actuel, now = e.b or {}, e.regle or {}, e.actuel, e.now
  local cut, r24, front = R.cut or 0.05, R.taux_24h or 0.2, R.f_front or 0.44
  local po = Conseils.po
  local paye, nature = l.cout / l.achete, b.u and "unite" or "marchandise"
  local function p(a) return po(prixPose(a, b)) end
  local age = now and l.t0 and now - l.t0
  local sac, stock, haut = l.sac, l.sac + l.vente, b.dhi
  local solde = plancherVente(b.sell, r24, cut, 0) or (actuel and math.floor(actuel / 2)) -- sans prix marchand : la moitié du moins cher (04/12)
  local function c(genre, texte, plancher) return { genre = genre, q = sac, plancher = plancher, texte = texte } end
  local function solder(texte) return c("solder", ("solder %d à %s%s"):format(sac, p(actuel), texte), solde) end
  if sac > 0 and actuel and (b.sell or 0) > 0 and prixPose(actuel, b) * (1 - cut) - r24 * b.sell < b.sell then
    return c("marchand", ("au marchand : %d (le moins cher, %s, rapporte moins que le marchand après part et dépôt)"):format(sac, po(actuel)))
  end
  if sac > 0 and l.retours >= SOLDER[nature] and actuel then return solder((" (revenu %d fois)"):format(l.retours)) end
  if sac > 0 and actuel and actuel > l.revente then
    return c("vendre", ("vendre %d à %s (24 h, aligné sur le moins cher)"):format(sac, p(actuel)), l.revente)
  end
  local passe = age and age >= GARDE
  if sac > 0 and age and age >= VIEUX and actuel then -- 04/12 : la mise tourne mieux ailleurs, même à petite perte
    return solder((" : lot de %.0f jours, la mise vaut mieux ailleurs"):format(age / 86400))
  end
  if sac > 0 and passe and haut and stock > front * haut and actuel then
    local jours = haut > 0 and math.min(99, stock / (front * haut)) or 99 -- ponytail: 99 = rien n'a quitté le front en 72 h
    return solder((" : %.1f jours de ventes à écouler, plus d'une journée après 72 h, même au débit haut"):format(jours))
  end
  if sac > 0 and actuel and actuel < paye then
    if not passe and age and e.place then return solder(" : pour la place (sacs pleins, lot encombrant)") end
    if (b.cor or 0) > (l.t0 or math.huge) then -- grill du 12/12 : un correctif depuis l'achat, pas un creux ; la garde tombe
      local quand = ("correctif du %s depuis l'achat"):format(date("%d/%m %Hh", b.cor))
      if b.sens == "baisse" then return solder((" : %s, à la baisse, pas de retour au niveau d'avant"):format(quand)) end
      if b.sens == "hausse" then return c("garder", ("garder : %s, à la hausse, le niveau se cherche"):format(quand)) end
      return c("juger", ("à juger au nouveau niveau : %s (sens non noté), sous ton prix d'achat"):format(quand))
    end
    if not passe and age then
      local g = c("garder", ("garder : sous ton prix d'achat, mais acheté il y a %.0f h (pas de coupe au creux avant 72 h)"):format(age / 3600))
      g.creux = true -- ce que la place peut faire solder
      return g
    end
    local niveau = e.niveau or b.n72
    if niveau and niveau < paye then
      return c("solder", ("remettre au niveau du jour : vendre %d à %s %s (niveau 72 h %s sous ton prix d'achat)"):format(sac,
        p(actuel), Conseils.quandPoser(b, e.offre, now), po(niveau)), solde)
    end
    -- sans niveau 72 h (moins de 24 relevés), on garde : le lot de plus de 4 jours se solde quand même
    return c("garder", niveau and "garder : le niveau 72 h reste au-dessus de ton prix d'achat" or "garder, cours sous ton prix d'achat : voir la tendance")
  end
  if sac > 0 then
    return c("revente", ("mettre en vente à la revente %s (24 h, %s) : elle attrape les envolées en ton absence"):format(po(l.revente),
      Conseils.quandPoser(b, e.offre, now)), l.revente)
  end
  if l.vente > 0 and actuel and actuel < (l.misePrix or 0) then
    return c("enVente", "en vente, passé derrière : laisser expirer, remettre au prix du moins cher" .. (l.retours + 1 >= SOLDER[nature] and " ou solder" or ""))
  end
  if l.vente > 0 then return c("enVente", "en vente, rien à faire") end
  return c("ailleurs", "ni au sac ni en vente (courrier, banque ?)")
end

-- Ce que le perso de négoce a hors lot : tout s'écoule (vendre(), tout = vrai) ; au marchand quand l'HV rapporte moins que
-- (1 + MARGE) fois lui, que le marché est trop mince ou que ça ne vaut pas la peine ; sinon une journée de débit à la fois.
-- nil : rien à dire (pas de prix marchand ni d'HV qui vaille).
function Conseils.horsLot(h, e)
  local b, R, actuel = e.b or {}, e.regle or {}, e.actuel
  local cut, r24, po = R.cut or 0.05, R.taux_24h or 0.2, Conseils.po
  local sell = b.sell or 0
  local marchand = sell > 0 and { genre = "marchand", q = h.tient, plancher = sell,
    texte = ("au marchand : %d (l'HV ne rapporte pas assez)"):format(h.tient) } or nil
  if not actuel then return nil end
  local prix = prixPose(actuel, b)
  local net = prix * (1 - cut) - r24 * sell
  if net < (1 + MARGE) * sell then return marchand end
  local d = b.d or 0
  if d < 1 then return marchand end -- marché trop mince
  local jour = math.max(1, math.floor(d))
  if math.floor(math.min(h.tient, jour) * (net - sell)) < VAUT then return marchand end -- ne vaut pas la peine
  -- ponytail: une journée de débit en vente à la fois (annonces de 24 h), nos annonces comprises ; le reste à la séance suivante
  local q = math.min(h.tient, jour - (h.enVente or 0))
  local plancher = plancherVente(sell, r24, cut, MARGE) or math.floor(actuel / 2)
  if q <= 0 then return { genre = "enVente", q = 0, plancher = plancher, texte = ("en vente : %d, une journée de débit ; la suite à la prochaine séance"):format(h.enVente) } end
  -- plafond : celui du barème ; sans lui 3 × le prix (la séance d'origine : 3 × max(habituel, prix), l'habituel n'est pas en jeu)
  return { genre = "vendre", q = q, plancher = plancher, plafond = b.pl or 3 * prix,
    texte = ("mettre en vente %d à %s, 24 h (%s de plus qu'au marchand ; %s)"):format(q, po(prix), po(math.floor(q * (net - sell))),
      Conseils.quandPoser(b, e.offre, e.now)) }
end

-- L'équipement (13/12 : le matos reçu d'un autre perso n'apparaissait pas dans Vendre ; au barème pour la vente seulement,
-- Bourselourde#28) : posé au moins cher du moment (1 pc dessous : à l'unité), jamais sous sa revente du barème (b.rv) ni sous
-- le marchand + marge après part et dépôt, au plus le plafond du barème (3 × le moins cher sans lui). Au marchand quand
-- son niveau des 72 h (b.n72, sinon sa revente ; sans barème, le moins cher) est sous le marchand + marge : jugé sur le
-- niveau du moment plutôt que sur la revente prudente (13/12, un équipement à 1 po 53 qui partait au marchand).
-- e = { b = la ligne du barème (ou nil), sell (prix du marchand), regle, actuel }.
function Conseils.equipement(h, e)
  local R, actuel, sell, b = e.regle or {}, e.actuel, e.sell or 0, e.b or {}
  local cut, r24, po = R.cut or 0.05, R.taux_24h or 0.2, Conseils.po
  if not actuel then return nil end
  local prix = actuel - 1
  local pm = plancherVente(sell, r24, cut, MARGE) or 1
  local marchand = sell > 0 and { genre = "marchand", q = h.tient, plancher = sell,
    texte = ("au marchand : %d (l'HV ne rapporte pas assez)"):format(h.tient) } or nil
  if (b.n72 or b.rv or prix) < pm then return marchand end
  local plancher = math.max(pm, b.rv or 0)
  local texte = prix >= plancher and ("mettre en vente %d au moins cher du moment, %s"):format(h.tient, po(prix))
    or ("mettre en vente %d %s, %s (le moins cher est dessous)"):format(h.tient,
      plancher == b.rv and "à la revente" or "au plancher du marchand", po(plancher))
  return { genre = "vendre", q = h.tient, plancher = plancher, plafond = b.pl or 3 * actuel,
    texte = texte .. (b.rv and "" or " ; hors barème, jamais sous " .. po(plancher)) }
end

-- Les lots à solder pour la place (glossaire : Solder) : quand les cases où acheter (libres − un tiers de ce qui est en
-- vente) passent sous CIBLE_PLACE, ceux que la garde des 72 h retient, les plus encombrants d'abord, jusqu'à les retrouver.
-- lots = { { reste, vente, id }, … }, conseils[k] celui du lot k ; rend { [k] = true }.
-- ponytail: « plus mauvais rendement » = le plus encombrant : sous leur prix d'achat, aucun n'a de gain attendu à comparer.
function Conseils.pourLaPlace(lots, conseils, libres, pile)
  if not libres then return {} end
  pile = pile or function() return 1 end
  local enVente = 0
  for _, l in ipairs(lots) do if l.vente > 0 then enVente = enVente + math.ceil(l.vente / pile(l.id)) end end
  local budget = libres - math.ceil(enVente / 3)
  if budget >= CIBLE_PLACE then return {} end
  local function enc(k) return math.ceil((lots[k].reste - lots[k].vente) / pile(lots[k].id)) end
  local ks, choisis, manque = {}, {}, CIBLE_PLACE - budget
  for k, c in pairs(conseils) do if c.creux then ks[#ks + 1] = k end end
  table.sort(ks, function(a, b) if enc(a) ~= enc(b) then return enc(a) > enc(b) end return a < b end)
  for _, k in ipairs(ks) do
    if manque <= 0 then break end
    choisis[k], manque = true, manque - enc(k)
  end
  return choisis
end

-- Devant nous d'une annonce en cours (glossaire ; Negoce#173) : dans les annonces de la recherche { prix, q, miens | aMoi },
-- nos annonces comprises, toutes les moins chères, et au même prix celles posées après elle : ce qui dépasse, à ce prix,
-- l'annonce elle-même (q, son reste) et ce qui y était à sa pose (memePrix du Journal, posé avant : derrière elle ; inconnu,
-- tout compte). Rend aussi Dépassée : un autre que nous est moins cher.
-- ponytail: au même prix, les ventes et les retraits depuis la pose ne sont pas suivis (le plancher à 0 suffit).
function Conseils.devant(annonces, prix, q, memePrix)
  local moins, meme, depassee = 0, 0, false
  for _, a in ipairs(annonces) do
    if a.prix < prix then
      moins = moins + a.q
      if a.q > (a.miens or (a.aMoi and a.q) or 0) then depassee = true end
    elseif a.prix == prix then meme = meme + a.q end
  end
  return moins + math.max(0, meme - q - (memePrix or 0)), depassee
end
-- L'attente (glossaire), en heures : devant nous ÷ le débit horaire (d du barème : unités par jour) ; nil sans débit.
function Conseils.attente(devant, d)
  if not d or d <= 0 then return end
  return devant / (d / 24)
end

-- La chance de vente (glossaire), la formule de Bourselourde (macros/chance.sql : changer les deux ensemble) :
--   chance = V / (V + (a · quantité + d · devant) · x^c),   x = prix / niveau, entre 1 et e
-- V : ce que le marché achètera d'ici là (mu du barème, par heure × les heures à venir, chacune pesée par le facteur du Moment,
-- tranches de 4 h, moments[1..6]) ; niveau : le prix habituel, n72 du barème. Une unité à nous demande a ventes à venir (d'autres
-- passent devant entre-temps), une unité devant nous d (elle peut aussi être retirée) : a, d, c ajustés sur ce qui est vraiment
-- arrivé (étude research/negoce/etude-chance de l'atelier, 26/12).
-- ponytail: l'heure du Moment est l'heure locale du joueur (Paris pour Bourselourde) ; ailleurs, les tranches glissent.
local MARCHANDISE, UNITE = { a = 4.1, d = 1, c = 3.7 }, { a = 4.7, d = 2.2, c = 3.2 }
function Conseils.p(devant, q, ventes, rel, marchandise)
  if not (ventes > 0) then return 0 end
  local k = marchandise and MARCHANDISE or UNITE
  return ventes / (ventes + (k.a * q + k.d * devant) * math.min(math.exp(1), math.max(1, rel or 1)) ^ k.c)
end
-- La chance que nos q unités, derrière `devant`, soient toutes parties d'ici `reste` heures, 48 au plus. b : la ligne du barème
-- (sans mu : nil, un vieux barème).
function Conseils.chance(devant, q, b, moments, t0, reste, prix, marchandise)
  if not (b and b.mu and moments and reste and reste > 0) then return end
  reste = math.min(reste, 48)
  local f = 0
  for i = 0, math.ceil(reste) - 1 do f = f + math.min(1, reste - i) * (moments[math.floor(date("*t", t0 + i * 3600).hour / 4) + 1] or 1) end
  return Conseils.p(devant, q, b.mu * f, prix and b.n72 and b.n72 > 0 and prix / b.n72 or 1, marchandise)
end

-- Le conseil d'une annonce (Negoce#174, revu le 26/12) : « annuler » (pour reposer au prix du mode marchand) seulement quand
-- elle est dépassée, que le marché est très cher en ce moment (le moins cher des autres à TRES_CHER fois le niveau ou plus : il
-- va redescendre), que notre prix de pose s'y aligne, et que le dépôt perdu pèse moins de DEPOT de la valeur au niveau.
-- Sinon « garder » : ce qui ne part pas revient et se repose, annuler ne fait gagner que quelques heures. Rejoué sur 24 jours
-- (etude-chance), en % de la valeur : annuler toute annonce dépassée fait perdre de 2 à 12, cette règle rapporte de 5 à 20.
-- a = { depassee, marche (nil : personne d'autre ne vend), niveau (nil : pas au barème, on garde), prix, q, depot }.
Conseils.TRES_CHER, Conseils.DEPOT = 1.25, 0.05
function Conseils.annonce(a)
  return a.depassee and a.niveau and a.marche >= Conseils.TRES_CHER * a.niveau and a.prix <= a.marche
    and a.depot < Conseils.DEPOT * a.q * a.niveau and "annuler" or "garder"
end

if ns then ns.Conseils = Conseils end
return Conseils
