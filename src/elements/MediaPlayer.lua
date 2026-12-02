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
        Shuffle = false,
        Volume = 100,
        Humanize = false,
        Position = Config.Position or 0,
        Duration = Config.Duration or 0,
        Callbacks = {
            OnSelect = Config.OnSelect,
            OnPlayPause = Config.OnPlayPause,
            OnPrev = Config.OnPrev,
            OnNext = Config.OnNext,
            OnLoop = Config.OnLoop,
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
        Size = UDim2.new(1, -158, 0, 18),
        Position = UDim2.new(0, 12, 0, 9),
        ThemeTag = { TextColor3 = "Text" },
        Parent = BarFrame,
    })

    local TrackHolder = New("Frame", {
        Size = UDim2.new(1, -162, 0, 12),
        Position = UDim2.new(0, 12, 0, 29),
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
        Position = UDim2.new(0, 12, 0, 44),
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
        Position = UDim2.new(1, -150, 0, 44),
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

    local LoopCtl = makeTransportBtn("repeat", -114, false)
    local PrevCtl = makeTransportBtn("skip-back", -84, false)
    local PlayCtl = makeTransportBtn("play", -42, true)
    local NextCtl = makeTransportBtn("skip-forward", -10, false)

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

    local function matchesQuery(Song)
        local Q = Player.SearchQuery
        if Q == "" then return true end
        local T = tostring(Song.Title or ""):lower()
        local S = tostring(Song.Subtitle or ""):lower()
        return T:find(Q, 1, true) ~= nil or S:find(Q, 1, true) ~= nil
    end

    local function songId(Song, Index)
        return Song.Id or Song.Title or Index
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

        local Rendered = 0
        for Index, Song in ipairs(SongsList or {}) do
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
                New("TextLabel", {
                    Text = tostring(Song.Title or ""),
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

                New("TextLabel", {
                    Text = tostring(Song.Subtitle or ""),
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

                if IsActive then
                    createEqualizer(Row)
                else
                    New("TextLabel", {
                        Text = tostring(Song.Duration or ""),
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
                end)
                Row.MouseLeave:Connect(function()
                    if not IsActive then Tween(Bg, 0.12, { ImageTransparency = 1 }):Play() end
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
            Player.Shuffle = V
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
        Player:SetNowPlaying(Song.Title, Song.Subtitle, Song.Seconds or Player.Duration, 0)
        Player:SetPlaying(true)
        Player:RefreshList()
        if Player.Callbacks.OnSelect then
            Creator.SafeCallback(Player.Callbacks.OnSelect, Song, Index)
        end
    end

    function Player:SetNowPlaying(Title, Subtitle, DurationSeconds, PositionSeconds)
        local Label = tostring(Title or "Ready to play")
        if Subtitle and Subtitle ~= "" then
            Label = Label .. " - " .. tostring(Subtitle)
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

    TrackHolder.InputBegan:Connect(function(Input)
        if Input.UserInputType ~= Enum.UserInputType.MouseButton1
            and Input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end
        local Frac = math.clamp(
            (Input.Position.X - TrackHolder.AbsolutePosition.X) / math.max(TrackHolder.AbsoluteSize.X, 1),
            0, 1
        )
        Player:SetPosition(Frac * Player.Duration, true)
        if Player.Callbacks.OnSeek then
            Creator.SafeCallback(Player.Callbacks.OnSeek, Frac)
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
    if Config.NowTitle then
        Player:SetNowPlaying(Config.NowTitle, Config.NowSubtitle, Player.Duration, Player.Position)
    end
    Player:RefreshList(false)

    return Player.__type, Player
end

return Element
