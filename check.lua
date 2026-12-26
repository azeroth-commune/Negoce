-- Vérification hors jeu (non chargée par le TOC) : luajit Negoce/check.lua, depuis le dossier qui contient les add-ons.
-- Simule juste ce qu'il faut de l'API WoW ; le socle Azeroth Commune (dépôt voisin) est chargé avant, comme dans le jeu, par
-- son adapter de test (AzerothCommune#128), qui pose les autres bouchons. Les données relevées : AC.remplir{ … }, en forme des
-- réponses des questions du socle (ADR 0005 de l'atelier de l'auteur) ; rien n'est écrit dans ses SavedVariables.
local noop = function() end
C_Timer = { After = noop, NewTicker = noop }
GetTime = function() return 100 end
hooksecurefunc = function(t, name, fn)
  if type(t) == "string" then return end -- crochets sur les fonctions globales du jeu : pas simulés
  local orig = t[name]
  t[name] = function(...) local r = orig and orig(...) fn(...) return r end
end
Enum = { BagIndex = {} }
C_Container, C_AuctionHouse, C_Item, C_Map = {}, {}, {}, {}
C_Item.GetItemInfo = noop -- pas en cache : le socle rempli par l'adapter répond
GetCoinTextureString = function(c) return tostring(c) end -- montants du socle (lib.Argent)
GetRealmName, UnitFactionGroup = function() return "Belegard" end, function() return "Alliance" end
GetNormalizedRealmName = function() return "Belegard" end
local MOI = "Player-1-0000BE1E"
UnitGUID = function(u) if u == "player" then return MOI end end
UnitName = function() return "Belegard", "Marteaudefer" end

-- Le socle, vide, chargé comme dans le jeu (sans ses gros fichiers générés) : fenêtres, tableaux, montants, questions, /ac.
local AC = dofile("AzerothCommune/tests/adaptateur/socle.lua")
local lib = AzerothCommune
-- Les rappels que le Négoce pose au socle (lettre envoyée, achat confirmé à l'HV), appelés ici à la place du jeu.
local rappelsLettre, rappelsAchat = {}, {}
lib.QuandLettreEnvoyee = function(_, fn) rappelsLettre[#rappelsLettre + 1] = fn end
lib.QuandAchatHV = function(_, fn) rappelsAchat[#rappelsAchat + 1] = fn end
local ns = {}
local function load(file) assert(loadfile("Negoce/" .. file .. ".lua"))("Negoce", ns) end
load("Negoce")
NegoceDB = nil
ns.onLoaded()

-- Points d'entrée : /negoce, ses outils et ses exports déclarés au socle (LibCommune#21).
assert(SLASH_NEGOCE1 == "/negoce" and type(SlashCmdList.NEGOCE) == "function", "/negoce")
local moi
for _, r in ipairs(lib.regroupes) do if r.nom == "Négoce" then moi = r end end
local tools = {}
for _, t in ipairs(moi.outils) do tools[#tools + 1] = t.libelle .. ":" .. t.fenetre end
assert(table.concat(tools, ",") == "Journal:NegoceLedgerFrame", table.concat(tools, ","))
local cles = {}
for _, e in ipairs(lib.Exports()) do if e.addon == "Négoce" then cles[#cles + 1] = e.cle end end
assert(table.concat(cles, ",") == "journal", "exports du Négoce dans la lib : " .. table.concat(cles, ","))
print("Négoce : points d'entrée OK")
-- Mécréant et les Alertes HV retirés (#31) : leurs données sauvegardées sont purgées au chargement.
NegoceDB.flip_reserve, NegoceDB.ah_spot, NegoceDB.alerts_off, NegoceDB.sort.mecreant = 50000, { 1, 0.5, 0.5 }, true, { key = "profit" }
ns.onLoaded()
assert(NegoceDB.flip_reserve == nil and NegoceDB.ah_spot == nil and NegoceDB.alerts_off == nil and NegoceDB.sort.mecreant == nil, "purge")
print("Négoce : données de Mécréant et des Alertes purgées OK")
-- Le barème de Negoce_Donnees (Negoce#116) remplace celui de Donnees.lua ; sans lui, celui de Donnees.lua reste.
NegoceDonnees = { bareme = { t = 1 } }
ns.onLoaded()
assert(NegoceDonnees.bareme.t == 1, "sans Negoce_Donnees : le barème de Donnees.lua")
NegoceDonnees_Bareme = { t = 2, [2589] = { pm = 824 } }
ns.onLoaded()
assert(NegoceDonnees.bareme.t == 2 and NegoceDonnees.bareme[2589].pm == 824, "le barème de Negoce_Donnees")
NegoceDonnees, NegoceDonnees_Bareme = nil, nil
ns.onLoaded()
assert(NegoceDonnees == nil, "sans aucune donnée : rien d'inventé")
print("Négoce : barème de Negoce_Donnees OK")
-- L'état de la clé du barème (Negoce#122) : absente, refusée (marqueur écrit par l'exécutable), sinon l'âge du barème.
time = os.time
NegoceDB.cleBareme = nil
assert(ns.etatCle() == "absente", ns.etatCle())
NegoceDB.cleBareme = ("ab"):rep(32)
assert(ns.etatCle() == "pas encore de barème", ns.etatCle())
NegoceDonnees_Bareme = { t = time() - 25 * 60 }
ns.onLoaded()
assert(ns.etatCle() == "barème de 25 min", ns.etatCle())
NegoceDonnees_Etat = { refus = true, t = time() }
assert(ns.etatCle() == "refusée par le serveur", ns.etatCle())
NegoceDonnees, NegoceDonnees_Bareme, NegoceDonnees_Etat, NegoceDB.cleBareme = nil, nil, nil, nil
print("Négoce : état de la clé du barème OK")

-- Lot.lua (Negoce#100, ADR 0006 de l'atelier de l'auteur) : une seule fonction, l'arrêté et le Journal en entrée, les lots et le compte
-- en sortie ; on ne teste que ce qu'elle rend. Les cas de l'ancien calcul des lots de la séance d'origine, transposés.
load("Lot")
local Lot = ns.Lot
local DUR, FAE = "Player-1-0000D06A", "Player-1-0000FAE1" -- Durgan (le perso de négoce), Faelith
local A, B, X = 1, 2, 3
local function op(kind, t, id, qty, money, extra)
  local e = { kind = kind, t = t, id = id, qty = qty, money = money, who = DUR }
  for k, v in pairs(extra or {}) do e[k] = v end
  return e
end
local function achat(t, id, qty, money, seance, extra)
  extra = extra or {}
  extra.revente, extra.seance = extra.revente or 100, seance
  return op("achat_hv", t, id, qty, money, extra)
end
local function joindre(...)
  local r = {}
  for _, t in ipairs({ ... }) do for _, e in ipairs(t) do r[#r + 1] = e end end
  table.sort(r, function(a, b) return a.t < b.t end)
  return r
end
local DEPART = { mise = 10000, cote = 0, envoye = 0 }
local function calcul(journal, arrete) return Lot.calculer(arrete or DEPART, journal) end
local function lotDe(lots, id, rang)
  local n = 0
  for _, l in ipairs(lots) do if l.id == id then n = n + 1; if n == (rang or 1) then return l end end end
end
local function proche(a, b) return math.abs(a - b) < 1e-6 end
-- gagnant : 10 achetés 500, posés (dépôt 20), vendus 970 (10 × 100 − 5 % + dépôt rendu) : 970 − 500 − 20 = +450 ;
-- perdant : 10 achetés 600, posés (20), vendus 400 : −220.
local gagnant = { achat(1100, A, 10, -500, 1000), op("mise_hv", 2000, A, 10, -20, { unit = 100 }), op("vente_hv", 3000, A, 10, 970, { unit = 100 }) }
local perdant = { achat(5100, B, 10, -600, 5000), op("mise_hv", 6000, B, 10, -20, { unit = 40 }), op("vente_hv", 7000, B, 10, 400, { unit = 40 }) }
do
  local lots, c = calcul(joindre(gagnant, perdant))
  assert(#lots == 2 and lots[1].resultat == 450 and lots[2].resultat == -220 and lots[1].solde and lots[2].solde, "deux lots soldés")
  assert(lots[1].achete == 10 and lots[1].cout == 500 and lots[1].depots == 20 and lots[1].vendu == 10 and lots[1].misePrix == 100, "achat, dépôt, vente")
  -- gain partagé 225 / 225 ; la perte ne touche que la mise : 10 000 + 225 − 220, mis de côté 225
  assert(c.mise == 10005 and c.cote == 225 and c.engage == 0 and c.disponible == 10005 and #c.horsLot == 0, "compte")
  -- perdant d'abord, gagnant ensuite : le même compte (le mis de côté ne regonfle jamais la mise)
  local inverse = {}
  for _, e in ipairs(joindre(gagnant, perdant)) do
    local x = {}
    for k, v in pairs(e) do x[k] = v end
    x.t = e.id == B and e.t - 4000 or e.t + 4000
    inverse[#inverse + 1] = x
  end
  table.sort(inverse, function(a, b) return a.t < b.t end)
  local _, c2 = calcul(inverse)
  assert(c2.mise == 10005 and c2.cote == 225, "ordre de réalisation indifférent")
  -- l'arrêté n'est pas touché
  assert(DEPART.mise == 10000 and DEPART.lots == nil, "arrêté intact")
end
do -- achats qui ne font pas de lot : sans revente, pour soi
  local lots = calcul({ op("achat_hv", 100, A, 5, -100), achat(110, A, 3, -60, 100, { soi = true }) })
  assert(#lots == 0, "ni sans revente ni pour soi")
end
do -- vente partielle : 6 vendus sur 10, le lot reste ouvert, rien de réalisé ; engagé = l'or pas encore revenu
  local lots, c = calcul({ gagnant[1], gagnant[2], op("vente_hv", 3000, A, 6, 582) })
  assert(lots[1].reste == 4 and lots[1].vendu == 6 and not lots[1].solde, "ouvert")
  assert(c.mise == 10000 and c.cote == 0 and c.engage == 0 and c.disponible == 10000, "582 rendus > 520 sortis : rien d'engagé")
  local _, c2 = calcul({ gagnant[1], gagnant[2], op("vente_hv", 3000, A, 2, 194) })
  assert(c2.engage == 326 and c2.disponible == 9674, "engagé 520 − 194")
end
do -- vente au marchand : consomme comme une vente HV, le plus ancien lot d'abord
  local j = { achat(100, A, 5, -250, 100), achat(200, A, 5, -300, 200), op("vente_marchand", 300, A, 7, 70) }
  local lots = calcul(j)
  assert(lotDe(lots, A, 1).reste == 0 and lotDe(lots, A, 2).reste == 3 and proche(lotDe(lots, A, 1).ventes, 50), "le plus ancien d'abord, au marchand aussi")
end
do -- vente du même objet par un autre perso : ne consomme pas ; à l'HV, elle est hors lot
  local lots, c = calcul({ achat(100, A, 5, -250, 100), op("vente_hv", 200, A, 3, 300, { who = FAE, gross = 316, name = "objet A" }),
    op("vente_marchand", 210, A, 2, 20, { who = FAE }) })
  assert(lots[1].reste == 5 and c.mise == 10000 and c.apport == 0, "le lot de Durgan n'est pas consommé, la mise ne bouge pas")
  assert(#c.horsLot == 1 and c.horsLot[1].qty == 3 and c.horsLot[1].gross == 316 and c.horsLot[1].name == "objet A", "hors lot : la vente HV")
end
do -- hors lot : objet sans lot ; vente au-delà du lot (10 en lot, 12 vendus : 2 hors lot) ; du perso de négoce : un apport (12/12)
  local hors = { op("vente_hv", 3600, X, 5, 580, { gross = 600 }), op("vente_hv", 3800, A, 3, 376, { unit = 130 }),
    op("vente_marchand", 3900, X, 2, 30) }
  local lots, c = calcul(joindre(gagnant, perdant, hors))
  assert(lots[1].resultat == 450 and c.mise == 10005 + 580 + 376 + 30 and c.apport == 986 and c.cote == 225, "la mise monte de leur net")
  assert(#c.horsLot == 2 and c.horsLot[1].id == X and c.horsLot[1].gross == 600 and c.horsLot[2].id == A and c.horsLot[2].gross == 390, "hors lot")
  local l8, c8 = calcul({ gagnant[1], gagnant[2], op("vente_hv", 3000, A, 12, 1164, { unit = 100 }) })
  assert(l8[1].vendu == 10 and #c8.horsLot == 1 and c8.horsLot[1].qty == 2 and c8.horsLot[1].gross == 200, "2 hors lot")
  assert(c8.mise == 10000 + 225 + 194 and c8.apport == 194, "seule la part hors lot (2 sur 12) est un apport")
end
do -- dépôts et retours : chacun au plus ancien lot ouvert de l'objet ; après un lot soldé, au suivant
  local j = { achat(100, A, 5, -250, 100), achat(200, A, 5, -250, 200), op("mise_hv", 300, A, 5, -10), op("retour_hv", 400, A, 5, 0),
    op("mise_hv", 500, A, 5, -10), op("retour_hv", 600, A, 5, 0), op("vente_hv", 700, A, 5, 500), op("mise_hv", 800, A, 5, -7),
    op("retour_hv", 900, A, 5, 0), op("mise_hv", 950, A, 5, -3, { who = FAE }) }
  local lots = calcul(j)
  local l1, l2 = lotDe(lots, A, 1), lotDe(lots, A, 2)
  assert(l1.depots == 20 and l1.retours == 2 and l1.solde and l1.resultat == 230, "lot 1 : 2 dépôts, 2 retours")
  assert(l2.depots == 7 and l2.retours == 1, "lot 2 : la mise en vente d'après ; celle d'un autre perso, rien")
  -- une pose de 12 sur deux lots de 5 : le dépôt à l'unité, 5 au premier, 5 au second, 2 hors lot non comptés ; le retour, aux deux
  local c
  lots, c = calcul({ achat(100, A, 5, -250, 100), achat(200, A, 5, -250, 200), op("mise_hv", 300, A, 12, -24), op("retour_hv", 400, A, 12, 0) })
  assert(lotDe(lots, A, 1).depots == 10 and lotDe(lots, A, 2).depots == 10 and lotDe(lots, A, 2).retours == 1, "dépôt à l'unité")
  assert(c.mise == 10000 - 4 and c.apport == -4, "le dépôt des 2 hors lot, sur la mise")
end
do -- L'annonce suivie par son identifiant (Negoce#155, ADR 0008 de l'atelier) : rattachée à son lot à la pose.
  local function pose(t, id, q, annonce, extra)
    extra = extra or {}
    extra.annonce, extra.unit, extra.terme = annonce, extra.unit or 100, extra.terme or t + 86400
    return op("mise_hv", t, id, q, extra.depot or -q, extra)
  end
  local function vente(t, id, q, annonce, money) return op("vente_hv", t, id, q, money or q * 95, { annonce = annonce }) end
  -- deux lots du même objet : la vente de l'annonce posée depuis le second ne consomme pas le premier
  local deux = { achat(100, A, 5, -250, 100), achat(200, A, 5, -250, 200), pose(300, A, 5, 11), pose(310, A, 5, 12) }
  local lots, c = calcul(joindre(deux, { vente(400, A, 5, 12) }))
  local l1, l2 = lotDe(lots, A, 1), lotDe(lots, A, 2)
  assert(l1.reste == 5 and l1.enVente == 5 and l1.vendu == 0 and l1.depots == 5, "le premier lot : toujours en annonce")
  assert(l2.solde and l2.vendu == 5 and l2.ventes == 475 and l2.enVente == 0 and l2.depots == 5, "le second lot : vendu par son annonce")
  assert(#c.annonces == 1 and c.annonces[1].annonce == 11 and c.annonces[1].reste == 5 and c.annonces[1].parts[1][1] == l1.cle, "annonces ouvertes")
  -- une marchandise vendue en deux fois sous le même identifiant : 17 puis 35 sur 126, au lot de l'annonce
  local gros = { achat(100, A, 126, -6300, 100), pose(200, A, 126, 21, { unit = 150, depot = -378 }) }
  lots, c = calcul(joindre(gros, { vente(300, A, 17, 21, 2474), vente(400, A, 35, 21, 5092) }))
  assert(lots[1].vendu == 52 and lots[1].reste == 74 and lots[1].enVente == 74 and lots[1].ventes == 7566 and c.annonces[1].reste == 74, "17 puis 35")
  -- l'arrêté garde les annonces : coupé entre les deux ventes, le même résultat
  local _, _, arr = calcul(joindre(gros, { vente(300, A, 17, 21, 2474) }))
  local l3, c3 = Lot.calculer(arr, { vente(400, A, 35, 21, 5092) })
  assert(l3[1].vendu == 52 and l3[1].ventes == 7566 and l3[1].enVente == 74 and c3.annonces[1].reste == 74, "arrêté : l'annonce suit")
  -- annulée : un retour, pas une vente ; son reste revient au lot (plus en annonce), et se repose
  lots, c = calcul(joindre(gros, { vente(300, A, 17, 21, 2474), op("retour_hv", 400, A, 109, 0, { annonce = 21, cause = "annule" }) }))
  assert(lots[1].reste == 109 and lots[1].enVente == 0 and lots[1].retours == 1 and lots[1].vendu == 17 and #c.annonces == 0, "annulée : le reste revient")
  -- une pose au-delà du lot : la part hors lot de l'annonce, vendue, est un apport (perso de négoce) et une vente hors lot
  lots, c = calcul({ achat(100, A, 5, -250, 100), pose(200, A, 8, 31, { depot = -16 }), vente(300, A, 8, 31, 760) })
  assert(lots[1].solde and lots[1].ventes == 475 and lots[1].depots == 10, "la part du lot")
  assert(c.apport == -6 + 285 and #c.horsLot == 1 and c.horsLot[1].qty == 3, "la part hors lot : dépôt et recette à la mise")
  -- une vente au marchand ne prend pas ce qui est en annonce : hors lot
  lots, c = calcul({ achat(100, A, 5, -250, 100), pose(200, A, 5, 41), op("vente_marchand", 300, A, 2, 30) })
  assert(lots[1].reste == 5 and lots[1].vendu == 0 and c.apport == 30, "au marchand : ce n'était pas le lot, il est en annonce")
  -- une vente sans identifiant (une ancienne opération) prend la plus ancienne annonce ouverte de l'objet
  lots = calcul(joindre(deux, { op("vente_hv", 400, A, 5, 475) }))
  assert(lotDe(lots, A, 1).solde and lotDe(lots, A, 2).reste == 5, "sans identifiant : la plus ancienne annonce")
  -- ce qu'on repose après le terme sans que la boîte ait dit le sort de l'annonce expirée : elle garde ses unités (#156), la
  -- nouvelle pose est hors lot
  lots, c = calcul({ achat(100, A, 5, -250, 100), pose(200, A, 5, 51, { terme = 1000 }), pose(2000, A, 5, 52) })
  assert(lots[1].retours == 0 and lots[1].enVente == 5 and #c.annonces == 2 and c.annonces[2].hors == 5, "reposé après le terme : rien de supposé")
  -- un retour sans identifiant (une ancienne opération) : compté au lot, l'annonce n'est pas touchée
  lots, c = calcul({ achat(100, A, 5, -250, 100), pose(200, A, 5, 61, { terme = 1000 }), op("retour_hv", 2000, A, 5, 0) })
  assert(lots[1].retours == 1 and lots[1].enVente == 5 and #c.annonces == 1, "ancien retour : l'annonce reste")
  -- un lot tout vendu dont une annonce reste ouverte n'existe pas ; un lot soldé se range comme avant
  local loin = { op("vente_hv", 400 + Lot.GARDE + 1, X, 1, 10) }
  lots = calcul(joindre(deux, { vente(400, A, 5, 12) }, loin))
  assert(#lots == 1 and lots[1].enVente == 5, "le lot soldé rangé, l'autre garde son annonce")

  -- Lot.releverAnnonces : ce que dit la liste complète de mes annonces
  local an = { { annonce = 1, id = A, who = DUR, reste = 126, q0 = 126, unit = 150, depot = 378, t = 0, terme = 5000 },
    { annonce = 2, id = B, who = DUR, reste = 4, q0 = 4, unit = 1000, depot = 40, t = 0, terme = 500 },
    { annonce = 3, id = B, who = DUR, reste = 1, q0 = 1, unit = 1000, depot = 10, t = 995, terme = 5000 } }
  local ops = Lot.releverAnnonces(an, { [1] = { q = 109, id = A }, [9] = { q = 2, id = X, unit = 30, terme = 4000 } }, 1000, DUR, { [8] = true })
  assert(#ops == 4 and table.remove(ops, 3).annonce == 3, "une vente, une annonce finie, une vendue avant d'être vue (la liste montre plus récent), une pose inconnue : " .. #ops)
  assert(ops[1].kind == "vente_hv" and ops[1].qty == 17 and ops[1].annonce == 1 and ops[1].money == 2550 - 127 + 51 and ops[1].src == "releve",
    "la quantité a baissé : vendu")
  -- l'annonce 2, absente après son terme : à lire au courrier (vendue ou revenue, Negoce#156)
  assert(ops[2].kind == "annonce_finie" and ops[2].annonce == 2 and ops[2].qty == 4 and ops[2].id == B, "absente après son terme : à lire")
  assert(ops[3].kind == "mise_hv" and ops[3].annonce == 9 and ops[3].qty == 2 and ops[3].id == X and ops[3].unit == 30 and ops[3].terme == 4000
    and ops[3].who == DUR, "une ligne inconnue du Journal : une pose")
  an[2].aLire = true -- déjà marquée : pas une seconde fois
  -- absente avant son terme sans avoir été vue au relevé d'avant (la liste du jeu date d'avant la pose, 13/12) : pas jugée
  assert(#Lot.releverAnnonces(an, {}, 400, DUR) == 0 and #Lot.releverAnnonces(an, {}, 400, DUR, nil, { [1] = true }) == 1,
    "absente avant son terme : vendue si le relevé d'avant la montrait")
  -- jamais vue au relevé d'avant, mais la liste est plus récente qu'elle (15/12) : vendue ; plus ancienne : pas jugée
  ops = Lot.releverAnnonces({ an[1] }, { [5] = { q = 1, id = X } }, 400, DUR)
  assert(ops[1].kind == "vente_hv" and ops[1].annonce == 1 and ops[1].qty == 126, "une annonce posée après elle est listée : vendue")
  assert(#Lot.releverAnnonces({ an[3] }, { [1] = { q = 126, id = A } }, 1000, DUR, { [1] = true }) == 0, "rien de plus récent : pas jugée")
  assert(#Lot.releverAnnonces({ an[1] }, {}, 1801, DUR) == 1, "posée il y a plus de 30 min : vendue")
  ops = Lot.releverAnnonces(an, {}, 400, DUR, nil, { [1] = true, [2] = true, [3] = true })
  assert(#ops == 3 and ops[3].annonce == 3 and ops[1].annonce == 1 and ops[1].qty == 126 and ops[2].annonce == 2 and ops[2].qty == 4 and ops[2].money == 4000 - 200 + 40,
    "absentes avant leur terme : vendues pour leur reste")
  ops = Lot.releverAnnonces(an, { [1] = { q = 126, id = A }, [3] = { q = 1, id = B }, [8] = { q = 1, id = X } }, 1000, DUR, { [8] = true })
  assert(#ops == 0, "rien n'a bougé ; une annonce annulée encore montrée n'est pas une pose")
end
print("Négoce : annonces suivies par leur identifiant OK")
do -- repris : sort du lot comme vendu, payé sur le mis de côté (l'envoyé)
  local lots, c = calcul({ achat(1100, A, 10, -500, 1000), { kind = "repris", t = 2000, id = A, qty = 10, money = 450 } })
  assert(lots[1].solde and lots[1].resultat == -50 and lots[1].reste == 0, "repris : soldé, −50")
  assert(c.envoye == 450 and c.mise == 10000 - 50, "payé sur le mis de côté")
end
do -- envoyé : l'or du perso de négoce vers un autre de mes persos ; ni vers un inconnu (pour = nil), ni d'un autre perso
  local j = { achat(100, A, 1, -10, 100), { kind = "courrier_envoye", t = 200, who = DUR, pour = FAE, money = -100000 },
    { kind = "courrier_envoye", t = 210, who = DUR, money = -500 }, { kind = "courrier_envoye", t = 220, who = FAE, pour = DUR, money = -700 } }
  local _, c = calcul(j, { mise = 10000, cote = 150000, envoye = 0 })
  assert(c.envoye == 100000 and c.mise == 10000 and c.apport == 0, "envoyé : " .. c.envoye)
  -- au-delà du mis de côté en attente : un retrait (12/12, cote = envoyé après une resynchro, 10 po à Belegard)
  local _, c2 = calcul(j, { mise = 500000, cote = 621414, envoye = 621414 })
  assert(c2.envoye == 621414 and c2.mise == 400000 and c2.apport == -100000 and c2.aEnvoyer == 0, "retrait de la mise")
  -- en partie : 30 000 en attente, 70 000 retirés ; le gain d'un lot soldé pas encore rangé compte dans l'attente
  local _, c3 = calcul(j, { mise = 500000, cote = 30000, envoye = 0 })
  assert(c3.envoye == 30000 and c3.mise == 430000 and c3.apport == -70000, "70 000 retirés")
  local _, c4 = calcul(joindre(gagnant, { { kind = "courrier_envoye", t = 4000, who = DUR, pour = FAE, money = -225 } }))
  assert(c4.envoye == 225 and c4.mise == 10225 and c4.cote == 225, "le gain frais envoyé : pas un retrait")
end
do -- à envoyer : au-delà de 10 po de mis de côté non envoyé
  local gros = { achat(1100, A, 10, -500, 1000), op("mise_hv", 2000, A, 10, 0), op("vente_hv", 3000, A, 10, 200500) } -- +200 000
  assert(select(2, calcul(gros)).aEnvoyer == 100000, "100 000 à envoyer")
  assert(select(2, calcul(gros, { mise = 10000, cote = 0, envoye = 1 })).aEnvoyer == 0, "99 999 : sous le seuil")
end
do -- mise à zéro : la perte avale la mise de départ
  local _, c = calcul(perdant, { mise = 150, cote = 0, envoye = 0 })
  assert(c.mise == -70 and c.disponible == 0, "mise à zéro")
end
do -- deux séances, deux lots ; deux achats d'une même séance, un seul lot ; le premier arrêté
  local lots = calcul({ achat(100, A, 5, -250, 100), achat(150, A, 5, -260, 140, { revente = 150 }) })
  assert(#lots == 2 and lots[1].revente == 100 and lots[2].revente == 150, "deux lots")
  lots = calcul({ op("achat_hv", 100, A, 5, -250, { revente = 100, seance = 90 }), op("achat_hv", 150, A, 4, -200, { revente = 100, seance = 90 }) })
  assert(#lots == 1 and lots[1].achete == 9 and lots[1].seance == 90, "une séance, un lot (#102)")
  local l0, c = Lot.calculer(nil, {})
  assert(#l0 == 0 and c.mise == 0 and c.cote == 0 and c.envoye == 0, "l'arrêté par défaut est vide")
end
do -- apport : du mis de côté à la mise, gardé dans l'arrêté ; négatif, l'inverse
  local ap, a0 = { kind = "apport", t = 500, money = 500000 }, { mise = 1000, cote = 600000, envoye = 0 }
  local _, c, arr = Lot.calculer(a0, { ap })
  assert(c.mise == a0.mise + 500000 and c.cote == a0.cote - 500000 and c.apport == 500000, "apport de 50 po")
  local _, c2 = Lot.calculer(arr, { { kind = "apport", t = 600, money = -100000 } })
  assert(c2.mise == a0.mise + 400000 and c2.apport == 400000 and c2.cote == a0.cote - 400000, "retour de 10 po")
end
do -- un lot soldé reste visible GARDE après la dernière opération, puis passe dans la mise ; de même le hors lot
  local loin = 3000 + Lot.GARDE + 1
  local lots, c = calcul(joindre(gagnant, { op("vente_hv", loin, X, 1, 10) }))
  assert(#lots == 0 and c.mise == 10235 and c.cote == 225 and #c.horsLot == 1 and c.horsLot[1].t == loin, "soldé il y a plus de 2 jours")
end
do -- repris par courrier (#103) : 4 objets d'un lot de 10 envoyés à Faelith, notés 120 l'unité
  local function lettre(t, pour, objets, who) return { kind = "courrier_envoye", t = t, who = who or DUR, pour = pour, money = 0, objets = objets } end
  local base = achat(100, A, 10, -500, 100)
  local lots, c = calcul({ base, lettre(200, FAE, { { id = A, count = 4, valeur = 120 }, { id = X, count = 2 } }) })
  assert(lots[1].reste == 6 and lots[1].ventes == 480 and lots[1].vendu == 4 and c.envoye == 480, "reste 6, les 4 à 120, payés sur l'envoyé")
  -- sans objet de lot, ou d'un autre perso : aucun lot touché ; à un perso qui n'est pas à moi : une perte du lot (#157)
  lots, c = calcul({ base, lettre(210, FAE, { { id = X, count = 3 } }), lettre(220, DUR, { { id = A, count = 2, valeur = 1 } }, FAE) })
  assert(lots[1].reste == 10 and lots[1].ventes == 0 and c.envoye == 0, "aucun lot touché")
  lots, c = calcul({ base, lettre(200, nil, { { id = A, count = 4, valeur = 120 } }) })
  assert(lots[1].reste == 6 and lots[1].perdu == 4 and lots[1].vendu == 0 and lots[1].ventes == 0 and c.envoye == 0, "à un autre joueur : perdu, pas repris")
  -- sans valeur notée : au prix payé (50 l'unité), résultat nul sur ces unités
  lots, c = calcul({ base, lettre(200, FAE, { { id = A, count = 10 } }) })
  assert(lots[1].solde and lots[1].resultat == 0 and c.envoye == 500, "au prix payé : résultat nul")
  -- contre remboursement : pas un repris
  lots, c = calcul({ base, { kind = "courrier_envoye", t = 200, who = DUR, pour = FAE, money = 0, cod = 5000, objets = { { id = A, count = 4, valeur = 120 } } } })
  assert(lots[1].reste == 10 and c.envoye == 0, "contre remboursement : pas un repris")
  -- l'aller-retour : 6 envoyés à Faelith (repris), elle en renvoie 5 à Durgan : ils reviennent au lot, l'envoyé baisse d'autant,
  -- le plus récent repris d'abord ; un courrier reçu d'objets jamais repris ne touche à rien
  local recu = function(t, objets) return { kind = "courrier_recu", t = t, who = DUR, de = "Faelith Poudrelune", money = 0, objets = objets } end
  lots, c = calcul({ base, lettre(200, FAE, { { id = A, count = 2, valeur = 100 } }), lettre(210, FAE, { { id = A, count = 4, valeur = 120 } }),
    recu(300, { { id = A, count = 5 }, { id = X, count = 3 } }) })
  assert(lots[1].reste == 9 and lots[1].vendu == 1 and lots[1].ventes == 100 and c.envoye == 100, "4 à 120 puis 1 à 100 annulés")
  local _, _, arr = calcul({ base, lettre(200, FAE, { { id = A, count = 4, valeur = 120 } }) })
  lots, c = Lot.calculer(arr, { recu(300, { { id = A, count = 4 } }) })
  assert(lots[1].reste == 10 and c.envoye == 0, "l'aller-retour à cheval sur un arrêté")
  -- l'historique (tout = true) : aussi les lots soldés depuis plus de GARDE ; le compte, le même
  local loin = { op("vente_hv", 3000 + Lot.GARDE + 1, X, 1, 10) }
  local l1, c1 = calcul(joindre(gagnant, loin))
  local l2, c2 = Lot.calculer(DEPART, joindre(gagnant, loin), { tout = true })
  assert(#l1 == 0 and #l2 == 1 and l2[1].solde and l2[1].resultat == 450 and c2.mise == c1.mise, "l'historique garde le lot soldé")
  local _, _, a2 = Lot.calculer(DEPART, joindre(gagnant, loin), { tout = true })
  assert(#a2.lots == 0 and a2.tous == nil, "l'arrêté reste borné")
  -- deux repris à rejouer d'un arrêté : leurs lots se ferment aussi en jeu
  lots = Lot.calculer({ mise = 0, cote = 0, envoye = 0, rejouer = {
    { kind = "repris", t = 1796419701, id = 279947, qty = 3, money = 26482 },
    { kind = "repris", t = 1796419702, id = 279952, qty = 4, money = 44832 } } }, { op("achat_hv", 1795807037, 279947, 3, -33297, { revente = 1, seance = 1 }),
    op("achat_hv", 1795947809, 279952, 4, -46332, { revente = 1, seance = 2 }), op("vente_marchand", 1796419800, 1, 1, 1) })
  assert(#lots == 2 and lots[1].solde and lots[2].solde and lots[1].ventes == 26482 and lots[2].ventes == 44832, "279947 et 279952 fermés")
end
print("Négoce : Lot.lua, lots et compte OK")

-- L'arrêté (#101) : couper le Journal à n'importe quel endroit (l'arrêté des opérations d'avant, puis la suite) rend
-- exactement les mêmes lots et le même compte que le Journal entier ; un repris à rejouer de l'arrêté y garde sa place.
do
  local J = {
    achat(100, A, 10, -500, 100), achat(150, A, 5, -300, 100), achat(200, B, 4, -400, 200), op("mise_hv", 300, A, 12, -24, { unit = 90 }),
    op("vente_hv", 400, A, 6, 520, { unit = 90 }), op("retour_hv", 500, A, 6, 0), op("vente_hv", 550, X, 2, 50, { gross = 52 }),
    op("mise_hv", 600, A, 9, -18, { unit = 85 }), { kind = "courrier_envoye", t = 650, who = DUR, pour = FAE, money = -3000 },
    op("vente_marchand", 700, B, 4, 40), op("vente_hv", 800, A, 4, 330, { who = FAE }), achat(900, A, 3, -150, 900),
    { kind = "courrier_envoye", t = 950, who = DUR, pour = FAE, money = 0, objets = { { id = A, count = 2, valeur = 80 } } },
    { kind = "courrier_recu", t = 960, who = DUR, de = "Faelith", money = 0, objets = { { id = A, count = 1 } } },
    op("vente_hv", 1000, A, 6, 520), op("vente_hv", 1000 + Lot.GARDE + 50, A, 3, 285), op("vente_hv", 1100 + Lot.GARDE, X, 1, 20),
  }
  local depart = { mise = 10000, cote = 500, envoye = 0, rejouer = { { kind = "repris", t = 850, id = A, qty = 1, money = 45 } } }
  local function pareil(a, b, ou)
    if type(a) == "number" and type(b) == "number" then assert(proche(a, b), ou .. " : " .. a .. " ≠ " .. b) return end
    assert(type(a) == type(b), ou .. " : " .. tostring(a) .. " ≠ " .. tostring(b))
    if type(a) ~= "table" then assert(a == b, ou .. " : " .. tostring(a) .. " ≠ " .. tostring(b)) return end
    for k, v in pairs(a) do pareil(v, b[k], ou .. "." .. tostring(k)) end
    for k in pairs(b) do assert(a[k] ~= nil, ou .. "." .. tostring(k) .. " en trop") end
  end
  local lots, c = Lot.calculer(depart, J)
  assert(#lots == 2 and c.envoye == 625 and #c.horsLot == 1, "le cas couvre un lot soldé hors de GARDE, le repris, l'aller-retour, l'envoi (un retrait de 2 500), le hors lot")
  for k = 0, #J do
    local avant, apres = {}, {}
    for i, e in ipairs(J) do if i <= k then avant[#avant + 1] = e else apres[#apres + 1] = e end end
    local _, _, arrete = Lot.calculer(depart, avant)
    local l2, c2 = Lot.calculer(arrete, apres)
    pareil(l2, lots, "coupe " .. k .. " : lots")
    pareil(c2, c, "coupe " .. k .. " : compte")
  end
  -- Un lot ouvert à l'arrêté continue d'être consommé par les ventes d'après, puis se solde.
  local _, _, arrete = Lot.calculer(DEPART, { achat(100, A, 10, -500, 100), op("vente_hv", 200, A, 4, 400) })
  assert(#arrete.lots == 1 and arrete.lots[1].reste == 6, "l'arrêté porte le lot ouvert")
  local l3, c3 = Lot.calculer(arrete, { op("vente_hv", 300, A, 6, 600) })
  assert(#l3 == 1 and l3[1].solde and l3[1].resultat == 500 and c3.mise == 10250 and c3.cote == 250, "soldé après l'arrêté")
  -- Lot.rejouer (onglet Bilan, Negoce#142) : à chaque instant, le même compte et les mêmes lots que Lot.calculer sur le Journal
-- coupé à cet instant (le repris à rejouer de l'arrêté, à 850, n'y entre qu'à partir de là) ; rien avant l'arrêté.
do
  local instants = { 50, 120, 450, 820, 870, 955, 1000, 1000 + Lot.GARDE + 60, 2000000000 }
  local r = Lot.rejouer(depart, J, instants)
  assert(#r == #instants, "un point par instant")
  for k, t in ipairs(instants) do
    local coupe = {}
    for _, e in ipairs(J) do if e.t <= t then coupe[#coupe + 1] = e end end
    local d = { mise = depart.mise, cote = depart.cote, envoye = 0, rejouer = {} }
    for _, o in ipairs(depart.rejouer) do if o.t <= t then d.rejouer[#d.rejouer + 1] = o end end
    local lots, c = Lot.calculer(d, coupe)
    assert(r[k].t == t, "instant " .. t)
    pareil(r[k].compte, c, "rejouer à " .. t .. " : compte")
    pareil(r[k].lots, lots, "rejouer à " .. t .. " : lots")
  end
  local p = Lot.rejouer({ mise = 5, cote = 0, envoye = 0, apres = 500, dernier = 500 }, { op("vente_hv", 600, X, 1, 10) }, { 100, 400, 700 })
  assert(#p == 1 and p[1].t == 700 and p[1].compte.mise == 5, "pas de point avant l'arrêté")
  end
end
print("Négoce : Lot.rejouer = Lot.calculer sur le Journal coupé OK")

-- Le réalisé et le latent (glossaire ; Negoce#151) : 10 achetés 50 (revente 100), 6 posés (dépôt 12) ; 4 vendus : 380 nets +
-- 8 de dépôt rendu, réalisé 380 − 4 × 50 = 180 (le dépôt rendu ne compte pas) ; 2 revenus : 4 de dépôt perdu, 176 ; 1 vendu
-- au marchand 30 : −20, 156. Latent des 5 restants : au cours 80, 5 × (80 × 0,95 − 50) = 130 ; sans cours, rien.
do
  local J = { achat(100, A, 10, -500, 100), op("mise_hv", 200, A, 6, -12, { annonce = 21, unit = 100, terme = 90000 }),
    op("vente_hv", 300, A, 4, 388, { annonce = 21, deposit = 8, gross = 400, unit = 100 }),
    op("retour_hv", 400, A, 2, 0, { annonce = 21 }), op("vente_marchand", 800, A, 1, 30) }
  local pts = Lot.rejouer(DEPART, J, { 150, 350, 450, 900 })
  assert(proche(pts[2].compte.realise, 180) and proche(pts[3].compte.realise, 176) and proche(pts[4].compte.realise, 156),
    "réalisé " .. pts[2].compte.realise .. " " .. pts[3].compte.realise .. " " .. pts[4].compte.realise)
  local s = Lot.sessions(pts)
  assert(#s == 3 and s[1].debut == 150 and s[1].fin == 350 and proche(s[1].gain, 180) and proche(s[2].gain, -4) and proche(s[3].gain, -20), "sessions")
  assert(proche(Lot.latent(pts[4].lots, function() return 80 end), 130), "latent au cours")
  assert(proche(Lot.latent(pts[4].lots, function() return 120 end), 5 * (120 * 0.95 - 50)), "latent : pas de plafond à la revente")
  assert(proche(Lot.latent(pts[4].lots, function() return nil end), 0), "latent sans cours : rien")
  -- tout vendu : plus de latent, le réalisé reste
  local p2 = Lot.rejouer(DEPART, joindre(J, { op("vente_marchand", 1000, A, 5, 400) }), { 1100 })
  assert(proche(p2[1].compte.realise, 156 + 400 - 250) and proche(Lot.latent(p2[1].lots, function() return 80 end), 0), "soldé")
  -- un repris au-dessus du coût, puis son aller-retour : réalisé + 30 puis − 30
  local R = { achat(100, A, 10, -500, 100), { kind = "courrier_envoye", t = 200, who = DUR, pour = FAE, money = 0, objets = { { id = A, count = 2, valeur = 65 } } },
    { kind = "courrier_recu", t = 300, who = DUR, de = "Faelith", money = 0, objets = { { id = A, count = 2 } } } }
  local p3 = Lot.rejouer(DEPART, R, { 250, 350 })
  assert(proche(p3[1].compte.realise, 30) and proche(p3[2].compte.realise, 0), "repris " .. p3[1].compte.realise .. " " .. p3[2].compte.realise)
end
print("Négoce : réalisé, sessions et latent OK")

-- La réparation des coûts de la bascule (13/12) : un lot de reprise (t0 = la bascule) coûté au cours, 10 × 95 ; deux achats
-- avant la bascule, 10 à 40 et 10 à 60 : prix moyen 50, coût 500, mise − 450 ; un achat pour soi et un achat d'après ne
-- comptent pas ; un lot d'un objet jamais acheté garde le cours.
do
  local arr = { mise = 5000, cote = 0, envoye = 0, apres = 1000, dernier = 1000, lots = {
    { cle = "1:1000", id = A, seance = 1000, who = DUR, achete = 10, reste = 10, enVente = 0, cout = 950, depots = 0, ventes = 0, vendu = 0, retours = 0, revente = 100, t0 = 1000 },
    { cle = "2:1000", id = B, seance = 1000, who = DUR, achete = 2, reste = 2, enVente = 0, cout = 300, depots = 0, ventes = 0, vendu = 0, retours = 0, revente = 200, t0 = 1000 } } }
  local J = { achat(100, A, 10, -400, 100), achat(200, A, 10, -600, 200), achat(300, A, 5, -5000, 300, { soi = true }), achat(1200, A, 5, -5000, 1200) }
  assert(Lot.reparerCouts(arr, J) == 1, "un lot réparé")
  assert(arr.lots[1].cout == 500 and arr.lots[2].cout == 300 and arr.mise == 4550, "coût " .. arr.lots[1].cout .. " mise " .. arr.mise)
  -- vendu ensuite 10 à 95 nets : le réalisé compte la vraie marge, 950 − 500
  local p = Lot.rejouer(arr, { op("vente_marchand", 1500, A, 10, 950) }, { 2000 })
  assert(proche(p[1].compte.realise, 450), "réalisé après réparation")
end
print("Négoce : coûts de la bascule réparés OK")
print("Négoce : arrêté, toute coupe = le Journal entier OK")

-- La bascule (#159, d'abord Resynchroniser #115) : l'arrêté neuf ferme les lots, relève la mise, garde le stock de
-- référence, et Lot.calculer repart de lui (le Journal d'avant ignoré, la suite comptée).
do
  local J = { achat(100, A, 10, -500, 100), achat(200, B, 4, -400, 200), op("vente_hv", 300, A, 4, 400),
    achat(400, X, 2, -100, 400, { who = FAE }) }
  local lots, c = Lot.calculer({ mise = 10000, cote = 900, envoye = 300, apport = 50 }, J)
  -- 1 000 d'or ; en main : 4 A, 1 B sans prix, 20 de l'objet 5 à 2 ; en annonces : 2 A en cours, 3 A au terme passé (pas
  -- comptés : déjà en main, revenus, ou vendus) ; 600 de mis de côté pas encore envoyés : effacés (12/12).
  local prix = { [A] = 90, [5] = 2 }
  local main, ann = { [A] = 4, [B] = 1, [5] = 20 }, { [71] = { id = A, q = 2, terme = 900 }, [72] = { id = A, q = 3, terme = 499 } }
  local arr = Lot.bascule(lots, c, 500, 1000, main, ann, function(id) return prix[id] end, DUR, function(id) return id == A and 120 or nil end)
  assert(arr.mise == 1000 + 540 and arr.cote == 300 and arr.envoye == 300 and arr.apport == 50, "mise relevée")
  assert(arr.stock[DUR][A] == 4 and arr.stock[DUR][B] == 1 and arr.stock[DUR][5] == 20 and arr.stock[DUR] ~= main,
    "le stock de référence : ce qu'il a en main, tous objets, sans les annonces")
  prix[5] = 1.9 * 0.95 -- le moins cher net de la part de l'HV : du cuivre pas entier
  local a5 = Lot.bascule({ { id = 5, reste = 1, who = DUR } }, c, 500, 1000, { [5] = 3 }, nil, function(id) return prix[id] end, DUR)
  assert(a5.mise == 1000 + 5 and a5.lots[1].cout == 5, "au cuivre inférieur")
  prix[5] = 2
  -- Ce qu'on a devient des lots de reprise (vu en jeu le 12/12 : compté hors lot, la mise disponible était gonflée) :
  -- un par objet qui a un lot ouvert et une valeur (B sans prix : rien), engagés ; seul l'or (moins le mis de côté non envoyé)
  -- est disponible. L'objet 5, tenu sans lot ouvert (jamais acheté pour le négoce, vu en jeu le 12/12) : ni lot ni mise.
  local l2, c2 = Lot.calculer(arr, J)
  assert(#l2 == 1 and l2[1].id == A and l2[1].reste == 6 and l2[1].cout == 540 and l2[1].revente == 120 and l2[1].who == DUR,
    "le lot de reprise : en main + annonces en cours, coût au moins cher, revente du barème")
  local a7 = Lot.bascule({ { id = 5, reste = 1, who = DUR } }, c, 500, 1000, { [5] = 3 }, {}, function(id) return prix[id] end, DUR)
  assert(a7.lots[1].revente == 2, "sans revente au barème : ce prix")
  assert(c2.mise == arr.mise and c2.engage == 540 and c2.disponible == 1000 and c2.cote == 300, "engagé = le stock, disponible = l'or, plus de mis de côté en attente")
  -- Les annonces en cours sont dans l'arrêté, rattachées au lot de reprise (#157 : adoptées au relevé, elles auraient retiré
  -- du stock en main des unités jamais comptées) ; celle au terme passé n'y est pas. Une baisse au relevé : une vente à ce lot.
  assert(#c2.annonces == 1 and c2.annonces[1].annonce == 71 and c2.annonces[1].parts[1][1] == l2[1].cle and l2[1].enVente == 2
    and c2.annonces[1].depot == 0, "l'annonce en cours : ouverte dans l'arrêté, au lot de reprise")
  assert(#Lot.releverAnnonces(c2.annonces, { [71] = { q = 2, id = A, unit = 150, terme = 900 } }, 600, DUR) == 0, "connue : pas adoptée")
  local ventes = Lot.releverAnnonces(c2.annonces, { [71] = { q = 1, id = A, unit = 150, terme = 900 } }, 700, DUR)
  assert(#ventes == 1 and ventes[1].kind == "vente_hv" and ventes[1].qty == 1, "une baisse : une vente")
  ventes[1].t = 700
  l2, c2 = Lot.calculer(arr, joindre(J, ventes))
  assert(l2[1].reste == 5 and l2[1].vendu == 1 and l2[1].enVente == 1 and c2.stock[DUR][A] == 4, "vendue au lot de reprise, le stock en main intact")
  local horsLot = Lot.bascule(lots, c, 500, 1000, {}, { [73] = { id = X, q = 3, unit = 10, terme = 900 } }, function(id) return prix[id] end, DUR)
  assert(horsLot.annonces[73].hors == 3 and #horsLot.annonces[73].parts == 0, "une annonce sans lot de reprise : hors lot")
  local suite = joindre(J, { op("vente_hv", 600, A, 6, 660), achat(650, A, 5, -250, 650), op("vente_hv", 700, A, 5, 450) })
  l2, c2 = Lot.calculer(arr, suite)
  assert(#l2 == 2 and l2[1].solde and l2[1].resultat == 120 and l2[2].solde and l2[2].resultat == 200
    and c2.mise == arr.mise + 60 + 100 and c2.engage == 0, "vendu au-dessus de son coût, le lot de reprise fait monter la mise")
  local _, _, plie = Lot.calculer(arr, { J[1], J[2] }) -- le Journal qui oublie ses vieilles opérations : l'arrêté reste
  l2 = Lot.calculer(plie, { J[3], J[4] })
  assert(#l2 == 1 and plie.apres == 500 and plie.mise == arr.mise, "plié, l'arrêté neuf tient")
  local _, _, plie2 = Lot.calculer(plie, suite) -- le stock gardé d'arrêté en arrêté, rejoué par les opérations (#157)
  assert(plie.stock[DUR][A] == 4 and plie2.stock[DUR][5] == 20 and plie2.stock[DUR][A] == 4 - (6 - 2) + 5 - 5 and arr.stock[DUR][A] == 4,
    "stock gardé d'arrêté en arrêté, rejoué")
  assert(Lot.ecarts == nil and Lot.resynchroniser == nil, "Resynchroniser et les écarts retirés")
end
assert(Lot.orDuCourrier({}) == 0 and Lot.orDuCourrier({ 1200, 0, 350 }) == 1550, "l'or du courrier : la somme des lettres")
print("Négoce : bascule sur l'état réel OK")
-- Le stock rejoué, le constat et « à lire au courrier » (#157, #156, ADR 0008 de l'atelier) : après la bascule, rejouer le
-- Journal donne ce que le perso a en main ; la boîte ouverte tranche les annonces à lire et constate le reste.
do
  local function pose(t, id, q, annonce, extra)
    extra = extra or {}
    extra.annonce = annonce
    return op("mise_hv", t, id, q, extra.depot or -q, extra)
  end
  -- L'arrêté de la bascule : 5 000 de mise, en main 10 A (un lot de reprise à 50 l'unité) et 3 X hors lot.
  local function depart()
    return { mise = 5000, cote = 0, envoye = 0, apport = 0, dernier = 500, apres = 500, negoce = DUR, stock = { [DUR] = { [A] = 10, [X] = 3 } },
      lots = { { cle = A .. ":500", id = A, seance = 500, who = DUR, achete = 10, reste = 10, enVente = 0, cout = 500, depots = 0, ventes = 0,
        vendu = 0, retours = 0, revente = 80, t0 = 500 } } }
  end
  local function jouer(j) return Lot.calculer(depart(), j) end
  local function suite(j, ops, t) -- les opérations rendues par Lot, datées, à la suite du Journal
    local r = joindre(j)
    for _, o in ipairs(ops) do o.t = t; r[#r + 1] = o end
    return r
  end
  -- chaque nature fait bouger le stock en main
  local J = { achat(600, B, 4, -400, 600), op("achat_marchand", 610, X, 2, -20), op("vente_marchand", 620, X, 1, 5),
    op("fabrication", 630, 77, 2, -30), op("consommation", 631, X, 1, 15), pose(640, A, 6, 91, { unit = 100, terme = 2000 }),
    op("vente_hv", 650, A, 2, 190, { annonce = 91 }), op("retour_hv", 660, A, 4, 0, { annonce = 91, cause = "annule" }),
    op("courrier_envoye", 670, nil, nil, 0, { pour = FAE, objets = { { id = B, count = 1 } } }),
    op("courrier_recu", 680, nil, nil, 0, { who = FAE, objets = { { id = B, count = 1 } } }),
    achat(690, A, 1, -40, nil, { who = FAE }) }
  local lots, c = jouer(J)
  local s = c.stock[DUR]
  assert(s[B] == 4 - 1 and s[X] == 3 + 2 - 1 - 1 and s[77] == 2, "achats, marchand, fabrication, consommation, lettre envoyée")
  assert(s[A] == 10 - 6 + 4, "pose : en annonce ; vente de l'annonce : rien ; retour : revenu en main")
  assert(c.stock[FAE] == nil, "un perso sans stock de référence n'est pas suivi")
  -- un objet de lot détruit : constat « sorti », le lot perd ces unités, le hors lot d'abord quand il y en a
  local ops = Lot.constater({ [A] = 10, [X] = 3 }, { [A] = 7, [X] = 5 }, DUR, 700)
  assert(#ops == 2 and ops[1].kind == "constat" and ops[1].id == A and ops[1].qty == -3 and ops[2].id == X and ops[2].qty == 2 and ops[1].who == DUR,
    "un constat par objet qui diffère")
  lots, c = jouer(ops)
  assert(lots[1].reste == 7 and lots[1].perdu == 3 and lots[1].vendu == 0 and c.stock[DUR][A] == 7 and c.stock[DUR][X] == 5, "sorti : perte du lot ; apparu : le stock")
  assert(c.mise == 5000 and c.apport == 0, "apparu : coût nul, hors lot, la mise ne bouge pas")
  assert(#Lot.constater(c.stock[DUR], { [A] = 7, [X] = 5 }, DUR, 800) == 0, "après le constat, plus d'écart : pas de second constat")
  lots, c = jouer({ op("constat", 700, A, -10, 0) })
  assert(lots[1].solde and lots[1].resultat == -500 and c.mise == 4500, "tout le lot sorti : la mise baisse de son coût")
  lots, c = jouer({ op("constat", 700, X, -2, 0) })
  assert(lots[1].reste == 10 and c.stock[DUR][X] == 1, "un objet hors lot sorti : aucun lot touché")
  -- hors lot d'abord : 2 A hors lot en main (12 en stock, 10 au lot), 3 sortent → 1 seule perdue par le lot
  lots, c = jouer({ op("achat_marchand", 600, A, 2, -10), op("constat", 700, A, -3, 0) })
  assert(lots[1].reste == 9 and lots[1].perdu == 1 and c.stock[DUR][A] == 9, "le hors lot sort d'abord")
  -- envoi à un autre joueur : sortie du lot, une perte ; contre remboursement : sa recette
  lots, c = jouer({ op("courrier_envoye", 600, nil, nil, 0, { objets = { { id = A, count = 4 } } }) })
  assert(lots[1].reste == 6 and lots[1].perdu == 4 and lots[1].ventes == 0 and c.stock[DUR][A] == 6, "envoyé à un autre joueur : perdu pour le lot")
  lots = jouer({ op("courrier_envoye", 600, nil, nil, 0, { cod = 900, objets = { { id = A, count = 4 }, { id = X, count = 2 } } }) })
  assert(lots[1].reste == 6 and lots[1].ventes == 600, "contre remboursement : la recette au prorata des unités")

  -- À lire au courrier : l'annonce absente après son terme
  local P = { pose(600, A, 6, 92, { unit = 100, depot = -12, terme = 1000 }) }
  lots, c = jouer(P)
  local rel = Lot.releverAnnonces(c.annonces, {}, 1500, DUR)
  assert(#rel == 1 and rel[1].kind == "annonce_finie" and rel[1].annonce == 92, "absente après son terme : à lire")
  local L = suite(P, rel, 1500)
  lots, c = jouer(L)
  assert(lots[1].aLire == 6 and lots[1].reste == 10 and lots[1].enVente == 6 and c.annonces[1].aLire, "le lot dit 6 à lire au courrier")
  assert(#Lot.releverAnnonces(c.annonces, {}, 1600, DUR) == 0, "marquée une fois")
  -- boîte ouverte, tout est revenu (dans les lettres ou les sacs) : un retour, les unités redeviennent à vendre
  ops = Lot.lireLaBoite(c, { [A] = 10, [X] = 3 }, DUR, 1700)
  assert(#ops == 1 and ops[1].kind == "retour_hv" and ops[1].qty == 6 and ops[1].annonce == 92 and ops[1].src == "boite", "tout revenu")
  local l2, c2 = jouer(suite(L, ops, 1700))
  assert(l2[1].aLire == 0 and l2[1].enVente == 0 and l2[1].reste == 10 and l2[1].retours == 1 and #c2.annonces == 0 and c2.stock[DUR][A] == 10, "revenu : à vendre")
  assert(#Lot.lireLaBoite(c2, { [A] = 10, [X] = 3 }, DUR, 1800) == 0, "boîte rouverte : rien de plus")
  -- rien n'est revenu : vendues, la recette au lot
  ops = Lot.lireLaBoite(c, { [A] = 4, [X] = 3 }, DUR, 1700)
  assert(#ops == 1 and ops[1].kind == "vente_hv" and ops[1].qty == 6 and ops[1].money == 600 - 30 + 12 and ops[1].annonce == 92, "rien revenu : vendu")
  l2, c2 = jouer(suite(L, ops, 1700))
  assert(l2[1].vendu == 6 and l2[1].ventes == 582 and l2[1].reste == 4 and l2[1].aLire == 0 and c2.stock[DUR][A] == 4, "la recette au lot")
  -- retour partiel : 2 revenues, 4 vendues ; et un objet ramassé en même temps (constat)
  ops = Lot.lireLaBoite(c, { [A] = 6, [X] = 4 }, DUR, 1700)
  assert(#ops == 3 and ops[1].kind == "retour_hv" and ops[1].qty == 2 and ops[2].kind == "vente_hv" and ops[2].qty == 4
    and ops[3].kind == "constat" and ops[3].id == X and ops[3].qty == 1, "retour partiel, vente du reste, constat")
  l2, c2 = jouer(suite(L, ops, 1700))
  assert(l2[1].reste == 6 and l2[1].vendu == 4 and l2[1].enVente == 0 and c2.stock[DUR][A] == 6 and c2.stock[DUR][X] == 4, "partiel")
  assert(#Lot.lireLaBoite(c2, { [A] = 6, [X] = 4 }, DUR, 1800) == 0, "rejoué, le stock égale ce que le jeu montre")
  -- un retour de marchandise en plusieurs piles (203 unités) : compté 203
  local gros = depart()
  gros.stock[DUR][B], gros.annonces = 0, { [93] = { annonce = 93, id = B, who = DUR, reste = 203, q0 = 203, unit = 10, depot = 0, t = 500, terme = 900, parts = {}, hors = 203, aLire = true } }
  local _, cg = Lot.calculer(gros, {})
  ops = Lot.lireLaBoite(cg, { [A] = 10, [X] = 3, [B] = 203 }, DUR, 1700)
  assert(#ops == 1 and ops[1].kind == "retour_hv" and ops[1].qty == 203, "203 revenues en plusieurs piles : 203")
  -- une annonce au terme passé que l'HV n'a pas relue : revenue, elle est fermée ; pas revenue, elle reste ouverte (l'HV la marquera)
  lots, c = jouer(P)
  ops = Lot.lireLaBoite(c, { [A] = 10, [X] = 3 }, DUR, 1700)
  assert(#ops == 1 and ops[1].kind == "retour_hv" and ops[1].qty == 6, "terme passé, revenue : un retour sans attendre l'HV")
  assert(#Lot.lireLaBoite(c, { [A] = 4, [X] = 3 }, DUR, 1700) == 0, "terme passé, pas revenue : rien, l'HV dira")
  assert(#Lot.lireLaBoite(c, { [A] = 10, [X] = 3 }, DUR, 900) == 1 and Lot.lireLaBoite(c, { [A] = 10, [X] = 3 }, DUR, 900)[1].kind == "constat",
    "avant son terme, une annonce n'est pas revenue : ce qui dépasse est un constat")
  -- sans stock de référence (avant la bascule) : la boîte ne constate rien d'un perso inconnu… tout serait « apparu »
  local _, c0 = Lot.calculer(nil, {})
  assert(c0.stock[DUR] == nil and #Lot.lireLaBoite(c0, { [A] = 3 }, DUR, 100) == 0, "avant la bascule : pas de stock, rien de constaté")
end
print("Négoce : stock rejoué, constat et à lire au courrier OK")
-- L'or rejoué et l'égalité de la mise (#158, ADR 0008 de l'atelier) : l'or du perso de négoce = mise + mis de côté pas envoyé +
-- ce que les lots pas rangés ont rendu moins ce qu'ils ont coûté, après chaque opération ; le constat d'or : apport ou retrait.
do
  -- La bascule : 10 000 d'or, 10 A en main qui ont un lot ouvert (repris à 50 l'unité).
  local ouvert = { { id = A, reste = 10, who = DUR } }
  local depart = Lot.bascule(ouvert, { envoye = 0, apport = 0 }, 500, 10000, { [A] = 10 }, {}, function() return 50 end, DUR)
  assert(depart.argent[DUR] == 10000 and depart.mise == 10500, "la bascule pose l'or de référence")
  local loin = 3000 + Lot.GARDE + 1
  local J = {
    achat(600, B, 4, -400, 600),                                            -- pour un ordre : un lot
    op("mise_hv", 610, B, 4, -8, { annonce = 71, unit = 150, terme = 9000 }), -- pose, dépôt au lot
    op("vente_hv", 620, B, 1, 145, { annonce = 71 }),                       -- vente partielle
    op("retour_hv", 630, B, 3, 0, { annonce = 71, cause = "annule" }),      -- retour
    op("courrier_envoye", 640, nil, nil, 0, { pour = FAE, objets = { { id = B, count = 1, valeur = 120 } } }), -- repris
    op("courrier_envoye", 650, nil, nil, -30, { pour = FAE }),              -- or envoyé : mis de côté en attente, puis retrait
    op("apport", 660, nil, nil, 200),                                       -- apport : pas d'or qui bouge
    op("achat_hv", 670, X, 2, -60),                                         -- achat hors ordre
    op("achat_hv", 675, X, 1, -25, { soi = true, revente = 90, seance = 600 }), -- achat pour soi
    op("achat_marchand", 680, X, 5, -50),                                   -- achat au marchand
    op("vente_marchand", 690, X, 3, 12),                                    -- vente hors lot : un apport
    op("mise_hv", 700, X, 2, -4, { annonce = 72, unit = 40, terme = 9000 }), -- dépôt hors lot
    op("vente_hv", 710, X, 2, 80, { annonce = 72 }),                        -- vente hors lot d'une annonce
    op("constat", 720, A, -2, 0),                                           -- 2 A sortis du lot de reprise : une perte
    op("vente_marchand", 730, B, 2, 700),                                   -- le lot de B soldé, avec un gain
    op("vente_marchand", 740, A, 8, 100),                                   -- le lot de reprise soldé, à perte
    op("courrier_envoye", 750, nil, nil, -40, { who = FAE, pour = DUR }),   -- or reçu d'un de mes persos : un apport
    op("courrier_recu", 760, nil, nil, 40, { de = "Faelith" }),             -- lu : rien de plus
    op("courrier_envoye", 770, nil, nil, -15, { dest = "Inconnu" }),        -- or envoyé à un autre joueur : une sortie
    op("fabrication", 780, 77, 1, -30), op("consommation", 781, X, 1, 30),  -- pas d'or
    op("constat", 790, nil, nil, -35, { name = "Or" }),                     -- une réparation : constat d'or, un retrait
    op("achat_marchand", loin, X, 1, -1),                                   -- les lots soldés sont rangés (GARDE passée)
  }
  local attendu = { [600] = -400, [610] = -8, [620] = 145, [650] = -30, [670] = -60, [675] = -25, [680] = -50, [690] = 12, [700] = -4,
    [710] = 80, [730] = 700, [740] = 100, [750] = 40, [770] = -15, [790] = -35, [loin] = -1 }
  local bourse = 10000
  for i = 1, #J do
    local j = {}
    for k = 1, i do j[k] = J[k] end
    local lots, c, arrete = Lot.calculer(depart, j)
    bourse = bourse + (attendu[J[i].t] or 0)
    assert(c.argent[DUR] == bourse, "or rejoué après l'opération " .. i .. " (" .. J[i].kind .. ") : " .. c.argent[DUR] .. " / " .. bourse)
    assert(math.abs(c.ecartMise) < 0.001, "égalité de la mise après l'opération " .. i .. " (" .. J[i].kind .. ") : " .. c.ecartMise)
    local ouverts = 0 -- la même égalité, recomptée du compte et des lots rendus
    for _, l in ipairs(lots) do if not l.solde then ouverts = ouverts + l.resultat end end
    assert(math.abs(c.mise + c.cote - c.envoye + ouverts - bourse) < 0.001, "égalité recomptée du compte, opération " .. i)
    -- et d'arrêté en arrêté : le reste du Journal rejoué sur l'arrêté rendu donne le même or
    local suite = {}
    for k = i + 1, #J do suite[#suite + 1] = J[k] end
    local _, c2 = Lot.calculer(arrete, suite)
    assert(math.abs(c2.ecartMise) < 0.001, "égalité tenue d'arrêté en arrêté, coupé après " .. i)
  end
  -- Un achat hors ordre : le mis de côté en attente d'abord, puis la mise.
  local base = { mise = 1000, cote = 300, envoye = 100, apport = 0, dernier = 500, apres = 500, negoce = DUR, argent = { [DUR] = 1200 }, lots = {} }
  local _, c = Lot.calculer(base, { op("achat_hv", 600, X, 1, -150) })
  assert(c.envoye == 250 and c.mise == 1000 and c.ecartMise == 0, "150 hors ordre : pris sur les 200 de mis de côté en attente")
  _, c = Lot.calculer(base, { op("achat_hv", 600, X, 1, -150), op("achat_marchand", 610, X, 1, -150) })
  assert(c.envoye == 300 and c.mise == 900 and c.apport == -100 and c.ecartMise == 0, "au-delà : un retrait de la mise")
  _, c = Lot.calculer(base, { op("achat_hv", 600, X, 1, -150, { who = FAE }) })
  assert(c.envoye == 100 and c.mise == 1000 and c.argent[DUR] == 1200, "l'achat d'un autre perso ne touche à rien")
  -- Une réparation : un constat d'or, un retrait ; le résultat d'aucun lot ne change, le mis de côté non plus.
  local avec = { achat(600, B, 4, -400, 600), op("vente_marchand", 610, B, 1, 150) }
  local lots0, c0 = Lot.calculer(depart, avec)
  local o = Lot.constaterOr(c0.argent[DUR], c0.argent[DUR] - 35, DUR)
  assert(o.kind == "constat" and o.money == -35 and o.id == nil and o.who == DUR, "l'or observé sous l'or rejoué : un constat de la différence")
  assert(Lot.constaterOr(c0.argent[DUR], c0.argent[DUR], DUR) == nil, "d'accord : pas de constat")
  o.t = 700
  local lots1, c1 = Lot.calculer(depart, joindre(avec, { o }))
  assert(c1.mise == c0.mise - 35 and c1.apport == c0.apport - 35 and c1.cote == c0.cote and c1.envoye == c0.envoye, "un retrait, à la mise seule")
  for i, l in ipairs(lots0) do assert(lots1[i].resultat == l.resultat and lots1[i].reste == l.reste, "aucun lot ne change") end
  assert(c1.argent[DUR] == c0.argent[DUR] - 35 and c1.ecartMise == 0 and Lot.constaterOr(c1.argent[DUR], c0.argent[DUR] - 35, DUR) == nil,
    "après le constat, l'or rejoué égale l'or observé")
  -- Sans or de référence (avant la bascule) : rien n'est rejoué, la mise suit les règles d'avant.
  local _, cx = Lot.calculer(DEPART, { op("achat_hv", 600, X, 1, -150) })
  assert(cx.ecartMise == nil and cx.argent[DUR] == nil and cx.mise == 10000, "pas d'or de référence : pas d'égalité à tenir")
end
print("Négoce : or rejoué et égalité de la mise OK")
-- Ordres.lua (Negoce#113) : barème + scan + lots + mise + sacs → ordres d'achat classés ; on ne teste que ce qu'il rend.
load("Ordres")
do
  local O = ns.Ordres
  local REGLE = { cut = 0.05, depot_perdu = 0.25, taux_24h = 0.6 }
  -- Un objet du barème : prix max 100, revente 200, 100 par jour, plafond de débit 40.
  local function ligne(x) local l = { pm = 100, rv = 200, d = 100, pd = 40, fam = "Trade Goods/7/0", sell = 0 }
    for k, v in pairs(x or {}) do l[k] = v end return l end
  local function entree(bareme, scan, x)
    bareme.regle = REGLE
    local e = { bareme = bareme, scan = scan, lots = {}, seance = 500, mise = 1000000, disponible = 1000000 }
    for k, v in pairs(x or {}) do e[k] = v end
    return e
  end
  local function paliers(...) local t, a = {}, { ... }
    for i = 1, #a, 2 do t[#t + 1] = { price = a[i], qty = a[i + 1] } end
    return { min = t[1].price, qty = 0, tiers = t } end
  local function ids(o) local t = {} for i, x in ipairs(o) do t[i] = x.id .. ":" .. x.qte end return table.concat(t, ",") end

  -- Paliers sous le prix max, bornés par le plafond de débit ; au-dessus du prix max : rien.
  local o, refus = O.calculer(entree({ [1] = ligne(), [2] = ligne(), [3] = ligne({ pm = false }) },
    { [1] = paliers(60, 30, 90, 30, 120, 50), [2] = paliers(101, 10), [3] = paliers(1, 10) }))
  assert(ids(o) == "1:40" and o[1].cout == 30 * 60 + 10 * 90 and o[1].prixMax == 100 and o[1].revente == 200, ids(o))
  assert(o[1].gain == math.floor(40 * 190 - 2700) and refus[2] == "pas sous le prix max" and refus[3] == nil, "gain, prix max, sans pm")
  -- 20 % de la mise par objet ; le gain mini ; l'afflux.
  o, refus = O.calculer(entree({ [1] = ligne(), [2] = ligne({ rv = 100 }), [3] = ligne({ aff = 50 }) },
    { [1] = paliers(50, 40), [2] = paliers(50, 40), [3] = { min = 50, qty = 60, tiers = { { price = 50, qty = 40 } } } }, { mise = 10000 }))
  assert(ids(o) == "1:40", ids(o))
  o = O.calculer(entree({ [1] = ligne() }, { [1] = paliers(50, 40) }, { mise = 5000, disponible = 5000 }))
  assert(ids(o) == "1:20", "20 % de 5000 = 1000, à 50 : 20 ; " .. ids(o))
  assert(refus[2] == "gain trop petit" and refus[3] == "afflux", tostring(refus[2]) .. " " .. tostring(refus[3]))
  -- 30 po au plus par objet, tous lots ouverts compris, au coût de ce qui reste (26/12) ; un lot vendu ne compte plus.
  local CHER = { [1] = ligne({ pm = 10000, rv = 20000 }) }
  local function tenus(...) local t = {}
    for i, reste in ipairs({ ... }) do t[i] = { id = 1, seance = i, reste = reste, achete = 20, cout = 200000, depots = 0, ventes = 0 } end return t end
  local function plaf(l) return O.calculer(entree(CHER, { [1] = paliers(10000, 40) }, { mise = 1e7, disponible = 1e7, lots = l })) end
  assert(ids(plaf({})) == "1:30", "30 po ; " .. ids(plaf({})))
  assert(ids(plaf(tenus(20, 5, 0))) == "1:5", "25 po déjà tenus en deux lots, le troisième vendu ; " .. ids(plaf(tenus(20, 5, 0))))
  o, refus = plaf(tenus(20, 10))
  assert(#o == 0 and refus[1] == "plafond par objet", tostring(refus[1]))
  -- Classement par priorité : la marge, pénalisée par le stock au-dessus de l'habituel.
  o = O.calculer(entree({ [1] = ligne(), [2] = ligne({ rv = 400 }), [3] = ligne({ rv = 400, q7 = 10 }) },
    { [1] = paliers(50, 40), [2] = paliers(50, 40), [3] = { min = 50, qty = 40, tiers = { { price = 50, qty = 40 } } } }))
  assert(ids(o) == "2:40,1:40,3:40", "marge, puis stock ×4 ; " .. ids(o))
  -- Famille : 40 % de la mise, lots en cours compris (ce qu'ils n'ont pas rendu) ; total ≤ mise disponible.
  local lots = { { id = 9, seance = 1, reste = 5, achete = 5, cout = 3000, depots = 0, ventes = 0 } }
  o = O.calculer(entree({ [1] = ligne({ rv = 400 }), [2] = ligne({ rv = 300 }), [9] = ligne({ pm = false }) },
    { [1] = paliers(50, 40), [2] = paliers(50, 40) }, { mise = 20000, disponible = 17000, lots = lots }))
  -- famille : 8000 − 3000 du lot = 5000 au prix max (100) : 40 pour le 1er, 10 pour le 2e
  assert(ids(o) == "1:40,2:10" and o[2].reduit and o[2].cout == 500, "famille, lots compris ; " .. ids(o))
  o = O.calculer(entree({ [1] = ligne({ rv = 400 }), [2] = ligne({ rv = 300, fam = "Reagent/0/0" }) },
    { [1] = paliers(50, 40), [2] = paliers(50, 40) }, { mise = 20000, disponible = 6000 }))
  assert(ids(o) == "1:40,2:20", "total au prix max ≤ disponible ; " .. ids(o))
  -- La réserve (Negoce#137) : ce que la mise ne couvre plus ; une annonce partie (palier au-dessus du prix max, lu par la
  -- recherche de la séance) libère la mise au suivant.
  local B = { [1] = ligne({ rv = 400 }), [2] = ligne({ rv = 300, fam = "A" }), [3] = ligne({ rv = 250, fam = "B" }) }
  local res
  o, refus, res = O.calculer(entree(B, { [1] = paliers(50, 40), [2] = paliers(50, 40), [3] = paliers(50, 40) },
    { mise = 20000, disponible = 4000 }))
  assert(ids(o) == "1:40" and ids(res) == "2:40,3:40" and res[1].reserve and not o[1].reserve, ids(o) .. " | " .. ids(res))
  o, refus, res = O.calculer(entree(B, { [1] = paliers(150, 40), [2] = paliers(50, 40), [3] = paliers(50, 40) },
    { mise = 20000, disponible = 4000 }))
  assert(ids(o) == "2:40" and ids(res) == "3:40" and refus[1] == "pas sous le prix max", ids(o) .. " | " .. ids(res))
  -- Un lot commencé que la mise ne couvre plus : fini (qte 0), jamais en réserve (vu en jeu le 13/12).
  o, refus, res = O.calculer(entree(B, { [1] = paliers(50, 40), [2] = paliers(50, 40), [3] = paliers(50, 40) },
    { mise = 20000, disponible = 0, comptes = { [1] = 3 } }))
  assert(ids(o) == "1:0" and o[1].pris == 3 and not o[1].reserve and ids(res) == "2:40,3:40", ids(o) .. " | " .. ids(res))
  -- La quantité de l'ordre, figée au premier clic (13/12) : le lot (qteOrdre) ou, pas encore au Journal, figees ; le scan,
  -- aveugle à nos achats, ne la fait plus remonter.
  local L = { { id = 1, seance = 500, reste = 3, achete = 3, cout = 150, depots = 0, ventes = 0, prixMax = 100, revente = 200, qteOrdre = 5 } }
  o = O.calculer(entree({ [1] = ligne({ rv = 2000 }) }, { [1] = paliers(50, 40) }, { lots = L }))
  assert(ids(o) == "1:2" and o[1].pris == 3, "figée par le lot : 5 − 3 ; " .. ids(o))
  o = O.calculer(entree({ [1] = ligne({ rv = 2000 }) }, { [1] = paliers(50, 40) }, { comptes = { [1] = 4 }, figees = { [1] = 5 } }))
  assert(ids(o) == "1:1", "figée au clic, pas encore au Journal : 5 − 4 ; " .. ids(o))
  -- Place : les premiers ne tiennent pas → rendement de la place (gain par case et par jour), le débordant réduit, le reste
  -- sans place (proposé quand même, après) ; un tiers de nos annonces revient.
  local pile = function(id) return id == 1 and 20 or 1 end
  o = O.calculer(entree({ [1] = ligne(), [2] = ligne({ rv = 1200 }), [3] = ligne({ rv = 1200 }) },
    { [1] = paliers(50, 40), [2] = paliers(50, 5), [3] = paliers(50, 5) }, { pile = pile, libres = 8, enVente = { [1] = 60 } }))
  -- place = 8 − ceil(3 / 3) = 7 ; rendement : 1 = 5600 / 2 cases, 2 et 3 = 5450 / 5 cases → 1 (2 cases), 2 (5), 3 sans place
  assert(ids(o) == "1:40,2:5,3:5" and o[3].sansPlace and not o[2].sansPlace, ids(o))
  o = O.calculer(entree({ [1] = ligne(), [2] = ligne({ rv = 1200 }) }, { [1] = paliers(50, 40), [2] = paliers(50, 5) },
    { pile = pile, libres = 5 }))
  assert(ids(o) == "1:40,2:3" and o[2].reduit, "le débordant réduit à ses cases ; " .. ids(o))
  -- Trop encombrant (15/12) : sous 10 pa de gain par case, rien ; un lot commencé continue ; sans place comptée, pas de règle.
  local gros = { [1] = ligne() } -- 40 unités à 50 : 40 cases sans pile, 2 par piles de 20
  gros[1].rv = 110 -- gain 40 × 104,5 − 2000 = 2180 : 54 par case sans pile, 1090 par pile
  o, refus = O.calculer(entree(gros, { [1] = paliers(50, 40) }, { libres = 100 }))
  assert(#o == 0 and refus[1] == "trop encombrant", tostring(refus[1]))
  o = O.calculer(entree(gros, { [1] = paliers(50, 40) }, { libres = 100, pile = pile }))
  assert(ids(o) == "1:40", "deux piles : 10 pa 90 par case ; " .. ids(o))
  o = O.calculer(entree(gros, { [1] = paliers(50, 40) }, { libres = 100, comptes = { [1] = 4 } }))
  assert(ids(o) == "1:36", "un lot commencé s'achète jusqu'au bout ; " .. ids(o))
  -- La séance : son lot fige prix max et revente, ce qu'il a acheté (ou ce que le jeu a confirmé) s'ôte ; tout acheté : au bout, à 0.
  lots = { { id = 1, seance = 500, reste = 30, achete = 30, cout = 1500, depots = 0, ventes = 0, prixMax = 80, revente = 150 },
    { id = 2, seance = 500, reste = 40, achete = 40, cout = 2000, depots = 0, ventes = 0, prixMax = 100, revente = 200 } }
  o = O.calculer(entree({ [1] = ligne({ rv = 999 }), [2] = ligne() }, { [1] = paliers(70, 40, 90, 40), [2] = paliers(50, 40) },
    { lots = lots, comptes = { [1] = 35 } }))
  assert(ids(o) == "1:5,2:0" and o[1].prixMax == 80 and o[1].revente == 150 and o[1].pris == 35 and o[2].pris == 40, ids(o))
  print("Négoce : ordres d'achat du barème OK")
end
-- Conseils.lua (Negoce#114) : les cas de check() de la séance d'origine sur conseil(), vendre() et solder_pour_la_place(),
-- transposés (rate24 = 0,2 comme leur défaut ; débit haut dhi = 24 μ_hi par jour ; correctif cor / sens du barème).
load("Conseils")
do
  local C = ns.Conseils
  local H, R = 3600, { cut = 0.05, taux_24h = 0.2, f_front = 0.44 }
  local function lot(x) local l = { achete = 10, cout = 500, sac = 10, vente = 0, retours = 0, t0 = 1100, misePrix = 0, revente = 100 }
    for k, v in pairs(x or {}) do l[k] = v end return l end
  -- conseil(l, revente, actuel, now, niveau, m) de la séance d'origine → C.lot(l, { b, actuel, now, niveau }) : le texte
  local function cs(l, actuel, now, niveau, b, place)
    return C.lot(l, { b = b or {}, regle = R, actuel = actuel, now = now, niveau = niveau, place = place }).texte end
  local function debut(s, p) return s:sub(1, #p) == p end
  local l5, l4, l3 = lot(), lot({ retours = 2 }), lot({ sac = 0, vente = 4, misePrix = 100 })
  assert(debut(cs(l4, 80), "mettre en vente à la revente"), cs(l4, 80))
  -- quand poser : l'offre entre étiage et crue ; sans étiage, la fenêtre de vente
  local eti = { e = 100, c = 400, h = 9 }
  assert(debut(C.quandPoser(eti, 90, 1e9), "maintenant : l'offre (90) est sous son étiage"))
  assert(debut(C.quandPoser(eti, 150, 1e9), "maintenant : l'offre (150) est près de son étiage"))
  assert(debut(C.quandPoser(eti, 350, 1e9), "pas maintenant") and C.quandPoser(eti, 350, 1e9):find("vers 9h", 1, true))
  assert(debut(C.quandPoser(eti, 250, 1e9), "quand l'offre baisse"))
  assert(C.quandPoser({}, 250, 1e9) == "aux heures de vente, 12-16h" and C.quandPoser(eti, nil, 1e9) == "aux heures de vente, 12-16h")
  assert(cs(l4, 80, nil, nil, { u = true, sell = 1 }) == "solder 10 à 79 pc (revenu 2 fois)", cs(l4, 80, nil, nil, { u = true, sell = 1 }))
  assert(debut(cs(l3, 90), "en vente, passé derrière") and cs(l3, 110) == "en vente, rien à faire")
  assert(debut(cs(l5, 120), "vendre 10 à 1 pa 20 pc (24 h") and debut(cs(l5, 40), "garder, cours sous"))
  -- sous le prix d'achat (50) : pas de coupe avant 72 h ; ensuite seulement si le niveau 72 h est passé dessous
  assert(debut(cs(l5, 40, 1100 + 10 * H, 45), "garder : sous ton prix d'achat, mais acheté il y a 10 h"))
  assert(debut(cs(l5, 40, 1100 + 80 * H, 45), "remettre au niveau du jour : vendre 10 à 40 pc"))
  -- un correctif depuis l'achat : la garde des 72 h tombe, selon son sens (grill du 12/12)
  assert(debut(cs(l5, 40, 1100 + 10 * H, 45, { cor = 1100 + H, sens = "baisse" }), "solder 10 à 40 pc : correctif du"))
  assert(debut(cs(l5, 40, 1100 + 10 * H, 45, { cor = 1100 + H, sens = "hausse" }), "garder : correctif du"))
  assert(debut(cs(l5, 40, 1100 + 10 * H, 45, { cor = 1000, sens = "baisse" }), "garder : sous ton prix d'achat"))
  assert(debut(cs(l5, 40, 1100 + 80 * H, 55), "garder : le niveau 72 h reste au-dessus"))
  assert(debut(cs(l5, 70), "mettre en vente à la revente 1 pa"), cs(l5, 70)) -- entre prix d'achat et revente
  assert(debut(cs(l5, 70, 1100 + 5 * 86400), "solder 10 à 70 pc : lot de 5 jours"))
  -- test de rythme au débit haut (6 par jour, 44 % pour nous) : après 72 h, 10 en stock = 3,8 jours → solder ; avant, non ;
  -- 24 par jour : on attend ; sans débit connu, on garde ; rien n'a quitté le front : 99 jours
  local mg = { sell = 1, dhi = 6 }
  assert(debut(cs(l5, 70, 1100 + 80 * H, 60, mg), "solder 10 à 70 pc : 3.8 jours"), cs(l5, 70, 1100 + 80 * H, 60, mg))
  assert(debut(cs(l5, 70, 1100 + 10 * H, 60, mg), "mettre en vente à la revente"))
  assert(debut(cs(l5, 70, 1100 + 80 * H, 60, { sell = 1, dhi = 24 }), "mettre en vente"))
  assert(debut(cs(l5, 70, 1100 + 80 * H, 60, { sell = 1 }), "mettre en vente"))
  assert(debut(cs(l5, 70, 1100 + 80 * H, 60, { sell = 1, dhi = 0 }), "solder 10 à 70 pc : 99.0 jours"))
  -- plancher du marchand : 70 × 0,95 − 0,2 × 70 = 52,5 < 70 → au marchand
  assert(debut(cs(l5, 70, 1100 + 10 * H, 60, { sell = 70, dhi = 6 }), "au marchand"))
  -- le plancher de la pose (ordre_lot) : la revente pour vendre ; solder : le marchand après part et dépôt, sans lui la
  -- moitié du moins cher ; garder : rien à poser
  assert(C.lot(l5, { regle = R, actuel = 130 }).plancher == 100)
  local s = C.lot(l4, { b = { u = true, sell = 1 }, regle = R, actuel = 80 })
  assert(s.genre == "solder" and s.plancher == 2 and s.q == 10, s.plancher) -- (1 + 0,2) / 0,95 = 1,26 → 2 pc
  assert(C.lot(l4, { b = { u = true, sell = 0 }, regle = R, actuel = 80 }).plancher == 40)
  assert(C.lot(l5, { regle = R, actuel = 40, now = 1100 + 80 * H, niveau = 45 }).plancher == 20) -- remettre au niveau du jour
  assert(C.lot(l5, { regle = R, actuel = 40, now = 1100 + 10 * H, niveau = 45 }).genre == "garder")
  assert(C.lot(l5, { b = { n72 = 45 }, regle = R, actuel = 40, now = 1100 + 80 * H }).plancher == 20) -- niveau 72 h pris au barème (n72)
  -- la place : 20 cases rendues par le gros lot, le petit reste gardé ; assez de place : rien
  local lp = { { reste = 400, vente = 0, id = 1 }, { reste = 30, vente = 0, id = 1 } }
  local g = { creux = true }
  local pl = C.pourLaPlace(lp, { g, g }, 3, function() return 20 end)
  assert(pl[1] and not pl[2], "le plus encombrant")
  assert(next(C.pourLaPlace(lp, { g, g }, C.CIBLE_PLACE, function() return 20 end)) == nil)
  local lg = lot({ cout = 1000, t0 = 1000 })
  assert(debut(cs(lg, 80, 1000 + 3600, nil, nil), "garder : sous ton prix d'achat"))
  assert(debut(cs(lg, 80, 1000 + 3600, nil, nil, true), "solder 10 à 80 pc : pour la place"))
  -- hors lot (vendre(), perso de négoce : tout s'écoule) : marchand 10, débit 100 par jour ; net 130 × 0,95 − 2 = 121,5
  local function hl(tient, actuel, b, enV) return C.horsLot({ tient = tient, enVente = enV or 0 }, { b = b, regle = R, actuel = actuel }) end
  -- L'équipement (13/12) : au moins cher − 1 pc, jamais sous marchand + 15 % après part et dépôt ni sous la revente du
  -- barème (Bourselourde#28) ; sinon au marchand.
  local pmq = math.ceil((1.15 * 1000 + 0.2 * 1000) / 0.95 - 1e-9)
  local hb = C.equipement({ tient = 2 }, { sell = 1000, regle = R, actuel = 5000 })
  assert(hb.genre == "vendre" and hb.q == 2 and hb.plancher == pmq and hb.plafond == 15000, hb.texte)
  assert(C.equipement({ tient = 1 }, { sell = 1000, regle = R, actuel = 1200 }).genre == "marchand", "l'HV ne rapporte pas assez")
  assert(C.equipement({ tient = 1 }, { sell = 1000, regle = R }) == nil, "pas encore de moins cher : pas de conseil")
  hb = C.equipement({ tient = 1 }, { b = { rv = 4000, pl = 9000 }, sell = 1000, regle = R, actuel = 3000 })
  assert(hb.genre == "vendre" and hb.plancher == 4000 and hb.plafond == 9000, "jamais sous la revente du barème : " .. hb.texte)
  assert(C.equipement({ tient = 1 }, { b = { rv = 1100 }, sell = 1000, regle = R, actuel = 3000 }).genre == "marchand", "revente sous le marchand")
  -- jugé sur le niveau 72 h quand le barème l'a (13/12) : revente prudente sous le seuil, niveau au-dessus → en vente,
  -- jamais sous le seuil du marchand
  hb = C.equipement({ tient = 1 }, { b = { rv = 1100, n72 = 3000 }, sell = 1000, regle = R, actuel = 2900 })
  assert(hb.genre == "vendre" and hb.plancher == pmq, "niveau 72 h au-dessus : " .. hb.texte)
  assert(C.equipement({ tient = 1 }, { b = { rv = 4000, n72 = 1300 }, sell = 1000, regle = R, actuel = 3000 }).genre == "marchand", "niveau 72 h sous le seuil")
  local b = { sell = 10, d = 100 }
  local v = hl(50, 130, b)
  assert(v.genre == "vendre" and v.q == 50 and v.plancher == 15, v.plancher) -- (1,15 × 10 + 2) / 0,95 = 14,2 → 15
  assert(hl(150, 130, b).q == 100 and hl(150, 130, b, 30).q == 70, "une journée de débit, nos annonces comprises")
  assert(hl(50, 130, b, 100).genre == "enVente")
  assert(hl(50, 130, { sell = 110, d = 100 }).genre == "marchand", "le marchand paie mieux")
  assert(hl(50, 14, b).genre == "marchand", "sous le plancher")
  assert(hl(50, 130, { sell = 10, d = 0.4 }).genre == "marchand", "marché trop mince")
  assert(hl(1, 104, b).genre == "marchand", "ne vaut pas la peine : 1 × 86 pc < 1 pa")
  assert(hl(50, 130, { sell = 0, d = 100 }).plancher == 65 and hl(50, 130, { sell = 0, d = 0 }) == nil, "sans prix marchand")
  -- Devant nous d'une annonce en cours (#173) : mon annonce de 5 à 100 ; 3 moins chères (2 à nous), 12 à 100 dont mes 5 et
  -- 4 déjà là à la pose : 3 posées après moi ; au-dessus, rien
  local rep = { { prix = 90, q = 1, miens = 0 }, { prix = 95, q = 2, miens = 2 }, { prix = 100, q = 12, miens = 5 }, { prix = 120, q = 40 } }
  local dv, dep = C.devant(rep, 100, 5, 4)
  assert(dv == 6 and dep, "moins chères + même prix posées après : " .. dv)
  assert(C.devant(rep, 100, 5) == 10, "à la pose inconnu : tout le même prix compte")
  assert(select(2, C.devant({ { prix = 95, q = 2, miens = 2 }, { prix = 100, q = 5, miens = 5 } }, 100, 5, 0)) == false, "moins chères à nous : pas Dépassée")
  assert(select(2, C.devant({ { prix = 90, q = 1, aMoi = true } }, 100, 1)) == false, "à l'unité : la nôtre")
  assert(C.devant(rep, 100, 5, 20) == 3, "jamais moins que les moins chères")
  -- l'attente : 6 devant, 48 par jour = 2 par heure → 3 h ; sans débit : rien
  assert(C.attente(6, 48) == 3 and C.attente(6, nil) == nil and C.attente(6, 0) == nil)
  -- La chance de vente (#174, formule du 26/12) : les cas de Bourselourde/check.py, chance()
  local P = C.p
  assert(P(1, 100, 8, 1, true) > 0.98 and P(10, 0, 8, 1, true) == 0, "le débit couvre largement / rien ne se vend")
  assert(math.abs(P(80, 10, 8, 1, true) - 1 / 2.9) < 1e-9 and math.abs(P(80, 10, 8, 1, false) - 1 / 4.2) < 1e-9, "tout le débit pour nous : loin d'être sûr")
  assert(math.abs(P(40, 10, 8, 2, true) - 1 / (1 + 1.9 * 0.5 ^ 0.69 * 2 ^ 3.2)) < 1e-9 and math.abs(P(40, 10, 8, 2, false) - 1 / (1 + 3.2 * 0.5 ^ 0.76 * 2 ^ 2.6)) < 1e-9,
    "la moitié du débit pour nous, deux fois l'habitude : les constantes de Bourselourde")
  assert(P(40, 10, 8, 5, true) == P(40, 10, 8, math.exp(1), true), "au-delà de 2,7 fois l'habitude, le prix ne compte plus davantage")
  assert(P(50, 10, 1, 1, true) < P(50, 10, 4, 1, true) and P(50, 10, 4, 1, true) < P(50, 10, 8, 1, true), "croissante dans le temps")
  assert(P(20, 10, 4, 1, true) > P(40, 10, 4, 1, true), "plus de monde devant : moins de chance")
  assert(P(20, 10, 4, 1.25, true) < P(20, 10, 4, 1, true) and P(20, 10, 4, 0.8, true) == P(20, 10, 4, 1, true)
    and P(20, 10, 4, nil, true) == P(20, 10, 4, 1, true), "cher face à l'habitude : moins ; dessous ou sans habitude : pareil")
  -- à l'échéance : 5 par heure, Moment à 1, habitude à 100
  local M1, b5, t0 = { 1, 1, 1, 1, 1, 1 }, { mu = 5, n72 = 100 }, 1700000000
  assert(math.abs(C.chance(3, b5, M1, t0, 24, 100, true) - P(3, 5, 24, 1, true)) < 1e-9, "24 h à 5 par heure")
  assert(math.abs(C.chance(3, b5, M1, t0, 1.5, 100, true) - P(3, 5, 1.5, 1, true)) < 1e-9, "l'heure entamée compte pour ce qu'il en reste")
  assert(C.chance(3, b5, M1, t0, 60, 100, true) == C.chance(3, b5, M1, t0, 48, 100, true), "48 h au plus")
  assert(C.chance(103, b5, M1, t0, 2, 100, true) < C.chance(103, b5, M1, t0, 24, 100, true), "plus loin : plus de chance")
  assert(math.abs(C.chance(3, b5, M1, t0, 24, 150, true) - P(3, 5, 24, 1.5, true)) < 1e-9, "notre prix face à l'habitude")
  assert(C.chance(3, { mu = 5 }, M1, t0, 24, 150, true) == C.chance(3, b5, M1, t0, 24, 100, true), "sans habitude au barème : comme au prix habituel")
  assert(C.chance(3, b5, { 0, 0, 0, 0, 0, 0 }, t0, 24, 100, true) == 0, "Moment à 0 : rien ne part")
  assert(C.chance(3, {}, M1, t0, 24) == nil and C.chance(3, b5, nil, t0, 24) == nil and C.chance(3, b5, M1, t0, -1) == nil, "sans mu, moments ou temps : rien")
  -- Le conseil (#174, revu le 26/12) : annuler seulement une annonce dépassée sur un marché très cher, dépôt léger
  local function an(t)
    local a = { depassee = true, marche = 130, niveau = 100, prix = 130, q = 10, depot = 40 }
    for k, v in pairs(t) do a[k] = v end
    return C.annonce(a)
  end
  assert(an{} == "annuler", "dépassée, marché à 1,3 fois l'habitude, dépôt à 4 % de la valeur")
  assert(an{ depassee = false } == "garder", "personne devant")
  assert(an{ marche = 120, prix = 120 } == "garder", "cher, pas assez")
  assert(an{ prix = 140 } == "garder", "notre plancher au-dessus du marché")
  assert(an{ depot = 50 } == "garder", "le dépôt perdu pèse trop")
  assert(C.annonce{ depassee = false, niveau = 100, prix = 100, q = 1, depot = 0 } == "garder", "personne d'autre ne vend")
  assert(C.annonce{ depassee = true, marche = 130, prix = 130, q = 1, depot = 0 } == "garder", "habitude inconnue : dans le doute, garder")
  print("Négoce : conseils de vente OK")
end

-- Journal : bilan par objet (achat chez le marchand, mise en vente, vente lue dans le courrier).
C_Container, C_AuctionHouse = C_Container or {}, C_AuctionHouse or {}
load("Ledger")
time = os.time
NegoceDB.ledger = {
  { t = time(), kind = "achat_marchand", id = 3857, qty = 100, money = -45000 },
  { t = time(), kind = "mise_hv", id = 3857, qty = 100, money = -3750 },
  { t = time(), kind = "vente_hv", id = 3857, qty = 60, money = 79800 + 3750 }, -- 60 × 14 pa − 5 % + dépôt rendu
  { t = time(), kind = "retour_hv", id = 3857, qty = 10, money = 0 },
}
local sum, total = ns.ledgerSummary()
assert(#sum == 1 and sum[1].bought == 100 and sum[1].sold == 60 and sum[1].onSale == 30, "quantités")
assert(total == -45000 - 3750 + 83550 and sum[1].money == total, "bilan = entrées − sorties")
print("Négoce : journal OK")

-- Tracé d'un objet (#15) : tout l'historique, même hors de la période ; dépôts perdus, mises en vente par vente.
NegoceDB.ledger = {
  { t = time() - 10 * 86400, kind = "achat_marchand", id = 2589, qty = 4, money = -400 },
  { t = time() - 10 * 86400, kind = "mise_hv", id = 2589, qty = 4, money = -40, deposit = 40 },
  { t = time() - 8 * 86400, kind = "retour_hv", id = 2589, qty = 4, money = 0 },
  { t = time() - 8 * 86400, kind = "mise_hv", id = 2589, qty = 4, money = -40, deposit = 40 },
  { t = time() - 2 * 86400, kind = "vente_hv", id = 2589, qty = 4, money = 950 + 40, deposit = 40 },
  { t = time(), kind = "achat_marchand", id = 999, qty = 1, money = -5 },
}
local recent = ns.ledgerSummary(7)
for _, s in ipairs(recent) do if s.key == 2589 then assert(s.spent == 0, "sur 7 jours, l'achat d'il y a 10 jours n'y est pas") end end
local trace, s = ns.ledgerTrace(2589)
assert(#trace == 5 and trace[1].kind == "achat_marchand" and trace[5].kind == "vente_hv", "tout l'historique, dans l'ordre")
assert(s.spent == 400 and s.deposits == 80 and s.lost == 40 and s.earned == 990, "coût, dépôts perdus, encaissé")
assert(s.money == -400 - 80 + 990 and s.postings == 2 and s.sales == 1, "bilan ; 2 mises en vente pour 1 vente")
assert(#ns.ledgerTrace(12345) == 0 and select(2, ns.ledgerTrace(12345)) == nil, "objet absent : tracé vide")
print("Négoce : tracé OK")

-- Fabrications (#16) : coût de revient. Minerai miné → barres ; 2 barres achetées en complément ; armure forgée, remise en
-- vente une fois, vendue. Prix d'achat du socle (marchands remplis par l'adapter) : minerai 10 pc, barre 40 pc, rien pour l'objet 5.
C_Item = C_Item or {}
C_Item.GetItemNameByID = C_Item.GetItemNameByID or function() end
AC.remplir{ marchands = { [2770] = 10, [3577] = 40 } }
local MIN, BAR, ARM = 2770, 3577, 2852
local function bilan(id) for _, s in ipairs((ns.ledgerSummary())) do if s.key == id then return s end end end
NegoceDB.ledger = {}
ns.ledgerCraft(BAR, 10, { { id = MIN, qty = 20 } }) -- 20 minerais minés : utilisé par nous, 200
ns.ledgerLog("achat_hv", BAR, 2, -60)
ns.ledgerCraft(ARM, 1, { { id = BAR, qty = 12 } }) -- 12 barres : 10 à 200 + 2 à 60, toutes du stock à coût connu
ns.ledgerLog("mise_hv", ARM, 1, -50, { deposit = 50 })
ns.ledgerLog("retour_hv", ARM, 1, 0)
ns.ledgerLog("mise_hv", ARM, 1, -50, { deposit = 50 })
ns.ledgerLog("vente_hv", ARM, 1, 950 + 50, { deposit = 50 })
local mi, ba, ar = bilan(MIN), bilan(BAR), bilan(ARM)
assert(mi.money == 200 and mi.own == 200, "minerai : sa valeur utilisé par nous (" .. mi.money .. ")")
assert(ba.money == 0 and ba.made == 10 and ba.used == 12, "barres : simple passage, bilan 0 (" .. ba.money .. ")")
assert(ar.craftCost == 260 and ar.cost == 260 and ar.lost == 50, "armure : coût de revient 260, dépôts perdus 50")
assert(ar.money == 1000 - 100 - 260, "armure : encaissé − dépôts − coût de revient (" .. ar.money .. ")")
local _, total = ns.ledgerSummary()
assert(total == -60 - 100 + 1000, "total = l'argent réel : vente − dépôts − achats (" .. total .. ")")
local conso = NegoceDB.ledger[1]
assert(conso.kind == "consommation" and conso.own == 20 and conso.ownValue == 200 and conso.craft == BAR, "ligne utilisé par nous")
-- Composant à la fois acheté et récolté : le stock à coût connu d'abord, le reste utilisé par nous.
NegoceDB.ledger = {}
ns.ledgerLog("achat_marchand", MIN, 5, -40)
ns.ledgerCraft(BAR, 4, { { id = MIN, qty = 8 } })
conso = NegoceDB.ledger[2]
assert(conso.money == 40 + 30 and conso.own == 3 and conso.ownValue == 30, "5 achetés à 40 + 3 utilisés par nous à 30")
assert(bilan(MIN).money == 30 and bilan(BAR).craftCost == 70, "le minerai acheté n'est pas compté comme récolté")
-- Une vente puise dans le stock à coût connu ; plusieurs exemplaires d'un coup ; composant sans prix.
NegoceDB.ledger = {}
ns.ledgerLog("achat_marchand", BAR, 4, -400)
ns.ledgerLog("vente_marchand", BAR, 2, 20)
ns.ledgerCraft(ARM, 3, { { id = BAR, qty = 3 }, { id = 5, qty = 1 } })
local c1, c2, fab = NegoceDB.ledger[3], NegoceDB.ledger[4], NegoceDB.ledger[5]
assert(c1.money == 200 + 40 and c1.own == 1, "2 barres restantes à 100 + 1 utilisée par nous à 40")
assert(c2.money == 0 and c2.noPrice and c2.own == 1, "sans prix : 0, signalé")
assert(fab.kind == "fabrication" and fab.qty == 3 and fab.money == -240, "3 exemplaires, coût 240")
local somme = 0
for i = 3, 5 do somme = somme + NegoceDB.ledger[i].money end
assert(somme == 0, "une fabrication ne touche pas la bourse")
print("Négoce : fabrications au coût de revient OK")

-- Achat en gros : épices par lots de 5, 20 par appel, 3 cases libres ; on en veut 100 -> 3 piles puis « sacs pleins ».
local calls, free, tick = {}, 3, nil
MerchantFrame = { IsShown = function() return true end }
GetMerchantNumItems = function() return 1 end
GetMerchantItemID = function() return 2678 end
C_MerchantFrame = { GetItemInfo = function() return { price = 9, stackCount = 5 } end }
GetMerchantItemMaxStack = function() return 20 end
GetMoney = function() return 1000000 end
NUM_BAG_SLOTS = 0
C_Container.GetContainerNumFreeSlots = function() return free, 0 end
C_Container.GetContainerNumSlots = function() return 0 end
BuyMerchantItem = function(_, q) calls[#calls + 1] = q; free = free - 1 end
C_Timer.NewTicker = function(_, fn) tick = fn return { Cancel = function() tick = nil end } end
C_Item.GetItemNameByID = function() return "Epices douces" end
StaticPopupDialogs = {}
local printed = {}
local realPrint = print
print = function(s) printed[#printed + 1] = s end
load("BulkBuy")
local clock = 1000
GetTime = function() clock = clock + 1 return clock end -- chaque tick avance d'une seconde : l'attente des sacs passe
ns.bulkBuy(2678, 100)
for _ = 1, 10 do if tick then tick() end end
print = realPrint
assert(#calls == 3 and calls[1] == 20 and calls[3] == 20, "3 piles de 20")
assert(printed[#printed]:find("60 acheté") and printed[#printed]:find("sacs pleins"), printed[#printed])
print("Négoce : achat en gros OK")

-- Mode marchand : le plafond de pose vient du barème (pl), sinon de Donnees.lua (l'atelier de l'auteur seulement), sinon
-- du défaut ; sans NegoceDonnees du tout (un copain sans barème), rien ne casse (#117). Le reste passe par le simulateur.
Enum.AuctionHouseSortOrder = Enum.AuctionHouseSortOrder or { Price = 0 }
load("Marchand")
assert(ns.lireLigneMarchand == nil, "plus de ligne collée (#117)")
NegoceDonnees = nil
assert(ns.prixPose(2589, 100, 900) == 300 and ns.enVenteMax(2589) == 1, "sans données : 3 × le plancher, un à la fois")
NegoceDonnees = { plafond = { [2589] = 500 }, debit = { [2589] = 4 } }
assert(ns.prixPose(2589, 100, 900) == 500 and ns.enVenteMax(2589) == 4, "Donnees.lua en repli")
NegoceDonnees.bareme = { [2589] = { pl = 700, d = 6 } }
assert(ns.prixPose(2589, 100, 900) == 700 and ns.enVenteMax(2589) == 6, "le barème d'abord")
NegoceDonnees = nil
print("Négoce : mode marchand sans ligne collée, barème d'abord OK")

-- Surveillance (#83) : l'ajout par id ou par lien, une fois par objet, pour le perso connecté ; le retrait.
load("Surveillance")
do
  local dits, vrai = {}, print
  print = function(t) dits[#dits + 1] = t end
  ns.surveiller("|cffffffff|Hitem:2589::::::::::::::::|h[Étoffe de lin]|h|r")
  ns.surveiller(2589)
  ns.surveiller(2592)
  print = vrai
  local t = NegoceDB.surveillance
  assert(#t == 2 and t[1].id == 2589 and t[1].qte == 1 and t[1].pour == MOI and t[1].prix == nil and t[1].ajout, "ajout")
  assert(dits[1]:find("ajouté") and dits[2]:find("déjà surveillé"), table.concat(dits, " | "))
  ns.retirerSurveillance(t[1])
  assert(#t == 1 and t[1].id == 2592 and ns.surveille(2592) and not ns.surveille(2589), "retrait")
  NegoceDB.surveillance = nil
end
print("Négoce : Surveillance OK")

-- Achat pour un autre perso (#88) : retenu « à envoyer », cumulé par destinataire et objet ; les pièces de la lettre en
-- quantités exactes (pile coupée, ce qui manque dans les sacs) ; l'envoi confirmé par le socle décompte.
load("Courrier")
do
  local BEL, LYR = "Player-1-00000BE1", "Player-1-00000LY1"
  ns.retenirEnvoi(BEL, 2589, 3)
  ns.retenirEnvoi(BEL, 2589, 2)
  ns.retenirEnvoi(BEL, 2592, 1)
  ns.retenirEnvoi(LYR, 2589, 1)
  local t = NegoceDB.aEnvoyer
  assert(#t == 3 and t[1].qte == 5 and t[1].pour == BEL, "cumul par destinataire et objet")
  local p, manque = ns.piecesLettre({ t[1], t[2] }, {
    { sac = 0, emplacement = 1, id = 2589, count = 4 }, { sac = 0, emplacement = 2, id = 2589, count = 20 },
    { sac = 1, emplacement = 3, id = 9999, count = 1 } })
  assert(#p == 2 and p[1].n == 4 and p[1].pile == 4 and p[2].n == 1 and p[2].pile == 20 and p[2].emplacement == 2,
    "la pile entière, puis une part coupée")
  assert(manque == 1, "l'étoffe de laine pas dans les sacs : " .. manque)
  assert(ns.texteAEnvoyer():find("À envoyer à", 1, true), "texte de l'onglet")
  -- la lettre confirmée, par le rappel du socle (fn(GUID, nom saisi, objets)) : 4 étoffes de lin parties chez Bélégar
  rappelsLettre[#rappelsLettre](BEL, "Bel Dupont", { { id = 2589, count = 4 } })
  assert(#t == 3 and t[1].qte == 1, "décompté")
  rappelsLettre[#rappelsLettre](BEL, "Bel Dupont", { { id = 2589, count = 1 }, { id = 2592, count = 1 } })
  assert(#t == 1 and t[1].pour == LYR, "à 0, la ligne part ; celles de Lyra restent")
  rappelsLettre[#rappelsLettre](nil, "Inconnu", { { id = 2589, count = 1 } })
  assert(#t == 1, "une lettre à un autre que les miens : rien")
  NegoceDB.aEnvoyer = nil
end
print("Négoce : à envoyer, pièces de la lettre OK")

-- Le prix posé (#74) : aligné sous le plafond, au plafond au-dessus, 3 × plancher sans données, jamais sous le plancher.
NegoceDonnees = nil
assert(select(1, ns.prixPose(1, 100, nil)) == 100, "personne : le plancher")
local p, hors = ns.prixPose(1, 100, 150)
assert(p == 150 and not hors, "sans données, sous 3 × plancher : aligné")
p, hors = ns.prixPose(1, 928, 17900)
assert(p == 2784 and hors, "sans données : 3 × plancher (potion de sauvageonne)")
NegoceDonnees = { t = 0, plafond = { [1] = 1200 } }
p, hors = ns.prixPose(1, 928, 1100)
assert(p == 1100 and not hors, "sous le plafond : aligné")
p, hors = ns.prixPose(1, 928, 17900)
assert(p == 1200 and hors, "au-dessus : le plafond")
NegoceDonnees.plafond[1] = 500
p, hors = ns.prixPose(1, 928, 17900)
assert(p == 928 and hors, "plafond sous le plancher : le plancher")
-- Un solde (plancher au marchand, 1422) ne baisse pas le plafond de secours : 3 × la revente du lot (9560).
p, hors = ns.prixPose(10321, 1422, 29999, 9560)
assert(p == 28680 and hors, "solde : plafond de secours sur la revente, pas sur le plancher abaissé")
assert(select(1, ns.prixPose(1, 928, 300)) == 928, "marché sous le plancher : au plancher (au-dessus)")
-- Vente hors lot (Gants du Croc, 05/12) : plancher au marchand 689, moins cher 18997 ; le plafond de la séance (3 × l'habituel)
-- remplace 3 × plancher (2067, la pose tombait à 20 pa).
p, hors = ns.prixPose(10413, 689, 18997, nil, 62853)
assert(p == 18997 and not hors, "hors lot : plafond de la séance, pas 3 × plancher")
NegoceDonnees = nil
print("Négoce : prix posé (plafond) OK")


-- Le relevé de mes annonces (Negoce#155) : 26 charbons posés à 4 pa 63 (annonce 77), il n'en reste que la ligne « vendu » :
-- l'annonce n'est plus en vente avant son terme, elle est vendue, pour 26 × 463 − 5 % + le dépôt rendu.
Enum = Enum or {}
Enum.AuctionStatus = { Active = 0, Sold = 1 }
local mesAnnonces = { { auctionID = 77, status = 1, quantity = 26, buyoutAmount = 463, itemKey = { itemID = 3857 } } }
C_AuctionHouse.GetNumOwnedAuctions = function() return #mesAnnonces end
C_AuctionHouse.GetOwnedAuctionInfo = function(i) return mesAnnonces[i] end
NegoceDB.ledger = { { t = time() - 100, who = MOI, kind = "mise_hv", id = 3857, qty = 26, money = -650, deposit = 650, unit = 463, annonce = 77,
  terme = time() + 3600 } }
local frames2 = {}
C_AuctionHouse.PostCommodity, C_AuctionHouse.CalculateCommodityDeposit = noop, noop
C_AuctionHouse.CancelAuction = noop
C_AuctionHouse.StartCommoditiesPurchase, C_AuctionHouse.ConfirmCommoditiesPurchase = noop, noop -- crochetables par le Journal
C_Item.GetItemID = function(item) return item end
CreateFrame = function() local fr = { RegisterEvent = function(self, e) self[e] = true end }; fr.SetScript = function(self, _, fn) self.fn = fn end; frames2[#frames2 + 1] = fr; return fr end
load("Ledger")
local lf
for _, fr in ipairs(frames2) do if fr.OWNED_AUCTIONS_UPDATED then lf = fr end end -- le cadre des ventes et du courrier
C_AuctionHouse.HasFullOwnedAuctionResults = function() return false end
lf.fn(lf, "OWNED_AUCTIONS_UPDATED")
assert(#NegoceDB.ledger == 1, "liste incomplète : rien n'est jugé")
C_AuctionHouse.HasFullOwnedAuctionResults = function() return true end
lf.fn(lf, "OWNED_AUCTIONS_UPDATED")
lf.fn(lf, "OWNED_AUCTIONS_UPDATED") -- deuxième passage : pas de doublon
local vu = NegoceDB.owned and NegoceDB.owned[UnitGUID("player")]
assert(vu and next(vu.q) == nil, "relevé de l'onglet Ventes : une vendue n'est plus en vente")
local sales = {}
for _, e in ipairs(NegoceDB.ledger) do if e.kind == "vente_hv" then sales[#sales + 1] = e end end
assert(#sales == 1 and sales[1].qty == 26 and sales[1].money == 12038 - 601 + 650 and sales[1].unit == 463, "vente inscrite une fois")
assert(sales[1].annonce == 77 and sales[1].src == "releve", "la vente porte l'identifiant de l'annonce (#65)")
print("Négoce : annonce disparue avant son terme, vendue OK")
-- Une marchandise vendue en plusieurs fois garde son identifiant, sa quantité baisse (vu en jeu le 13/12) : 126 posés, relevés
-- à 109 puis à 74 : deux ventes, 17 et 35, sur la même annonce ; annulée ensuite : un retour pour le reste, jamais une vente ;
-- une ligne que le Journal ne connaît pas : une pose qu'il a ratée, inscrite.
do
  local garde = NegoceDB.ledger
  NegoceDB.ledger = { { t = time() - 100, who = MOI, kind = "mise_hv", id = 3857, qty = 126, money = -378, deposit = 378, unit = 150, annonce = 78,
    terme = time() + 3600 } }
  ns.journalChange()
  local function ventes()
    local r = {}
    for _, e in ipairs(NegoceDB.ledger) do if e.kind == "vente_hv" then r[#r + 1] = e end end
    return r
  end
  mesAnnonces = { { auctionID = 78, status = 0, quantity = 109, buyoutAmount = 150, itemKey = { itemID = 3857 }, timeLeftSeconds = 3600 } }
  lf.fn(lf, "OWNED_AUCTIONS_UPDATED"); lf.fn(lf, "OWNED_AUCTIONS_UPDATED")
  mesAnnonces[1].quantity = 74
  lf.fn(lf, "OWNED_AUCTIONS_UPDATED"); lf.fn(lf, "OWNED_AUCTIONS_UPDATED")
  local v = ventes()
  assert(#v == 2 and v[1].qty == 17 and v[2].qty == 35 and v[1].annonce == 78 and v[2].annonce == 78, "126 → 109 → 74 : deux ventes, 17 et 35")
  assert(v[1].money == 17 * 150 - 127 + 51 and v[1].gross == 2550 and v[1].cut == 127 and v[1].deposit == 51, "recette calculée de l'annonce")
  assert(NegoceDB.owned[MOI].q[3857] == 74, "ce qui est encore en vente")
  lf.fn(lf, "AUCTION_CANCELED", 78) -- sans appel : rien
  C_AuctionHouse.CancelAuction(78)
  lf.fn(lf, "AUCTION_CANCELED", 110)
  local r = NegoceDB.ledger[#NegoceDB.ledger]
  assert(r.kind == "retour_hv" and r.qty == 74 and r.annonce == 78 and r.cause == "annule", "annulée : un retour pour son reste")
  lf.fn(lf, "OWNED_AUCTIONS_UPDATED") -- la liste la montre encore : ni vente, ni pose
  mesAnnonces = {}
  lf.fn(lf, "OWNED_AUCTIONS_UPDATED")
  assert(#ventes() == 2 and NegoceDB.ledger[#NegoceDB.ledger] == r, "annulée : jamais une vente")
  mesAnnonces = { { auctionID = 90, status = 0, quantity = 5, buyoutAmount = 200, itemKey = { itemID = 3857 }, timeLeftSeconds = 7200 } }
  lf.fn(lf, "OWNED_AUCTIONS_UPDATED"); lf.fn(lf, "OWNED_AUCTIONS_UPDATED")
  local m = NegoceDB.ledger[#NegoceDB.ledger]
  assert(m.kind == "mise_hv" and m.annonce == 90 and m.qty == 5 and m.unit == 200 and m.src == "releve" and m.money == 0
    and NegoceDB.ledger[#NegoceDB.ledger - 1] == r, "annonce inconnue du Journal : une pose, une fois")
  NegoceDB.ledger = garde
  ns.journalChange()
  mesAnnonces = { { auctionID = 77, status = 1, quantity = 26, buyoutAmount = 463, itemKey = { itemID = 3857 } } }
end
print("Négoce : annonce vendue en plusieurs fois, annulée, inconnue OK")
-- Le perso d'une opération (LibCommune#19) : son GUID, affiché par son nom ; une opération d'avant garde son ancien texte.
assert(sales[1].who == MOI, "opération inscrite sous le GUID du perso")
assert(ns.nomDuPerso(MOI) == "Belegard Marteaudefer", "affiché par son nom (lib.Personnage)")
assert(ns.nomDuPerso("Belegard Marteaudefer-Kerys") == "Belegard Marteaudefer", "ancien texte : avant le royaume")
assert(ns.nomDuPerso("Player-1-0000DEAD") == "?" and ns.nomDuPerso(nil) == "", "GUID inconnu, rien")
print("Négoce : perso du journal par GUID OK")
-- Dépôt d'une mise en vente que le jeu ne chiffre pas : lib.Depot, taux du dépôt (20 % pour 8 h, pas mesuré) × revente (Objet).
local OBJETS = { [3857] = { nom = "Charbon", prixRevente = 125 }, [2678] = { nom = "Epices douces", prixRevente = 1 } }
AC.remplir{ objets = OBJETS }
local n0 = #NegoceDB.ledger
C_AuctionHouse.PostCommodity(3857, 2, 10, 500)
assert(#NegoceDB.ledger == n0, "pas inscrite avant que le jeu ne la crée")
lf.fn(lf, "AUCTION_HOUSE_AUCTION_CREATED", 4242)
local posted = NegoceDB.ledger[#NegoceDB.ledger]
assert(posted.kind == "mise_hv" and posted.deposit == 250, "dépôt : 20 % de 125 × 10 (" .. tostring(posted.deposit) .. ")")
assert(posted.annonce == 4242, "la mise en vente porte l'identifiant de l'annonce créée (#65)")
-- Les trois durées de Forever (1 : 2 h, 2 : 8 h, 3 : 24 h), aux facteurs 0,5, 1 et 3 du dépôt de 8 h, comme l'ancien
-- DURATION_FACTOR ; une durée inconnue compte pour 8 h.
for _, cas in ipairs({ { 1, 125 }, { 3, 750 }, { 9, 250 } }) do
  C_AuctionHouse.PostCommodity(3857, cas[1], 10, 500)
  lf.fn(lf, "AUCTION_HOUSE_AUCTION_CREATED", 4300 + cas[1])
  local e = NegoceDB.ledger[#NegoceDB.ledger]
  assert(e.kind == "mise_hv" and e.deposit == cas[2], ("durée %d : dépôt %s"):format(cas[1], tostring(e.deposit)))
end
print("Négoce : dépôt du journal par la lib OK")
-- Mise en vente inscrite à sa création (#44) : refusée, abandonnée à la confirmation ou HV fermée, rien au Journal.
n0 = #NegoceDB.ledger
C_AuctionHouse.PostCommodity(3857, 2, 3, 500); lf.fn(lf, "AUCTION_HOUSE_POST_ERROR"); lf.fn(lf, "AUCTION_HOUSE_AUCTION_CREATED")
assert(#NegoceDB.ledger == n0, "refusée : rien")
C_AuctionHouse.PostCommodity(3857, 2, 4, 500); lf.fn(lf, "AUCTION_HOUSE_POST_WARNING") -- confirmation abandonnée…
C_AuctionHouse.PostCommodity(3857, 2, 5, 500); lf.fn(lf, "AUCTION_HOUSE_AUCTION_CREATED") -- … une autre pose la remplace
assert(#NegoceDB.ledger == n0 + 1 and NegoceDB.ledger[#NegoceDB.ledger].qty == 5, "seule la pose créée")
C_AuctionHouse.PostCommodity(3857, 2, 6, 500); lf.fn(lf, "AUCTION_HOUSE_CLOSED"); lf.fn(lf, "AUCTION_HOUSE_AUCTION_CREATED")
assert(#NegoceDB.ledger == n0 + 1, "HV fermée : oubliée")
-- Un PostItem de 3 objets : une annonce par objet, chacune inscrite avec son identifiant et sa part du dépôt (Negoce#155).
C_AuctionHouse.PostItem = noop
load("Ledger")
lf = nil
for _, fr in ipairs(frames2) do if fr.OWNED_AUCTIONS_UPDATED then lf = fr end end
n0 = #NegoceDB.ledger
C_AuctionHouse.PostItem(3857, 3, 3, nil, 900)
for i = 1, 3 do lf.fn(lf, "AUCTION_HOUSE_AUCTION_CREATED", 5000 + i) end
lf.fn(lf, "AUCTION_HOUSE_AUCTION_CREATED", 5004) -- une de trop : rien
assert(#NegoceDB.ledger == n0 + 3, "une mise en vente par objet")
for i = 1, 3 do
  local e = NegoceDB.ledger[n0 + i]
  assert(e.kind == "mise_hv" and e.qty == 1 and e.annonce == 5000 + i and e.deposit == 75 and e.money == -75 and e.terme, "objet " .. i)
end
print("Négoce : mise en vente inscrite à sa création OK")
-- Facture du courrier (#7) : elle confirme la vente de l'onglet HV ; or pris, l'argent du courrier passe à 0 et sa clé
-- change : relue, elle ne doit pas inscrire une deuxième vente à 0.
local mailMoney = 11986
GetInboxNumItems = function() return 1 end
GetInboxHeaderInfo = function() return nil, nil, "Hôtel des ventes", "Enchère réussie : Charbon (26)", mailMoney, 0, 29.5, 0 end
GetInboxInvoiceInfo = function() return "seller", "Charbon", "Acheteur", 12038, 0, 650, 602, nil, nil, nil, 26 end
lf.fn(lf, "MAIL_INBOX_UPDATE")
mailMoney = 0
lf.fn(lf, "MAIL_INBOX_UPDATE")
sales = {}
for _, e in ipairs(NegoceDB.ledger) do if e.kind == "vente_hv" then sales[#sales + 1] = e end end
assert(#sales == 1 and sales[1].mail and sales[1].money == 11986, "facture relue après prise de l'or : " .. #sales .. " vente(s)")
-- Une facture n'inscrit jamais de vente (Negoce#155) : sans vente connue de cette quantité, rien.
GetInboxHeaderInfo = function() return nil, nil, "Hôtel des ventes", "Enchère réussie : Charbon (3)", 1500, 0, 29.4, 0 end
GetInboxInvoiceInfo = function() return "seller", "Charbon", "Acheteur", 1500, 0, 75, 75, nil, nil, nil, 3 end
local nAvant = #NegoceDB.ledger
lf.fn(lf, "MAIL_INBOX_UPDATE")
assert(#NegoceDB.ledger == nAvant, "une facture n'ajoute jamais de vente")
-- Les doublons déjà inscrits (facture à 0, une vraie vente rapporte toujours quelque chose) sont purgés au chargement.
NegoceDB.ledger[#NegoceDB.ledger + 1] = { t = time(), kind = "vente_hv", name = "Charbon", qty = 26, money = 0, mail = true }
ns.onLoaded()
sales = {}
for _, e in ipairs(NegoceDB.ledger) do if e.kind == "vente_hv" then sales[#sales + 1] = e end end
assert(#sales == 1 and sales[1].money == 11986, "doublon à 0 purgé")
print("Négoce : facture relue après prise de l'or OK")
-- Courrier entre mes persos (Negoce#94). Reçu : un courrier de Durgan (relevé par le socle) avec or et objets, inscrit une
-- fois même relu ; une lettre d'un inconnu, rien. Envoyé : le rappel du socle (4e argument : la lettre) inscrit l'or sortant.
AC.remplir{ objets = OBJETS, personnages = { ["Player-1-0000D06A"] = { nom = "Durgan Bourselourde" } } }
GetInboxHeaderInfo = function() return nil, nil, "Durgan", "pour toi", 5000, 0, 29.5, 1 end
GetInboxInvoiceInfo = function() return nil end
GetInboxItem = function(_, a) if a == 1 then return "Cuir épais", 4304, 134, 20 end end
local n1 = #NegoceDB.ledger
lf.fn(lf, "MAIL_INBOX_UPDATE"); lf.fn(lf, "MAIL_INBOX_UPDATE")
local r = NegoceDB.ledger[#NegoceDB.ledger]
assert(#NegoceDB.ledger == n1 + 1 and r.kind == "courrier_recu" and r.money == 5000 and r.de == "Durgan", "courrier de Durgan : une ligne")
assert(r.objets[1].id == 4304 and r.objets[1].count == 20 and r.id == nil, "ses objets, sans id de ligne")
-- l'or pris avant les objets : relu à 0 or, toujours une seule ligne (relecture du #96)
GetInboxHeaderInfo = function() return nil, nil, "Durgan", "pour toi", 0, 0, 29.5, 1 end
lf.fn(lf, "MAIL_INBOX_UPDATE")
assert(#NegoceDB.ledger == n1 + 1, "or pris avant les objets : pas de deuxième ligne")
-- une lettre retournée (wasReturned) n'est pas un courrier reçu
GetInboxHeaderInfo = function() return nil, nil, "Durgan", "revenue", 300, 0, 27.5, 0, nil, true end
lf.fn(lf, "MAIL_INBOX_UPDATE")
assert(#NegoceDB.ledger == n1 + 1, "lettre retournée : rien")
-- Forever : l'expéditeur au nom complet (vu en jeu le 05/12, scénario lot-05-12-courrier)
GetInboxHeaderInfo = function() return nil, nil, "Durgan Bourselourde", "Résidu lumineux (20)", 100, 0, 29.9, 1 end
lf.fn(lf, "MAIL_INBOX_UPDATE")
assert(#NegoceDB.ledger == n1 + 2 and NegoceDB.ledger[#NegoceDB.ledger].de == "Durgan Bourselourde", "expéditeur au nom complet : reconnu")
n1 = n1 + 1
GetInboxHeaderInfo = function() return nil, nil, "Inconnu", "salut", 100, 0, 28.5, 0 end
lf.fn(lf, "MAIL_INBOX_UPDATE")
assert(#NegoceDB.ledger == n1 + 1, "courrier d'un joueur qui n'est pas à moi : rien")
for _, fn in ipairs(rappelsLettre) do fn("Player-1-0000FAE1", "Faelith", {}, { money = 100000, cod = 0, sujet = "or" }) end
local env = NegoceDB.ledger[#NegoceDB.ledger]
assert(env.kind == "courrier_envoye" and env.money == -100000 and env.dest == "Faelith" and env.pour == "Player-1-0000FAE1", "10 po envoyés")
local n2 = #NegoceDB.ledger
for _, fn in ipairs(rappelsLettre) do fn(nil, "Quelquun", {}, { money = 0, cod = 0, sujet = "texte" }) end
assert(#NegoceDB.ledger == n2, "lettre sans or ni objet : rien")
for _, fn in ipairs(rappelsLettre) do fn(nil, "Quelquun", { { id = 4304, count = 3 } }, { money = 0, cod = 0, sujet = "" }) end
assert(NegoceDB.ledger[#NegoceDB.ledger].kind == "courrier_envoye" and NegoceDB.ledger[#NegoceDB.ledger].money == 0, "objets seuls : inscrite")
local lignes, total = ns.ledgerSummary(nil)
for _, l in ipairs(lignes) do assert(not tostring(l.key):find("^Courrier"), "pas de ligne d'objet pour le courrier") end
print("Négoce : courrier envoyé et reçu entre mes persos OK")
-- Repris (#103) : une lettre à un de mes persos avec des objets d'un lot ouvert note leur valeur à l'unité, le moins cher du
-- scan net de la part de l'HV ; un objet hors lot, rien ; sans cours connu, rien (Lot.lua prendra le prix payé).
do
  NegoceDB.ledger = { { t = time(), who = MOI, kind = "achat_hv", id = 4304, qty = 10, money = -500, revente = 100, seance = 1 } }
  AC.remplir{ objets = OBJETS, cours = { [4304] = { min = 200, qty = 50 } } }
  local function envoyer(pour) for _, fn in ipairs(rappelsLettre) do fn(pour, "Faelith", { { id = 4304, count = 4 }, { id = 2589, count = 1 } }, { money = 0 }) end end
  envoyer("Player-1-0000FAE1")
  local e = NegoceDB.ledger[#NegoceDB.ledger]
  assert(e.kind == "courrier_envoye" and e.objets[1].valeur == 190 and e.objets[1].count == 4 and e.objets[2].valeur == nil, "valeur à l'unité notée")
  envoyer(nil)
  assert(NegoceDB.ledger[#NegoceDB.ledger].objets[1].valeur == nil, "à un autre que les miens : pas de repris")
  AC.remplir{ objets = OBJETS }
  envoyer("Player-1-0000FAE1")
  assert(NegoceDB.ledger[#NegoceDB.ledger].objets[1].valeur == nil, "sans cours : rien noté")
  NegoceDB.ledger = {}
end
print("Négoce : repris par courrier, valeur notée OK")
-- Achat HV d'un objet à l'unité : seul le courrier « Vente gagnée » le voit (0 or, l'objet joint, prix dans la facture).
GetInboxHeaderInfo = function() return nil, nil, "Hôtel des ventes", "Vente gagnée : Arc court lourd", 0, 0, 29.5, 1 end
GetInboxInvoiceInfo = function() return "buyer", "Arc court lourd", "Vendeur", 1500, 1500, 0, 0, nil, nil, nil, 1 end
lf.fn(lf, "MAIL_INBOX_UPDATE")
lf.fn(lf, "MAIL_INBOX_UPDATE")
local buys = {}
for _, e in ipairs(NegoceDB.ledger) do if e.kind == "achat_hv" and e.name == "Arc court lourd" then buys[#buys + 1] = e end end
assert(#buys == 1 and buys[1].money == -1500 and buys[1].mail, "achat à l'unité inscrit une fois par son courrier")
-- Trois courriers identiques (même objet à l'unité, même heure) : trois achats, et toujours trois une fois relus.
GetInboxNumItems = function() return 3 end
GetInboxHeaderInfo = function() return nil, nil, "Hôtel des ventes", "Vente gagnée : Carquois", 0, 0, 29.5, 1 end
GetInboxInvoiceInfo = function() return "buyer", "Carquois", "Vendeur", 3000, 3000, 0, 0, nil, nil, nil, 1 end
lf.fn(lf, "MAIL_INBOX_UPDATE")
lf.fn(lf, "MAIL_INBOX_UPDATE")
buys = {}
for _, e in ipairs(NegoceDB.ledger) do if e.kind == "achat_hv" and e.name == "Carquois" then buys[#buys + 1] = e end end
assert(#buys == 3, "courriers identiques : un achat chacun, " .. #buys)
GetInboxNumItems = function() return 1 end
-- Une lettre de retour de l'HV (expirée, annulée) n'inscrit rien (Negoce#156) : l'annulation l'est au geste, et le sort d'une
-- annonce expirée est tranché à la boîte ouverte par ce que le perso a en main (Lot.lireLaBoite), pas par une lettre.
AUCTION_EXPIRED_MAIL_SUBJECT = "Vente aux enchères expirée : %s"
GetInboxHeaderInfo = function() return nil, nil, "Hôtel des ventes", "Vente aux enchères expirée : Charbon (203)", 0, 0, 29.6, 1 end
GetInboxInvoiceInfo = function() return nil end
GetInboxItem = function() return "Charbon", 3857, nil, 20 end
local nRetours = #NegoceDB.ledger
lf.fn(lf, "MAIL_INBOX_UPDATE")
AUCTION_REMOVED_MAIL_SUBJECT = "Vente aux enchères annulée : %s"
GetInboxHeaderInfo = function() return nil, nil, "Hôtel des ventes", "Vente aux enchères annulée : Charbon", 0, 0, 29.5, 1 end
lf.fn(lf, "MAIL_INBOX_UPDATE")
assert(#NegoceDB.ledger == nRetours, "une lettre de retour n'inscrit rien")
GetInboxHeaderInfo = function() return nil, nil, "Hôtel des ventes", "Vente aux enchères expirée : Charbon", 0, 0, 29.6, 1 end
print("Négoce : annonce revenue inscrite OK")
-- Objet en lot : déjà inscrit à la confirmation d'achat, son courrier le confirme sans doublon.
NegoceDB.ledger[#NegoceDB.ledger + 1] = { t = time(), kind = "achat_hv", id = 3857, name = "Charbon", qty = 20, money = -900 }
GetInboxHeaderInfo = function() return nil, nil, "Hôtel des ventes", "Vente gagnée : Charbon", 0, 0, 29.4, 1 end
GetInboxInvoiceInfo = function() return "buyer", "Charbon", "Vendeur", 900, 900, 0, 0, nil, nil, nil, 20 end
lf.fn(lf, "MAIL_INBOX_UPDATE")
buys = {}
for _, e in ipairs(NegoceDB.ledger) do if e.kind == "achat_hv" and e.name == "Charbon" then buys[#buys + 1] = e end end
assert(#buys == 1 and buys[1].mail and buys[1].money == -900, "achat en lot confirmé, pas doublé : " .. #buys)
print("Négoce : achats HV par le courrier OK")

-- Achat HV au rappel du socle (#52) : marchandise puis objet à l'unité, inscrits à la confirmation, au prix du rappel.
-- (le Journal est chargé deux fois par ce fichier : seul le dernier rappel est le vivant)
local function achatSocle(id, qte, prix) rappelsAchat[#rappelsAchat](id, qte, prix, MOI) end
local function achats(id)
  local r = {}
  for _, e in ipairs(NegoceDB.ledger) do if e.kind == "achat_hv" and e.id == id then r[#r + 1] = e end end
  return r
end
achatSocle(4306, 10, 700)
buys = achats(4306)
assert(#buys == 1 and buys[1].qty == 10 and buys[1].money == -700 and buys[1].unit == 70 and buys[1].who == MOI and not buys[1].mail,
  "achat en lot inscrit au rappel du socle : " .. #buys)
achatSocle(2592, 1, 1500)
buys = achats(2592)
assert(#buys == 1 and buys[1].money == -1500 and buys[1].unit == 1500, "objet à l'unité inscrit au rappel du socle")
-- La facture « Vente gagnée » qui suit marque l'achat sans le doubler.
GetInboxNumItems = function() return 1 end
GetInboxHeaderInfo = function() return nil, nil, "Hôtel des ventes", "Vente gagnée : Drap de laine", 0, 0, 29.3, 1 end
GetInboxInvoiceInfo = function() return "buyer", "Drap de laine", "Vendeur", 1500, 1500, 0, 0, nil, nil, nil, 1 end
C_Item.GetItemNameByID = function(id) return id == 2592 and "Drap de laine" or nil end
for _, e in ipairs(NegoceDB.ledger) do if e.id == 2592 then e.name = "Drap de laine" end end
lf.fn(lf, "MAIL_INBOX_UPDATE")
buys = achats(2592)
assert(#buys == 1 and buys[1].mail, "facture : marque sans doubler, " .. #buys)
-- Devis puis ConfirmCommoditiesPurchase seul (échec : le socle ne compte rien) n'inscrit plus rien.
C_AuctionHouse.StartCommoditiesPurchase(3000)
lf.fn(lf, "COMMODITY_PRICE_UPDATED", 100, 500)
C_AuctionHouse.ConfirmCommoditiesPurchase(3000, 5)
assert(#achats(3000) == 0, "Confirm sans réussite : rien")
achatSocle(3001, 2, nil) -- devis manqué par le socle : rien ici, la facture l'inscrira
assert(#achats(3001) == 0, "rappel sans prix : rien")
print("Négoce : achats HV au rappel du socle OK")

-- Lots en cours (#56, calculés par Lot.lua depuis #100) : un achat confirmé pour un ordre d'achat de la séance porte sa
-- revente et son prix max ; les achats d'un même ordre forment un lot ; les ventes de l'objet qui suivent le consomment, le
-- plus ancien d'abord.
local LOT1, LOT2 = 7001, 7002
-- Les ordres d'achat viennent du barème et du scan (Ordres.lua, Negoce#113) : ordreAchat(id, qté, prix max, revente)
-- pose un barème et un scan dont le calcul rend cet ordre (le scan à 1 pc, autant que la quantité), et une séance commencée
-- il y a « depuis » secondes.
C_Item.GetItemMaxStackSizeByID = C_Item.GetItemMaxStackSizeByID or function() return 20 end -- par piles : pas « trop encombrant »
local function ordreAchat(id, q, pm, rv, depuis)
  NegoceDonnees = { bareme = { t = time(), regle = {}, [id] = { pm = pm, rv = rv, pd = q, d = q } } }
  AC.remplir{ cours = { [id] = { min = 1, qty = q, tiers = { { price = 1, qty = q } } } } }
  NegoceDB.marchand = NegoceDB.marchand or {}
  NegoceDB.marchand[MOI] = { actif = true, seance = time() - (depuis or 0) }
  NegoceDB.arrete = NegoceDB.arrete or { mise = 10000000, cote = 0, envoye = 0 } -- une mise pour acheter (par défaut : 0)
end
local function lot(id)
  local r = {}
  for _, l in ipairs((ns.calculerLots())) do
    if l.id == id and l.reste > 0 and l.who == MOI then l.paye = l.cout / l.achete; r[#r + 1] = l end
  end
  return r
end
local function vente(kind, id, q) ns.ledgerLog(kind, id, q, 100 * q) end
ordreAchat(LOT1, 40, 90, 130)
achatSocle(LOT1, 25, 2000)
local l = lot(LOT1)
assert(#l == 1 and l[1].achete == 25 and l[1].reste == 25 and l[1].revente == 130 and l[1].paye == 80 and l[1].t0, "premier achat : un lot")
assert(l[1].prixMax == 90, "le prix max de l'ordre, figé dans le lot")
achatSocle(LOT1, 10, 900)
l = lot(LOT1)
assert(#l == 1 and l[1].achete == 35 and l[1].reste == 35 and math.abs(l[1].paye - 2900 / 35) < 1e-9, "même ordre : même lot, grossi")
achatSocle(LOT2, 5, 500)
assert(#lot(LOT2) == 0, "objet sans ordre : pas de lot")
-- Le barème change pendant la séance (un /reload) : le lot garde le prix max et la revente du premier achat (#113).
local seance1 = NegoceDB.marchand[MOI].seance
NegoceDonnees.bareme[LOT1].pm, NegoceDonnees.bareme[LOT1].rv = 120, 170
achatSocle(LOT1, 2, 180)
l = lot(LOT1)
assert(#l == 1 and l[1].achete == 37 and l[1].revente == 130 and l[1].prixMax == 90, "même séance : un seul lot, figé")
assert(ns.ordreAchat(LOT1) == 130 and select(4, ns.ordreAchat(LOT1)) == 90, "l'ordre reprend le prix max et la revente du lot")
for _, e in ipairs(NegoceDB.ledger) do if e.id == LOT1 and e.kind == "achat_hv" then assert(e.seance == seance1, "l'achat porte la séance") end end
-- Deuxième séance, une autre revente : un deuxième lot du même objet.
ordreAchat(LOT1, 20, 95, 150, 60)
achatSocle(LOT1, 10, 950)
l = lot(LOT1)
assert(#l == 2 and l[1].revente == 130 and l[2].revente == 150 and l[2].reste == 10, "deux lots, deux reventes")
vente("vente_hv", LOT1, 32)
l = lot(LOT1)
assert(#l == 2 and l[1].reste == 5 and l[2].reste == 10, "la vente consomme le plus ancien d'abord")
vente("vente_marchand", LOT1, 8)
l = lot(LOT1)
assert(#l == 1 and l[1].revente == 150 and l[1].reste == 7, "tout vendu : fermé ; une vente au marchand consomme aussi")
vente("vente_hv", LOT1, 20)
assert(#lot(LOT1) == 0, "plus rien : aucun lot")
-- Le plancher d'un lot : sa revente.
local LOT3 = 7003
ordreAchat(LOT3, 20, 90, 130)
achatSocle(LOT3, 20, 1800)
ordreAchat(LOT3, 20, 95, 150, 60)
achatSocle(LOT3, 20, 1900)
local function aVendre(id)
  local r = {}
  for _, x in ipairs(ns.lotsAVendre()) do if x.id == id then r[#r + 1] = x end end
  return r
end
l = aVendre(LOT3)
assert(#l == 2 and l[1].plancher == 130 and l[2].plancher == 150 and l[1].reste == 20, "la revente")
-- Nos annonces déjà en vente (relevé de l'onglet Ventes) ôtées de ce qui reste à poser, le plus ancien lot d'abord.
NegoceDB.owned = { [UnitGUID("player")] = { t = 0, q = { [LOT3] = 25 } } }
l = aVendre(LOT3)
assert(l[1].reste == 0 and l[1].enVente == 20 and l[2].reste == 15 and l[2].enVente == 5, "en vente : pas reproposé")
NegoceDB.owned = nil
NegoceDB.marchand[MOI], NegoceDonnees = nil, nil
print("Négoce : lots en cours OK")

-- Le Journal oublie ses plus vieilles opérations en les reportant d'abord dans l'arrêté (#101) : mêmes lots, même compte.
do
  NegoceDB.ledger, NegoceDB.arrete = {
    { t = 100, who = MOI, kind = "achat_hv", id = LOT1, qty = 10, money = -500, revente = 100, seance = 1 },
    { t = 200, who = MOI, kind = "mise_hv", id = LOT1, qty = 10, money = -20 },
    { t = 300, who = MOI, kind = "vente_hv", id = LOT1, qty = 4, money = 400 },
  }, { mise = 10000, cote = 0, envoye = 0 }
  local l1, c1 = ns.calculerLots()
  NegoceDB.journalMax = 2
  ns.ledgerLog("vente_marchand", 9999, 1, 5)
  assert(#NegoceDB.ledger == 2 and NegoceDB.ledger[1].t == 300 and NegoceDB.arrete, "deux oubliées, reportées dans l'arrêté")
  local l2, c2 = ns.calculerLots()
  assert(#l2 == 1 and l2[1].reste == l1[1].reste and l2[1].resultat == l1[1].resultat and c2.mise == c1.mise + 5 and c2.engage == c1.engage,
    "le même lot, la même mise (plus la vente hors lot)")
  local txt = ns.texteCompte(c2)
  assert(txt:find("Dispo", 1, true) and txt:find("engagé", 1, true) and txt:find("de côté", 1, true), "le compte du mode marchand")
  assert(ns.texteCompte({ mise = -70, cote = 5, engage = 0, disponible = 0 }):find("Mise à zéro", 1, true), "mise à zéro")
  NegoceDB.ledger, NegoceDB.arrete, NegoceDB.journalMax = {}, nil, nil
  assert(ns.texteCompte(select(2, ns.calculerLots())):find("Bascule à faire", 1, true), "sans arrêté : la bascule à faire")
end
print("Négoce : le Journal reporte dans l'arrêté ce qu'il oublie OK")

-- Tout relevé passe par le socle : plus de UnitFactionGroup dans le code chargé (#27).
-- Le source d'un fichier de la TOC ; Donnees.lua (généré hors du jeu, #74) peut manquer : vide.
local function source(f) local h = io.open("Negoce/" .. f .. ".lua") return h and h:read("*a") or "" end
for f in io.open("Negoce/Negoce.toc"):read("*a"):gmatch("([%w_]+)%.lua") do
  assert(not source(f):find("UnitFactionGroup", 1, true), f .. ".lua lit UnitFactionGroup")
end
assert(not io.open("Negoce/Negoce.lua"):read("*a"):find("GetRealmName", 1, true), "Negoce.lua : appel direct au royaume")
print("Négoce : faction lue par le socle seulement OK")

-- Sacs et date : plus pris dans la base (LibCommune#20).
for f in io.open("Negoce/Negoce.toc"):read("*a"):gmatch("([%w_]+)%.lua") do
  local src = source(f)
  for _, nom in ipairs({ "containers", "isBag", "isBank", "now" }) do
    assert(not src:find("G%." .. nom .. "%f[^%w_]"), f .. ".lua lit encore " .. nom .. " dans la base")
  end
end
print("Négoce : sacs par le socle, plus par la base OK")

-- Les données relevées par les questions du socle seulement (ADR 0005, #98) : ni Lire, ni Souscrire, ni les anciens
-- assistants, ni les SavedVariables du socle.
for f in io.open("Negoce/Negoce.toc"):read("*a"):gmatch("([%w_]+)%.lua") do
  local src = source(f)
  for _, nom in ipairs({ ":Lire(", ".Lire(", "Souscrire", "PrixMarchands", "QuandReleve", "RetenirObjet", "MaisonHV",
    "AzerothCommuneDB", "AzerothCommuneItems", "AzerothCommuneMarket" }) do
    assert(not src:find(nom, 1, true), f .. ".lua nomme encore " .. nom)
  end
end
print("Négoce : données relevées par les questions du socle OK")

-- /ac export journal : la commande du socle trouve les exports déclarés par le Négoce (LibCommune#21).
local exporte = {}
local exporter = lib.Exporter
lib.Exporter = function(data, nom) exporte[#exporte + 1] = { data, nom } end
NegoceDB.ledger = NegoceDB.ledger or {}
SlashCmdList.AZEROTHCOMMUNE("export journal")
lib.Exporter = exporter
assert(exporte[1] and exporte[1][2] == "ac-journal" and exporte[1][1].operations == NegoceDB.ledger, "/ac export journal, image « ac-journal »")
print("Négoce : exports par /ac export OK")

-- Détection d'une fabrication (#16) : sort de la recette réussi, puis quantité faite → ledgerCraft avec les composants
-- de la recette de la base des recettes du socle (clé : le sort). (L'événement réel se vérifie en jeu.)
do
  local cf
  for _, fr in ipairs(frames2) do if fr.UNIT_SPELLCAST_SUCCEEDED then cf = fr end end
  local later
  local vraiAfter, vraiCraft = C_Timer.After, ns.ledgerCraft
  C_Timer.After = function(_, fn) later = fn end
  AC.remplir{ recettes = { [3307] = { output = 3575, reagents = { { id = 2772, qty = 2 }, { currency = 1, qty = 3 } } } } }
  local appel
  ns.ledgerCraft = function(id, qty, rg) appel = { id = id, qty = qty, rg = rg } end
  cf.fn(cf, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 3307)
  cf.fn(cf, "TRADE_SKILL_ITEM_CRAFTED_RESULT", { itemID = 3575, quantity = 2 })
  later()
  assert(appel and appel.id == 3575 and appel.qty == 2, "objet et quantité faite")
  assert(#appel.rg == 1 and appel.rg[1].id == 2772 and appel.rg[1].qty == 2, "composants de la recette, sans les monnaies")
  appel = nil
  cf.fn(cf, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 9999) -- pas une recette : rien
  cf.fn(cf, "UNIT_SPELLCAST_SUCCEEDED", "target", "cast", 3307) -- pas moi : rien
  assert(appel == nil, "ni sort inconnu ni autre unité")
  C_Timer.After, ns.ledgerCraft = vraiAfter, vraiCraft
  AC.verifier() -- la base des recettes, en lecture seule, n'a pas bougé
  print("Négoce : détection d'une fabrication OK")
end
