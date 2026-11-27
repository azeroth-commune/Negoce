-- Mode marchand dans wow-ui-sim (tools/sim.sh test Negoce), par la fenêtre seulement (Negoce#41, #42) : le simulateur
-- ouvre l'HV du jeu sur AUCTION_HOUSE_SHOW et la ferme sur AUCTION_HOUSE_CLOSED.
local function hv(ouverte) FireEvent(ouverte and "AUCTION_HOUSE_SHOW" or "AUCTION_HOUSE_CLOSED") end
local function visible() return NegoceMarchandFrame ~= nil and NegoceMarchandFrame:IsShown() end

-- Ce que dit le chat pendant fn().
local function dits(fn)
    local t, vrai = {}, print
    print = function(...) t[#t + 1] = table.concat({ ... }, " ") end
    local ok, err = pcall(fn)
    print = vrai
    assertTrue(ok, tostring(err))
    return table.concat(t, "\n")
end

-- Le mode marchand sur ce perso (on) ou pas, quel que soit l'état de départ : /negoce marchand dit l'état.
local function mode(on)
    local d = dits(function() SlashCmdList.NEGOCE("marchand") end)
    if (d:find("marchand activé", 1, true) ~= nil) ~= on then d = dits(function() SlashCmdList.NEGOCE("marchand") end) end
    return d
end

-- « Coller la séance », la ligne dans le champ, Accepter ; renvoie ce que dit le chat.
local function coller(ligne)
    return dits(function()
        NegoceMarchandFrame.coller:Click()
        local d = StaticPopup_FindVisible("NEGOCE_COLLER")
        assertNotNil(d, "le champ de collage s'ouvre")
        local box = d.GetEditBox and d:GetEditBox() or d.editBox
        box:SetText(ligne)
        StaticPopup_OnClick(d, 1)
    end)
end

-- Les lignes d'ordre montrées, dans l'ordre.
local function lignes()
    local t = {}
    for _, l in ipairs(NegoceMarchandFrame.lignes) do if l:IsShown() then t[#t + 1] = l end end
    return t
end

test("sans mode marchand, ouvrir l'HV n'ouvre rien", function()
    mode(false)
    hv(true)
    assertTrue(AuctionHouseFrame:IsShown(), "l'HV du jeu est ouverte")
    assertTrue(not visible(), "pas de fenêtre du mode marchand")
    hv(false)
end)

test("/negoce marchand : la fenêtre s'ouvre avec l'HV, à sa droite ; retapée, elle n'y est plus", function()
    local d = mode(true)
    assertTrue(d:find("perso de négoce", 1, true) ~= nil, d)
    hv(true)
    assertTrue(visible(), "ouverte avec l'HV")
    assertEquals(math.floor(AuctionHouseFrame:GetRight() + 0.5), math.floor(NegoceMarchandFrame:GetLeft() + 0.5) - 4)
    hv(false)
    assertTrue(not visible(), "fermée avec l'HV")
    d = mode(false)
    assertTrue(d:find("désactivé", 1, true) ~= nil, d)
    hv(true)
    assertTrue(not visible(), "plus de fenêtre")
    mode(true) -- HV ouverte : elle apparaît tout de suite
    assertTrue(visible(), "le mode activé HV ouverte la montre")
    mode(false)
    assertTrue(not visible(), "le mode retiré HV ouverte la cache")
    hv(false)
end)

test("la case des options règle le même mode", function()
    mode(false)
    assertNotNil(NegoceCaseMarchand, "case sur la page Négoce des options")
    assertTrue(not NegoceCaseMarchand:GetChecked())
    NegoceCaseMarchand:Click()
    hv(true)
    assertTrue(visible(), "case cochée : la fenêtre s'ouvre à l'HV")
    hv(false)
    mode(false)
    assertTrue(not NegoceCaseMarchand:GetChecked(), "/negoce marchand décoche la case")
end)

test("une ligne collée : une ligne par ordre ; une ligne invalide est refusée, la liste gardée", function()
    mode(true)
    hv(true)
    coller("NEGOCE1 V=2589:20:150,2592:5:30000")
    local l = lignes()
    assertEquals(2, #l)
    assertEquals(2589, l[1].id)
    assertEquals("20", l[1].qte:GetText())
    assertEquals(AzerothCommune.ArgentCourt(150), l[1].plancher:GetText())
    assertEquals(2592, l[2].id)
    for _, mauvaise in ipairs({ "NEGOCE0 V=2589:1:1", "n'importe quoi", "NEGOCE1 V=2589:0:150", "NEGOCE1 V=2589:3" }) do
        local d = coller(mauvaise)
        assertTrue(d:find("refusée", 1, true) ~= nil, mauvaise .. " → " .. d)
        assertEquals(2, #lignes(), "liste gardée après " .. mauvaise)
    end
    hv(false)
    hv(true)
    assertEquals(2, #lignes(), "la liste reste d'une ouverture à l'autre")
    coller("NEGOCE1 V=2771:7:90")
    assertEquals(1, #lignes(), "une nouvelle ligne remplace la liste")
    hv(false)
    mode(false)
end)

test("⚙ → Vider la liste", function()
    mode(true)
    hv(true)
    coller("NEGOCE1 V=2589:20:150")
    assertEquals(1, #lignes())
    local dd = NegoceMarchandFrame.reglage
    dd:GenerateMenu()
    local vider
    for _, e in dd:GetMenuDescription():EnumerateElementDescriptions() do
        if MenuUtil.GetElementText(e) == "Vider la liste" then vider = e end
    end
    assertNotNil(vider, "« Vider la liste » dans le menu ⚙")
    dd:Pick(vider, MenuInputContext.MouseButton, "LeftButton")
    assertEquals(0, #lignes())
    assertTrue(NegoceMarchandFrame.vide:IsShown(), "le texte de la liste vide")
    hv(false)
    mode(false)
end)
