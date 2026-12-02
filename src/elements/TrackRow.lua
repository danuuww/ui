local Creator = require("../modules/Creator")
local New = Creator.New
local Tween = Creator.Tween

local Element = {}

-- A single song row: index, title + subtitle, right-aligned duration and a play
-- button. Clicking the row or the button fires Callback(Row). Used by the Piano
-- library so a list of songs reads like a media player rather than a dropdown.
function Element:New(Config)
    local Radius = 9

    local Row = {
        __type = "TrackRow",
        Title = Config.Title or "",
        Subtitle = Config.Subtitle or "",
        Duration = Config.Duration or "",
        Index = Config.Index,
        Active = Config.Active == true,
        Callback = Config.Callback,
        UIElements = {},
    }

    local Container = New("TextButton", {
        Size = UDim2.new(1, 0, 0, 52),
        BackgroundTransparency = 1,
        Text = "",
        Parent = Config.Parent,
    })

    local Bg = Creator.NewRoundFrame(Radius, "Squircle", {
        Name = "Bg",
        Size = UDim2.new(1, 0, 1, 0),
        ThemeTag = {
            ImageColor3 = Row.Active and "Accent" or "Text",
        },
        ImageTransparency = Row.Active and 0.88 or 1,
        Parent = Container,
    })

    local Number = New("TextLabel", {
        Text = Row.Index and (tostring(Row.Index) .. ".") or "",
        TextSize = 14,
        FontFace = Font.new(Creator.Font, Enum.FontWeight.Medium),
        TextXAlignment = "Center",
        BackgroundTransparency = 1,
        Size = UDim2.new(0, 26, 1, 0),
        Position = UDim2.new(0, 8, 0, 0),
        ThemeTag = {
            TextColor3 = Row.Active and "Primary" or "Placeholder",
        },
        Parent = Container,
    })

    local TitleLabel = New("TextLabel", {
        Text = Row.Title,
        TextSize = 17,
        FontFace = Font.new(Creator.Font, Enum.FontWeight.SemiBold),
        TextXAlignment = "Left",
        TextTruncate = "AtEnd",
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -220, 0, 22),
        Position = UDim2.new(0, 40, 0, 7),
        ThemeTag = {
            TextColor3 = "Text",
        },
        Parent = Container,
    })

    local SubLabel = New("TextLabel", {
        Text = Row.Subtitle,
        TextSize = 13,
        FontFace = Font.new(Creator.Font, Enum.FontWeight.Regular),
        TextXAlignment = "Left",
        TextTruncate = "AtEnd",
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -220, 0, 17),
        Position = UDim2.new(0, 40, 0, 29),
        ThemeTag = {
            TextColor3 = "Placeholder",
        },
        TextTransparency = 0.15,
        Parent = Container,
    })

    local DurationLabel = New("TextLabel", {
        Text = Row.Duration,
        TextSize = 14,
        FontFace = Font.new(Creator.Font, Enum.FontWeight.Medium),
        TextXAlignment = "Right",
        BackgroundTransparency = 1,
        Size = UDim2.new(0, 70, 1, 0),
        Position = UDim2.new(1, -122, 0, 0),
        ThemeTag = {
            TextColor3 = "Placeholder",
        },
        Parent = Container,
    })

    local PlayButton = New("TextButton", {
        Size = UDim2.new(0, 34, 0, 34),
        Position = UDim2.new(1, -44, 0.5, 0),
        AnchorPoint = Vector2.new(0, 0.5),
        BackgroundTransparency = 1,
        Text = "",
        Parent = Container,
    })

    local PlayBg = Creator.NewRoundFrame(8, "Squircle", {
        Name = "PlayBg",
        Size = UDim2.new(1, 0, 1, 0),
        ThemeTag = {
            ImageColor3 = "Button",
        },
        ImageTransparency = 0.72,
        Parent = PlayButton,
    })

    local PlayIconData = Creator.Icon(Row.Active and "solar:pause-bold" or "solar:play-bold")
    local PlayIcon = New("ImageLabel", {
        Image = PlayIconData[1],
        ImageRectSize = PlayIconData[2].ImageRectSize,
        ImageRectOffset = PlayIconData[2].ImageRectPosition,
        Size = UDim2.new(0, 14, 0, 14),
        Position = UDim2.new(0.5, 0, 0.5, 0),
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundTransparency = 1,
        ThemeTag = {
            ImageColor3 = Row.Active and "Primary" or "Text",
        },
        Parent = PlayButton,
    })

    Row.UIElements.Container = Container
    Row.UIElements.Bg = Bg
    Row.UIElements.Number = Number
    Row.UIElements.Title = TitleLabel
    Row.UIElements.Subtitle = SubLabel
    Row.UIElements.Duration = DurationLabel
    Row.UIElements.PlayButton = PlayButton
    Row.UIElements.PlayBg = PlayBg
    Row.UIElements.PlayIcon = PlayIcon
    Row.ElementFrame = Container

    function Row:SetActive(IsActive)
        Row.Active = IsActive
        Creator.AddThemeObject(Bg, { ImageColor3 = IsActive and "Accent" or "Text" })
        Bg.ImageTransparency = IsActive and 0.88 or 1
        Creator.AddThemeObject(Number, { TextColor3 = IsActive and "Primary" or "Placeholder" })
        Creator.AddThemeObject(PlayIcon, { ImageColor3 = IsActive and "Primary" or "Text" })
        local IconData = Creator.Icon(IsActive and "solar:pause-bold" or "solar:play-bold")
        PlayIcon.Image = IconData[1]
        PlayIcon.ImageRectSize = IconData[2].ImageRectSize
        PlayIcon.ImageRectOffset = IconData[2].ImageRectPosition
    end

    function Row:SetTitle(Text)
        Row.Title = tostring(Text or "")
        TitleLabel.Text = Row.Title
    end

    function Row:SetSubtitle(Text)
        Row.Subtitle = tostring(Text or "")
        SubLabel.Text = Row.Subtitle
    end

    function Row:SetDuration(Text)
        Row.Duration = tostring(Text or "")
        DurationLabel.Text = Row.Duration
    end

    Container.MouseEnter:Connect(function()
        if not Row.Active then
            Tween(Bg, 0.12, { ImageTransparency = 0.94 }):Play()
            Tween(PlayBg, 0.12, { ImageTransparency = 0.6 }):Play()
        end
    end)
    Container.MouseLeave:Connect(function()
        if not Row.Active then
            Tween(Bg, 0.12, { ImageTransparency = 1 }):Play()
            Tween(PlayBg, 0.12, { ImageTransparency = 0.72 }):Play()
        end
    end)

    local function fire()
        if Row.Callback then
            Creator.SafeCallback(Row.Callback, Row)
        end
    end

    Container.MouseButton1Click:Connect(fire)
    PlayButton.MouseButton1Click:Connect(fire)

    return Row.__type, Row
end

return Element
