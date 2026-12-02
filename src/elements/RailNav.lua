local Creator = require("../modules/Creator")
local New = Creator.New
local Tween = Creator.Tween

local Element = {}

-- Left rail with selectable tabs and an optional nested list, used by media-style
-- panels (Piano library, playlist browsers). Keeps a single active item and renders
-- a red rail marker on the active one, matching the hub's existing accent colour.
function Element:New(Config)
    local Radius = 9
    local Rail = {
        __type = "RailNav",
        Items = {},
        Active = Config.Default,
        Callback = Config.Callback,
        UIElements = {},
    }

    local Container = New("Frame", {
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = "Y",
        BackgroundTransparency = 1,
        Parent = Config.Parent,
    }, {
        New("UIListLayout", {
            FillDirection = "Vertical",
            Padding = UDim.new(0, 4),
            SortOrder = "LayoutOrder",
        }),
    })

    Rail.UIElements.Container = Container
    Rail.UIElements.Items = {}
    Rail.ElementFrame = Container

    local function makeItem(Item)
        local IsActive = (Rail.Active == Item.Id)

        -- Outer frame grows with its children; the click target and the nested list
        -- live inside it. TextButton itself does not support AutomaticSize reliably.
        local Holder = New("Frame", {
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = "Y",
            BackgroundTransparency = 1,
            LayoutOrder = Item.Order or (#Rail.UIElements.Items + 1),
            Parent = Container,
        }, {
            New("UIListLayout", {
                FillDirection = "Vertical",
                Padding = UDim.new(0, 2),
                SortOrder = "LayoutOrder",
            }),
        })

        local Row = New("TextButton", {
            Size = UDim2.new(1, 0, 0, 42),
            BackgroundTransparency = 1,
            Text = "",
            LayoutOrder = 1,
            Parent = Holder,
        })

        local Bg = Creator.NewRoundFrame(Radius, "Squircle", {
            Name = "Bg",
            Size = UDim2.new(1, 0, 1, 0),
            ThemeTag = {
                ImageColor3 = IsActive and "Accent" or "Text",
            },
            ImageTransparency = IsActive and 0.9 or 1,
            Parent = Row,
        })

        local Marker = Creator.NewRoundFrame(4, "Squircle", {
            Name = "Marker",
            Size = UDim2.new(0, 3, 0, IsActive and 22 or 0),
            Position = UDim2.new(0, 0, 0.5, 0),
            AnchorPoint = Vector2.new(0, 0.5),
            ThemeTag = {
                ImageColor3 = "Primary",
            },
            ImageTransparency = IsActive and 0 or 1,
            Parent = Row,
        })

        local IconLabel
        if Item.Icon and Item.Icon ~= "" then
            local IconData = Creator.Icon(Item.Icon)
            IconLabel = New("ImageLabel", {
                Image = IconData[1],
                ImageRectSize = IconData[2].ImageRectSize,
                ImageRectOffset = IconData[2].ImageRectPosition,
                Size = UDim2.new(0, 17, 0, 17),
                Position = UDim2.new(0, 12, 0.5, 0),
                AnchorPoint = Vector2.new(0, 0.5),
                BackgroundTransparency = 1,
                ThemeTag = {
                    ImageColor3 = IsActive and "Primary" or "Icon",
                },
                Parent = Row,
            })
        end

        local Label = New("TextLabel", {
            Text = Item.Title or "",
            TextSize = 16,
            FontFace = Font.new(Creator.Font, Enum.FontWeight.Medium),
            TextXAlignment = "Left",
            BackgroundTransparency = 1,
            Size = UDim2.new(1, -(IconLabel and 45 or 26), 1, 0),
            Position = UDim2.new(0, IconLabel and 37 or 12, 0, 0),
            TextTruncate = "AtEnd",
            ThemeTag = {
                TextColor3 = IsActive and "Text" or "Placeholder",
            },
            Parent = Row,
        })

        -- Optional nested list container, filled by SetSubItems.
        local SubContainer = New("Frame", {
            Size = UDim2.new(1, -16, 0, 0),
            AutomaticSize = "Y",
            BackgroundTransparency = 1,
            Visible = false,
            LayoutOrder = 2,
            Parent = Holder,
        }, {
            New("UIListLayout", {
                FillDirection = "Vertical",
                Padding = UDim.new(0, 2),
                SortOrder = "LayoutOrder",
            }),
        })

        local Entry = {
            Id = Item.Id,
            Holder = Holder,
            Row = Row,
            Bg = Bg,
            Marker = Marker,
            Label = Label,
            Icon = IconLabel,
            SubContainer = SubContainer,
            SubItems = {},
            Active = IsActive,
        }
        Rail.UIElements.Items[Item.Id] = Entry
        table.insert(Rail.Items, Entry)

        local function applyActive(IsOn)
            Entry.Active = IsOn
            Bg.ImageTransparency = IsOn and 0.9 or 1
            Marker.Size = UDim2.new(0, 3, 0, IsOn and 22 or 0)
            Marker.ImageTransparency = IsOn and 0 or 1
            -- Re-register the theme tag so the active row switches palette entries
            -- without hardcoding colours (keeps parity with every other element).
            Creator.AddThemeObject(Label, {
                TextColor3 = IsOn and "Text" or "Placeholder",
            })
            if IconLabel then
                Creator.AddThemeObject(IconLabel, {
                    ImageColor3 = IsOn and "Primary" or "Icon",
                })
            end
        end
        Entry.ApplyActive = applyActive

        Row.MouseEnter:Connect(function()
            if not Entry.Active then
                Tween(Bg, 0.12, { ImageTransparency = 0.96 }):Play()
            end
        end)
        Row.MouseLeave:Connect(function()
            if not Entry.Active then
                Tween(Bg, 0.12, { ImageTransparency = 1 }):Play()
            end
        end)

        Row.MouseButton1Click:Connect(function()
            Rail:Select(Item.Id)
        end)

        return Entry
    end

    function Rail:Select(Id, Silent)
        for _, Entry in pairs(Rail.UIElements.Items) do
            Entry.ApplyActive(Entry.Id == Id)
        end
        Rail.Active = Id

        -- Show the nested list only for the selected tab.
        for _, Entry in pairs(Rail.UIElements.Items) do
            Entry.SubContainer.Visible = (Entry.Id == Id) and next(Entry.SubItems) ~= nil
        end

        if not Silent and Rail.Callback then
            Creator.SafeCallback(Rail.Callback, Id)
        end
    end

    function Rail:SetSubItems(Id, List, SubCallback)
        local Entry = Rail.UIElements.Items[Id]
        if not Entry then return end

        for _, Child in ipairs(Entry.SubContainer:GetChildren()) do
            if Child:IsA("TextButton") then
                Child:Destroy()
            end
        end
        Entry.SubItems = {}

        for Index, Item in ipairs(List or {}) do
            local SubRow = New("TextButton", {
                Size = UDim2.new(1, 0, 0, 30),
                BackgroundTransparency = 1,
                Text = "",
                LayoutOrder = Index,
                Parent = Entry.SubContainer,
            }, {
                New("TextLabel", {
                    Text = tostring(Item),
                    TextSize = 14,
                    FontFace = Font.new(Creator.Font, Enum.FontWeight.Medium),
                    TextXAlignment = "Left",
                    TextTruncate = "AtEnd",
                    BackgroundTransparency = 1,
                    Size = UDim2.new(1, -8, 1, 0),
                    Position = UDim2.new(0, 8, 0, 0),
                    ThemeTag = {
                        TextColor3 = "Placeholder",
                    },
                }),
            })

            local Label = SubRow:FindFirstChildOfClass("TextLabel")
            SubRow.MouseEnter:Connect(function()
                Creator.AddThemeObject(Label, { TextColor3 = "Text" })
            end)
            SubRow.MouseLeave:Connect(function()
                Creator.AddThemeObject(Label, { TextColor3 = "Placeholder" })
            end)
            SubRow.MouseButton1Click:Connect(function()
                if SubCallback then
                    Creator.SafeCallback(SubCallback, Item, Id)
                end
            end)

            table.insert(Entry.SubItems, SubRow)
        end

        Entry.SubContainer.Visible = (Rail.Active == Id) and #List > 0
    end

    for Index, Item in ipairs(Config.Items or {}) do
        Item.Order = Index
        makeItem(Item)
    end

    if Rail.Active then
        Rail:Select(Rail.Active, true)
    end

    return Rail.__type, Rail
end

return Element
