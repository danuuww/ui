local Creator = require("../modules/Creator")
local New = Creator.New
local Tween = Creator.Tween

local Element = {}

-- Unified media player card:
--   Header row  : left title + top-right search bar
--   Single card : left rail (Recent / Playlist) | right scrollable list (5 rows visible)
--                 bottom transport bar (title, progress + times, loop / prev / play-pause / next)
-- Built as one element so WindUI lays it out as a single clean card without splitting
-- the rail, list and transport across vertical gaps.
function Element:New(Config)
    local NewElements = Config.Window and Config.Window.NewElements
    local CardRadius = Config.Radius or (NewElements and 16 or 12)
    local RailWidth = Config.RailWidth or 112
    local VisibleRows = Config.VisibleRows or 5
    local RowHeight = 39
    local RowGap = 1
    local ListPad = 4
    local SplitHeight = (VisibleRows * RowHeight) + ((VisibleRows - 1) * RowGap) + (ListPad * 2)
    local BarHeight = 67
    local CardHeight = SplitHeight + 1 + BarHeight

    local Player = {
        __type = "MediaPlayer",
        Title = Config.Title or "Music Player",
        Tab = "recent",          -- "recent" | "playlist"
        SelectedPlaylist = nil,  -- name of opened playlist, nil = playlist directory view
        SearchQuery = "",
        Songs = Config.Songs or {},         -- { Title, Subtitle, Duration, Seconds, Id }
        Playlists = Config.Playlists or {}, -- { { Name = "...", Songs = { ... } }, ... }
        ActiveId = Config.ActiveId,
        Playing = Config.Playing == true,
        Loop = Config.Loop == true,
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

    -- Outer wrapper (header + card)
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
    -- Header Row: left title + right search box
    ------------------------------------------------------------------
    local HeaderRow = New("Frame", {
        Size = UDim2.new(1, 0, 0, 30),
        BackgroundTransparency = 1,
        LayoutOrder = 1,
        Parent = Wrapper,
    })

    local TitleLabel = New("TextLabel", {
        Text = Player.Title,
        TextSize = 20,
        FontFace = Font.new(Creator.Font, Enum.FontWeight.SemiBold),
        TextXAlignment = "Left",
        TextTruncate = "AtEnd",
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -166, 1, 0),
        Position = UDim2.new(0, 2, 0, 0),
        ThemeTag = {
            TextColor3 = "Text",
        },
        Parent = HeaderRow,
    })

    local SearchHolder = New("Frame", {
        Size = UDim2.new(0, 156, 0, 28),
        Position = UDim2.new(1, 0, 0.5, 0),
        AnchorPoint = Vector2.new(1, 0.5),
        BackgroundTransparency = 1,
        Parent = HeaderRow,
    })

    Creator.NewRoundFrame(9, "Squircle", {
        Size = UDim2.new(1, 0, 1, 0),
        ThemeTag = { ImageColor3 = "ElementBackground" },
        ImageTransparency = 0.92,
        Parent = SearchHolder,
    })

    Creator.NewRoundFrame(9, NewElements and "Glass-1" or "SquircleOutline", {
        Size = UDim2.new(1, 0, 1, 0),
        ThemeTag = {
            ImageColor3 = "SectionBoxBorder",
        },
        ImageTransparency = 0.82,
        Parent = SearchHolder,
    })

    local SearchImg, SearchRectSize, SearchRectOff = resolveIcon("search")
    New("ImageLabel", {
        Image = SearchImg,
        ImageRectSize = SearchRectSize,
        ImageRectOffset = SearchRectOff,
        Size = UDim2.new(0, 13, 0, 13),
        Position = UDim2.new(0, 9, 0.5, 0),
        AnchorPoint = Vector2.new(0, 0.5),
        BackgroundTransparency = 1,
        ThemeTag = { ImageColor3 = "Placeholder" },
        Parent = SearchHolder,
    })

    local SearchBox = New("TextBox", {
        Text = "",
        PlaceholderText = Config.SearchPlaceholder or "Cari musik...",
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
    -- Unified Card
    ------------------------------------------------------------------
    local Card = Creator.NewRoundFrame(CardRadius, "Squircle", {
        Name = "MediaPlayerCard",
        Size = UDim2.new(1, 0, 0, CardHeight),
        ClipsDescendants = true,
        LayoutOrder = 2,
        ThemeTag = {
            ImageColor3 = "ElementBackground",
        },
        ImageTransparency = 0.93,
        Parent = Wrapper,
    })

    Creator.NewRoundFrame(CardRadius, NewElements and "Glass-1" or "SquircleOutline", {
        Name = "CardBorder",
        Size = UDim2.new(1, 0, 1, 0),
        ZIndex = 5,
        ThemeTag = {
            ImageColor3 = "SectionBoxBorder",
        },
        ImageTransparency = 0.78,
        Parent = Card,
    })

    ------------------------------------------------------------------
    -- Upper Split Area (Left Rail + Right List)
    ------------------------------------------------------------------
    local SplitArea = New("Frame", {
        Name = "SplitArea",
        Size = UDim2.new(1, 0, 0, SplitHeight),
        BackgroundTransparency = 1,
        Parent = Card,
    })

    local RailPanel = New("Frame", {
        Name = "LeftRail",
        Size = UDim2.new(0, RailWidth, 1, 0),
        BackgroundTransparency = 1,
        ClipsDescendants = true,
        Parent = SplitArea,
    })

    -- Subtle darker tint for the left rail so it separates visually inside the card.
    New("Frame", {
        Size = UDim2.new(1, 0, 1, 0),
        BorderSizePixel = 0,
        BackgroundTransparency = 0.72,
        ThemeTag = { BackgroundColor3 = "Background" },
        Parent = RailPanel,
    })

    local RailContent = New("Frame", {
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        Parent = RailPanel,
    }, {
        New("UIPadding", {
            PaddingTop = UDim.new(0, 8),
            PaddingLeft = UDim.new(0, 8),
            PaddingRight = UDim.new(0, 8),
            PaddingBottom = UDim.new(0, 8),
        }),
        New("UIListLayout", {
            FillDirection = "Vertical",
            Padding = UDim.new(0, 4),
            SortOrder = "LayoutOrder",
        }),
    })

    local function makeRailButton(Id, LabelText, IconName, Order)
        local Btn = New("TextButton", {
            Name = Id,
            Size = UDim2.new(1, 0, 0, 34),
            BackgroundTransparency = 1,
            Text = "",
            LayoutOrder = Order,
            Parent = RailContent,
        })

        local Bg = Creator.NewRoundFrame(8, "Squircle", {
            Name = "Bg",
            Size = UDim2.new(1, 0, 1, 0),
            ThemeTag = { ImageColor3 = "Text" },
            ImageTransparency = 1,
            Parent = Btn,
        })

        local Border = Creator.NewRoundFrame(8, "Glass-1.4", {
            Name = "Border",
            Size = UDim2.new(1, 0, 1, 0),
            ThemeTag = { ImageColor3 = "Text" },
            ImageTransparency = 1,
            Parent = Btn,
        })

        local Img, RectSize, RectOff = resolveIcon(IconName)
        local IconImg = New("ImageLabel", {
            Image = Img,
            ImageRectSize = RectSize,
            ImageRectOffset = RectOff,
            Size = UDim2.new(0, 14, 0, 14),
            Position = UDim2.new(0, 10, 0.5, 0),
            AnchorPoint = Vector2.new(0, 0.5),
            BackgroundTransparency = 1,
            ThemeTag = { ImageColor3 = "Placeholder" },
            Parent = Btn,
        })

        local TextLbl = New("TextLabel", {
            Text = LabelText,
            TextSize = 13,
            FontFace = Font.new(Creator.Font, Enum.FontWeight.Medium),
            TextXAlignment = "Left",
            TextTruncate = "AtEnd",
            BackgroundTransparency = 1,
            Size = UDim2.new(1, -34, 1, 0),
            Position = UDim2.new(0, 30, 0, 0),
            ThemeTag = { TextColor3 = "Placeholder" },
            Parent = Btn,
        })

        return {
            Button = Btn,
            Bg = Bg,
            Border = Border,
            Icon = IconImg,
            Label = TextLbl,
        }
    end

    local RecentNav = makeRailButton("Recent", "Recent", "clock", 1)
    local PlaylistNav = makeRailButton("Playlist", "Playlist", "folder", 2)

    local function updateRailVisuals()
        local isRecent = Player.Tab == "recent"
        RecentNav.Bg.ImageTransparency = isRecent and 0.89 or 1
        RecentNav.Border.ImageTransparency = isRecent and 0.80 or 1
        Creator.AddThemeObject(RecentNav.Label, { TextColor3 = isRecent and "Text" or "Placeholder" })
        Creator.AddThemeObject(RecentNav.Icon, { ImageColor3 = isRecent and "Text" or "Placeholder" })

        local isPlaylist = Player.Tab == "playlist"
        PlaylistNav.Bg.ImageTransparency = isPlaylist and 0.89 or 1
        PlaylistNav.Border.ImageTransparency = isPlaylist and 0.80 or 1
        Creator.AddThemeObject(PlaylistNav.Label, { TextColor3 = isPlaylist and "Text" or "Placeholder" })
        Creator.AddThemeObject(PlaylistNav.Icon, { ImageColor3 = isPlaylist and "Text" or "Placeholder" })
    end

    -- Optional "+" button at the bottom of the rail when OnAddPlaylist is supplied.
    if Player.Callbacks.OnAddPlaylist then
        local AddBtn = New("TextButton", {
            Size = UDim2.new(0, 28, 0, 28),
            Position = UDim2.new(0.5, 0, 1, -10),
            AnchorPoint = Vector2.new(0.5, 1),
            BackgroundTransparency = 1,
            Text = "",
            Parent = RailPanel,
        })
        Creator.NewRoundFrame(8, "Squircle", {
            Size = UDim2.new(1, 0, 1, 0),
            ThemeTag = { ImageColor3 = "Text" },
            ImageTransparency = 0.92,
            Parent = AddBtn,
        })
        local PImg, PRSize, PROff = resolveIcon("plus")
        New("ImageLabel", {
            Image = PImg,
            ImageRectSize = PRSize,
            ImageRectOffset = PROff,
            Size = UDim2.new(0, 14, 0, 14),
            Position = UDim2.new(0.5, 0, 0.5, 0),
            AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundTransparency = 1,
            ThemeTag = { ImageColor3 = "Placeholder" },
            Parent = AddBtn,
        })
        AddBtn.MouseButton1Click:Connect(function()
            Creator.SafeCallback(Player.Callbacks.OnAddPlaylist)
        end)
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

    -- Right Pane: scrollable 5-row viewport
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
        ScrollBarThickness = 3,
        ScrollBarImageTransparency = 0.55,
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
    -- Horizontal Divider between SplitArea and Bottom MediaBar
    ------------------------------------------------------------------
    New("Frame", {
        Size = UDim2.new(1, 0, 0, 1),
        Position = UDim2.new(0, 0, 0, SplitHeight),
        BorderSizePixel = 0,
        BackgroundTransparency = 0.90,
        ThemeTag = { BackgroundColor3 = "Text" },
        Parent = Card,
    })

    ------------------------------------------------------------------
    -- Bottom Media Bar (docked inside the same card)
    ------------------------------------------------------------------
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

    -- Transport buttons on the right of the media bar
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

        local Img, RectSize, RectOff = resolveIcon(IconName)
        local IconImg = New("ImageLabel", {
            Image = Img,
            ImageRectSize = RectSize,
            ImageRectOffset = RectOff,
            Size = UDim2.new(0, IsPrimary and 15 or 13, 0, IsPrimary and 15 or 13),
            Position = UDim2.new(0.5, 0, 0.5, 0),
            AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundTransparency = 1,
            ImageColor3 = IsPrimary and Color3.fromRGB(18, 12, 12) or nil,
            ThemeTag = not IsPrimary and { ImageColor3 = "Text" } or nil,
            Parent = Btn,
        })

        Btn.MouseEnter:Connect(function()
            if not IsPrimary then
                Tween(Bg, 0.12, { ImageTransparency = 0.88 }):Play()
            end
        end)
        Btn.MouseLeave:Connect(function()
            if not IsPrimary then
                Tween(Bg, 0.12, { ImageTransparency = 1 }):Play()
            end
        end)

        return { Button = Btn, Bg = Bg, Icon = IconImg }
    end

    local LoopCtl = makeTransportBtn("repeat", -114, false)
    local PrevCtl = makeTransportBtn("skip-back", -84, false)
    local PlayCtl = makeTransportBtn("play", -42, true)
    local NextCtl = makeTransportBtn("skip-forward", -10, false)

    ------------------------------------------------------------------
    -- List rendering (songs OR playlists OR songs inside a playlist)
    ------------------------------------------------------------------
    local SongRows = {}

    local function clearScroll()
        for _, Child in ipairs(ListScroll:GetChildren()) do
            if not Child:IsA("UIListLayout") and not Child:IsA("UIPadding") then
                Child:Destroy()
            end
        end
        SongRows = {}
    end

    local function matchesQuery(Song)
        local q = Player.SearchQuery
        if q == "" then return true end
        local t = tostring(Song.Title or ""):lower()
        local s = tostring(Song.Subtitle or ""):lower()
        return t:find(q, 1, true) ~= nil or s:find(q, 1, true) ~= nil
    end

    local function getSongId(Song, Index)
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
        local heights = { 7, 14, 10, 6 }
        for i, h in ipairs(heights) do
            Creator.NewRoundFrame(99, "Squircle", {
                Size = UDim2.new(0, 3, 0, h),
                Position = UDim2.new(0, (i - 1) * 5, 1, 0),
                AnchorPoint = Vector2.new(0, 1),
                ThemeTag = { ImageColor3 = "Primary" },
                ImageTransparency = i == 4 and 0.55 or 0,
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
                Player:RefreshList()
            end)
        end

        local Rendered = 0
        for Index, Song in ipairs(SongsList or {}) do
            if matchesQuery(Song) then
                Rendered += 1
                Order += 1
                local Id = getSongId(Song, Index)
                local IsActive = (Player.ActiveId ~= nil and Player.ActiveId == Id)

                local Row = New("TextButton", {
                    Size = UDim2.new(1, 0, 0, RowHeight),
                    BackgroundTransparency = 1,
                    Text = "",
                    LayoutOrder = Order,
                    Parent = ListScroll,
                })

                local Bg = Creator.NewRoundFrame(8, "Squircle", {
                    Size = UDim2.new(1, 0, 1, 0),
                    ThemeTag = { ImageColor3 = "Text" },
                    ImageTransparency = IsActive and 0.89 or 1,
                    Parent = Row,
                })

                if IsActive then
                    Creator.NewRoundFrame(8, "Glass-1.4", {
                        Size = UDim2.new(1, 0, 1, 0),
                        ThemeTag = { ImageColor3 = "Text" },
                        ImageTransparency = 0.80,
                        Parent = Row,
                    })
                end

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
                    local PImg, PRSize, PROff = resolveIcon(Player.Playing and "pause" or "play")
                    New("ImageLabel", {
                        Image = PImg,
                        ImageRectSize = PRSize,
                        ImageRectOffset = PROff,
                        Size = UDim2.new(0, 10, 0, 10),
                        Position = UDim2.new(0.5, 0, 0.5, 0),
                        AnchorPoint = Vector2.new(0.5, 0.5),
                        BackgroundTransparency = 1,
                        ImageColor3 = Color3.new(1, 1, 1),
                        Parent = Ring,
                    })
                end

                local RightReserve = IsActive and 42 or 78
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
                        BackgroundTransparency = 1,
                        Size = UDim2.new(0, 38, 1, 0),
                        Position = UDim2.new(1, -76, 0, 0),
                        ThemeTag = { TextColor3 = "Placeholder" },
                        Parent = Row,
                    })

                    local PlayBtn = New("TextButton", {
                        Size = UDim2.new(0, 24, 0, 24),
                        Position = UDim2.new(1, -32, 0.5, 0),
                        AnchorPoint = Vector2.new(0, 0.5),
                        BackgroundTransparency = 1,
                        Text = "",
                        Parent = Row,
                    })
                    Creator.NewRoundFrame(6, "Squircle", {
                        Size = UDim2.new(1, 0, 1, 0),
                        ThemeTag = { ImageColor3 = "Text" },
                        ImageTransparency = 0.88,
                        Parent = PlayBtn,
                    })
                    local Img, RSize, ROff = resolveIcon("play")
                    New("ImageLabel", {
                        Image = Img,
                        ImageRectSize = RSize,
                        ImageRectOffset = ROff,
                        Size = UDim2.new(0, 10, 0, 10),
                        Position = UDim2.new(0.5, 0, 0.5, 0),
                        AnchorPoint = Vector2.new(0.5, 0.5),
                        BackgroundTransparency = 1,
                        ThemeTag = { ImageColor3 = "Text" },
                        Parent = PlayBtn,
                    })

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
                    if not IsActive then
                        Tween(Bg, 0.12, { ImageTransparency = 0.94 }):Play()
                    end
                end)
                Row.MouseLeave:Connect(function()
                    if not IsActive then
                        Tween(Bg, 0.12, { ImageTransparency = 1 }):Play()
                    end
                end)

                Row.MouseButton1Click:Connect(function()
                    Player:PlaySong(Song, Index)
                end)

                SongRows[Index] = Row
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

            local FImg, FRSize, FROff = resolveIcon("folder")
            New("ImageLabel", {
                Image = FImg,
                ImageRectSize = FRSize,
                ImageRectOffset = FROff,
                Size = UDim2.new(0, 15, 0, 15),
                Position = UDim2.new(0, 10, 0.5, 0),
                AnchorPoint = Vector2.new(0, 0.5),
                BackgroundTransparency = 1,
                ThemeTag = { ImageColor3 = "Primary" },
                Parent = Row,
            })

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
                Player:RefreshList()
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
    -- Public API
    ------------------------------------------------------------------
    function Player:RefreshList()
        updateRailVisuals()
        if Player.Tab == "playlist" then
            if Player.SelectedPlaylist then
                local foundSongs = {}
                for _, Pl in ipairs(Player.Playlists or {}) do
                    if (Pl.Name or tostring(Pl)) == Player.SelectedPlaylist then
                        foundSongs = Pl.Songs or {}
                        break
                    end
                end
                renderSongs(foundSongs, true, Player.SelectedPlaylist)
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
        if Player.Tab == "playlist" then
            Player:RefreshList()
        end
    end

    function Player:PlaySong(Song, Index)
        local Id = getSongId(Song, Index)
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
        if DurationSeconds ~= nil then
            Player:SetDuration(DurationSeconds)
        end
        if PositionSeconds ~= nil then
            Player:SetPosition(PositionSeconds, true)
        end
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
        Creator.AddThemeObject(LoopCtl.Icon, {
            ImageColor3 = Player.Loop and "Primary" or "Text",
        })
    end

    function Player:SelectTab(TabId)
        Player.Tab = (TabId == "playlist") and "playlist" or "recent"
        Player.SelectedPlaylist = nil
        Player:RefreshList()
        if Player.Callbacks.OnTabChange then
            Creator.SafeCallback(Player.Callbacks.OnTabChange, Player.Tab)
        end
    end

    ------------------------------------------------------------------
    -- Wire events
    ------------------------------------------------------------------
    RecentNav.Button.MouseButton1Click:Connect(function()
        Player:SelectTab("recent")
    end)
    PlaylistNav.Button.MouseButton1Click:Connect(function()
        Player:SelectTab("playlist")
    end)

    SearchBox:GetPropertyChangedSignal("Text"):Connect(function()
        Player.SearchQuery = tostring(SearchBox.Text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
        -- Typing while viewing the playlist directory jumps to songs so results appear.
        if Player.Tab == "playlist" and not Player.SelectedPlaylist and Player.SearchQuery ~= "" then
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

    Player:SetDuration(Player.Duration)
    Player:SetPosition(Player.Position, true)
    Player:SetPlaying(Player.Playing)
    Player:SetLoop(Player.Loop)
    if Config.NowTitle then
        Player:SetNowPlaying(Config.NowTitle, Config.NowSubtitle, Player.Duration, Player.Position)
    end
    Player:RefreshList()

    return Player.__type, Player
end

return Element
