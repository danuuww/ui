local cloneref = (cloneref or clonereference or function(instance)
    return instance
end)

local UserInputService = cloneref(game:GetService("UserInputService"))
local RunService = cloneref(game:GetService("RunService"))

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
        -- How many rows are built at once. A row costs about 13 GUI instances,
        -- and they are created synchronously, so a large first page shows up as
        -- a startup hitch. 15 is about three screens of content: enough to
        -- scroll naturally, small enough to build instantly. Later pages are
        -- appended, never rebuilt, so paging stays cheap at any depth.
        RenderLimit = Config.InitialRows or 15,
        RenderStep = Config.RowsPerPage or 50,
        -- Recent holds played songs only, newest first, capped so the tab
        -- stays a short "what did I just hear" list instead of a second
        -- copy of the whole library.
        Recent = {},
        RecentLimit = Config.RecentLimit or 10,
        Bpm = 120,
        NativeBpm = 120,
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
            OnBpmChange = Config.OnBpmChange,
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
    -- artist look identical. Instead the text scrolls, but only while hovered.
    --
    -- Cost control is the whole point of this function. A list can hold hundreds
    -- of rows, and the first version of this used AutomaticSize on every label,
    -- which forces Roblox to re-run layout for all of them every single frame.
    -- That was the CPU spike. Now the label has a fixed oversized width and the
    -- clip frame hides the overflow, so layout runs once and never again.
    --
    -- No task or tween is created until the user actually hovers a row.
    local function attachMarquee(Label, Loop)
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

        -- Fixed width wide enough for any title. The clip trims what does not
        -- fit, so no layout pass is ever needed to discover the text length.
        Label.Size = UDim2.new(0, 2000, 1, 0)
        Label.Position = UDim2.new(0, 0, 0, 0)
        Label.AnchorPoint = Vector2.new(0, 0)
        Label.TextTruncate = "None"
        Label.TextXAlignment = "Left"
        Label.TextWrapped = false
        Label.RichText = false
        Label.Parent = Clip

        -- Frame-driven scroll. The old version tweened with the default
        -- Quad-Out easing (fast start, crawling tail) and measured the
        -- text once, so a font that settled late or a resized window
        -- left the tail of long titles permanently off-screen. Stepping
        -- by dt each Heartbeat keeps the speed constant and smooth, and
        -- widths are recomputed every frame.
        --
        -- Loop mode (the now-playing bar) runs like a train: the title
        -- scrolls left, leaves, and re-enters from the right behind a
        -- fixed gap, forever. A second label carries the re-entering
        -- copy so the wrap is seamless. Hover rows scroll once to the
        -- tail and hold there until MouseLeave.
        local SPEED = 42 -- pixels per second
        local GAP = 48 -- space between train copies
        local Connection = nil
        local Offset = 0
        local PauseUntil = 0

        local Label2 = nil
        if Loop then
            Label2 = New("TextLabel", {
                Text = Label.Text,
                TextSize = Label.TextSize,
                FontFace = Label.FontFace,
                TextTruncate = "None",
                TextXAlignment = "Left",
                TextWrapped = false,
                RichText = false,
                BackgroundTransparency = 1,
                Size = Label.Size,
                Position = UDim2.new(0, 0, 0, 0),
                AnchorPoint = Vector2.new(0, 0),
                Visible = false,
                ThemeTag = { TextColor3 = "Text" },
                Parent = Clip,
            })
        end

        local function halt()
            if Connection then
                Connection:Disconnect()
                Connection = nil
            end
            Offset = 0
            Label.Position = UDim2.new(0, 0, 0, 0)
            if Label2 then Label2.Visible = false end
        end

        local function start()
            halt()
            PauseUntil = os.clock() + 0.8
            Connection = RunService.Heartbeat:Connect(function(dt)
                if not Label.Parent then
                    halt()
                    return
                end
                local Visible = Clip.AbsoluteSize.X
                if Visible <= 0 then return end
                local TextWidth = Label.TextBounds.X
                local NeedWidth = math.max(2000, TextWidth + 4)
                if Label.Size.X.Offset ~= NeedWidth then
                    Label.Size = UDim2.new(0, NeedWidth, 1, 0)
                end
                local Travel = TextWidth - Visible
                if Travel <= 6 then
                    if Offset ~= 0 then
                        Offset = 0
                        Label.Position = UDim2.new(0, 0, 0, 0)
                    end
                    if Label2 then Label2.Visible = false end
                    return
                end
                if os.clock() < PauseUntil then return end

                if Loop then
                    if Label2.Text ~= Label.Text then
                        Label2.Text = Label.Text
                    end
                    if Label2.Size.X.Offset ~= NeedWidth then
                        Label2.Size = UDim2.new(0, NeedWidth, 1, 0)
                    end
                    local Cycle = TextWidth + GAP
                    Offset += SPEED * dt
                    if Offset >= Cycle then
                        Offset -= Cycle
                    end
                    Label.Position = UDim2.new(0, -Offset, 0, 0)
                    Label2.Position = UDim2.new(0, -Offset + Cycle, 0, 0)
                    Label2.Visible = true
                else
                    Offset += SPEED * dt
                    if Offset >= Travel then
                        Offset = Travel
                        PauseUntil = os.clock() + 3600
                    end
                    Label.Position = UDim2.new(0, -Offset, 0, 0)
                end
            end)
        end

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

    -- Background fades go through one helper that cancels the previous tween
    -- on the same surface. Without the cancel, a hover tween started by a tap
    -- can finish after a tab switch already set the final value and overwrite
    -- it, which leaves a stale shadow on the previous tab. Touch input makes
    -- this easy to hit because MouseLeave does not fire reliably there.
    local function playBgTween(Holder, Object, Transparency, Animate)
        if Holder.BgTween then
            Holder.BgTween:Cancel()
            Holder.BgTween = nil
        end
        if Animate then
            Holder.BgTween = Tween(Object, 0.12, { ImageTransparency = Transparency })
            Holder.BgTween:Play()
        else
            Object.ImageTransparency = Transparency
        end
    end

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

        local TweenHolder = {}

        Btn.MouseEnter:Connect(function()
            if Player.Tab ~= Id then
                playBgTween(TweenHolder, Bg, 0.95, true)
            end
        end)
        Btn.MouseLeave:Connect(function()
            if Player.Tab ~= Id then
                playBgTween(TweenHolder, Bg, 1, true)
            end
        end)

        return {
            Id = Id,
            Button = Btn,
            Bg = Bg,
            Icon = IconImg,
            Label = TextLbl,
            Order = Order,
            TweenHolder = TweenHolder,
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

    local IndicatorTween = nil

    local function moveIndicator(TabEntry, Animate)
        local TargetY = (TabEntry.Order - 1) * (TAB_HEIGHT + TAB_GAP)
        local TargetPos = UDim2.new(0, 0, 0, TargetY)
        if IndicatorTween then
            IndicatorTween:Cancel()
            IndicatorTween = nil
        end
        if Animate then
            IndicatorTween = Tween(Indicator, 0.22, { Position = TargetPos })
            IndicatorTween:Play()
        else
            Indicator.Position = TargetPos
        end
    end

    local function updateRailVisuals(AnimateIndicator)
        for _, Entry in ipairs(RailTabs) do
            local IsActive = (Player.Tab == Entry.Id)
            -- Every tab background is reset on each switch, active or not.
            -- The moving indicator carries the highlight, so all row surfaces
            -- stay clear; leaving inactive tabs to MouseLeave is what stranded
            -- a shadow on the previous tab under touch input.
            playBgTween(Entry.TweenHolder, Entry.Bg, 1, false)
            if IsActive then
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
    -- Sticky playlist header: back button + playlist name pinned above
    -- the scroll area while a playlist is open, so the way back never
    -- scrolls away with the songs. The scroll frame shrinks below it.
    ------------------------------------------------------------------
    local HEADER_HEIGHT = 32

    local PlaylistHeader = New("Frame", {
        Name = "PlaylistHeader",
        Size = UDim2.new(1, 0, 0, HEADER_HEIGHT),
        BackgroundTransparency = 1,
        Visible = false,
        Parent = RightPane,
    })

    local HeaderBackBtn = New("TextButton", {
        Size = UDim2.new(1, -12, 1, -4),
        Position = UDim2.new(0, 6, 0, 2),
        BackgroundTransparency = 1,
        Text = "",
        Parent = PlaylistHeader,
    })
    local HeaderBackBg = Creator.NewRoundFrame(8, "Squircle", {
        Size = UDim2.new(1, 0, 1, 0),
        ThemeTag = { ImageColor3 = "Text" },
        ImageTransparency = 1,
        Parent = HeaderBackBtn,
    })
    local HeaderBackIcon = makeThemedIcon(HeaderBackBtn, "solar:arrow-left-bold", 16, "Primary", 6, 0, Vector2.new(0, 0.5))
    HeaderBackIcon.Position = UDim2.new(0, 6, 0.5, 0)
    local HeaderNameLabel = New("TextLabel", {
        TextSize = 13,
        FontFace = Font.new(Creator.Font, Enum.FontWeight.SemiBold),
        TextXAlignment = "Left",
        TextTruncate = "AtEnd",
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -34, 1, 0),
        Position = UDim2.new(0, 28, 0, 0),
        ThemeTag = { TextColor3 = "Primary" },
        Parent = HeaderBackBtn,
    })
    local HeaderTweenHolder = {}
    HeaderBackBtn.MouseEnter:Connect(function()
        playBgTween(HeaderTweenHolder, HeaderBackBg, 0.93, true)
    end)
    HeaderBackBtn.MouseLeave:Connect(function()
        playBgTween(HeaderTweenHolder, HeaderBackBg, 1, true)
    end)

    -- Hairline under the header, aligned with the row dividers.
    New("Frame", {
        Size = UDim2.new(1, -12, 0, 1),
        Position = UDim2.new(0, 6, 1, -1),
        BorderSizePixel = 0,
        BackgroundTransparency = 0.90,
        ThemeTag = { BackgroundColor3 = "Text" },
        Parent = PlaylistHeader,
    })

    local function setHeaderVisible(Visible)
        PlaylistHeader.Visible = Visible
        if Visible then
            ListScroll.Position = UDim2.new(0, 0, 0, HEADER_HEIGHT)
            ListScroll.Size = UDim2.new(1, 0, 1, -HEADER_HEIGHT)
        else
            ListScroll.Position = UDim2.new(0, 0, 0, 0)
            ListScroll.Size = UDim2.new(1, 0, 1, 0)
        end
    end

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

    -- Tempo readout centred between the elapsed and duration labels.
    -- Tapping it jumps to Settings, where the stepper lives.
    local BpmBarLabel = New("TextButton", {
        Text = "120 BPM",
        TextSize = 11,
        FontFace = Font.new(Creator.Font, Enum.FontWeight.Medium),
        TextXAlignment = "Center",
        BackgroundTransparency = 1,
        AutoButtonColor = false,
        Size = UDim2.new(0, 90, 0, 14),
        -- Centred inside the seek-track span (between the elapsed and
        -- duration labels), not the whole bar: on narrow screens the
        -- bar centre lands on top of the duration label.
        Position = UDim2.new(0.5, (BarTextLeft - BarTextRight) / 2, 0, 46),
        AnchorPoint = Vector2.new(0.5, 0),
        ThemeTag = { TextColor3 = "Placeholder" },
        Parent = BarFrame,
    })
    BpmBarLabel.MouseButton1Click:Connect(function()
        Player:SelectTab(TAB_SETTINGS)
    end)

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
    --
    -- All of this parsing runs once per song and is cached. It used to run on
    -- every list render, so each tab switch and each search keystroke repaid
    -- the pattern matching for every visible song.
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

    local function deriveArtist(Song)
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
    local function deriveSeconds(Song)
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

    local MetaCache = setmetatable({}, { __mode = "k" })

    local function songMeta(Song)
        local Meta = MetaCache[Song]
        if Meta then return Meta end

        local RawTitle = tostring(Song.Title or Song.title or "")
        local Title = cleanSongTitle(RawTitle)
        local Artist = deriveArtist(Song)
        local Seconds = deriveSeconds(Song)
        local Given = Song.Duration or Song.DurationText or Song.dur
        local DurationText = ""
        if Given and tostring(Given) ~= "" then
            DurationText = tostring(Given)
        elseif Seconds > 0 then
            DurationText = formatTime(Seconds)
        end

        Meta = {
            Id = Song.Id or Song.id or RawTitle,
            Title = Title,
            Artist = Artist,
            Seconds = Seconds,
            DurationText = DurationText,
            -- One lowercase haystack per song, so search is a single plain
            -- find instead of lowercasing four fields per song per keystroke.
            Blob = (Title .. " " .. Artist .. " " .. RawTitle .. " " .. tostring(Song.Genre or Song.genre or "")):lower(),
        }
        MetaCache[Song] = Meta
        return Meta
    end

    local function matchesQuery(Song, Q)
        if Q == "" then return true end
        return songMeta(Song).Blob:find(Q, 1, true) ~= nil
    end

    ------------------------------------------------------------------
    -- View holders
    --
    -- Each tab owns a holder frame inside the scroll area and switching
    -- tabs toggles visibility. The previous design destroyed and rebuilt
    -- every row on each switch, which cost hundreds of GUI instances and
    -- made tab changes feel stuck. A visibility toggle costs one layout
    -- pass, so tabs now respond instantly and rows are built once.
    ------------------------------------------------------------------
    local function makeHolder(Name, Order)
        return New("Frame", {
            Name = Name,
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = "Y",
            BackgroundTransparency = 1,
            LayoutOrder = Order,
            Visible = false,
            Parent = ListScroll,
        }, {
            New("UIListLayout", {
                FillDirection = "Vertical",
                Padding = UDim.new(0, RowGap),
                SortOrder = "LayoutOrder",
            }),
        })
    end

    local RecentHolder = makeHolder("RecentView", 1)
    local PlaylistListHolder = makeHolder("PlaylistListView", 2)
    local SettingsHolder = makeHolder("SettingsView", 4)
    local SearchHolder = makeHolder("SearchView", 5)
    local PlaylistHolders = {} -- [PlaylistName] = { Holder, SongsRef, State }
    local FixedHolders = { RecentHolder, PlaylistListHolder, SettingsHolder, SearchHolder }

    local function showHolder(Holder)
        for _, H in ipairs(FixedHolders) do
            H.Visible = (H == Holder)
        end
        local IsPlaylistHolder = false
        for _, Entry in pairs(PlaylistHolders) do
            Entry.Holder.Visible = (Entry.Holder == Holder)
            if Entry.Holder == Holder then
                IsPlaylistHolder = true
            end
        end
        setHeaderVisible(IsPlaylistHolder)
        ListScroll.CanvasPosition = Vector2.zero
    end

    -- Row registry: one song can have rows in several holders at once
    -- (Recent, its playlist, search results). Active-state changes update
    -- every built row of that song in place instead of rebuilding lists.
    local RowsById = {}
    local HolderRefs = {}

    local function unregisterRow(Ref)
        local List = RowsById[Ref.Id]
        if List then
            for I = #List, 1, -1 do
                if List[I] == Ref then table.remove(List, I) end
            end
            if #List == 0 then RowsById[Ref.Id] = nil end
        end
        local HRefs = HolderRefs[Ref.Holder]
        if HRefs then
            for I = #HRefs, 1, -1 do
                if HRefs[I] == Ref then table.remove(HRefs, I) end
            end
        end
    end

    local function clearHolder(Holder)
        local Refs = HolderRefs[Holder]
        if Refs then
            for _, Ref in ipairs(Refs) do
                local List = RowsById[Ref.Id]
                if List then
                    for I = #List, 1, -1 do
                        if List[I] == Ref then table.remove(List, I) end
                    end
                    if #List == 0 then RowsById[Ref.Id] = nil end
                end
            end
            HolderRefs[Holder] = nil
        end
        for _, Child in ipairs(Holder:GetChildren()) do
            if not Child:IsA("UIListLayout") then
                Child:Destroy()
            end
        end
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

    -- The active trailing cluster (ring + equalizer) is built lazily the
    -- first time a row becomes active. Most rows in a long playlist are
    -- never played, so building eight extra instances for every row up
    -- front is pure cost, and on mobile that cost is the lag.
    local function buildActiveCluster(Ref)
        local Cluster = New("Frame", {
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            Parent = Ref.Row,
        })
        local Ring = Creator.NewRoundFrame(99, "Squircle", {
            Size = UDim2.new(0, 18, 0, 18),
            Position = UDim2.new(0, 9, 0.5, 0),
            AnchorPoint = Vector2.new(0, 0.5),
            ThemeTag = { ImageColor3 = "Primary" },
            ImageTransparency = 0.15,
            Parent = Cluster,
        })
        local RingIcon = New("ImageLabel", {
            Size = UDim2.new(0, 10, 0, 10),
            Position = UDim2.new(0.5, 0, 0.5, 0),
            AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundTransparency = 1,
            ImageColor3 = Color3.new(1, 1, 1),
            Parent = Ring,
        })
        createEqualizer(Cluster)
        Ref.ActiveCluster = Cluster
        Ref.RingIcon = RingIcon
    end

    -- State changes are a handful of property writes on existing
    -- instances, plus the one-time lazy cluster build on first play.
    local function applyRowState(Ref)
        local IsActive = (Player.ActiveId ~= nil and Player.ActiveId == Ref.Id)
        playBgTween(Ref, Ref.Bg, IsActive and 0.88 or 1, false)
        if IsActive and not Ref.ActiveCluster then
            buildActiveCluster(Ref)
        end
        if Ref.ActiveCluster then
            Ref.ActiveCluster.Visible = IsActive
        end
        Ref.InactiveCluster.Visible = not IsActive

        local TextX = IsActive and 34 or 10
        local RightReserve = IsActive and 34 or 74
        Ref.TitleClip.Position = UDim2.new(0, TextX, 0, 4)
        Ref.TitleClip.Size = UDim2.new(1, -(TextX + RightReserve), 0, 17)
        Ref.SubClip.Position = UDim2.new(0, TextX, 0, 21)
        Ref.SubClip.Size = UDim2.new(1, -(TextX + RightReserve), 0, 14)

        if IsActive then
            local Img, RSize, ROff = resolveIcon(Player.Playing and "pause" or "play")
            Ref.RingIcon.Image = Img
            Ref.RingIcon.ImageRectSize = RSize
            Ref.RingIcon.ImageRectOffset = ROff
        else
            Ref.TitleScroll.Halt()
            Ref.SubScroll.Halt()
        end
    end

    local function setActiveId(Id)
        local Prev = Player.ActiveId
        Player.ActiveId = Id
        if Prev ~= nil and Prev ~= Id and RowsById[Prev] then
            for _, Ref in ipairs(RowsById[Prev]) do applyRowState(Ref) end
        end
        if Id ~= nil and RowsById[Id] then
            for _, Ref in ipairs(RowsById[Id]) do applyRowState(Ref) end
        end
    end

    local function buildSongRow(Song, Index, ListRef, Holder, Order)
        local Meta = songMeta(Song)

        local Row = New("TextButton", {
            Size = UDim2.new(1, 0, 0, RowHeight),
            BackgroundTransparency = 1,
            Text = "",
            LayoutOrder = Order,
            Parent = Holder,
        })

        -- Single rounded surface for both states; no second outline layer,
        -- which used to leave a visible hard edge around the highlight.
        local Bg = Creator.NewRoundFrame(18, "Squircle", {
            Size = UDim2.new(1, 0, 1, 0),
            ThemeTag = { ImageColor3 = "Text" },
            ImageTransparency = 1,
            Parent = Row,
        })

        local InactiveCluster = New("Frame", {
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            Parent = Row,
        })
        New("TextLabel", {
            Text = Meta.DurationText,
            TextSize = 12,
            FontFace = Font.new(Creator.Font, Enum.FontWeight.Medium),
            TextXAlignment = "Right",
            TextTruncate = "AtEnd",
            BackgroundTransparency = 1,
            Size = UDim2.new(0, 34, 1, 0),
            Position = UDim2.new(1, -70, 0, 0),
            ThemeTag = { TextColor3 = "Placeholder" },
            Parent = InactiveCluster,
        })

        local PlayBtn = New("TextButton", {
            Size = UDim2.new(0, 22, 0, 22),
            Position = UDim2.new(1, -30, 0.5, 0),
            AnchorPoint = Vector2.new(0, 0.5),
            BackgroundTransparency = 1,
            Text = "",
            AutoButtonColor = false,
            Parent = InactiveCluster,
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
            Parent = InactiveCluster,
        })

        -- Reserve exactly the width the trailing controls occupy so the title
        -- and subtitle can never run underneath the duration or play button.
        -- Geometry starts at the inactive values; applyRowState adjusts it.
        local RowTitle = New("TextLabel", {
            Text = Meta.Title,
            TextSize = 13,
            FontFace = Font.new(Creator.Font, Enum.FontWeight.SemiBold),
            TextXAlignment = "Left",
            TextTruncate = "AtEnd",
            BackgroundTransparency = 1,
            Size = UDim2.new(1, -84, 0, 17),
            Position = UDim2.new(0, 10, 0, 4),
            ThemeTag = { TextColor3 = "Text" },
            Parent = Row,
        })
        -- Nothing scrolls on its own: an active row in a 200 song list
        -- would otherwise start an animation loop the moment the list
        -- renders. Scrolling is strictly a hover affordance.
        local TitleScroll = attachMarquee(RowTitle)

        local RowSubtitle = New("TextLabel", {
            Text = Meta.Artist,
            TextSize = 11,
            FontFace = Font.new(Creator.Font, Enum.FontWeight.Regular),
            TextXAlignment = "Left",
            TextTruncate = "AtEnd",
            BackgroundTransparency = 1,
            Size = UDim2.new(1, -84, 0, 14),
            Position = UDim2.new(0, 10, 0, 21),
            ThemeTag = { TextColor3 = "Placeholder" },
            Parent = Row,
        })
        local SubScroll = attachMarquee(RowSubtitle)

        local Ref = {
            Id = Meta.Id,
            Song = Song,
            Index = Index,
            ListRef = ListRef,
            Holder = Holder,
            Row = Row,
            Bg = Bg,
            BgTween = nil,
            ActiveCluster = nil,
            RingIcon = nil,
            InactiveCluster = InactiveCluster,
            TitleClip = TitleScroll.Clip,
            SubClip = SubScroll.Clip,
            TitleScroll = TitleScroll,
            SubScroll = SubScroll,
        }

        local ById = RowsById[Ref.Id]
        if not ById then
            ById = {}
            RowsById[Ref.Id] = ById
        end
        ById[#ById + 1] = Ref

        local HRefs = HolderRefs[Holder]
        if not HRefs then
            HRefs = {}
            HolderRefs[Holder] = HRefs
        end
        HRefs[#HRefs + 1] = Ref

        PlayBtn.MouseButton1Click:Connect(function()
            Player:PlaySong(Song, Ref.Index, Ref.ListRef)
        end)
        Row.MouseEnter:Connect(function()
            if Player.ActiveId ~= Ref.Id then playBgTween(Ref, Bg, 0.94, true) end
            TitleScroll.Start()
            SubScroll.Start()
        end)
        Row.MouseLeave:Connect(function()
            if Player.ActiveId ~= Ref.Id then playBgTween(Ref, Bg, 1, true) end
            TitleScroll.Halt()
            SubScroll.Halt()
        end)
        Row.MouseButton1Click:Connect(function()
            Player:PlaySong(Song, Ref.Index, Ref.ListRef)
        end)

        applyRowState(Ref)
        return Ref
    end

    -- Lists build in full, a batch of rows per frame. Building a whole
    -- playlist in one frame is a visible hitch on mobile, while a
    -- "show more" button makes the user pay taps for songs that should
    -- simply be there. Batching across frames gives the full list with
    -- no single-frame spike: the first batch is on screen immediately
    -- and the rest stream in below the fold within a few frames.
    local HolderStates = {}

    local function buildBatch(State, Count)
        local Songs = State.Songs
        local Limit = math.min(#Songs, State.Rendered + Count)
        for I = State.Rendered + 1, Limit do
            State.Order += 1
            buildSongRow(Songs[I], I, State.ListRef, State.Holder, State.Order)
        end
        State.Rendered = Limit
    end

    local function renderSongList(Holder, Songs, ListRef)
        clearHolder(Holder)
        local State = {
            Holder = Holder,
            Songs = Songs or {},
            ListRef = ListRef or Songs,
            Rendered = 0,
            Order = 0,
        }
        HolderStates[Holder] = State

        if #State.Songs == 0 then
            State.Order += 1
            New("TextLabel", {
                Text = "No songs found",
                TextSize = 13,
                FontFace = Font.new(Creator.Font, Enum.FontWeight.Medium),
                BackgroundTransparency = 1,
                Size = UDim2.new(1, 0, 0, 40),
                LayoutOrder = State.Order,
                ThemeTag = { TextColor3 = "Placeholder" },
                Parent = Holder,
            })
            return State
        end

        buildBatch(State, Player.RenderLimit)
        if State.Rendered < #State.Songs then
            task.spawn(function()
                while State.Rendered < #State.Songs do
                    task.wait()
                    if HolderStates[Holder] ~= State then return end
                    buildBatch(State, Player.RenderStep)
                end
            end)
        end
        return State
    end

    ------------------------------------------------------------------
    -- Recent: played songs only, newest first, capped
    ------------------------------------------------------------------
    local RecentRows = {}
    local RecentEmptyLabel = nil

    local function renderRecent()
        clearHolder(RecentHolder)
        RecentRows = {}
        RecentEmptyLabel = nil
        if #Player.Recent == 0 then
            RecentEmptyLabel = New("TextLabel", {
                Text = "No songs played yet",
                TextSize = 13,
                FontFace = Font.new(Creator.Font, Enum.FontWeight.Medium),
                BackgroundTransparency = 1,
                Size = UDim2.new(1, 0, 0, 40),
                ThemeTag = { TextColor3 = "Placeholder" },
                Parent = RecentHolder,
            })
            return
        end
        for I, Song in ipairs(Player.Recent) do
            RecentRows[songMeta(Song).Id] = buildSongRow(Song, I, Player.Recent, RecentHolder, I)
        end
    end

    -- Recent updates incrementally: an existing row just moves to the
    -- top via LayoutOrder, a new song builds one row, and only the row
    -- pushed past the cap is destroyed. Rebuilding all ten rows on
    -- every play and next was a steady per-song hitch.
    local function syncRecentHolder()
        if RecentEmptyLabel then
            RecentEmptyLabel:Destroy()
            RecentEmptyLabel = nil
        end
        local Wanted = {}
        for I, Song in ipairs(Player.Recent) do
            local Id = songMeta(Song).Id
            Wanted[Id] = true
            local Ref = RecentRows[Id]
            if Ref then
                Ref.Index = I
                Ref.ListRef = Player.Recent
                Ref.Row.LayoutOrder = I
            else
                RecentRows[Id] = buildSongRow(Song, I, Player.Recent, RecentHolder, I)
            end
        end
        for Id, Ref in pairs(RecentRows) do
            if not Wanted[Id] then
                unregisterRow(Ref)
                Ref.Row:Destroy()
                RecentRows[Id] = nil
            end
        end
    end

    local function pushRecent(Song)
        local Id = songMeta(Song).Id
        for I = #Player.Recent, 1, -1 do
            if songMeta(Player.Recent[I]).Id == Id then
                table.remove(Player.Recent, I)
            end
        end
        table.insert(Player.Recent, 1, Song)
        while #Player.Recent > Player.RecentLimit do
            table.remove(Player.Recent)
        end
        syncRecentHolder()
    end

    ------------------------------------------------------------------
    -- Playlists
    ------------------------------------------------------------------
    local openPlaylist

    local function renderPlaylistList()
        clearHolder(PlaylistListHolder)
        local Playlists = Player.Playlists or {}
        if #Playlists == 0 then
            New("TextLabel", {
                Text = "No playlists yet",
                TextSize = 13,
                FontFace = Font.new(Creator.Font, Enum.FontWeight.Medium),
                BackgroundTransparency = 1,
                Size = UDim2.new(1, 0, 0, 40),
                ThemeTag = { TextColor3 = "Placeholder" },
                Parent = PlaylistListHolder,
            })
            return
        end

        for Index, Pl in ipairs(Playlists) do
            local Name = Pl.Name or tostring(Pl)
            local PlSongs = Pl.Songs or {}

            -- Playlist rows are shorter than song rows: they carry one line
            -- of text, and song-row height made the list feel sparse.
            local Row = New("TextButton", {
                Size = UDim2.new(1, 0, 0, 33),
                BackgroundTransparency = 1,
                Text = "",
                LayoutOrder = Index,
                Parent = PlaylistListHolder,
            })

            local Bg = Creator.NewRoundFrame(8, "Squircle", {
                Size = UDim2.new(1, 0, 1, 0),
                ThemeTag = { ImageColor3 = "Text" },
                ImageTransparency = 1,
                Parent = Row,
            })

            local FolderIcon = makeThemedIcon(Row, "folder", 14, "Primary", 9, 0, Vector2.new(0, 0.5))
            FolderIcon.Position = UDim2.new(0, 9, 0.5, 0)

            New("TextLabel", {
                Text = Name,
                TextSize = 13,
                FontFace = Font.new(Creator.Font, Enum.FontWeight.SemiBold),
                TextXAlignment = "Left",
                TextTruncate = "AtEnd",
                BackgroundTransparency = 1,
                Size = UDim2.new(1, -100, 1, 0),
                Position = UDim2.new(0, 30, 0, 0),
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

            local TweenHolder = {}
            Row.MouseEnter:Connect(function()
                playBgTween(TweenHolder, Bg, 0.93, true)
            end)
            Row.MouseLeave:Connect(function()
                playBgTween(TweenHolder, Bg, 1, true)
            end)
            Row.MouseButton1Click:Connect(function()
                playBgTween(TweenHolder, Bg, 1, false)
                openPlaylist(Name)
            end)
        end
    end

    -- Playlist song lists are built once per playlist and cached. The
    -- cache key is the Songs table reference: hosts that rebuild their
    -- library hand over fresh tables, which is exactly when rows must
    -- be rebuilt too.
    function openPlaylist(Name)
        Player.SelectedPlaylist = Name
        local Songs = {}
        for _, Pl in ipairs(Player.Playlists or {}) do
            if (Pl.Name or tostring(Pl)) == Name then
                Songs = Pl.Songs or {}
                break
            end
        end

        local Entry = PlaylistHolders[Name]
        if not Entry then
            Entry = { Holder = makeHolder("Playlist_" .. Name, 3) }
            PlaylistHolders[Name] = Entry
        end
        if Entry.SongsRef ~= Songs then
            Entry.SongsRef = Songs
            Entry.State = renderSongList(Entry.Holder, Songs, Songs)
        end
        HeaderNameLabel.Text = Name
        showHolder(Entry.Holder)
    end

    HeaderBackBtn.MouseButton1Click:Connect(function()
        playBgTween(HeaderTweenHolder, HeaderBackBg, 1, false)
        Player.SelectedPlaylist = nil
        showHolder(PlaylistListHolder)
    end)

    local function renderSearch()
        local Q = Player.SearchQuery
        local Results = {}
        for _, Song in ipairs(Player.Songs or {}) do
            if matchesQuery(Song, Q) then
                Results[#Results + 1] = Song
            end
        end
        renderSongList(SearchHolder, Results, Results)
    end

    local function showTabHolder()
        if Player.Tab == TAB_SETTINGS then
            showHolder(SettingsHolder)
        elseif Player.SearchQuery ~= "" then
            showHolder(SearchHolder)
        elseif Player.Tab == TAB_PLAYLIST then
            if Player.SelectedPlaylist then
                openPlaylist(Player.SelectedPlaylist)
            else
                showHolder(PlaylistListHolder)
            end
        else
            showHolder(RecentHolder)
        end
    end

    ------------------------------------------------------------------
    -- Settings view: add song form + playback preferences.
    -- Built once; the holder persists across tab switches, so typed
    -- text and toggle states survive leaving and returning.
    ------------------------------------------------------------------
    local settingsState = {
        SongTitle = "",
        SongUrl = "",
    }

    local BpmValueLabel, BpmHintLabel = nil, nil

    local function applyBpm(Value, Fire)
        Player.Bpm = math.clamp(math.floor(tonumber(Value) or Player.NativeBpm), 20, 400)
        if BpmValueLabel then
            BpmValueLabel.Text = string.format("%d BPM", Player.Bpm)
        end
        if BpmBarLabel then
            BpmBarLabel.Text = string.format("%d BPM", Player.Bpm)
        end
        if BpmHintLabel then
            BpmHintLabel.Text = Player.Bpm == Player.NativeBpm
                and string.format("Song tempo: %d BPM", Player.NativeBpm)
                or string.format("Song tempo: %d BPM (modified)", Player.NativeBpm)
        end
        if Fire then
            if Player.Callbacks.OnBpmChange then
                Creator.SafeCallback(Player.Callbacks.OnBpmChange, Player.Bpm)
            end
            if Player.Callbacks.OnSettingChange then
                Creator.SafeCallback(Player.Callbacks.OnSettingChange, "bpm", Player.Bpm)
            end
        end
    end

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

    local function buildSettings()
        local Page = New("Frame", {
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = "Y",
            BackgroundTransparency = 1,
            Parent = SettingsHolder,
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
                Id = "custom:" .. T,
                Title = T,
                Subtitle = "",
                Duration = "-",
                Seconds = 0,
                Code = C,
            }
            -- Show it in search right away; the host persists it through
            -- OnAddSong and hands back authoritative lists, which replace
            -- this temporary entry under the same Id.
            table.insert(Player.Songs, Entry)
            if Player.SearchQuery ~= "" then renderSearch() end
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

        -- Tempo stepper. The value starts at the song's own BPM; the
        -- host reports it through SetBpm whenever a song starts, and
        -- every step fires OnSettingChange("bpm", value) so playback
        -- speed follows immediately.
        local BpmRow = New("Frame", {
            Size = UDim2.new(1, 0, 0, 26),
            BackgroundTransparency = 1,
            LayoutOrder = 4,
            Parent = PrefSection,
        })

        New("TextLabel", {
            Text = "Tempo",
            TextSize = 12,
            FontFace = Font.new(Creator.Font, Enum.FontWeight.Medium),
            TextXAlignment = "Left",
            BackgroundTransparency = 1,
            Size = UDim2.new(0, 52, 1, 0),
            ThemeTag = { TextColor3 = "Text" },
            Parent = BpmRow,
        })

        -- The controls sit in one right-anchored group so they can
        -- never overlap the label or each other on narrow screens:
        -- [-] [120 BPM] [+] [reset icon], 160px total.
        local StepGroup = New("Frame", {
            Size = UDim2.new(0, 160, 1, 0),
            Position = UDim2.new(1, 0, 0, 0),
            AnchorPoint = Vector2.new(1, 0),
            BackgroundTransparency = 1,
            Parent = BpmRow,
        })

        local function makeStepBtn(Text, X)
            local Btn = New("TextButton", {
                Size = UDim2.new(0, 26, 0, 26),
                Position = UDim2.new(0, X, 0, 0),
                BackgroundTransparency = 1,
                Text = "",
                AutoButtonColor = false,
                Parent = StepGroup,
            })
            Creator.NewRoundFrame(7, "Squircle", {
                Size = UDim2.new(1, 0, 1, 0),
                ThemeTag = { ImageColor3 = "Text" },
                ImageTransparency = 0.92,
                Parent = Btn,
            })
            New("TextLabel", {
                Text = Text,
                TextSize = 15,
                FontFace = Font.new(Creator.Font, Enum.FontWeight.SemiBold),
                BackgroundTransparency = 1,
                Size = UDim2.new(1, 0, 1, 0),
                ThemeTag = { TextColor3 = "Text" },
                Parent = Btn,
            })
            return Btn
        end

        local MinusBtn = makeStepBtn("-", 0)
        BpmValueLabel = New("TextLabel", {
            Text = string.format("%d BPM", Player.Bpm),
            TextSize = 12,
            FontFace = Font.new(Creator.Font, Enum.FontWeight.SemiBold),
            TextXAlignment = "Center",
            BackgroundTransparency = 1,
            Size = UDim2.new(0, 64, 1, 0),
            Position = UDim2.new(0, 32, 0, 0),
            ThemeTag = { TextColor3 = "Text" },
            Parent = StepGroup,
        })
        local PlusBtn = makeStepBtn("+", 102)

        local ResetBtn = New("TextButton", {
            Size = UDim2.new(0, 26, 0, 26),
            Position = UDim2.new(0, 134, 0, 0),
            BackgroundTransparency = 1,
            Text = "",
            AutoButtonColor = false,
            Parent = StepGroup,
        })
        Creator.NewRoundFrame(7, "Squircle", {
            Size = UDim2.new(1, 0, 1, 0),
            ThemeTag = { ImageColor3 = "Text" },
            ImageTransparency = 0.92,
            Parent = ResetBtn,
        })
        local ResetImg, ResetRSize, ResetROff = resolveIcon("solar:restart-bold")
        if ResetImg == "" then
            ResetImg, ResetRSize, ResetROff = resolveIcon("solar:refresh-bold")
        end
        if ResetImg == "" then
            ResetImg, ResetRSize, ResetROff = resolveIcon("rotate-ccw")
        end
        New("ImageLabel", {
            Image = ResetImg,
            ImageRectSize = ResetRSize,
            ImageRectOffset = ResetROff,
            Size = UDim2.new(0, 14, 0, 14),
            Position = UDim2.new(0.5, 0, 0.5, 0),
            AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundTransparency = 1,
            ThemeTag = { ImageColor3 = "Text" },
            Parent = ResetBtn,
        })
        ResetBtn.MouseButton1Click:Connect(function()
            applyBpm(Player.NativeBpm, true)
        end)

        local function bindStep(Btn, Delta)
            local Holding = false
            Btn.MouseButton1Down:Connect(function()
                Holding = true
                applyBpm(Player.Bpm + Delta, true)
                task.spawn(function()
                    task.wait(0.45)
                    while Holding do
                        applyBpm(Player.Bpm + Delta, true)
                        task.wait(0.09)
                    end
                end)
            end)
            Btn.MouseButton1Up:Connect(function()
                Holding = false
            end)
            Btn.MouseLeave:Connect(function()
                Holding = false
            end)
        end
        bindStep(MinusBtn, -1)
        bindStep(PlusBtn, 1)

        BpmHintLabel = makeSettingLabel(PrefSection,
            string.format("Song tempo: %d BPM", Player.NativeBpm), 0, 11)
        BpmHintLabel.LayoutOrder = 5
    end

    buildSettings()

    ------------------------------------------------------------------
    -- Public API
    ------------------------------------------------------------------
    function Player:RefreshList(AnimateIndicator)
        updateRailVisuals(AnimateIndicator)
        renderRecent()
        renderPlaylistList()
        if Player.SearchQuery ~= "" and Player.Tab ~= TAB_SETTINGS then
            renderSearch()
        end
        showTabHolder()
    end

    function Player:SetSongs(Songs)
        Player.Songs = Songs or {}
        if Player.SearchQuery ~= "" then
            renderSearch()
        end
    end

    function Player:SetPlaylists(Playlists)
        Player.Playlists = Playlists or {}
        renderPlaylistList()
        if Player.Tab == TAB_PLAYLIST and Player.SelectedPlaylist then
            openPlaylist(Player.SelectedPlaylist)
        end
    end

    function Player:PlaySong(Song, Index, ListRef)
        if not Song then return end
        local Meta = songMeta(Song)
        pushRecent(Song)
        Player:SetActiveSong(Meta.Id, true)
        Player:SetNowPlaying(
            Meta.Title,
            Meta.Artist,
            Meta.Seconds > 0 and Meta.Seconds or Player.Duration,
            0
        )
        if Player.Callbacks.OnSelect then
            Creator.SafeCallback(Player.Callbacks.OnSelect, Song, Index, ListRef)
        end
    end

    -- Marks a song active without firing OnSelect. Hosts use this when
    -- playback changes on their side (auto-next, resume) so the rows
    -- and transport follow without a list rebuild.
    function Player:SetActiveSong(Id, IsPlaying)
        Player.Playing = IsPlaying == true
        setActiveId(Id)
        local Img, RSize, ROff = resolveIcon(Player.Playing and "pause" or "play")
        PlayCtl.Icon.Image = Img
        PlayCtl.Icon.ImageRectSize = RSize
        PlayCtl.Icon.ImageRectOffset = ROff
    end

    local NowTitleToken = 0
    function Player:SetNowPlaying(Title, Subtitle, DurationSeconds, PositionSeconds)
        -- The bar shows the title alone. Subtitle stays in the signature
        -- for callers that pass one, but it is not rendered: title plus
        -- genre read as clutter at this size, and long titles run as
        -- scrolling text instead.
        NowTitle.Text = tostring(Title or "Ready to play")
        if DurationSeconds ~= nil then Player:SetDuration(DurationSeconds) end
        if PositionSeconds ~= nil then Player:SetPosition(PositionSeconds, true) end

        -- Long titles scroll in the bar. The short delay lets text layout
        -- settle so the marquee measures the new string, not the old one.
        NowTitleToken += 1
        local Token = NowTitleToken
        NowTitleMarquee.Halt()
        task.delay(0.05, function()
            if Token == NowTitleToken then
                NowTitleMarquee.Start()
            end
        end)
    end

    function Player:SetDuration(Seconds)
        Player.Duration = tonumber(Seconds) or 0
        DurationLabel.Text = formatTime(Player.Duration)
        Player._lastFrac = nil
    end

    function Player:SetPosition(Seconds, NoAnim)
        Player.Position = tonumber(Seconds) or 0
        local Frac = Player.Duration > 0 and math.clamp(Player.Position / Player.Duration, 0, 1) or 0
        local WholeSecond = math.floor(Player.Position)

        -- Playback hosts report progress many times per second. Writing
        -- text and sizes on every report forces text layout each time,
        -- so identical seconds and sub-pixel fill changes are skipped.
        if Player._lastSecond ~= WholeSecond then
            Player._lastSecond = WholeSecond
            ElapsedLabel.Text = formatTime(Player.Position)
        end
        local Delta = Player._lastFrac ~= nil and math.abs(Frac - Player._lastFrac) or 1
        if Delta < 0.001 then
            return
        end
        -- Playback reports arrive per note rest, far faster than the eye
        -- can follow a 4px bar. Small movements update at most 20 times
        -- a second; seeks jump by more than the threshold and stay instant.
        local Now = os.clock()
        if Delta < 0.01 and Player._lastFillAt and (Now - Player._lastFillAt) < 0.05 then
            return
        end
        Player._lastFillAt = Now
        Player._lastFrac = Frac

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
        if Player.ActiveId ~= nil and RowsById[Player.ActiveId] then
            for _, Ref in ipairs(RowsById[Player.ActiveId]) do
                applyRowState(Ref)
            end
        end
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

    function Player:SetBpm(Bpm, NativeBpm)
        Player.NativeBpm = math.clamp(math.floor(tonumber(NativeBpm) or tonumber(Bpm) or 120), 20, 400)
        applyBpm(Bpm or Player.NativeBpm, false)
    end

    function Player:SelectTab(TabId)
        if TabId ~= TAB_RECENT and TabId ~= TAB_PLAYLIST and TabId ~= TAB_SETTINGS then
            TabId = TAB_RECENT
        end
        Player.Tab = TabId
        Player.SelectedPlaylist = nil
        updateRailVisuals(true)
        showTabHolder()
        if Player.Callbacks.OnTabChange then
            Creator.SafeCallback(Player.Callbacks.OnTabChange, Player.Tab)
        end
    end

    function Player:GetRowCount()
        local N = 0
        for _, Refs in pairs(HolderRefs) do
            N += #Refs
        end
        return N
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

    -- Search applies after a short pause in typing. Rebuilding results
    -- on every keystroke made fast typing stutter; one rebuild per
    -- pause is indistinguishable to the user and far cheaper.
    local SearchToken = 0
    SearchBox:GetPropertyChangedSignal("Text"):Connect(function()
        SearchToken += 1
        local Token = SearchToken
        task.delay(0.18, function()
            if Token ~= SearchToken then return end
            Player.SearchQuery = tostring(SearchBox.Text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
            if Player.Tab == TAB_SETTINGS then return end
            if Player.SearchQuery == "" then
                showTabHolder()
            else
                renderSearch()
                showHolder(SearchHolder)
            end
            if Player.Callbacks.OnSearch then
                Creator.SafeCallback(Player.Callbacks.OnSearch, SearchBox.Text)
            end
        end)
    end)

    PlayCtl.Button.MouseButton1Click:Connect(function()
        Player:SetPlaying(not Player.Playing)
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
    Player:SetLoop(Player.Loop)
    Player:SetShuffle(Player.Shuffle)
    Player:SetPlaying(Player.Playing)

    -- A host that starts mid-song passes ActiveId; seed Recent with that
    -- song so the tab is not empty while it is audibly playing.
    if Player.ActiveId ~= nil then
        for _, Song in ipairs(Player.Songs or {}) do
            if songMeta(Song).Id == Player.ActiveId then
                Player.Recent = { Song }
                break
            end
        end
    end

    renderRecent()
    renderPlaylistList()
    updateRailVisuals(false)
    if Player.ActiveId ~= nil then
        setActiveId(Player.ActiveId)
    end
    if Config.NowTitle then
        Player:SetNowPlaying(Config.NowTitle, Config.NowSubtitle, Player.Duration, Player.Position)
    end
    showTabHolder()

    return Player.__type, Player
end

return Element
