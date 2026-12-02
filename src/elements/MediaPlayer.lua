local cloneref = (cloneref or clonereference or function(instance)
    return instance
end)

local UserInputService = cloneref(game:GetService("UserInputService"))

local Creator = require("../modules/Creator")
local New = Creator.New
local Tween = Creator.Tween

local Element = {}

-- Unified media player card, modelled on the reference layout:
--
--   Piano Player                                  [ search ]
--   ┌───────────────────────────────────────────────────────┐
--   │ ( Recent )  │  song row                             │
--   │   Playlist  │  song row                             │
--   │   Settings  │  ... 5 rows visible, scrolls inside   │
--   ├───────────────────────────────────────────────────────┤
--   │ Now playing ................  loop prev [play] next   │
--   │ progress ....................  1:24            3:05   │
--   └───────────────────────────────────────────────────────┘
--
-- The active tab is marked by a sliding rounded indicator that hugs the list edge,
-- so switching tabs feels continuous rather than a hard swap.
function Element:New(Config)
    local NewElements = Config.Window and Config.Window.NewElements
    local CardRadius = Config.Radius or (NewElements and 16 or 12)
    local RailWidth = Config.RailWidth or 108
    local VisibleRows = Config.VisibleRows or 5
    local RowHeight = 39
    local RowGap = 1
    local ListPad = 4
    local SplitHeight = (VisibleRows * RowHeight) + ((VisibleRows - 1) * RowGap) + (ListPad * 2)
    local BarHeight = 67
    local CardHeight = SplitHeight + 1 + BarHeight

    -- Transport cluster geometry. Declared before the bar frame because the
    -- bar labels reserve ClusterWidth so text can never slide under the
    -- buttons. Measured inwards from the right edge so it is width-independent.
    --   [loop 26] 8 [prev 26] 10 [play 36] 10 [next 26] 8 [shuffle 26] 10(edge)
    -- Shuffle sits on the right, directly beside next, as requested; repeat
    -- mirrors it on the far left so the two mode toggles frame the transport.
    local EDGE_PAD = 10
    local BTN_SMALL = 26
    local BTN_PLAY = 36
    local GAP = 8
    local GAP_PLAY = 10

    local ShuffleOffset = -EDGE_PAD
    local NextOffset = ShuffleOffset - BTN_SMALL - GAP
    local PlayOffset = NextOffset - BTN_SMALL - GAP_PLAY
    local PrevOffset = PlayOffset - BTN_PLAY - GAP_PLAY
    local LoopOffset = PrevOffset - BTN_SMALL - GAP

    local ClusterWidth = math.abs(LoopOffset) + BTN_SMALL
    local BarTextLeft = 12
    local BarTextRight = ClusterWidth + 6

    local TAB_RECENT   = "recent"
    local TAB_PLAYLIST = "playlist"
    local TAB_SETTINGS = "settings"

    local Player = {
        __type = "MediaPlayer",
        Title = Config.Title or "Music Player",
        Tab = TAB_RECENT,
        SelectedPlaylist = nil,
        SearchQuery = "",
        Songs = Config.Songs or {},
        Playlists = Config.Playlists or {},
        ActiveId = Config.ActiveId,
        Playing = Config.Playing == true,
        Loop = Config.Loop == true,
        Shuffle = Config.Shuffle == true,
        Volume = 100,
        Humanize = false,
        Position = Config.Position or 0,
        Duration = Config.Duration or 0,
        -- How many rows are built at once. Shared libraries can hold hundreds of
        -- songs and a row is ~11 GUI objects, so an unbounded list costs
        -- thousands of instances and measurably lowers the frame rate.
        RenderLimit = Config.InitialRows or 50,
        RenderStep = Config.RowsPerPage or 50,
        Callbacks = {
            OnSelect = Config.OnSelect,
            OnPlayPause = Config.OnPlayPause,
            OnPrev = Config.OnPrev,
            OnNext = Config.OnNext,
            OnLoop = Config.OnLoop,
            OnShuffle = Config.OnShuffle,
            OnSeek = Config.OnSeek,
            OnSearch = Config.OnSearch,
            OnTabChange = Config.OnTabChange,
            OnAddPlaylist = Config.OnAddPlaylist,
            OnAddSong = Config.OnAddSong,
            OnSettingChange = Config.OnSettingChange,
        },
        UIElements = {},
    }

    local function resolveIcon(IconId)
        local Ok, Data = pcall(Creator.Icon, IconId)
        if not Ok or type(Data) ~= "table" then
            return "", nil, nil
        end
        local Img = Data[1]
        local Rect = Data[2]
        if type(Rect) ~= "table" then
            return (type(Img) == "string" and Img) or "", nil, nil
        end
        return (type(Img) == "string" and Img) or "", Rect.ImageRectSize, Rect.ImageRectPosition
    end

    local function formatTime(Seconds)
        Seconds = math.max(0, math.floor(tonumber(Seconds) or 0))
        return string.format("%d:%02d", math.floor(Seconds / 60), Seconds % 60)
    end

    -- Centred by default: callers that want a left-aligned icon pass an explicit
    -- Anchor. Using (0, 0.5) here made icons bleed out of their button by half a
    -- width, which is what overlapped the song rows.
    local function makeThemedIcon(Parent, IconName, Size, ColorTag, X, Y, Anchor)
        local Img, RSize, ROff = resolveIcon(IconName)
        return New("ImageLabel", {
            Image = Img,
            ImageRectSize = RSize,
            ImageRectOffset = ROff,
            Size = UDim2.new(0, Size, 0, Size),
            Position = UDim2.new(0.5, X or 0, 0.5, Y or 0),
            AnchorPoint = Anchor or Vector2.new(0.5, 0.5),
            BackgroundTransparency = 1,
            ThemeTag = { ImageColor3 = ColorTag },
            Parent = Parent,
        })
    end

    -- Long titles used to be cut off with "..." which made two songs by the same
    -- artist look identical. Instead the text scrolls, but only when it actually
    -- overflows and only when told to, so the list stays calm: the now-playing
    -- title always scrolls, and a row scrolls on hover or when it is the active
    -- song. Short titles never move at all.
    --
    -- The label is reparented into a clipping frame of the same size and allowed
    -- to grow to its natural width. Without the clip the text would bleed over
    -- the duration label and the play button next to it.
    local function attachMarquee(Label, AutoStart)
        local OriginalParent = Label.Parent
        if not OriginalParent then return end

        local Clip = New("Frame", {
            Size = Label.Size,
            Position = Label.Position,
            AnchorPoint = Label.AnchorPoint,
            BackgroundTransparency = 1,
            ClipsDescendants = true,
            ZIndex = Label.ZIndex,
            LayoutOrder = Label.LayoutOrder,
            Parent = OriginalParent,
        })

        Label.Size = UDim2.new(1, 0, 1, 0)
        Label.Position = UDim2.new(0, 0, 0, 0)
        Label.AnchorPoint = Vector2.new(0, 0)
        Label.AutomaticSize = "X"
        Label.TextTruncate = "None"
        Label.TextXAlignment = "Left"
        Label.Parent = Clip

        local RunToken = 0
        local Overflow = 0

        local function halt()
            RunToken += 1
            Tween(Label, 0.12, { Position = UDim2.new(0, 0, 0, 0) }):Play()
        end

        local function start()
            RunToken += 1
            local Token = RunToken
            task.spawn(function()
                -- TextBounds and AbsoluteSize settle a frame after layout.
                task.wait(0.12)
                if Token ~= RunToken or not Label.Parent then return end

                Overflow = Label.AbsoluteSize.X - Clip.AbsoluteSize.X
                if Overflow <= 6 then return end

                task.wait(0.55)
                while Token == RunToken and Label.Parent do
                    local Travel = math.min(Overflow, 240)
                    local Duration = math.max(Travel / 32, 1.3)
                    Tween(Label, Duration, { Position = UDim2.new(0, -Travel, 0, 0) }):Play()
                    task.wait(Duration + 0.65)
                    if Token ~= RunToken or not Label.Parent then return end
                    Tween(Label, Duration, { Position = UDim2.new(0, 0, 0, 0) }):Play()
                    task.wait(Duration + 0.85)
                end
            end)
        end

        -- Text changes (e.g. switching songs in place) reset the scroll position.
        Label:GetPropertyChangedSignal("Text"):Connect(function()
            halt()
            if AutoStart then start() end
        end)

        if AutoStart then task.defer(start) end

        return { Start = start, Halt = halt, Clip = Clip }
    end

    ------------------------------------------------------------------
    -- Wrapper
    ------------------------------------------------------------------
    local Wrapper = New("Frame", {
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = "Y",
        BackgroundTransparency = 1,
        Parent = Config.Parent,
    }, {
        New("UIListLayout", {
            FillDirection = "Vertical",
            Padding = UDim.new(0, 8),
            SortOrder = "LayoutOrder",
        }),
    })

    ------------------------------------------------------------------
    -- Header: title left, search right
    ------------------------------------------------------------------
    local HeaderRow = New("Frame", {
        Size = UDim2.new(1, 0, 0, 30),
        BackgroundTransparency = 1,
        LayoutOrder = 1,
        Parent = Wrapper,
    })

    New("TextLabel", {
        Text = Player.Title,
        TextSize = 20,
        FontFace = Font.new(Creator.Font, Enum.FontWeight.SemiBold),
        TextXAlignment = "Left",
        TextTruncate = "AtEnd",
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -178, 1, 0),
        Position = UDim2.new(0, 2, 0, 0),
        ThemeTag = { TextColor3 = "Text" },
        Parent = HeaderRow,
    })

    local SearchHolder = New("Frame", {
        Size = UDim2.new(0, 168, 0, 28),
        Position = UDim2.new(1, 0, 0.5, 0),
        AnchorPoint = Vector2.new(1, 0.5),
        BackgroundTransparency = 1,
        Parent = HeaderRow,
    })

    -- Modest rounding: 8px reads as a soft pill without becoming a capsule.
    local SearchRadius = 17
    Creator.NewRoundFrame(SearchRadius, "Squircle", {
        Size = UDim2.new(1, 0, 1, 0),
        ThemeTag = { ImageColor3 = "ElementBackground" },
        ImageTransparency = 0.92,
        Parent = SearchHolder,
    })
    Creator.NewRoundFrame(SearchRadius, NewElements and "Glass-1" or "SquircleOutline", {
        Size = UDim2.new(1, 0, 1, 0),
        ThemeTag = { ImageColor3 = "SectionBoxBorder" },
        ImageTransparency = 0.82,
        Parent = SearchHolder,
    })

    local SearchIcon = makeThemedIcon(SearchHolder, "search", 13, "Placeholder", 9, 0, Vector2.new(0, 0.5))
    SearchIcon.Position = UDim2.new(0, 9, 0.5, 0)

    local SearchBox = New("TextBox", {
        Text = "",
        PlaceholderText = Config.SearchPlaceholder or "Search songs...",
        TextSize = 12,
        FontFace = Font.new(Creator.Font, Enum.FontWeight.Regular),
        TextXAlignment = "Left",
        ClearTextOnFocus = false,
        ClipsDescendants = true,
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -32, 1, 0),
        Position = UDim2.new(0, 26, 0, 0),
        ThemeTag = {
            TextColor3 = "Text",
            PlaceholderColor3 = "Placeholder",
        },
        Parent = SearchHolder,
    })

    ------------------------------------------------------------------
    -- Card
    ------------------------------------------------------------------
    local Card = Creator.NewRoundFrame(CardRadius, "Squircle", {
        Name = "MediaPlayerCard",
        Size = UDim2.new(1, 0, 0, CardHeight),
        ClipsDescendants = true,
        LayoutOrder = 2,
        ThemeTag = { ImageColor3 = "ElementBackground" },
        ImageTransparency = 0.93,
        Parent = Wrapper,
    })

    Creator.NewRoundFrame(CardRadius, NewElements and "Glass-1" or "SquircleOutline", {
        Name = "CardBorder",
        Size = UDim2.new(1, 0, 1, 0),
        ZIndex = 0,
        ThemeTag = { ImageColor3 = "SectionBoxBorder" },
        ImageTransparency = 0.78,
        Parent = Card,
    })

    local SplitArea = New("Frame", {
        Name = "SplitArea",
        Size = UDim2.new(1, 0, 0, SplitHeight),
        BackgroundTransparency = 1,
        Parent = Card,
    })

    ------------------------------------------------------------------
    -- Left rail: full-bleed column with a slightly darker wash
    ------------------------------------------------------------------
    local RailPanel = New("Frame", {
        Name = "LeftRail",
        Size = UDim2.new(0, RailWidth, 1, 0),
        BackgroundTransparency = 1,
        ClipsDescendants = true,
        Parent = SplitArea,
    })

    New("Frame", {
        Size = UDim2.new(1, 0, 1, 0),
        BorderSizePixel = 0,
        BackgroundTransparency = 0.80,
        ThemeTag = { BackgroundColor3 = "Background" },
        Parent = RailPanel,
    })

    local RailContent = New("Frame", {
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        ZIndex = 2,
        Parent = RailPanel,
    }, {
        New("UIPadding", {
            PaddingTop = UDim.new(0, 8),
            PaddingLeft = UDim.new(0, 8),
            PaddingRight = UDim.new(0, 6),
            PaddingBottom = UDim.new(0, 8),
        }),
        New("UIListLayout", {
            FillDirection = "Vertical",
            Padding = UDim.new(0, 3),
            SortOrder = "LayoutOrder",
        }),
    })

    local TAB_HEIGHT = 38
    local TAB_GAP = 3

    local function makeRailTab(Id, LabelText, IconName, Order)
        local Btn = New("TextButton", {
            Name = Id,
            Size = UDim2.new(1, 0, 0, TAB_HEIGHT),
            BackgroundTransparency = 1,
            Text = "",
            ZIndex = 3,
            LayoutOrder = Order,
            Parent = RailContent,
        })

        local Bg = Creator.NewRoundFrame(18, "Squircle", {
            Name = "Bg",
            Size = UDim2.new(1, 0, 1, 0),
            ThemeTag = { ImageColor3 = "Text" },
            ImageTransparency = 1,
            Parent = Btn,
        })

        local IconImg = makeThemedIcon(Btn, IconName, 15, "Placeholder", 11, 0, Vector2.new(0, 0.5))
        IconImg.Position = UDim2.new(0, 11, 0.5, 0)

        local TextLbl = New("TextLabel", {
            Text = LabelText,
            TextSize = 13,
            FontFace = Font.new(Creator.Font, Enum.FontWeight.Medium),
            TextXAlignment = "Left",
            TextTruncate = "AtEnd",
            BackgroundTransparency = 1,
            Size = UDim2.new(1, -36, 1, 0),
            Position = UDim2.new(0, 33, 0, 0),
            ThemeTag = { TextColor3 = "Placeholder" },
            Parent = Btn,
        })

        Btn.MouseEnter:Connect(function()
            if Player.Tab ~= Id then
                Tween(Bg, 0.12, { ImageTransparency = 0.95 }):Play()
            end
        end)
        Btn.MouseLeave:Connect(function()
            if Player.Tab ~= Id then
                Tween(Bg, 0.12, { ImageTransparency = 1 }):Play()
            end
        end)

        return {
            Id = Id,
            Button = Btn,
            Bg = Bg,
            Icon = IconImg,
            Label = TextLbl,
            Order = Order,
        }
    end

    local RecentTab   = makeRailTab(TAB_RECENT, "Recent", "clock", 1)
    local PlaylistTab = makeRailTab(TAB_PLAYLIST, "Playlist", "folder", 2)
    local SettingsTab = makeRailTab(TAB_SETTINGS, "Settings", "settings", 3)

    local RailTabs = { RecentTab, PlaylistTab, SettingsTab }

    -- Sliding indicator. Lives in its own overlay layer (same rect as RailContent)
    -- so it can be positioned freely and its width always equals the tab width.
    -- A dedicated layer also keeps it out of the vertical layout flow.
    local IndicatorLayer = New("Frame", {
        Name = "TabIndicatorLayer",
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        ZIndex = 1,
        Parent = RailPanel,
    }, {
        New("UIPadding", {
            PaddingTop = UDim.new(0, 8),
            PaddingLeft = UDim.new(0, 8),
            PaddingRight = UDim.new(0, 6),
            PaddingBottom = UDim.new(0, 8),
        }),
    })

    local Indicator = Creator.NewRoundFrame(18, "Squircle", {
        Name = "TabIndicator",
        Size = UDim2.new(1, 0, 0, TAB_HEIGHT),
        Position = UDim2.new(0, 0, 0, 0),
        ZIndex = 1,
        ThemeTag = { ImageColor3 = "Text" },
        ImageTransparency = 0.92,
        Parent = IndicatorLayer,
    })

    local function moveIndicator(TabEntry, Animate)
        local TargetY = (TabEntry.Order - 1) * (TAB_HEIGHT + TAB_GAP)
        local TargetPos = UDim2.new(0, 0, 0, TargetY)
        if Animate then
            Tween(Indicator, 0.22, { Position = TargetPos }):Play()
        else
            Indicator.Position = TargetPos
        end
    end

    local function updateRailVisuals(AnimateIndicator)
        for _, Entry in ipairs(RailTabs) do
            local IsActive = (Player.Tab == Entry.Id)
            if IsActive then
                -- The moving indicator carries the highlight, so the row itself stays clear.
                Entry.Bg.ImageTransparency = 1
                Creator.AddThemeObject(Entry.Label, { TextColor3 = "Text" })
                Creator.AddThemeObject(Entry.Icon, { ImageColor3 = "Text" })
            else
                Creator.AddThemeObject(Entry.Label, { TextColor3 = "Placeholder" })
                Creator.AddThemeObject(Entry.Icon, { ImageColor3 = "Placeholder" })
            end
        end
        local ActiveEntry = (Player.Tab == TAB_PLAYLIST and PlaylistTab)
            or (Player.Tab == TAB_SETTINGS and SettingsTab)
            or RecentTab
        moveIndicator(ActiveEntry, AnimateIndicator)
    end

    -- Vertical hairline between rail and list
    New("Frame", {
        Size = UDim2.new(0, 1, 1, 0),
        Position = UDim2.new(0, RailWidth, 0, 0),
        BorderSizePixel = 0,
        BackgroundTransparency = 0.90,
        ThemeTag = { BackgroundColor3 = "Text" },
        Parent = SplitArea,
    })

    ------------------------------------------------------------------
    -- Right pane: list / playlist / settings all share this viewport
    ------------------------------------------------------------------
    local RightPane = New("Frame", {
        Name = "RightPane",
        Size = UDim2.new(1, -(RailWidth + 1), 1, 0),
        Position = UDim2.new(0, RailWidth + 1, 0, 0),
        BackgroundTransparency = 1,
        ClipsDescendants = true,
        Parent = SplitArea,
    })

    local ListScroll = New("ScrollingFrame", {
        Name = "ListScroll",
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 0,
        ScrollBarImageTransparency = 1,
        ThemeTag = { ScrollBarImageColor3 = "Text" },
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = "Y",
        ScrollingDirection = Enum.ScrollingDirection.Y,
        Parent = RightPane,
    }, {
        New("UIPadding", {
            PaddingTop = UDim.new(0, ListPad),
            PaddingBottom = UDim.new(0, ListPad),
            PaddingLeft = UDim.new(0, 6),
            PaddingRight = UDim.new(0, 6),
        }),
        New("UIListLayout", {
            FillDirection = "Vertical",
            Padding = UDim.new(0, RowGap),
            SortOrder = "LayoutOrder",
        }),
    })

    ------------------------------------------------------------------
    -- Divider + bottom media bar
    ------------------------------------------------------------------
    New("Frame", {
        Size = UDim2.new(1, 0, 0, 1),
        Position = UDim2.new(0, 0, 0, SplitHeight),
        BorderSizePixel = 0,
        BackgroundTransparency = 0.90,
        ThemeTag = { BackgroundColor3 = "Text" },
        Parent = Card,
    })

    local BarFrame = New("Frame", {
        Name = "BottomMediaBar",
        Size = UDim2.new(1, 0, 0, BarHeight),
        Position = UDim2.new(0, 0, 0, SplitHeight + 1),
        BackgroundTransparency = 1,
        Parent = Card,
    })

    New("Frame", {
        Size = UDim2.new(1, 0, 1, 0),
        BorderSizePixel = 0,
        BackgroundTransparency = 0.72,
        ThemeTag = { BackgroundColor3 = "Background" },
        Parent = BarFrame,
    })

    local NowTitle = New("TextLabel", {
        Text = "Ready to play",
        TextSize = 13,
        FontFace = Font.new(Creator.Font, Enum.FontWeight.SemiBold),
        TextXAlignment = "Left",
        TextTruncate = "AtEnd",
        BackgroundTransparency = 1,
        -- Stops short of the shuffle button so the scrolling title can never run
        -- underneath the transport cluster.
        Size = UDim2.new(1, -(BarTextLeft + BarTextRight), 0, 18),
        Position = UDim2.new(0, BarTextLeft, 0, 9),
        ThemeTag = { TextColor3 = "Text" },
        Parent = BarFrame,
    })
    local NowTitleMarquee = attachMarquee(NowTitle, true)

    local TrackHolder = New("Frame", {
        Name = "SeekTrack",
        -- 22px tall even though the bar is 4px, so touch users get a real hit
        -- target. The bar is centred inside, so the visual stays identical.
        Size = UDim2.new(1, -(BarTextLeft + BarTextRight), 0, 22),
        Position = UDim2.new(0, BarTextLeft, 0, 24),
        BackgroundTransparency = 1,
        Parent = BarFrame,
    })

    Creator.NewRoundFrame(99, "Squircle", {
        Size = UDim2.new(1, 0, 0, 4),
        Position = UDim2.new(0, 0, 0.5, 0),
        AnchorPoint = Vector2.new(0, 0.5),
        ThemeTag = { ImageColor3 = "Text" },
        ImageTransparency = 0.78,
        Parent = TrackHolder,
    })

    local TrackFill = Creator.NewRoundFrame(99, "Squircle", {
        Size = UDim2.new(0, 0, 0, 4),
        Position = UDim2.new(0, 0, 0.5, 0),
        AnchorPoint = Vector2.new(0, 0.5),
        ThemeTag = { ImageColor3 = "Text" },
        ImageTransparency = 0.05,
        Parent = TrackHolder,
    })

    local TrackKnob = Creator.NewRoundFrame(99, "Squircle", {
        Size = UDim2.new(0, 10, 0, 10),
        Position = UDim2.new(0, 0, 0.5, 0),
        AnchorPoint = Vector2.new(0.5, 0.5),
        ThemeTag = { ImageColor3 = "Text" },
        ImageTransparency = 0,
        Parent = TrackHolder,
    })

    local ElapsedLabel = New("TextLabel", {
        Text = "0:00",
        TextSize = 11,
        FontFace = Font.new(Creator.Font, Enum.FontWeight.Medium),
        TextXAlignment = "Left",
        BackgroundTransparency = 1,
        Size = UDim2.new(0, 50, 0, 14),
        Position = UDim2.new(0, BarTextLeft, 0, 46),
        ThemeTag = { TextColor3 = "Placeholder" },
        Parent = BarFrame,
    })

    local DurationLabel = New("TextLabel", {
        Text = "0:00",
        TextSize = 11,
        FontFace = Font.new(Creator.Font, Enum.FontWeight.Medium),
        TextXAlignment = "Right",
        BackgroundTransparency = 1,
        Size = UDim2.new(0, 50, 0, 14),
        -- Right edge lines up with the seek track, which stops where the
        -- transport cluster begins.
        Position = UDim2.new(1, -BarTextRight, 0, 46),
        AnchorPoint = Vector2.new(1, 0),
        ThemeTag = { TextColor3 = "Placeholder" },
        Parent = BarFrame,
    })

    local function makeTransportBtn(IconName, RightOffset, IsPrimary)
        local BtnSize = IsPrimary and 36 or 26
        local Btn = New("TextButton", {
            Size = UDim2.new(0, BtnSize, 0, BtnSize),
            Position = UDim2.new(1, RightOffset, 0.5, 0),
            AnchorPoint = Vector2.new(1, 0.5),
            BackgroundTransparency = 1,
            Text = "",
            AutoButtonColor = false,
            Parent = BarFrame,
        })

        local Bg = Creator.NewRoundFrame(IsPrimary and 99 or 7, "Squircle", {
            Size = UDim2.new(1, 0, 1, 0),
            ImageColor3 = IsPrimary and Color3.new(1, 1, 1) or nil,
            ThemeTag = not IsPrimary and { ImageColor3 = "Text" } or nil,
            ImageTransparency = IsPrimary and 0 or 1,
            Parent = Btn,
        })

        local Img, RSize, ROff = resolveIcon(IconName)
        local IconImg = New("ImageLabel", {
            Image = Img,
            ImageRectSize = RSize,
            ImageRectOffset = ROff,
            Size = UDim2.new(0, IsPrimary and 15 or 13, 0, IsPrimary and 15 or 13),
            Position = UDim2.new(0.5, 0, 0.5, 0),
            AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundTransparency = 1,
            ImageColor3 = IsPrimary and Color3.fromRGB(18, 12, 12) or nil,
            ThemeTag = not IsPrimary and { ImageColor3 = "Text" } or nil,
            Parent = Btn,
        })

        Btn.MouseEnter:Connect(function()
            if not IsPrimary then Tween(Bg, 0.12, { ImageTransparency = 0.88 }):Play() end
        end)
        Btn.MouseLeave:Connect(function()
            if not IsPrimary then Tween(Bg, 0.12, { ImageTransparency = 1 }):Play() end
        end)

        return { Button = Btn, Bg = Bg, Icon = IconImg }
    end

    -- Offsets are declared at the top of the bar so the labels above could
    -- reserve the same footprint. Only the button factory lives here.
    local LoopCtl = makeTransportBtn("repeat", LoopOffset, false)
    local PrevCtl = makeTransportBtn("skip-back", PrevOffset, false)
    local PlayCtl = makeTransportBtn("play", PlayOffset, true)
    local NextCtl = makeTransportBtn("skip-forward", NextOffset, false)
    local ShuffleCtl = makeTransportBtn("shuffle", ShuffleOffset, false)

    ------------------------------------------------------------------
    -- View builders (all rendered inside ListScroll)
    ------------------------------------------------------------------
    local function clearScroll()
        for _, Child in ipairs(ListScroll:GetChildren()) do
            if not Child:IsA("UIListLayout") and not Child:IsA("UIPadding") then
                Child:Destroy()
            end
        end
    end

    local function rowCount()
        local N = 0
        for _, C in ipairs(ListScroll:GetChildren()) do
            if C:IsA("TextButton") then N += 1 end
        end
        return N
    end

    local function songId(Song, Index)
        return Song.Id or Song.id or Song.Title or Song.title or Index
    end

    ------------------------------------------------------------------
    -- Song metadata
    --
    -- Shared songs only carry a single "title" string. The BluuHub song
    -- repository writes "Artist - Song (Detect Tempo Max)", but the direction of
    -- that dash is not consistent: some entries are "Song - Artist". Splitting
    -- automatically therefore guesses wrong roughly half the time, so the split
    -- is only done when the caller supplies an explicit Artist field.
    --
    -- What can be done safely is strip the processing notes that midi2lua
    -- appends, because those are a closed set of known phrases. Everything else
    -- is left untouched and simply scrolls when it does not fit.
    ------------------------------------------------------------------
    local NOISE_PATTERNS = {
        "detect tempo[^)]*",
        "detect tempo",
        "piano cover[^)]*",
        "piano tutorial",
        "piano karaoke[^)]*",
        "karaoke[^)]*",
        "sheet music[^)]*",
        "tutorial",
        "very easy",
        "easy",
        "trimmed",
        "original key",
        "female key",
        "male key",
        "with lyrics",
    }

    local function isNoisePhrase(Body)
        local Low = Body:lower()
        for _, Pattern in ipairs(NOISE_PATTERNS) do
            if Low:find(Pattern) then return true end
        end
        return false
    end

    -- Removes trailing "(...)", "[...]" groups that contain only processing
    -- notes. Repeats because some titles stack two of them.
    local function cleanSongTitle(Title)
        local Result = tostring(Title or "")
        local Changed = true
        while Changed do
            Changed = false
            local Prefix, Body = Result:match("^(.-)%s*[%(%[]([^%]%)]*)[]%)]%s*$")
            if Prefix and Body and isNoisePhrase(Body) then
                Result = Prefix
                Changed = true
            end
        end
        return (Result:gsub("%s+$", ""))
    end

    -- First meaningful trailing "(...)" group, used as a subtitle when the
    -- caller did not provide an artist. "Detect Tempo" notes are meaningless to
    -- a listener, but "Piano Cover by Riyandi Kusuma" is genuinely useful.
    local function deriveDescriptor(Title)
        local Groups = {}
        for Body in tostring(Title or ""):gmatch("[%(%[]([^%]%)]*)[]%)]") do
            Groups[#Groups + 1] = Body
        end
        for Index = #Groups, 1, -1 do
            local Body = Groups[Index]:gsub("^%s+", ""):gsub("%s+$", "")
            if Body ~= "" and not isNoisePhrase(Body) then
                return Body
            end
        end
        return nil
    end

    local function songArtist(Song)
        local Explicit = Song.Artist or Song.artist or Song.Subtitle or Song.subtitle
        if Explicit and Explicit ~= "" then return tostring(Explicit) end

        local Descriptor = deriveDescriptor(Song.Title or Song.title)
        if Descriptor then return Descriptor end

        -- Fallback: real data is better than an empty line.
        local Bits = {}
        local Bpm = tonumber(Song.Bpm or Song.bpm)
        if Bpm then Bits[#Bits + 1] = Bpm .. " BPM" end
        local Genre = Song.Genre or Song.genre
        if Genre and Genre ~= "" then Bits[#Bits + 1] = tostring(Genre) end
        if #Bits > 0 then return table.concat(Bits, "  ·  ") end
        return ""
    end

    -- Duration is absent from shared songs, but every event stream is a list of
    -- rests with beat counts, so the real length is derivable.
    local function songSeconds(Song)
        local Direct = tonumber(Song.Seconds or Song.seconds)
        if Direct and Direct > 0 then return Direct end

        local Events = Song.Events or Song.events or Song.ev
        if type(Events) == "table" then
            local Bpm = tonumber(Song.Bpm or Song.bpm) or 120
            local Beats = 0
            for _, Event in ipairs(Events) do
                if type(Event) == "table" and Event.t == "r" then
                    Beats += tonumber(Event.b) or 0
                end
            end
            if Beats > 0 then return Beats * 60 / Bpm end
        end
        return 0
    end

    local function songDuration(Song)
        local Given = Song.Duration or Song.DurationText or Song.dur
        if Given and tostring(Given) ~= "" then return tostring(Given) end
        local Seconds = songSeconds(Song)
        if Seconds > 0 then return formatTime(Seconds) end
        return ""
    end

    local function matchesQuery(Song)
        local Q = Player.SearchQuery
        if Q == "" then return true end
        local Fields = {
            Song.Title or Song.title,
            Song.Artist or Song.artist,
            Song.Subtitle or Song.subtitle,
            Song.Genre or Song.genre,
        }
        for _, Field in ipairs(Fields) do
            if Field and tostring(Field):lower():find(Q, 1, true) then return true end
        end
        return false
    end

    local function createEqualizer(Parent)
        local Holder = New("Frame", {
            Size = UDim2.new(0, 22, 0, 16),
            Position = UDim2.new(1, -12, 0.5, 0),
            AnchorPoint = Vector2.new(1, 0.5),
            BackgroundTransparency = 1,
            Parent = Parent,
        })
        for I, H in ipairs({ 7, 14, 10, 6 }) do
            Creator.NewRoundFrame(99, "Squircle", {
                Size = UDim2.new(0, 3, 0, H),
                Position = UDim2.new(0, (I - 1) * 5, 1, 0),
                AnchorPoint = Vector2.new(0, 1),
                ThemeTag = { ImageColor3 = "Primary" },
                ImageTransparency = I == 4 and 0.55 or 0,
                Parent = Holder,
            })
        end
        return Holder
    end

    local function renderSongs(SongsList, ShowBackHeader, BackTitle)
        clearScroll()
        local Order = 0

        -- A shared library can hold hundreds of songs. Instantiating a row for
        -- every one of them costs thousands of GUI objects and measurably drops
        -- the frame rate, so only a window of rows is built at a time and the
        -- rest are paged in as the user scrolls to the bottom.
        local Total = 0
        for _, Song in ipairs(SongsList or {}) do
            if matchesQuery(Song) then Total += 1 end
        end

        local Rendered = 0
        local Target = math.min(Total, Player.RenderLimit)

        if ShowBackHeader then
            Order += 1
            local BackBtn = New("TextButton", {
                Size = UDim2.new(1, 0, 0, 28),
                BackgroundTransparency = 1,
                Text = "",
                LayoutOrder = Order,
                Parent = ListScroll,
            })
            New("TextLabel", {
                Text = "<  " .. tostring(BackTitle or "Playlists"),
                TextSize = 12,
                FontFace = Font.new(Creator.Font, Enum.FontWeight.SemiBold),
                TextXAlignment = "Left",
                TextTruncate = "AtEnd",
                BackgroundTransparency = 1,
                Size = UDim2.new(1, -12, 1, 0),
                Position = UDim2.new(0, 8, 0, 0),
                ThemeTag = { TextColor3 = "Primary" },
                Parent = BackBtn,
            })
            BackBtn.MouseButton1Click:Connect(function()
                Player.SelectedPlaylist = nil
                Player:RefreshList(true)
            end)
        end

        for Index, Song in ipairs(SongsList or {}) do
            if Rendered >= Target then break end
            if matchesQuery(Song) then
                Rendered += 1
                Order += 1
                local Id = songId(Song, Index)
                local IsActive = (Player.ActiveId ~= nil and Player.ActiveId == Id)

                local Row = New("TextButton", {
                    Size = UDim2.new(1, 0, 0, RowHeight),
                    BackgroundTransparency = 1,
                    Text = "",
                    LayoutOrder = Order,
                    Parent = ListScroll,
                })

                -- Single rounded surface for both states; no second outline layer,
                -- which used to leave a visible hard edge around the highlight.
                local Bg = Creator.NewRoundFrame(18, "Squircle", {
                    Size = UDim2.new(1, 0, 1, 0),
                    ThemeTag = { ImageColor3 = "Text" },
                    ImageTransparency = IsActive and 0.88 or 1,
                    Parent = Row,
                })

                local TextX = IsActive and 34 or 10
                if IsActive then
                    local Ring = Creator.NewRoundFrame(99, "Squircle", {
                        Size = UDim2.new(0, 18, 0, 18),
                        Position = UDim2.new(0, 9, 0.5, 0),
                        AnchorPoint = Vector2.new(0, 0.5),
                        ThemeTag = { ImageColor3 = "Primary" },
                        ImageTransparency = 0.15,
                        Parent = Row,
                    })
                    local Img, RSize, ROff = resolveIcon(Player.Playing and "pause" or "play")
                    New("ImageLabel", {
                        Image = Img,
                        ImageRectSize = RSize,
                        ImageRectOffset = ROff,
                        Size = UDim2.new(0, 10, 0, 10),
                        Position = UDim2.new(0.5, 0, 0.5, 0),
                        AnchorPoint = Vector2.new(0.5, 0.5),
                        BackgroundTransparency = 1,
                        ImageColor3 = Color3.new(1, 1, 1),
                        Parent = Ring,
                    })
                end

                -- Reserve exactly the width the trailing controls occupy so the title
                -- and subtitle can never run underneath the duration or play button.
                local RightReserve = IsActive and 34 or 74
                local RowTitle = New("TextLabel", {
                    Text = tostring(cleanSongTitle(Song.Title or Song.title)),
                    TextSize = 13,
                    FontFace = Font.new(Creator.Font, Enum.FontWeight.SemiBold),
                    TextXAlignment = "Left",
                    TextTruncate = "AtEnd",
                    BackgroundTransparency = 1,
                    Size = UDim2.new(1, -(TextX + RightReserve), 0, 17),
                    Position = UDim2.new(0, TextX, 0, 4),
                    ThemeTag = { TextColor3 = "Text" },
                    Parent = Row,
                })
                -- Only the active row scrolls on its own; the rest wait for hover.
                local TitleScroll = attachMarquee(RowTitle, IsActive)

                local RowSubtitle = New("TextLabel", {
                    Text = tostring(songArtist(Song) or ""),
                    TextSize = 11,
                    FontFace = Font.new(Creator.Font, Enum.FontWeight.Regular),
                    TextXAlignment = "Left",
                    TextTruncate = "AtEnd",
                    BackgroundTransparency = 1,
                    Size = UDim2.new(1, -(TextX + RightReserve), 0, 14),
                    Position = UDim2.new(0, TextX, 0, 21),
                    ThemeTag = { TextColor3 = "Placeholder" },
                    Parent = Row,
                })
                local SubScroll = attachMarquee(RowSubtitle, false)

                if IsActive then
                    createEqualizer(Row)
                else
                    New("TextLabel", {
                        Text = songDuration(Song),
                        TextSize = 12,
                        FontFace = Font.new(Creator.Font, Enum.FontWeight.Medium),
                        TextXAlignment = "Right",
                        TextTruncate = "AtEnd",
                        BackgroundTransparency = 1,
                        Size = UDim2.new(0, 34, 1, 0),
                        Position = UDim2.new(1, -70, 0, 0),
                        ThemeTag = { TextColor3 = "Placeholder" },
                        Parent = Row,
                    })

                    local PlayBtn = New("TextButton", {
                        Size = UDim2.new(0, 22, 0, 22),
                        Position = UDim2.new(1, -30, 0.5, 0),
                        AnchorPoint = Vector2.new(0, 0.5),
                        BackgroundTransparency = 1,
                        Text = "",
                        AutoButtonColor = false,
                        Parent = Row,
                    })
                    Creator.NewRoundFrame(6, "Squircle", {
                        Size = UDim2.new(1, 0, 1, 0),
                        ThemeTag = { ImageColor3 = "Text" },
                        ImageTransparency = 0.88,
                        Parent = PlayBtn,
                    })
                    makeThemedIcon(PlayBtn, "play", 9, "Text", 0, 0, Vector2.new(0.5, 0.5))

                    New("Frame", {
                        Size = UDim2.new(1, -16, 0, 1),
                        Position = UDim2.new(0, 8, 1, 0),
                        BorderSizePixel = 0,
                        BackgroundTransparency = 0.93,
                        ThemeTag = { BackgroundColor3 = "Text" },
                        Parent = Row,
                    })

                    PlayBtn.MouseButton1Click:Connect(function()
                        Player:PlaySong(Song, Index)
                    end)
                end

                Row.MouseEnter:Connect(function()
                    if not IsActive then Tween(Bg, 0.12, { ImageTransparency = 0.94 }):Play() end
                    if not IsActive then
                        TitleScroll.Start()
                        SubScroll.Start()
                    end
                end)
                Row.MouseLeave:Connect(function()
                    if not IsActive then Tween(Bg, 0.12, { ImageTransparency = 1 }):Play() end
                    if not IsActive then
                        TitleScroll.Halt()
                        SubScroll.Halt()
                    end
                end)
                Row.MouseButton1Click:Connect(function()
                    Player:PlaySong(Song, Index)
                end)
            end
        end

        if Rendered == 0 then
            New("TextLabel", {
                Text = "No songs found",
                TextSize = 13,
                FontFace = Font.new(Creator.Font, Enum.FontWeight.Medium),
                BackgroundTransparency = 1,
                Size = UDim2.new(1, 0, 0, 40),
                ThemeTag = { TextColor3 = "Placeholder" },
                Parent = ListScroll,
            })
        elseif Rendered < Total then
            Order += 1
            local Remaining = Total - Rendered
            local MoreBtn = New("TextButton", {
                Size = UDim2.new(1, 0, 0, 30),
                BackgroundTransparency = 1,
                Text = "",
                LayoutOrder = Order,
                Parent = ListScroll,
            })
            New("TextLabel", {
                Text = ("Show %d more"):format(math.min(Remaining, Player.RenderStep)),
                TextSize = 12,
                FontFace = Font.new(Creator.Font, Enum.FontWeight.SemiBold),
                TextXAlignment = "Center",
                BackgroundTransparency = 1,
                Size = UDim2.new(1, 0, 1, 0),
                ThemeTag = { TextColor3 = "Primary" },
                Parent = MoreBtn,
            })
            MoreBtn.MouseButton1Click:Connect(function()
                Player.RenderLimit += Player.RenderStep
                renderSongs(SongsList, ShowBackHeader, BackTitle)
            end)
        end
    end

    local function renderPlaylists()
        clearScroll()
        local Count = 0
        for Index, Pl in ipairs(Player.Playlists or {}) do
            Count += 1
            local Name = Pl.Name or tostring(Pl)
            local PlSongs = Pl.Songs or {}

            local Row = New("TextButton", {
                Size = UDim2.new(1, 0, 0, RowHeight),
                BackgroundTransparency = 1,
                Text = "",
                LayoutOrder = Index,
                Parent = ListScroll,
            })

            local Bg = Creator.NewRoundFrame(8, "Squircle", {
                Size = UDim2.new(1, 0, 1, 0),
                ThemeTag = { ImageColor3 = "Text" },
                ImageTransparency = 1,
                Parent = Row,
            })

            local FolderIcon = makeThemedIcon(Row, "folder", 15, "Primary", 10, 0, Vector2.new(0, 0.5))
            FolderIcon.Position = UDim2.new(0, 10, 0.5, 0)

            New("TextLabel", {
                Text = Name,
                TextSize = 13,
                FontFace = Font.new(Creator.Font, Enum.FontWeight.SemiBold),
                TextXAlignment = "Left",
                TextTruncate = "AtEnd",
                BackgroundTransparency = 1,
                Size = UDim2.new(1, -100, 1, 0),
                Position = UDim2.new(0, 32, 0, 0),
                ThemeTag = { TextColor3 = "Text" },
                Parent = Row,
            })

            New("TextLabel", {
                Text = tostring(#PlSongs) .. " songs",
                TextSize = 11,
                FontFace = Font.new(Creator.Font, Enum.FontWeight.Regular),
                TextXAlignment = "Right",
                BackgroundTransparency = 1,
                Size = UDim2.new(0, 60, 1, 0),
                Position = UDim2.new(1, -68, 0, 0),
                ThemeTag = { TextColor3 = "Placeholder" },
                Parent = Row,
            })

            Row.MouseEnter:Connect(function()
                Tween(Bg, 0.12, { ImageTransparency = 0.93 }):Play()
            end)
            Row.MouseLeave:Connect(function()
                Tween(Bg, 0.12, { ImageTransparency = 1 }):Play()
            end)
            Row.MouseButton1Click:Connect(function()
                Player.SelectedPlaylist = Name
                Player:RefreshList(true)
            end)
        end

        if Count == 0 then
            New("TextLabel", {
                Text = "No playlists yet",
                TextSize = 13,
                FontFace = Font.new(Creator.Font, Enum.FontWeight.Medium),
                BackgroundTransparency = 1,
                Size = UDim2.new(1, 0, 0, 40),
                ThemeTag = { TextColor3 = "Placeholder" },
                Parent = ListScroll,
            })
        end
    end

    ------------------------------------------------------------------
    -- Settings view: add song form + playback preferences
    ------------------------------------------------------------------
    local settingsState = {
        SongTitle = "",
        SongUrl = "",
    }

    local function makeSettingLabel(Parent, Text, Y, Size, Weight, ColorTag)
        return New("TextLabel", {
            Text = Text,
            TextSize = Size or 11,
            FontFace = Font.new(Creator.Font, Weight or Enum.FontWeight.Medium),
            TextXAlignment = "Left",
            TextTruncate = "AtEnd",
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 14),
            Position = UDim2.new(0, 0, 0, Y),
            ThemeTag = { TextColor3 = ColorTag or "Placeholder" },
            Parent = Parent,
        })
    end

    local function makeSettingInput(Parent, Placeholder, Y, OnText)
        local Holder = New("Frame", {
            Size = UDim2.new(1, 0, 0, 26),
            Position = UDim2.new(0, 0, 0, Y),
            BackgroundTransparency = 1,
            Parent = Parent,
        })
        Creator.NewRoundFrame(7, "Squircle", {
            Size = UDim2.new(1, 0, 1, 0),
            ThemeTag = { ImageColor3 = "Text" },
            ImageTransparency = 0.94,
            Parent = Holder,
        })
        local Box = New("TextBox", {
            Text = "",
            PlaceholderText = Placeholder,
            TextSize = 12,
            FontFace = Font.new(Creator.Font, Enum.FontWeight.Regular),
            TextXAlignment = "Left",
            ClearTextOnFocus = false,
            ClipsDescendants = true,
            BackgroundTransparency = 1,
            Size = UDim2.new(1, -16, 1, 0),
            Position = UDim2.new(0, 8, 0, 0),
            ThemeTag = {
                TextColor3 = "Text",
                PlaceholderColor3 = "Placeholder",
            },
            Parent = Holder,
        })
        Box:GetPropertyChangedSignal("Text"):Connect(function()
            OnText(tostring(Box.Text or ""))
        end)
        return Box
    end

    local function makeSettingToggle(Parent, LabelText, Y, Initial, OnChanged)
        -- The row itself is the hit target, so it must span the full width; the
        -- switch is anchored to the right edge of that same row.
        local Row = New("TextButton", {
            Size = UDim2.new(1, 0, 0, 26),
            Position = UDim2.new(0, 0, 0, Y),
            BackgroundTransparency = 1,
            Text = "",
            AutoButtonColor = false,
            Parent = Parent,
        })

        local State = Initial == true

        New("TextLabel", {
            Text = LabelText,
            TextSize = 12,
            FontFace = Font.new(Creator.Font, Enum.FontWeight.Medium),
            TextXAlignment = "Left",
            BackgroundTransparency = 1,
            Size = UDim2.new(1, -40, 1, 0),
            ThemeTag = { TextColor3 = "Text" },
            Parent = Row,
        })

        local Track = Creator.NewRoundFrame(99, "Squircle", {
            Size = UDim2.new(0, 28, 0, 15),
            Position = UDim2.new(1, 0, 0.5, 0),
            AnchorPoint = Vector2.new(1, 0.5),
            ThemeTag = { ImageColor3 = State and "Primary" or "Text" },
            ImageTransparency = State and 0.15 or 0.80,
            Parent = Row,
        })

        local Knob = Creator.NewRoundFrame(99, "Squircle", {
            Size = UDim2.new(0, 11, 0, 11),
            Position = UDim2.new(State and 1 or 0, State and -2 or 2, 0.5, 0),
            AnchorPoint = Vector2.new(State and 1 or 0, 0.5),
            ImageColor3 = Color3.new(1, 1, 1),
            Parent = Track,
        })

        local function apply()
            Creator.AddThemeObject(Track, { ImageColor3 = State and "Primary" or "Text" })
            Track.ImageTransparency = State and 0.15 or 0.80
            local Target = State and UDim2.new(1, -2, 0.5, 0) or UDim2.new(0, 2, 0.5, 0)
            local TargetAnchor = State and Vector2.new(1, 0.5) or Vector2.new(0, 0.5)
            Knob.AnchorPoint = TargetAnchor
            Tween(Knob, 0.16, { Position = Target }):Play()
        end

        Row.MouseButton1Click:Connect(function()
            State = not State
            apply()
            if OnChanged then OnChanged(State) end
        end)

        return Row
    end

    local function renderSettings()
        clearScroll()

        local Page = New("Frame", {
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = "Y",
            BackgroundTransparency = 1,
            Parent = ListScroll,
        }, {
            New("UIListLayout", {
                FillDirection = "Vertical",
                Padding = UDim.new(0, 8),
                SortOrder = "LayoutOrder",
            }),
        })

        -- Add song section
        local AddSection = New("Frame", {
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = "Y",
            BackgroundTransparency = 1,
            LayoutOrder = 1,
            Parent = Page,
        }, {
            New("UIListLayout", {
                FillDirection = "Vertical",
                Padding = UDim.new(0, 5),
                SortOrder = "LayoutOrder",
            }),
        })

        makeSettingLabel(AddSection, "ADD SONG", 0, 10, Enum.FontWeight.SemiBold, "Primary").LayoutOrder = 1

        local TitleInput = makeSettingInput(AddSection, "Song title", 0, function(V)
            settingsState.SongTitle = V
        end)
        TitleInput.LayoutOrder = 2

        local CodeInput = makeSettingInput(AddSection, "Paste MIDI2LUA or piano code", 0, function(V)
            settingsState.SongUrl = V
        end)
        CodeInput.LayoutOrder = 3

        local AddRow = New("Frame", {
            Size = UDim2.new(1, 0, 0, 26),
            BackgroundTransparency = 1,
            LayoutOrder = 4,
            Parent = AddSection,
        })

        local AddBtn = New("TextButton", {
            Size = UDim2.new(0, 96, 1, 0),
            BackgroundTransparency = 1,
            Text = "",
            Parent = AddRow,
        })
        Creator.NewRoundFrame(7, "Squircle", {
            Size = UDim2.new(1, 0, 1, 0),
            ThemeTag = { ImageColor3 = "Primary" },
            ImageTransparency = 0.10,
            Parent = AddBtn,
        })
        New("TextLabel", {
            Text = "Add Song",
            TextSize = 12,
            FontFace = Font.new(Creator.Font, Enum.FontWeight.SemiBold),
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 1, 0),
            ThemeTag = { TextColor3 = "Text" },
            Parent = AddBtn,
        })
        AddBtn.MouseButton1Click:Connect(function()
            local T = settingsState.SongTitle:gsub("^%s+", ""):gsub("%s+$", "")
            local C = settingsState.SongUrl:gsub("^%s+", ""):gsub("%s+$", "")
            if T == "" or C == "" then return end
            local Entry = {
                Title = T,
                Subtitle = "",
                Duration = "-",
                Seconds = 0,
                Code = C,
            }
            table.insert(Player.Songs, Entry)
            Player:RefreshList(true)
            TitleInput.Text = ""
            CodeInput.Text = ""
            settingsState.SongTitle = ""
            settingsState.SongUrl = ""
            if Player.Callbacks.OnAddSong then
                Creator.SafeCallback(Player.Callbacks.OnAddSong, Entry)
            end
        end)

        -- Playback preferences
        local PrefSection = New("Frame", {
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = "Y",
            BackgroundTransparency = 1,
            LayoutOrder = 2,
            Parent = Page,
        }, {
            New("UIListLayout", {
                FillDirection = "Vertical",
                Padding = UDim.new(0, 2),
                SortOrder = "LayoutOrder",
            }),
        })

        local PrefTitle = makeSettingLabel(PrefSection, "PLAYBACK", 0, 10, Enum.FontWeight.SemiBold, "Primary")
        PrefTitle.LayoutOrder = 1
        PrefTitle.Size = UDim2.new(1, 0, 0, 18)

        makeSettingToggle(PrefSection, "Humanize timing", 0, Player.Humanize, function(V)
            Player.Humanize = V
            if Player.Callbacks.OnSettingChange then
                Creator.SafeCallback(Player.Callbacks.OnSettingChange, "humanize", V)
            end
        end).LayoutOrder = 2

        makeSettingToggle(PrefSection, "Shuffle queue", 0, Player.Shuffle, function(V)
            Player:SetShuffle(V)
            if Player.Callbacks.OnSettingChange then
                Creator.SafeCallback(Player.Callbacks.OnSettingChange, "shuffle", V)
            end
        end).LayoutOrder = 3
    end

    ------------------------------------------------------------------
    -- Public API
    ------------------------------------------------------------------
    function Player:RefreshList(AnimateIndicator)
        updateRailVisuals(AnimateIndicator)
        if Player.Tab == TAB_SETTINGS then
            renderSettings()
        elseif Player.Tab == TAB_PLAYLIST then
            if Player.SelectedPlaylist then
                local Found = {}
                for _, Pl in ipairs(Player.Playlists or {}) do
                    if (Pl.Name or tostring(Pl)) == Player.SelectedPlaylist then
                        Found = Pl.Songs or {}
                        break
                    end
                end
                renderSongs(Found, true, Player.SelectedPlaylist)
            else
                renderPlaylists()
            end
        else
            renderSongs(Player.Songs, false)
        end
    end

    function Player:SetSongs(Songs)
        Player.Songs = Songs or {}
        -- A whole new library means the previous paging window is meaningless.
        Player.RenderLimit = Config.InitialRows or 50
        Player:RefreshList()
    end

    function Player:SetPlaylists(Playlists)
        Player.Playlists = Playlists or {}
        if Player.Tab == TAB_PLAYLIST then Player:RefreshList(true) end
    end

    function Player:PlaySong(Song, Index)
        local Id = songId(Song, Index)
        Player.ActiveId = Id
        Player.Playing = true
        local Seconds = songSeconds(Song)
        Player:SetNowPlaying(
            cleanSongTitle(Song.Title or Song.title),
            songArtist(Song),
            Seconds > 0 and Seconds or Player.Duration,
            0
        )
        Player:SetPlaying(true)
        Player:SetShuffle(Player.Shuffle)
        Player:RefreshList()
        if Player.Callbacks.OnSelect then
            Creator.SafeCallback(Player.Callbacks.OnSelect, Song, Index)
        end
    end

    function Player:SetNowPlaying(Title, Subtitle, DurationSeconds, PositionSeconds)
        local Label = tostring(Title or "Ready to play")
        if Subtitle and Subtitle ~= "" then
            Label = Label .. "  ·  " .. tostring(Subtitle)
        end
        NowTitle.Text = Label
        if DurationSeconds ~= nil then Player:SetDuration(DurationSeconds) end
        if PositionSeconds ~= nil then Player:SetPosition(PositionSeconds, true) end
    end

    function Player:SetDuration(Seconds)
        Player.Duration = tonumber(Seconds) or 0
        DurationLabel.Text = formatTime(Player.Duration)
    end

    function Player:SetPosition(Seconds, NoAnim)
        Player.Position = tonumber(Seconds) or 0
        ElapsedLabel.Text = formatTime(Player.Position)
        local Frac = Player.Duration > 0 and math.clamp(Player.Position / Player.Duration, 0, 1) or 0
        if NoAnim then
            TrackFill.Size = UDim2.new(Frac, 0, 0, 4)
            TrackKnob.Position = UDim2.new(Frac, 0, 0.5, 0)
        else
            Tween(TrackFill, 0.15, { Size = UDim2.new(Frac, 0, 0, 4) }):Play()
            Tween(TrackKnob, 0.15, { Position = UDim2.new(Frac, 0, 0.5, 0) }):Play()
        end
    end

    function Player:SetPlaying(IsPlaying)
        Player.Playing = IsPlaying == true
        local Img, RSize, ROff = resolveIcon(Player.Playing and "pause" or "play")
        PlayCtl.Icon.Image = Img
        PlayCtl.Icon.ImageRectSize = RSize
        PlayCtl.Icon.ImageRectOffset = ROff
    end

    function Player:SetLoop(IsLoop)
        Player.Loop = IsLoop == true
        -- Two distinct glyphs: plain repeat when off, "repeat one" when on, so the
        -- state is readable without relying on colour alone.
        local Img, RSize, ROff = resolveIcon(Player.Loop and "repeat-1" or "repeat")
        LoopCtl.Icon.Image = Img
        LoopCtl.Icon.ImageRectSize = RSize
        LoopCtl.Icon.ImageRectOffset = ROff
        Creator.AddThemeObject(LoopCtl.Icon, {
            ImageColor3 = Player.Loop and "Primary" or "Text",
        })
    end

    function Player:SetShuffle(IsShuffle)
        Player.Shuffle = IsShuffle == true
        -- The icon pack has no crossed-out shuffle glyph, so state is carried by
        -- colour: muted when off, Primary when on. This mirrors the loop button,
        -- which additionally swaps glyph because lucide ships "repeat-1".
        Creator.AddThemeObject(ShuffleCtl.Icon, {
            ImageColor3 = Player.Shuffle and "Primary" or "Text",
        })
    end

    function Player:SelectTab(TabId)
        if TabId ~= TAB_RECENT and TabId ~= TAB_PLAYLIST and TabId ~= TAB_SETTINGS then
            TabId = TAB_RECENT
        end
        Player.Tab = TabId
        Player.SelectedPlaylist = nil
        Player:RefreshList(true)
        if Player.Callbacks.OnTabChange then
            Creator.SafeCallback(Player.Callbacks.OnTabChange, Player.Tab)
        end
    end

    function Player:GetRowCount()
        return rowCount()
    end

    ------------------------------------------------------------------
    -- Wire events
    ------------------------------------------------------------------
    RecentTab.Button.MouseButton1Click:Connect(function()
        Player:SelectTab(TAB_RECENT)
    end)
    PlaylistTab.Button.MouseButton1Click:Connect(function()
        Player:SelectTab(TAB_PLAYLIST)
    end)
    SettingsTab.Button.MouseButton1Click:Connect(function()
        Player:SelectTab(TAB_SETTINGS)
    end)

    SearchBox:GetPropertyChangedSignal("Text"):Connect(function()
        Player.SearchQuery = tostring(SearchBox.Text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
        -- A new query changes the result set, so the paging window starts over.
        Player.RenderLimit = Config.InitialRows or 50
        if Player.Tab == TAB_SETTINGS then return end
        if Player.Tab == TAB_PLAYLIST and not Player.SelectedPlaylist and Player.SearchQuery ~= "" then
            renderSongs(Player.Songs, false)
        else
            Player:RefreshList()
        end
        if Player.Callbacks.OnSearch then
            Creator.SafeCallback(Player.Callbacks.OnSearch, SearchBox.Text)
        end
    end)

    PlayCtl.Button.MouseButton1Click:Connect(function()
        Player:SetPlaying(not Player.Playing)
        Player:RefreshList()
        if Player.Callbacks.OnPlayPause then
            Creator.SafeCallback(Player.Callbacks.OnPlayPause, Player.Playing)
        end
    end)
    PrevCtl.Button.MouseButton1Click:Connect(function()
        if Player.Callbacks.OnPrev then Creator.SafeCallback(Player.Callbacks.OnPrev) end
    end)
    NextCtl.Button.MouseButton1Click:Connect(function()
        if Player.Callbacks.OnNext then Creator.SafeCallback(Player.Callbacks.OnNext) end
    end)
    LoopCtl.Button.MouseButton1Click:Connect(function()
        Player:SetLoop(not Player.Loop)
        if Player.Callbacks.OnLoop then Creator.SafeCallback(Player.Callbacks.OnLoop, Player.Loop) end
    end)
    ShuffleCtl.Button.MouseButton1Click:Connect(function()
        Player:SetShuffle(not Player.Shuffle)
        if Player.Callbacks.OnShuffle then Creator.SafeCallback(Player.Callbacks.OnShuffle, Player.Shuffle) end
        if Player.Callbacks.OnSettingChange then
            Creator.SafeCallback(Player.Callbacks.OnSettingChange, "shuffle", Player.Shuffle)
        end
    end)

    -- Seek bar: click to jump, drag to scrub. Touch targets need more room than
    -- the 4px visual bar, so the holder stays 20px tall and the bar is centred
    -- inside it. InputChanged is used instead of InputBegan only, which is what
    -- made the old slider click-only on both PC and mobile.
    local ScrubConnection = nil
    local ScrubEndConnection = nil
    local ScrubToken = 0

    local function seekToScreenX(ScreenX)
        local Width = math.max(TrackHolder.AbsoluteSize.X, 1)
        local Frac = math.clamp((ScreenX - TrackHolder.AbsolutePosition.X) / Width, 0, 1)
        Player:SetPosition(Frac * Player.Duration, true)
        if Player.Callbacks.OnSeek then
            Creator.SafeCallback(Player.Callbacks.OnSeek, Frac)
        end
    end

    local function endScrub()
        ScrubToken += 1
        if ScrubConnection then
            ScrubConnection:Disconnect()
            ScrubConnection = nil
        end
        if ScrubEndConnection then
            ScrubEndConnection:Disconnect()
            ScrubEndConnection = nil
        end
        Tween(TrackKnob, 0.10, { Size = UDim2.new(0, 10, 0, 10) }):Play()
    end

    TrackHolder.InputBegan:Connect(function(Input)
        local IsTouch = Input.UserInputType == Enum.UserInputType.Touch
        if not IsTouch and Input.UserInputType ~= Enum.UserInputType.MouseButton1 then
            return
        end

        ScrubToken += 1
        local Token = ScrubToken

        Tween(TrackKnob, 0.10, { Size = UDim2.new(0, 13, 0, 13) }):Play()
        seekToScreenX(Input.Position.X)

        if ScrubConnection then ScrubConnection:Disconnect() end
        ScrubConnection = UserInputService.InputChanged:Connect(function(Moved)
            if Token ~= ScrubToken then return end
            -- Touch keeps the same InputObject while dragging; the mouse reports a
            -- separate MouseMovement object, so each needs its own match rule.
            if IsTouch then
                if Moved ~= Input then return end
            elseif Moved.UserInputType ~= Enum.UserInputType.MouseMovement then
                return
            end
            seekToScreenX(Moved.Position.X)
        end)

        if ScrubEndConnection then ScrubEndConnection:Disconnect() end
        ScrubEndConnection = UserInputService.InputEnded:Connect(function(Ended)
            if IsTouch then
                if Ended ~= Input then return end
            elseif Ended.UserInputType ~= Enum.UserInputType.MouseButton1 then
                return
            end
            endScrub()
        end)
    end)

    TrackHolder.MouseEnter:Connect(function()
        if not ScrubConnection then
            Tween(TrackKnob, 0.10, { Size = UDim2.new(0, 12, 0, 12) }):Play()
        end
    end)
    TrackHolder.MouseLeave:Connect(function()
        if not ScrubConnection then
            Tween(TrackKnob, 0.10, { Size = UDim2.new(0, 10, 0, 10) }):Play()
        end
    end)

    Player.ElementFrame = Wrapper
    Player.UIElements.Wrapper = Wrapper
    Player.UIElements.Card = Card
    Player.UIElements.Indicator = Indicator

    Player:SetDuration(Player.Duration)
    Player:SetPosition(Player.Position, true)
    Player:SetPlaying(Player.Playing)
    Player:SetLoop(Player.Loop)
    Player:SetShuffle(Player.Shuffle)
    if Config.NowTitle then
        Player:SetNowPlaying(Config.NowTitle, Config.NowSubtitle, Player.Duration, Player.Position)
    end
    Player:RefreshList(false)

    return Player.__type, Player
end

return Element
