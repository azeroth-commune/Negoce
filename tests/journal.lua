-- Journal dans wow-ui-sim (tools/sim.sh test Negoce) : la fenêtre s'ouvre, un clic sur un objet montre son tracé.
local function outil(libelle)
    for _, r in ipairs(AzerothCommune.regroupes) do
        if r.nom == "Négoce" then for _, t in ipairs(r.outils) do if t.libelle == libelle then return t end end end
    end
end

local function ligneCliquable(f)
    for _, c in ipairs({ f:GetChildren() }) do
        if c.item and c:GetScript("OnMouseUp") then return c end
        local r = ligneCliquable(c)
        if r then return r end
    end
end

test("Journal : clic sur un objet → son tracé, sur tout l'historique", function()
    local garde = NegoceDB.ledger
    NegoceDB.ledger = {
        { t = time() - 10 * 86400, kind = "achat_marchand", id = 2589, qty = 4, money = -400 },
        { t = time() - 10 * 86400, kind = "mise_hv", id = 2589, qty = 4, money = -40, deposit = 40 },
        { t = time() - 2 * 86400, kind = "vente_hv", id = 2589, qty = 4, money = 990, deposit = 40 },
    }
    outil("Journal").ouvrir()
    local f = NegoceLedgerFrame
    assertTrue(f:IsShown())
    local ligne = ligneCliquable(f)
    assertNotNil(ligne)
    ligne:GetScript("OnMouseUp")(ligne, "LeftButton")
    local texte = f.status:GetText()
    print("tracé : " .. texte)
    assertTrue(texte:find("tout l'historique", 1, true) ~= nil)
    assertTrue(texte:find("1 mise(s) en vente pour 1 vente(s)", 1, true) ~= nil)
    f:Hide()
    NegoceDB.ledger = garde
end)

test("Journal : une fabrication s'affiche, son coût de revient au tracé", function()
    local garde = NegoceDB.ledger
    NegoceDB.ledger = {
        { t = time(), kind = "consommation", id = 2770, qty = 20, money = 200, own = 20, ownValue = 200, craft = 2840 },
        { t = time(), kind = "fabrication", id = 2840, qty = 10, money = -200, unit = 20 },
    }
    local f = NegoceLedgerFrame
    if f:IsShown() then f:Hide() end
    outil("Journal").ouvrir()
    local ligne = ligneCliquable(f)
    assertNotNil(ligne)
    ligne:GetScript("OnMouseUp")(ligne, "LeftButton")
    local texte = f.status:GetText()
    print("tracé : " .. texte)
    assertTrue(texte:find("tout l'historique", 1, true) ~= nil)
    f:Hide()
    NegoceDB.ledger = garde
end)

-- En-tête « Objet » du tableau montré, et nombre de lignes montrées (#37).
local function enTeteObjet(f)
    for _, c in ipairs({ f:GetChildren() }) do
        if type(c.text) == "table" and c.text.GetText and c:IsVisible() and c.text:GetText() == "Objet" then return c end
        local r = enTeteObjet(c)
        if r then return r end
    end
end
local function lignesMontrees(f, n)
    n = n or 0
    for _, c in ipairs({ f:GetChildren() }) do
        if c.item and c:IsVisible() then n = n + 1 end
        n = lignesMontrees(c, n)
    end
    return n
end

-- Asynchrone : le jeu (et le simulateur) signale un changement de taille (OnSizeChanged) à l'image suivante.
async_test("Journal agrandi : la colonne Objet s'élargit, plus de lignes (#37)", function(done)
    local garde = NegoceDB.ledger
    NegoceDB.ledger = {}
    for i = 1, 60 do NegoceDB.ledger[i] = { t = time() - i * 60, kind = "achat_marchand", id = 2589 + i, qty = 1, money = -10 } end
    local f = NegoceLedgerFrame
    if f:IsShown() then f:Hide() end
    outil("Journal").ouvrir()
    f.vues.Tabs[2]:Click() -- Opérations : une ligne par opération
    local w, h = f:GetSize()
    local larg, n = enTeteObjet(f):GetWidth(), lignesMontrees(f)
    f:SetSize(w + 200, h + 200)
    C_Timer.After(0.05, function()
        local larg2, n2 = enTeteObjet(f):GetWidth(), lignesMontrees(f)
        f:SetSize(w, h)
        f:Hide()
        NegoceDB.ledger = garde
        done(function()
            print(("Objet %d → %d px, %d → %d lignes"):format(larg, larg2, n, n2))
            assertEquals(math.floor(larg + 200 + 0.5), math.floor(larg2 + 0.5), "la colonne Objet prend la largeur gagnée")
            assertTrue(n2 >= n + 8, "plus haute : plus de lignes")
        end)
    end)
end)
