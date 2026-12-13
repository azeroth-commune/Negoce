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

-- La clé du barème (Negoce#122) : un champ des options, gardé dans NegoceDB, jamais réaffiché, l'état à côté.
test("Clé du barème : saisie gardée pour le compte, masquée, l'état à côté du champ", function()
    local e, avant, etat = NegoceCleBareme, NegoceDB.cleBareme, NegoceDonnees_Etat
    assertNotNil(e, "champ sur la page Négoce des options")
    NegoceDB.cleBareme, NegoceDonnees_Etat = nil, nil
    e:GetScript("OnShow")(e)
    assertEquals("absente", e.etat:GetText())
    e:SetText("pas une clé")
    e:GetScript("OnEnterPressed")(e)
    assertEquals(nil, NegoceDB.cleBareme)
    assertEquals("64 caractères (0-9, a-f) attendus", e.etat:GetText())
    e:SetText(" " .. ("AB12"):rep(16) .. " ")
    e:GetScript("OnEnterPressed")(e)
    e:GetScript("OnEditFocusLost")(e)
    assertEquals(("ab12"):rep(16), NegoceDB.cleBareme)
    assertEquals("…ab12", e:GetText())
    assertEquals("gardée : /reload pour que l'exécutable la voie", e.etat:GetText())
    NegoceDB.cleBareme, NegoceDonnees_Etat = avant, etat
end)

-- Sous la clé, l'adresse de l'exécutable, à copier : une frappe la remet telle quelle (Negoce#118).
test("Lien de l'exécutable : sous la clé, lecture seule", function()
    local l = NegoceLienExecutable
    assertNotNil(l, "champ sur la page Négoce des options")
    assertEquals("github.com/azeroth-commune/Negoce/releases", l:GetText())
    l:GetScript("OnTextChanged")(l, true)
    assertEquals("github.com/azeroth-commune/Negoce/releases", l:GetText())
end)

-- Un autre joueur n'a pas Donnees.lua (écrit par l'atelier de l'auteur seulement) : le barème de Negoce_Donnees seul suffit (#117).
-- Le chargement est rejoué ici sans NegoceDonnees ; avec le bouchon de Negoce_Donnees dans les racines, c'est aussi le vrai.
test("sans Donnees.lua, seulement Negoce_Donnees : l'onglet Acheter se remplit, aucune erreur (#117)", function()
    local donnees, bareme, arrete, g = NegoceDonnees, NegoceDonnees_Bareme, NegoceDB.arrete, UnitGUID("player")
    NegoceDB.marchand = NegoceDB.marchand or {}
    local avant = NegoceDB.marchand[g]
    local ok, err = pcall(function()
        NegoceDonnees, NegoceDonnees_Bareme = nil, { t = time(), regle = {}, [2589] = { pm = 90, rv = 1800, pd = 5, d = 5 } }
        FireEvent("ADDON_LOADED", "Negoce")
        assertEquals(nil, NegoceDonnees.plafond, "rien de Donnees.lua")
        NegoceDB.arrete = { mise = 10000000, cote = 0, envoye = 0 }
        AzerothCommuneTest.remplir{ cours = { [2589] = { min = 1, qty = 5, tiers = { { price = 1, qty = 5 } } } } }
        NegoceDB.marchand[g] = { actif = true }
        FireEvent("AUCTION_HOUSE_SHOW")
        local f, vu = NegoceMarchandFrame, false
        assertTrue(f.vueVendre:IsShown(), "l'HV s'ouvre sur Vendre")
        f.Tabs[1]:Click()
        for _, l in ipairs(f.lignes) do if l:IsShown() and l.id == 2589 then vu = true end end
        assertTrue(vu, "l'ordre d'achat du barème")
        f.majEntete()
        assertEquals("Barème 0 min", f.boutonBareme:GetText())
    end)
    FireEvent("AUCTION_HOUSE_CLOSED")
    NegoceDonnees, NegoceDonnees_Bareme, NegoceDB.arrete, NegoceDB.marchand[g] = donnees, bareme, arrete, avant
    assertEquals("ok", ok and "ok" or tostring(err))
end)
