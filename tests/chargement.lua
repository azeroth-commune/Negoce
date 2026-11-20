-- Tests d'intégration dans wow-ui-sim (tools/sim.sh test Negoce) : le Négoce chargé avec GameData dans l'interface
-- Forever simulée (le WTF de session du simulateur ne contient pas nos SavedVariables : la migration n'y voit que du vide, elle est testée dans check.lua).
test("le Négoce se charge avec GameData", function()
    assertNotNil(GameDataAPI)
    assertType("table", NegoceDB)
    assertType("table", NegoceDB.sort)
end)

test("/negoce existe", function()
    assertEquals("/negoce", SLASH_NEGOCE1)
    assertType("function", SlashCmdList.NEGOCE)
end)

test("journal et réglages repris de GameDataDB", function()
    for _, k in ipairs({ "ledger", "ledger_sold", "ledger_seen", "flip_reserve", "flip_absent", "alerts_off" }) do
        assertNil(GameDataDB[k])
    end
    print("journal du Négoce : " .. #(NegoceDB.ledger or {}) .. " opération(s)")
end)

test("outils du Négoce dans le hub de GameData, exports dans son registre", function()
    local labels = {}
    for _, t in ipairs(GameDataAPI.hubTools) do labels[t[1]] = true end
    assertTrue(labels["Mécréant"] and labels["Journal"] and labels["Alertes HV"])
    assertType("function", GameDataAPI.exports.journal)
    assertType("function", GameDataAPI.exports.mecreant)
end)

test("Mécréant, Journal et Alertes HV s'ouvrent", function()
    for _, cmd in ipairs({ "mecreant", "journal", "opportunites" }) do SlashCmdList.NEGOCE(cmd) end
    assertTrue(NegoceFlipFrame:IsShown())
    assertTrue(NegoceLedgerFrame:IsShown())
    assertTrue(NegoceAlertFrame:IsShown())
    for _, cmd in ipairs({ "mecreant", "journal", "opportunites" }) do SlashCmdList.NEGOCE(cmd) end
end)

test("Mécréant calcule par lib:Lire, avec les vrais accesseurs de GameData (export mecreant)", function()
    local out = GameDataAPI.exports.mecreant()
    assertType("table", out.deals)
    print("Mécréant : " .. #out.deals .. " affaire(s) dans le simulateur")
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
