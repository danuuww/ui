local Creator = require("../modules/Creator")
local New = Creator.New

local Element = {}

-- Scrollable list container that owns TrackRow children, so the host script only
-- deals with data (`SetItems`) instead of rebuilding UI by hand.
function Element:New(Config)
    local Radius = Config.Radius or 12
    local MaxHeight = Config.MaxHeight or 320

    local TrackList = {
        __type = "TrackList",
        Items = {},
        Rows = {},
        ActiveIndex = nil,
        OnSelect = Config.OnSelect,
        UIElements = {},
    }

    local Container = New("Frame", {
        Size = UDim2.new(1, 0, 0, MaxHeight),
        BackgroundTransparency = 1,
        Parent = Config.Parent,
    })

    local Scroll = New("ScrollingFrame", {
        Name = "Scroll",
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 4,
        ScrollBarImageTransparency = 0.45,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = "Y",
        ScrollingDirection = Enum.ScrollingDirection.Y,
        Parent = Container,
    }, {
        New("UIListLayout", {
            FillDirection = "Vertical",
            Padding = UDim.new(0, 2),
            SortOrder = "LayoutOrder",
        }),
    })

    TrackList.UIElements.Container = Container
    TrackList.UIElements.Scroll = Scroll
    TrackList.ElementFrame = Container

    function TrackList:SetMaxHeight(Height)
        MaxHeight = Height
        Container.Size = UDim2.new(1, 0, 0, Height)
    end

    function TrackList:Clear()
        for _, Row in ipairs(TrackList.Rows) do
            if Row.Destroy then
                pcall(Row.Destroy, Row)
            end
        end
        TrackList.Rows = {}
        TrackList.Items = {}
        TrackList.ActiveIndex = nil
    end

    function TrackList:SetActive(Index)
        TrackList.ActiveIndex = Index
        for RowIndex, Row in ipairs(TrackList.Rows) do
            Row:SetActive(RowIndex == Index)
        end
    end

    -- Items: { { Title=..., Subtitle=..., Duration=... }, ... }
    function TrackList:SetItems(Items)
        TrackList:Clear()

        for Index, Item in ipairs(Items or {}) do
            local RowType, Row = require("./TrackRow"):New({
                Parent                = Scroll,
                Index                 = Index,
                Title                 = Item.Title or tostring(Item),
                Subtitle              = Item.Subtitle or "",
                Duration              = Item.Duration or "",
                Active                = (Index == TrackList.ActiveIndex),
                Callback              = function(SelectedRow)
                    TrackList:SetActive(Index)
                    if TrackList.OnSelect then
                        Creator.SafeCallback(TrackList.OnSelect, Item, Index, SelectedRow)
                    end
                end,
            })
            Row.LayoutOrder = Index
            TrackList.Rows[Index] = Row
            TrackList.Items[Index] = Item
        end

        if TrackList.ActiveIndex then
            TrackList:SetActive(TrackList.ActiveIndex)
        end
    end

    return TrackList.__type, TrackList
end

return Element
