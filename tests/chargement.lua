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

test("sacs lus par la lib, plus par GameData (LibCommune#20)", function()
    local lib = LibStub("LibCommune-1.0")
    assertNil(GameDataAPI.containers)
    assertNil(GameDataAPI.isBag)
    assertType("table", lib.Conteneurs(lib.EstSac))
end)
