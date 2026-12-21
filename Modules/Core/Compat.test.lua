dofile("setupTests.lua")

local function LoadCompat(options, tweak)
    TestUtils.resetEnvironment(options)
    if tweak then tweak() end
    local ns = {}
    TestUtils.loadFile(ns, "Modules/Core/Compat.lua")
    return ns
end

describe("Compat", function()
    describe("client flavor", function()
        it("retail is neither Classic nor Forever", function()
            local ns = LoadCompat({ projectID = 1, interfaceVersion = 120100 })
            assert.is_false(ns.IsClassic)
            assert.is_false(ns.IsForever)
            assert.are.equal("PortraitFrameFlatTemplate", ns.PORTRAIT_FRAME_TEMPLATE)
        end)

        it("Classic Era is Classic and uses the textured portrait frame", function()
            local ns = LoadCompat({ projectID = 2, interfaceVersion = 11509 })
            assert.is_true(ns.IsClassic)
            assert.is_false(ns.IsForever)
            assert.are.equal("PortraitFrameTemplate", ns.PORTRAIT_FRAME_TEMPLATE)
        end)

        it("Forever is told apart by its 1.6x build number", function()
            local ns = LoadCompat({ projectID = 1, interfaceVersion = 16001 })
            assert.is_true(ns.IsForever)
        end)
    end)

    describe("reagent bag", function()
        it("exists on retail", function()
            local ns = LoadCompat({ projectID = 1, interfaceVersion = 120100 })
            assert.are.equal(5, ns.ReagentBagID)
        end)

        it("exists on Forever even when it reports its own project ID", function()
            local ns = LoadCompat({ projectID = 18, interfaceVersion = 16001 })
            assert.is_true(ns.IsClassic)
            assert.are.equal(5, ns.ReagentBagID)
        end)

        it("does not exist on Classic Era, where bag 5 is a bank bag", function()
            local ns = LoadCompat({ projectID = 2, interfaceVersion = 11509 })
            assert.is_nil(ns.ReagentBagID)
        end)
    end)

    describe("API fallbacks", function()
        it("prefers the namespaced C_Item functions", function()
            local ns = LoadCompat()
            assert.are.equal(C_Item.GetItemInfo, ns.GetItemInfo)
            assert.are.equal(C_Item.EquipItemByName, ns.EquipItemByName)
        end)

        it("falls back to the bare globals when C_Item lacks them", function()
            local legacy = function() end
            local ns = LoadCompat(nil, function()
                C_Item.GetItemInfo = nil
                _G.GetItemInfo = legacy
            end)
            assert.are.equal(legacy, ns.GetItemInfo)
        end)

        it("formats money as plain text when no coin API exists", function()
            local ns = LoadCompat(nil, function()
                _G.C_CurrencyInfo = nil
                _G.GetCoinTextureString = nil
            end)
            assert.are.equal("12g 3s 4c", ns.GetCoinTextureString(120304))
        end)
    end)

    describe("GetItemQualityColor", function()
        it("returns nil for no quality", function()
            local ns = LoadCompat()
            assert.is_nil(ns:GetItemQualityColor(nil))
        end)

        it("uses C_Item.GetItemQualityColor", function()
            local ns = LoadCompat()
            local r = ns:GetItemQualityColor(4)
            assert.near(0.4, r, 0.0001)
        end)

        it("falls back to ITEM_QUALITY_COLORS", function()
            local ns = LoadCompat(nil, function()
                C_Item.GetItemQualityColor = nil
                ITEM_QUALITY_COLORS[3] = { r = 0, g = 0.44, b = 0.87 }
            end)
            local r, g, b = ns:GetItemQualityColor(3)
            assert.are.same({ 0, 0.44, 0.87 }, { r, g, b })
        end)
    end)

    describe("GetEffectiveItemLevel", function()
        it("uses the detailed (scaled) item level", function()
            local ns = LoadCompat()
            TestUtils.addItem(100, { itemLevel = 250 })
            assert.are.equal(250, ns:GetEffectiveItemLevel(100))
        end)

        it("falls back to GetItemInfo when the detailed call errors", function()
            local ns = LoadCompat()
            C_Item.GetDetailedItemLevelInfo = function() error("boom") end
            TestUtils.addItem(100, { itemLevel = 42 })
            assert.are.equal(42, ns:GetEffectiveItemLevel(100))
        end)
    end)

    describe("OpenStackSplitFrame", function()
        it("uses the frame's method where it exists, even on a Classic project ID (Forever)", function()
            local ns = LoadCompat({ projectID = 18, interfaceVersion = 16001 })
            local opened
            _G.StackSplitFrame = { OpenStackSplitFrame = function(_, maxStack) opened = maxStack end }
            _G.OpenStackSplitFrame = nil
            ns:OpenStackSplitFrame(20, {}, "BOTTOMRIGHT", "TOPRIGHT")
            assert.are.equal(20, opened)
        end)

        it("falls back to the old global where the frame has no method (Classic Era, TBC)", function()
            local ns = LoadCompat({ projectID = 2, interfaceVersion = 11509 })
            local opened
            _G.StackSplitFrame = {}
            _G.OpenStackSplitFrame = function(maxStack) opened = maxStack end
            ns:OpenStackSplitFrame(15, {}, "BOTTOMRIGHT", "TOPRIGHT")
            assert.are.equal(15, opened)
        end)
    end)

    describe("GetItemStatsTable", function()
        it("is empty without a hyperlink", function()
            local ns = LoadCompat()
            assert.are.same({}, ns:GetItemStatsTable(nil))
        end)

        it("is empty when the API errors", function()
            local ns = LoadCompat()
            C_Item.GetItemStats = function() error("boom") end
            assert.are.same({}, ns:GetItemStatsTable("item:1"))
        end)
    end)

    describe("bank", function()
        it("Classic's personal bank is BANK_CONTAINER plus the bank bag slots", function()
            local ns = LoadCompat({ projectID = 2, interfaceVersion = 11509 }, function()
                _G.NUM_BANKBAGSLOTS = 2
            end)
            ns:InitBankBagIDs()
            assert.are.same({ BANK_CONTAINER, 5, 6 }, ns.PersonalBankBagIDs)
            assert.are.same({}, ns.WarbandBankBagIDs)
        end)

        describe("SetTooltipBagItem", function()
            local function RecordingTooltip()
                local calls = {}
                return {
                    SetBagItem = function(_, bagID, slot)
                        table.insert(calls, { "bag", bagID, slot })
                    end,
                    SetInventoryItem = function(_, unit, slot)
                        table.insert(calls, { "inventory", unit, slot })
                    end,
                }, calls
            end

            local function ClassicWithBank()
                return LoadCompat({ projectID = 2, interfaceVersion = 11509 }, function()
                    _G.BankButtonIDToInvSlotID = function(slot) return 39 + slot end
                end)
            end

            after_each(function()
                _G.BankButtonIDToInvSlotID = nil
            end)

            it("shows Classic's main bank through its inventory slots", function()
                local ns = ClassicWithBank()
                local tooltip, calls = RecordingTooltip()
                ns:SetTooltipBagItem(tooltip, BANK_CONTAINER, 3)
                assert.are.same({ { "inventory", "player", 42 } }, calls)
            end)

            it("shows Classic's bank bags as ordinary bags", function()
                local ns = ClassicWithBank()
                local tooltip, calls = RecordingTooltip()
                ns:SetTooltipBagItem(tooltip, 5, 3)
                assert.are.same({ { "bag", 5, 3 } }, calls)
            end)

            it("leaves the modern bank to SetBagItem", function()
                local ns = LoadCompat(nil, function()
                    Enum.BankType = { Character = 0, Account = 2 }
                    _G.C_Bank = { FetchPurchasedBankTabIDs = function() return {} end }
                    _G.BankButtonIDToInvSlotID = function(slot) return 39 + slot end
                end)
                local tooltip, calls = RecordingTooltip()
                ns:SetTooltipBagItem(tooltip, BANK_CONTAINER, 3)
                assert.are.same({ { "bag", BANK_CONTAINER, 3 } }, calls)
            end)
        end)

        it("the modern bank reads its purchased tabs from C_Bank", function()
            local ns = LoadCompat(nil, function()
                Enum.BankType = { Character = 0, Account = 2 }
                _G.C_Bank = {
                    FetchPurchasedBankTabIDs = function(bankType)
                        return bankType == 0 and { 6, 7 } or { 12 }
                    end,
                }
            end)
            assert.is_true(ns:UsesModernBank())
            ns:InitBankBagIDs()
            assert.are.same({ 6, 7 }, ns.PersonalBankBagIDs)
            assert.are.same({ 12 }, ns.WarbandBankBagIDs)
        end)

        it("offers nothing to buy away from a banker", function()
            local ns = LoadCompat()
            ns.AtBank = false
            assert.is_nil(ns:GetNextBankPurchase())
        end)

        it("offers Classic's next bank slot and whether it's affordable", function()
            local ns = LoadCompat({ projectID = 2, interfaceVersion = 11509 }, function()
                _G.GetNumBankSlots = function() return 1, false end
                _G.GetBankSlotCost = function() return 1000 end
            end)
            ns.AtBank = true
            TestUtils.state.money = 500
            assert.are.same({ kind = "slot", cost = 1000, canAfford = false }, ns:GetNextBankPurchase())
        end)

        it("does not open the purchase popup when it can't be afforded", function()
            local ns = LoadCompat({ projectID = 2, interfaceVersion = 11509 }, function()
                _G.GetNumBankSlots = function() return 1, false end
                _G.GetBankSlotCost = function() return 1000 end
            end)
            ns.AtBank = true
            ns:RequestBankPurchase()
            assert.are.equal(0, #TestUtils.calls("StaticPopup_Show"))
            TestUtils.state.money = 5000
            ns:RequestBankPurchase()
            assert.are.equal("CONFIRM_BUY_BANK_SLOT", TestUtils.calls("StaticPopup_Show")[1][1])
        end)
    end)

    describe("items nothing happens on right-click for", function()
        local function Load(equippable, spells, questInfo)
            local ns = LoadCompat(nil, function()
                _G.C_Item = _G.C_Item or {}
                _G.C_Item.IsEquippableItem = function(id) return equippable[id] == true end
                _G.C_Item.GetItemSpell = function(id) return spells[id] end
                _G.C_Container.GetContainerItemQuestInfo = function() return questInfo or { isQuestItem = false, isActive = false } end
            end)
            return ns
        end

        it("a plain item has no use", function()
            local ns = Load({}, {})
            assert.is_true(ns:ItemHasNoUse(1, {}, 0, 1))
        end)

        it("equipment, items with a use effect, lootable and readable ones do", function()
            local ns = Load({ [2] = true }, { [3] = "Healing" })
            assert.is_false(ns:ItemHasNoUse(2, {}, 0, 1))
            assert.is_false(ns:ItemHasNoUse(3, {}, 0, 1))
            assert.is_false(ns:ItemHasNoUse(4, { hasLoot = true }, 0, 1))
            assert.is_false(ns:ItemHasNoUse(5, { isReadable = true }, 0, 1))
        end)

        it("a quest starter does, an item of a quest already taken doesn't", function()
            assert.is_false(Load({}, {}, { isQuestItem = true, questID = 99, isActive = false }):ItemHasNoUse(6, {}, 0, 1))
            assert.is_true(Load({}, {}, { isQuestItem = true, questID = 99, isActive = true }):ItemHasNoUse(6, {}, 0, 1))
        end)

        it("no item, no answer", function()
            assert.is_false(Load({}, {}):ItemHasNoUse(nil, nil, 0, 1))
        end)
    end)

    describe("Fabrikao recipe search", function()
        after_each(function()
            _G.FabrikaoAPI = nil
            _G.SlashCmdList = nil
        end)

        it("is unavailable without Fabrikao", function()
            local ns = LoadCompat()
            _G.FabrikaoAPI, _G.SlashCmdList = nil, {}
            assert.is_false(ns:CanSearchRecipes())
            assert.has_no.errors(function() ns:SearchRecipesUsing(2589, "Linen Cloth") end)
        end)

        it("asks Fabrikao's API for the item's recipes", function()
            local ns = LoadCompat()
            local asked
            _G.FabrikaoAPI = { ShowRecipesUsing = function(itemID) asked = itemID end }
            _G.SlashCmdList = {}
            assert.is_true(ns:CanSearchRecipes())
            ns:SearchRecipesUsing(2589, "Linen Cloth")
            assert.are.equal(2589, asked)
        end)

        it("without the API (older Fabrikao), searches its slash command for the item's name", function()
            local ns = LoadCompat()
            local sent
            _G.FabrikaoAPI, _G.SlashCmdList = nil, { FABRIKAO = function(msg) sent = msg end }
            assert.is_true(ns:CanSearchRecipes())
            ns:SearchRecipesUsing(2589, "Linen Cloth")
            assert.are.equal("find Linen Cloth", sent)
        end)

        it("the slash command needs the item's name", function()
            local ns = LoadCompat()
            local sent
            _G.FabrikaoAPI, _G.SlashCmdList = nil, { FABRIKAO = function(msg) sent = msg end }
            ns:SearchRecipesUsing(2589, nil)
            assert.is_nil(sent)
        end)
    end)

    describe("bag sorting", function()
        it("sorts the bags with C_Container.SortBags", function()
            local calls = 0
            local ns = LoadCompat(nil, function()
                C_Container.SortBags = function() calls = calls + 1 end
            end)
            assert.is_true(ns:CanSortBags())
            ns:SortBags()
            assert.are.equal(1, calls)
        end)

        it("can't sort on a client without the API", function()
            local ns = LoadCompat(nil, function()
                C_Container.SortBags = nil
                _G.SortBags = nil
            end)
            assert.is_false(ns:CanSortBags())
            assert.has_no.errors(function() ns:SortBags() end)
        end)

        it("sorts the viewed bank by its BankType where SortBank exists", function()
            local sorted
            local ns = LoadCompat(nil, function()
                Enum.BankType = { Character = 0, Account = 2 }
                C_Container.SortBank = function(bankType) sorted = bankType end
            end)
            ns:SortBank("WARBAND")
            assert.are.equal(2, sorted)
            ns:SortBank("PERSONAL")
            assert.are.equal(0, sorted)
        end)

        it("falls back to the older per-bank calls", function()
            local personal, warband = 0, 0
            local ns = LoadCompat(nil, function()
                C_Container.SortBank = nil
                C_Container.SortBankBags = function() personal = personal + 1 end
                C_Container.SortAccountBankBags = function() warband = warband + 1 end
            end)
            ns:SortBank("PERSONAL")
            ns:SortBank("WARBAND")
            assert.are.same({ 1, 1 }, { personal, warband })
        end)

        it("can't sort a Warband bank the client has no call for", function()
            local ns = LoadCompat(nil, function()
                C_Container.SortBank = nil
                C_Container.SortBankBags = function() end
                C_Container.SortAccountBankBags = nil
                _G.SortAccountBankBags = nil
            end)
            assert.is_true(ns:CanSortBank("PERSONAL"))
            assert.is_false(ns:CanSortBank("WARBAND"))
        end)
    end)
end)
