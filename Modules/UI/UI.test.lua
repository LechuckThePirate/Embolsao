dofile("setupTests.lua")

describe("UI", function()
    local ns, UI

    before_each(function()
        TestUtils.resetEnvironment()
        TestUtils.addItem(10, { name = "Sword", quality = 3, classID = 2, subClassID = 7, equipLoc = "INVTYPE_WEAPON" })
        TestUtils.addItem(20, { name = "Rag", quality = 0, classID = 15, subClassID = 0 })
        TestUtils.setBag(0, 16, {
            [1] = { itemID = 10 },
            [2] = { itemID = 20, stackCount = 3 },
            [3] = { itemID = 20, stackCount = 2, isNew = true },
        })
        ns = TestUtils.startAddon()
        UI = ns.UI
        ns:ScanBags()
    end)

    it("builds both windows at load", function()
        assert.is_not_nil(UI.bagsWindow)
        assert.is_not_nil(UI.bankWindow)
    end)

    it("opens the bags and lays out the items without errors", function()
        assert.has_no.errors(function()
            UI.bagsWindow.OpenDirect()
            UI:BuildTabs()
            UI:Refresh()
        end)
        assert.is_true(UI.bagsWindow.IsShown())
        -- One item button per entry got its icon.
        local textured = 0
        for _, frame in ipairs(TestUtils.state.frames) do
            if frame.__frameType == "ItemButton" and frame.__texture then textured = textured + 1 end
        end
        assert.is_true(textured >= 2, "item buttons drawn: " .. textured)
    end)

    it("lays out every sort mode, grouped and not", function()
        UI.bagsWindow.OpenDirect()
        for _, mode in ipairs(UI:GetSortModes()) do
            UI:SetTabSort("ALL", mode.id, true)
            UI:SetTabGrouping("ALL", true, true)
            assert.has_no.errors(function() UI:Refresh() end, mode.id)
            UI:SetTabGrouping("ALL", false, false)
            assert.has_no.errors(function() UI:Refresh() end, mode.id)
        end
    end)

    it("lays out a gearset tab", function()
        ns.Filters:CreateCustomTab({ name = "Set", tabType = "gearset", forcedItemIDs = { [10] = true, [99] = true } })
        UI.bagsWindow.OpenDirect()
        assert.has_no.errors(function() UI:BuildTabs() end)
    end)

    it("the tab-editor accessors go through Layout", function()
        UI:SetTabSort("t1", "NAME", false)
        assert.are.same({ "NAME", false }, { UI:GetTabSort("t1") })
        UI:SetTabPinnedGroups("t1", false, false, true)
        assert.are.same({ false, false, true }, { UI:GetTabPinnedGroups("t1") })
    end)

    describe("right-click on an item", function()
        local function itemButton(itemID)
            UI.bagsWindow.OpenDirect()
            UI:Refresh()
            for _, frame in ipairs(TestUtils.state.frames) do
                if frame.__frameType == "ItemButton" and frame.itemID == itemID and frame:IsShown() then return frame end
            end
        end

        local function rightClick(button)
            TestUtils.state.lastMenu = nil
            button.__scripts.OnClick(button, "RightButton")
        end

        it("opens the item actions menu when it would do nothing else", function()
            rightClick(itemButton(20))
            assert.is_not_nil(TestUtils.state.lastMenu)
        end)

        it("leaves it to the vendor, the bank and the mail when one is open", function()
            _G.MerchantFrame = { IsShown = function() return true end }
            rightClick(itemButton(20))
            assert.is_nil(TestUtils.state.lastMenu)
            _G.MerchantFrame = nil

            ns.AtBank = true
            rightClick(itemButton(20))
            assert.is_nil(TestUtils.state.lastMenu)
        end)
    end)

    it("the window is top-level: it comes above the other addons' windows when shown or clicked", function()
        UI.bagsWindow.OpenDirect()
        assert.is_true(_G.EmbolsaoWindowFrame.__toplevel)
    end)

    it("the eye button toggles showing hidden items", function()
        assert.is_falsy(ns.ShowHiddenItems)
        UI.ToggleShowHidden()
        assert.is_true(ns.ShowHiddenItems)
        UI.ToggleShowHidden()
        assert.is_false(ns.ShowHiddenItems)
    end)

    describe("the Clean Up Bags button", function()
        local function SortButton()
            UI.bagsWindow.OpenDirect()
            local button = _G.EmbolsaoBagsPane.sortButton
            if button then
                button.SetEnabled = function(self, on) self.__enabled = on end
            end
            return button
        end

        it("isn't there on a client that can't sort", function()
            C_Container.SortBags = nil
            _G.SortBags = nil
            assert.is_nil(SortButton())
        end)

        it("sorts the real bags", function()
            local sorted = 0
            C_Container.SortBags = function() sorted = sorted + 1 end
            local button = SortButton()
            button.__scripts.OnClick(button, "LeftButton")
            assert.are.equal(1, sorted)
        end)

        it("is off while another character's bags are on show", function()
            C_Container.SortBags = function() end
            EmbolsaoDB.characterItems = {
                ["Alt-TestRealm"] = { name = "Alt", class = "MAGE", time = 1,
                    bagsSnapshot = { bagIDs = { 0 }, bags = { [0] = { n = 1, slots = {} } } } },
            }
            local button = SortButton()
            UI:Refresh()
            assert.is_true(button.__enabled)
            UI.ViewCharacter("Alt-TestRealm")
            UI:Refresh()
            assert.is_false(button.__enabled)
        end)
    end)

    it("disabling saves the choice and closes the windows", function()
        UI.bagsWindow.OpenDirect()
        UI:SetDisabled(true)
        assert.is_true(ns.db.disabled)
        UI:SetDisabled(false)
        assert.is_false(ns.db.disabled)
    end)

    describe("in combat", function()
        local function FindItemButton(itemID)
            for _, frame in ipairs(TestUtils.state.frames) do
                if frame.__frameType == "ItemButton" and frame.itemID == itemID and frame:IsShown() then
                    return frame
                end
            end
        end

        after_each(function()
            _G.InCombatLockdown = function() return false end
        end)

        it("brings the closed bags up to date as combat starts, so the bags key opens them current", function()
            UI.bagsWindow.OpenDirect()
            UI.GetHost():Hide()
            assert.is_false(UI.bagsWindow.IsShown())

            TestUtils.addItem(30, { name = "Potion", quality = 1, classID = 0, subClassID = 1 })
            TestUtils.setBag(0, 16, {
                [1] = { itemID = 10 },
                [2] = { itemID = 20, stackCount = 3 },
                [3] = { itemID = 20, stackCount = 2 },
                [4] = { itemID = 30 },
            })
            TestUtils.fireEvent("PLAYER_REGEN_DISABLED")

            local potion = FindItemButton(30)
            assert.is_not_nil(potion, "the potion got a button while the bags were closed")
            assert.are.equal("/use 0 4", potion.UseOverlay:GetAttribute("macrotext2"))
        end)

        it("closing the window leaves a protected stack popout to combat's end", function()
            UI.bagsWindow.OpenDirect()
            UI.bagsWindow.ToggleStackExpansion(20)
            local popout = _G.EmbolsaoBagsStackPopoutFrame
            assert.is_true(popout:IsShown())

            -- The game refuses to hide it from addon code in combat.
            popout.IsProtected = function() return true end
            local realHide = popout.Hide
            popout.Hide = function(self)
                assert(not InCombatLockdown(), "popout hidden in combat")
                realHide(self)
            end
            _G.InCombatLockdown = function() return true end

            assert.has_no.errors(function() UI.bagsWindow.ToggleStackExpansion(nil) end)
            assert.is_true(popout:IsShown())
            -- Nor is it opened again meanwhile.
            UI.bagsWindow.ToggleStackExpansion(20)
            assert.is_nil(UI.bagsWindow.stackPopoutItemID)

            _G.InCombatLockdown = function() return false end
            TestUtils.fireEvent("PLAYER_REGEN_ENABLED")
            assert.is_false(popout:IsShown())
        end)

        it("closing the bags in combat with the popout already closed doesn't touch it", function()
            UI.bagsWindow.OpenDirect()
            UI.bagsWindow.ToggleStackExpansion(20)
            UI.bagsWindow.ToggleStackExpansion(nil)
            local popout = _G.EmbolsaoBagsStackPopoutFrame
            popout.IsProtected = function() return true end
            popout.Hide = function() error("popout hidden in combat") end
            _G.InCombatLockdown = function() return true end

            -- (The pane's OnHide is what the secure bags key ends up running.)
            assert.has_no.errors(function() UI.bagsWindow.GetFrame():Hide() end)
        end)
    end)

    describe("offline bank", function()
        it("has nothing to show before any visit to a banker", function()
            assert.is_nil(UI.GetOfflineStartView())
        end)

        it("opens on the personal bank, or the Warband one if that's all there is", function()
            ns:SaveBankSnapshot("WARBAND", { 12 }, {})
            assert.are.equal("WARBAND", UI.GetOfflineStartView())
            ns:SaveBankSnapshot("PERSONAL", { 6 }, {})
            assert.are.equal("PERSONAL", UI.GetOfflineStartView())
        end)

        it("toggles the saved copy on and off", function()
            ns:SaveBankSnapshot("PERSONAL", { 6 }, { [6] = { n = 4, slots = { [1] = { i = 10, c = 1 } } } })
            UI.ToggleOfflineBank()
            assert.is_true(ns.BankOffline)
            assert.are.equal(1, ns.BankVirtualInventory[10].count)
            UI.ToggleOfflineBank()
            assert.is_false(ns.BankOffline)
        end)

        it("turning Offline Bank off drops the saved copies", function()
            ns:SaveBankSnapshot("PERSONAL", { 6 }, {})
            ns:SaveBankSnapshot("WARBAND", { 12 }, {})
            ns.db.offlineBank = false
            UI:RefreshOfflineBank()
            assert.is_nil(EmbolsaoCharDB.bankSnapshot)
            assert.is_nil(EmbolsaoDB.warbandBankSnapshot)
        end)
    end)

    describe("at the banker", function()
        it("opening and closing the bank tracks where the player is", function()
            TestUtils.fireEvent("BANKFRAME_OPENED")
            assert.is_true(ns.AtBank)
            TestUtils.fireEvent("BANKFRAME_CLOSED")
            assert.is_false(ns.AtBank)
            assert.are.equal("PERSONAL", ns.BankViewMode)
        end)

        it("a banker ends the offline view", function()
            ns:SaveBankSnapshot("PERSONAL", { 6 }, {})
            UI.ToggleOfflineBank()
            TestUtils.fireEvent("BANKFRAME_OPENED")
            assert.is_false(ns.BankOffline)
        end)

        it("offers no deposit-all away from a retail banker", function()
            assert.is_nil(UI.GetDepositBankType())
        end)

        -- Opening the purchase popup from our own click handler taints its
        -- data table and C_Bank.PurchaseBankTab then rejects it, so on the
        -- modern bank the button runs Blizzard's handler (from its template)
        -- and only tells it which bank to buy for.
        it("buys a modern bank tab through Blizzard's own click handler", function()
            TestUtils.resetEnvironment()
            Enum.BankType = { Character = 0, Account = 2 }
            _G.C_Bank = {
                FetchPurchasedBankTabIDs = function() return {} end,
                FetchNextPurchasableBankTabData = function() return { tabCost = 100, canAfford = true } end,
            }
            ns = TestUtils.startAddon()
            UI = ns.UI
            ns.AtBank = true
            ns.BankViewMode = "WARBAND"

            UI.bankWindow.OpenDirect()
            UI.bankWindow.UpdateBankFooter()

            local button = UI.bankWindow.GetFrame().footer.purchaseButton
            assert.is_nil(button:GetScript("OnClick"))
            assert.are.equal(Enum.BankType.Account, button:GetAttribute("overrideBankType"))
        end)

        -- On Forever, Blizzard's bank OnShow opens the bags (OpenAllBags) and
        -- then buys the free first bank tab (PurchaseFirstSlot ->
        -- PurchaseBankTab, protected). Our hooks on Blizzard's bags running in
        -- between, and the bag state their OnHide wrote whenever we had hidden
        -- them from addon code (a vendor, the bags key...), tainted it:
        -- "Embolsao: ADDON_ACTION_FORBIDDEN -- PurchaseBankTab()", and a new
        -- character's bank pane stayed empty ("Empty Slots 0").
        describe("a new character's first visit to the modern bank", function()
            local bags, bank, blizzardBagScripts, bagScriptsAtPurchase, purchases

            before_each(function()
                TestUtils.resetEnvironment()
                Enum.BankType = { Character = 0, Account = 2 }
                purchases = 0
                _G.C_Bank = {
                    FetchPurchasedBankTabIDs = function() return {} end,
                    FetchNextPurchasableBankTabData = function() return { tabCost = 0, canAfford = true } end,
                }
                -- Blizzard's own scripts on its bag frame (ContainerFrame_OnShow
                -- / _OnHide): whatever runs them from addon code runs them tainted.
                blizzardBagScripts = 0
                bags = CreateFrame("Frame", "ContainerFrame1", UIParent)
                bags:Hide()
                bags:SetScript("OnShow", function() blizzardBagScripts = blizzardBagScripts + 1 end)
                bags:SetScript("OnHide", function() blizzardBagScripts = blizzardBagScripts + 1 end)
                bank = CreateFrame("Frame", "BankFrame", UIParent)
                bank:Hide()
                bank:SetScript("OnShow", function()
                    bags:Show() -- OpenAllBags(self)
                    -- PurchaseFirstSlot(): nothing of ours may have run by now
                    bagScriptsAtPurchase = blizzardBagScripts
                    purchases = purchases + 1
                end)
                ns = TestUtils.startAddon()
                UI = ns.UI
            end)

            it("keeps Blizzard's bags out of sight, with none of their scripts run", function()
                assert.are_not.equal(UIParent, bags:GetParent())
                bags:Show()
                assert.is_false(bags:IsVisible())
                assert.are.equal(0, blizzardBagScripts)
            end)

            it("takes the bags over after a vendor opened them, without running Blizzard's bag scripts", function()
                bags:Show() -- OpenAllBags at a vendor
                UI.PollNativeBagFrames()
                assert.is_true(UI.bagsWindow.IsShown())
                assert.is_false(bags:IsShown())
                UI.PollNativeBagFrames()
                assert.is_true(UI.bagsWindow.IsShown())
                assert.are.equal(0, blizzardBagScripts)
            end)

            it("runs nothing of ours while the bank buys the free tab, and takes over just after", function()
                -- the bags had been opened (and taken over) before the bank
                bags:Show()
                UI.PollNativeBagFrames()
                UI.bagsWindow.Hide()

                bank:Show()
                assert.are.equal(1, purchases)
                assert.are.equal(0, bagScriptsAtPurchase)

                UI.PollNativeBagFrames()
                TestUtils.runTimers()
                assert.is_true(ns.AtBank)
                assert.is_true(UI.bagsWindow.IsShown())
                assert.is_false(bags:IsShown())
                assert.are.equal(0, blizzardBagScripts)
            end)

            it("lets Blizzard's bags be seen while Embolsao is disabled, and takes them back after", function()
                UI:SetDisabled(true)
                assert.are.equal(UIParent, bags:GetParent())
                bags:Show()
                UI.PollNativeBagFrames()
                assert.is_true(bags:IsVisible())
                assert.is_falsy(UI.bagsWindow.IsShown())

                UI:SetDisabled(false)
                UI.PollNativeBagFrames()
                assert.are_not.equal(UIParent, bags:GetParent())
            end)
        end)
    end)

    describe("at a vendor", function()
        local repairs

        before_each(function()
            repairs = 0
            _G.CanMerchantRepair = function() return true end
            _G.GetRepairAllCost = function() return 500, true end
            _G.RepairAllItems = function() repairs = repairs + 1 end
            TestUtils.state.money = 1000
        end)

        after_each(function()
            _G.CanMerchantRepair, _G.GetRepairAllCost, _G.RepairAllItems = nil, nil, nil
        end)

        it("repairs everything on its own by default", function()
            assert.is_true(ns.db.autoRepair)
            TestUtils.fireEvent("MERCHANT_SHOW")
            assert.are.equal(1, repairs)
        end)

        it("leaves the gear alone when the option is off", function()
            ns.db.autoRepair = false
            TestUtils.fireEvent("MERCHANT_SHOW")
            assert.are.equal(0, repairs)
        end)

        it("does nothing at a vendor that can't repair, or with nothing to repair", function()
            _G.CanMerchantRepair = function() return false end
            TestUtils.fireEvent("MERCHANT_SHOW")
            _G.CanMerchantRepair = function() return true end
            _G.GetRepairAllCost = function() return 0, true end
            TestUtils.fireEvent("MERCHANT_SHOW")
            assert.are.equal(0, repairs)
        end)

        it("doesn't try to repair what it can't pay for", function()
            TestUtils.state.money = 100
            TestUtils.fireEvent("MERCHANT_SHOW")
            assert.are.equal(0, repairs)
        end)
    end)

    describe("alt viewer", function()
        before_each(function()
            TestUtils.addItem(30, { name = "Alt's thing" })
            EmbolsaoDB.characterItems = {
                ["Alt-TestRealm"] = {
                    name = "Alt", class = "MAGE", time = 1,
                    bagsSnapshot = { bagIDs = { 0 }, bags = { [0] = { n = 2, slots = { [1] = { i = 30, c = 2 } } } } },
                },
            }
        end)

        it("offers the other characters in the window's menu", function()
            MenuUtil.CreateContextMenu(nil, function(_, root) UI.BuildViewCharacterMenu(root) end)
            assert.is_not_nil(TestUtils.state.findMenuEntry(ns.L.VIEW_CHARACTER))
        end)

        it("shows another character's bags, then your own again", function()
            UI.bagsWindow.OpenDirect()
            UI.ViewCharacter("Alt-TestRealm")
            assert.are.equal("Alt-TestRealm", ns.ViewChar)
            assert.are.equal(2, ns.AltInventory[30].count)
            UI.ViewCharacter(nil)
            assert.is_nil(ns.ViewChar)
        end)

        it("can't switch characters at a banker", function()
            TestUtils.fireEvent("BANKFRAME_OPENED")
            UI.ViewCharacter("Alt-TestRealm")
            assert.is_nil(ns.ViewChar)
        end)
    end)
end)
