-- Tests d'intégration dans wow-ui-sim (tools/sim.sh test Negoce) : le Négoce chargé avec le socle Azeroth Commune dans
-- l'interface Forever simulée.
test("le Négoce se charge avec le socle", function()
    assertNotNil(AzerothCommune)
    assertType("table", NegoceDB)
    assertType("table", NegoceDB.sort)
end)

test("/negoce existe", function()
    assertEquals("/negoce", SLASH_NEGOCE1)
    assertType("function", SlashCmdList.NEGOCE)
end)

test("outils et exports du Négoce déclarés au socle", function()
    local lib = AzerothCommune
    local moi
    for _, r in ipairs(lib.regroupes) do if r.nom == "Négoce" then moi = r end end
    assertEquals(1, #moi.outils)
    assertEquals("Journal", moi.outils[1].libelle)
end)

test("exports du Négoce déclarés au socle : /ac export les liste", function()
    local dits, vraiPrint = {}, print
    print = function(...) dits[#dits + 1] = table.concat({ ... }, " ") end
    local ok, err = pcall(SlashCmdList.AZEROTHCOMMUNE, "export")
    print = vraiPrint
    assertTrue(ok, tostring(err))
    local tout = table.concat(dits, "\n")
    assertTrue(tout:find("journal", 1, true) ~= nil, "clé journal : " .. tout)
    assertTrue(tout:find("mecreant", 1, true) == nil, "plus de clé mecreant : " .. tout)
end)

test("Mécréant et Alertes HV retirés : ni fenêtre ni commande", function()
    for _, cmd in ipairs({ "mecreant", "opportunites", "alertes", "absents" }) do SlashCmdList.NEGOCE(cmd) end
    assertNil(NegoceFlipFrame)
    assertNil(NegoceAlertFrame)
end)

test("Journal : une opération sous le GUID du perso et une d'avant (ancien texte) s'affichent", function()
    local l = NegoceDB.ledger or {}
    NegoceDB.ledger = l
    local n = #l
    l[n + 1] = { t = time(), who = UnitGUID("player"), kind = "achat_marchand", id = 2589, qty = 1, money = -10 }
    l[n + 2] = { t = time(), who = "Ancien Perso-Royaume", kind = "achat_marchand", id = 2589, qty = 1, money = -10 }
    SlashCmdList.NEGOCE("journal")
    assertTrue(NegoceLedgerFrame:IsShown())
    SlashCmdList.NEGOCE("journal")
    l[n + 2], l[n + 1] = nil, nil
    assertEquals("Player-", UnitGUID("player"):sub(1, 7))
end)
