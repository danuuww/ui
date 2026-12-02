local Creator = require("../modules/Creator")
local New = Creator.New
local Tween = Creator.Tween

local Element = {}

-- Media player bar: cover, title/subtitle, transport controls and a progress track.
-- Deliberately dumb: it only renders state and reports intent through callbacks, so
-- the host script owns playback.
function Element:New(Config)
    local Radius = 12

    local Bar = {
        __type = "MediaBar",
        Title = Config.Title or "Nothing playing",
        Subtitle = Config.Subtitle or "",
        Position = Config.Position or 0,
        Duration = Config.Duration or 0,
        Loop = Config.Loop == true,
        Playing = Config.Playing == true,
        Callbacks = {
            Prev = Config.OnPrev,
            Next = Config.OnNext,
            PlayPause = Config.OnPlayPause,
            Loop = Config.OnLoop,
            Seek = Config.OnSeek,
        },
        UIElements = {},
    }

    local Container = Creator.NewRoundFrame(Radius, "Squircle", {
        Name = "MediaBar",
        Size = UDim2.new(1, 0, 0, 92),
        ThemeTag = {
            ImageColor3 = "Accent",
        },
        ImageTransparency = 0.94,
        Parent = Config.Parent,
    })

    -- Icon lookup goes through Creator.Icon, but that helper can return a table with
    -- no rect entry depending on the pack. Everything here degrades to an empty image
    -- rather than erroring, so the bar always constructs.
    local function resolveIcon(IconId)
        local Ok, Data = pcall(Creator.Icon, IconId)
        if not Ok or type(Data) ~= "table" then
            return "", nil, nil
        end
        local Image = Data[1]
        local Rect = Data[2]
        if type(Rect) ~= "table" then
            return (type(Image) == "string" and Image) or "", nil, nil
        end
        return (type(Image) == "string" and Image) or "", Rect.ImageRectSize, Rect.ImageRectPosition
    end

    ------------------------------------------------------------------
    -- Left: cover + text
    ------------------------------------------------------------------
    local CoverHolder = New("Frame", {
        Size = UDim2.new(0, 56, 0, 56),
        Position = UDim2.new(0, 14, 0, 12),
        BackgroundTransparency = 1,
        Parent = Container,
    })

    local Cover = Creator.NewRoundFrame(8, "Squircle", {
        Name = "Cover",
        Size = UDim2.new(1, 0, 1, 0),
        ImageColor3 = Color3.fromRGB(244, 241, 236),
        Parent = CoverHolder,
    })

    local CoverImage, CoverRectSize, CoverRectOffset = resolveIcon(Config.CoverIcon or "solar:music-note-bold")
    local CoverIcon = New("ImageLabel", {
        Image = CoverImage,
        ImageRectSize = CoverRectSize,
        ImageRectOffset = CoverRectOffset,
        Size = UDim2.new(0, 30, 0, 30),
        Position = UDim2.new(0.5, 0, 0.5, 0),
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundTransparency = 1,
        ImageColor3 = Color3.fromRGB(28, 24, 24),
        Parent = Cover,
    })

    local TitleLabel = New("TextLabel", {
        Text = Bar.Title,
        TextSize = 16,
        FontFace = Font.new(Creator.Font, Enum.FontWeight.SemiBold),
        TextXAlignment = "Left",
        TextTruncate = "AtEnd",
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -300, 0, 20),
        Position = UDim2.new(0, 82, 0, 14),
        ThemeTag = {
            TextColor3 = "Text",
        },
        Parent = Container,
    })

    local SubLabel = New("TextLabel", {
        Text = Bar.Subtitle,
        TextSize = 13,
        FontFace = Font.new(Creator.Font, Enum.FontWeight.Regular),
        TextXAlignment = "Left",
        TextTruncate = "AtEnd",
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -300, 0, 16),
        Position = UDim2.new(0, 82, 0, 33),
        ThemeTag = {
            TextColor3 = "Placeholder",
        },
        Parent = Container,
    })

    ------------------------------------------------------------------
    -- Progress under the text
    ------------------------------------------------------------------
    local ElapsedLabel = New("TextLabel", {
        Text = "0:00",
        TextSize = 12,
        FontFace = Font.new(Creator.Font, Enum.FontWeight.Medium),
        TextXAlignment = "Left",
        BackgroundTransparency = 1,
        Size = UDim2.new(0, 40, 0, 14),
        Position = UDim2.new(0, 82, 0, 54),
        ThemeTag = {
            TextColor3 = "Placeholder",
        },
        Parent = Container,
    })

    local TrackHolder = New("Frame", {
        Size = UDim2.new(1, -300, 0, 6),
        Position = UDim2.new(0, 126, 0, 58),
        BackgroundTransparency = 1,
        Parent = Container,
    })

    local TrackBg = Creator.NewRoundFrame(99, "Squircle", {
        Name = "TrackBg",
        Size = UDim2.new(1, 0, 1, 0),
        ThemeTag = { ImageColor3 = "Text" },
        ImageTransparency = 0.78,
        Parent = TrackHolder,
    })

    local TrackFill = Creator.NewRoundFrame(99, "Squircle", {
        Name = "TrackFill",
        Size = UDim2.new(0, 0, 1, 0),
        ThemeTag = { ImageColor3 = "Primary" },
        ImageTransparency = 0,
        Parent = TrackHolder,
    })

    local Knob = Creator.NewRoundFrame(99, "Squircle", {
        Name = "Knob",
        Size = UDim2.new(0, 11, 0, 11),
        Position = UDim2.new(0, 0, 0.5, 0),
        AnchorPoint = Vector2.new(0.5, 0.5),
        ThemeTag = { ImageColor3 = "Primary" },
        ImageTransparency = 0,
        Parent = TrackHolder,
    })

    local DurationLabel = New("TextLabel", {
        Text = "0:00",
        TextSize = 12,
        FontFace = Font.new(Creator.Font, Enum.FontWeight.Medium),
        TextXAlignment = "Right",
        BackgroundTransparency = 1,
        Size = UDim2.new(0, 44, 0, 14),
        Position = UDim2.new(1, -186, 0, 54),
        ThemeTag = {
            TextColor3 = "Placeholder",
        },
        Parent = Container,
    })

    ------------------------------------------------------------------
    -- Right: transport
    ------------------------------------------------------------------
    -- Returns a table, not multiple values: the bundler's variable merging
    -- mishandles multi-return assignments and silently dropped nodes here.
    local function makeControl(IconId, XOffset, IsPrimary)
        local ControlSize = IsPrimary and 40 or 30
        local Button = New("TextButton", {
            Size = UDim2.new(0, ControlSize, 0, ControlSize),
            Position = UDim2.new(1, XOffset, 0.5, 0),
            AnchorPoint = Vector2.new(1, 0.5),
            BackgroundTransparency = 1,
            Text = "",
            Parent = Container,
        })

        local Bg = Creator.NewRoundFrame(IsPrimary and 99 or 8, "Squircle", {
            Name = "Bg",
            Size = UDim2.new(1, 0, 1, 0),
            ThemeTag = {
                ImageColor3 = IsPrimary and "Text" or "Button",
            },
            ImageTransparency = IsPrimary and 0 or 1,
            Parent = Button,
        })

        local CtrlImage, CtrlRectSize, CtrlRectOffset = resolveIcon(IconId)
        local IconLabel = New("ImageLabel", {
            Image = CtrlImage,
            ImageRectSize = CtrlRectSize,
            ImageRectOffset = CtrlRectOffset,
            Size = UDim2.new(0, IsPrimary and 18 or 15, 0, IsPrimary and 18 or 15),
            Position = UDim2.new(0.5, 0, 0.5, 0),
            AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundTransparency = 1,
            ThemeTag = {
                ImageColor3 = IsPrimary and "Accent" or "Placeholder",
            },
            Parent = Button,
        })

        Button.MouseEnter:Connect(function()
            if not IsPrimary then
                Tween(Bg, 0.12, { ImageTransparency = 0.86 }):Play()
            end
        end)
        Button.MouseLeave:Connect(function()
            if not IsPrimary then
                Tween(Bg, 0.12, { ImageTransparency = 1 }):Play()
            end
        end)

        return { Button = Button, Bg = Bg, Icon = IconLabel }
    end

    -- Distinct names from the parameters on purpose: the bundler renames locals to
    -- short identifiers, and reusing a parameter name here made it pass the control
    -- table to Creator.Icon instead of the icon string.
    local MakeControl = makeControl

    local LoopControl  = MakeControl("solar:repeat-bold", -206, false)
    local PrevControl  = MakeControl("solar:skip-back-bold", -158, false)
    local PlayControl  = MakeControl("solar:pause-bold", -70, true)
    local NextControl  = MakeControl("solar:skip-forward-bold", -126, false)

    local LoopBtn, LoopBg, LoopIcon = LoopControl.Button, LoopControl.Bg, LoopControl.Icon
    local PrevBtn = PrevControl.Button
    local PlayBtn, PlayBg, PlayIcon = PlayControl.Button, PlayControl.Bg, PlayControl.Icon
    local NextBtn = NextControl.Button
    local NextBtn = NextCtl.Button

    Bar.UIElements.Container = Container
    Bar.UIElements.Cover = Cover
    Bar.UIElements.Title = TitleLabel
    Bar.UIElements.Subtitle = SubLabel
    Bar.UIElements.Elapsed = ElapsedLabel
    Bar.UIElements.Duration = DurationLabel
    Bar.UIElements.TrackHolder = TrackHolder
    Bar.UIElements.TrackFill = TrackFill
    Bar.UIElements.Knob = Knob
    Bar.UIElements.LoopButton = LoopBtn
    Bar.UIElements.PrevButton = PrevBtn
    Bar.UIElements.PlayButton = PlayBtn
    Bar.UIElements.NextButton = NextBtn
    Bar.ElementFrame = Container

    local function formatTime(Seconds)
        Seconds = math.max(0, math.floor(tonumber(Seconds) or 0))
        return string.format("%d:%02d", math.floor(Seconds / 60), Seconds % 60)
    end

    function Bar:SetTitle(Text)
        Bar.Title = tostring(Text or "")
        TitleLabel.Text = Bar.Title
    end

    function Bar:SetSubtitle(Text)
        Bar.Subtitle = tostring(Text or "")
        SubLabel.Text = Bar.Subtitle
    end

    function Bar:SetDuration(Seconds)
        Bar.Duration = tonumber(Seconds) or 0
        DurationLabel.Text = formatTime(Bar.Duration)
    end

    function Bar:SetPosition(Seconds, NoAnim)
        Bar.Position = tonumber(Seconds) or 0
        ElapsedLabel.Text = formatTime(Bar.Position)
        local Fraction = Bar.Duration > 0
            and math.clamp(Bar.Position / Bar.Duration, 0, 1)
            or 0
        if NoAnim then
            TrackFill.Size = UDim2.new(Fraction, 0, 1, 0)
            Knob.Position = UDim2.new(Fraction, 0, 0.5, 0)
        else
            Tween(TrackFill, 0.15, { Size = UDim2.new(Fraction, 0, 1, 0) }):Play()
            Tween(Knob, 0.15, { Position = UDim2.new(Fraction, 0, 0.5, 0) }):Play()
        end
    end

    function Bar:SetPlaying(IsPlaying)
        Bar.Playing = IsPlaying == true
        local NewImage, NewRectSize, NewRectOffset =
            resolveIcon(Bar.Playing and "solar:pause-bold" or "solar:play-bold")
        PlayIcon.Image = NewImage
        PlayIcon.ImageRectSize = NewRectSize
        PlayIcon.ImageRectOffset = NewRectOffset
    end

    function Bar:SetLoop(IsLoop)
        Bar.Loop = IsLoop == true
        Creator.AddThemeObject(LoopIcon, {
            ImageColor3 = Bar.Loop and "Primary" or "Placeholder",
        })
        LoopBg.ImageTransparency = Bar.Loop and 0.86 or 1
    end

    PlayBtn.MouseButton1Click:Connect(function()
        Bar:SetPlaying(not Bar.Playing)
        if Bar.Callbacks.PlayPause then
            Creator.SafeCallback(Bar.Callbacks.PlayPause, Bar.Playing)
        end
    end)
    PrevBtn.MouseButton1Click:Connect(function()
        if Bar.Callbacks.Prev then Creator.SafeCallback(Bar.Callbacks.Prev) end
    end)
    NextBtn.MouseButton1Click:Connect(function()
        if Bar.Callbacks.Next then Creator.SafeCallback(Bar.Callbacks.Next) end
    end)
    LoopBtn.MouseButton1Click:Connect(function()
        Bar:SetLoop(not Bar.Loop)
        if Bar.Callbacks.Loop then Creator.SafeCallback(Bar.Callbacks.Loop, Bar.Loop) end
    end)

    TrackHolder.InputBegan:Connect(function(Input)
        if Input.UserInputType ~= Enum.UserInputType.MouseButton1
            and Input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        local Fraction = math.clamp(
            (Input.Position.X - TrackHolder.AbsolutePosition.X) / math.max(TrackHolder.AbsoluteSize.X, 1),
            0, 1
        )
        Bar:SetPosition(Fraction * Bar.Duration, true)
        if Bar.Callbacks.Seek then
            Creator.SafeCallback(Bar.Callbacks.Seek, Fraction)
        end
    end)

    Bar:SetDuration(Bar.Duration)
    Bar:SetPosition(Bar.Position, true)
    Bar:SetPlaying(Bar.Playing)
    Bar:SetLoop(Bar.Loop)

    return Bar.__type, Bar
end

return Element
