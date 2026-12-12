-- Le barème lu depuis l'add-on Negoce_Donnees (Negoce#116), écrit hors du jeu par l'exécutable du dossier client/.
-- Avec un Negoce_Donnees bouchonné dans les racines du simulateur (NegoceDonnees_Bareme = { t = …, [2589] = { pm = … } }),
-- le vrai chargement : Negoce_Donnees avant Négoce (OptionalDeps), puis lu à son ADDON_LOADED.
test("Negoce_Donnees chargé : le Négoce lit son barème", function()
    if not NegoceDonnees_Bareme then return end -- pas de Negoce_Donnees dans ces racines : le test suivant couvre la lecture
    assertEquals(NegoceDonnees_Bareme, NegoceDonnees.bareme)
end)

test("le barème de Negoce_Donnees remplace celui de Donnees.lua", function()
    local donnees, bareme = NegoceDonnees, NegoceDonnees_Bareme
    NegoceDonnees, NegoceDonnees_Bareme = { bareme = { t = 1 } }, { t = 2, [2589] = { pm = 824 } }
    FireEvent("ADDON_LOADED", "Negoce")
    local lu = NegoceDonnees.bareme
    NegoceDonnees, NegoceDonnees_Bareme = donnees, bareme
    assertEquals(2, lu.t)
    assertEquals(824, lu[2589].pm)
end)
