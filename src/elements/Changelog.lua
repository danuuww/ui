local Creator = require("../modules/Creator")
local New = Creator.New
local Tween = Creator.Tween

local Element = {}

-- Changelog timeline: three newest releases, one open at a time.
--
--   ●  ┌ v0.0.6.7  [LATEST]            21 Dec 2026  › ┐
--   │  │ Updates for this version below.             │
--   │  │ [ADDED]                                     │
--   │  │ • Fish Counter now tracks all six rarities  │
--   ○  └ v0.0.6.6            14 Dec 2026  6 changes › ┘
--   ○    v0.0.6.5            10 Dec 2026  3 changes ›
--
-- Releases arrive chronological (oldest first, append-only in the script)
-- and are sorted here by version, so adding a release never means moving
-- old blocks around. Only the three newest render. A category that is
-- empty or absent renders no pill.
--
-- The timeline line is drawn per segment: every release except the last
-- draws from its own node centre to the next node centre, tracking its
-- row height while the accordion animates. The last release draws
-- nothing, so the line always terminates exactly at the bottom node,
-- open, closed, or mid-animation.
function Element:New(Config)
	local NewElements = Config.Window and Config.Window.NewElements
	local CardRadius = Config.Radius or (NewElements and 14 or 12)
	local Categories = { "Added", "Fixed", "Improved", "Removed", "Changes" }
	local Gap = 9
	local HeaderHeight = 40
	local AnimTime = 0.75
	local AnimEase = { Enum.EasingStyle.Quint, Enum.EasingDirection.Out }

	local function parseVersion(version)
		local parts = {}
		for number in string.gmatch(tostring(version or ""), "%d+") do
			table.insert(parts, tonumber(number))
		end
		return parts
	end

	local releases = {}
	for _, release in ipairs(Config.Releases or {}) do
		if type(release) == "table" and release.Version then
			table.insert(releases, release)
		end
	end
	table.sort(releases, function(a, b)
		local pa, pb = parseVersion(a.Version), parseVersion(b.Version)
		for i = 1, math.max(#pa, #pb) do
			local va, vb = pa[i] or 0, pb[i] or 0
			if va ~= vb then
				return va > vb
			end
		end
		return false
	end)
	while #releases > 3 do
		table.remove(releases)
	end

	local Module = {
		__type = "Changelog",
		Title = Config.Title or "Changelog",
		Releases = releases,
		UIElements = {},
	}

	-- No UIListLayout: rows and timeline segments are positioned
	-- manually (layoutAll below). Segments live on the Wrapper, not
	-- inside a row, so nothing clips them at a row's bottom edge when
	-- they cross the inter-row gap to the next node.
	local Wrapper = New("Frame", {
		Name = "Changelog",
		Size = UDim2.new(1, 0, 0, 0),
		BackgroundTransparency = 1,
		ClipsDescendants = false,
		Parent = Config.Parent,
	})
	Module.ElementFrame = Wrapper
	Module.UIElements.Wrapper = Wrapper

	local items = {}

	-- Manual row layout: rows stack with Gap between them, each segment
	-- spans its node centre to the next node centre across the gap.
	-- Runs on every Clip size change, so it tracks the accordion tween.
	local function layoutAll()
		local y = 0
		for i, item in ipairs(items) do
			item.Row.Position = UDim2.new(0, 0, 0, y)
			if item.Segment then
				item.Segment.Position = UDim2.new(0, 9, 0, y + HeaderHeight / 2)
				item.Segment.Size = UDim2.new(0, 2, 0, item.Height + Gap)
			end
			y += item.Height + (i < #items and Gap or 0)
		end
		Wrapper.Size = UDim2.new(1, 0, 0, y)
	end

	local function label(parent, text, size, weight, transparency, themeTag)
		return New("TextLabel", {
			Text = text,
			TextSize = size,
			FontFace = Font.new(Creator.Font, weight),
			TextXAlignment = "Left",
			TextYAlignment = "Center",
			BackgroundTransparency = 1,
			TextTransparency = transparency or 0,
			ThemeTag = { TextColor3 = themeTag or "Text" },
			Parent = parent,
		})
	end

	-- Category pills share one fixed width, sized for the longest label
	-- (IMPROVED) so all five line up identically.
	local CategoryPillWidth = 66
	local function pill(parent, text, solid)
		local width = solid and (#text * 5 + 12) or CategoryPillWidth
		local frame = New("Frame", {
			Name = text .. "Pill",
			Size = UDim2.new(0, width, 0, solid and 14 or 16),
			BorderSizePixel = 0,
			BackgroundTransparency = solid and 0 or 0.82,
			ThemeTag = { BackgroundColor3 = "Accent" },
			Parent = parent,
		}, {
			New("UICorner", { CornerRadius = UDim.new(1, 0) }),
		})
		local textLabel = label(
			frame,
			text,
			solid and 8 or 9,
			Enum.FontWeight.Bold,
			0,
			"White"
		)
		textLabel.Size = UDim2.new(1, 0, 1, 0)
		textLabel.TextXAlignment = "Center"
		return frame, width
	end

	for index, release in ipairs(releases) do
		local isLatest = index == 1
		local changes = 0
		for _, category in ipairs(Categories) do
			if type(release[category]) == "table" then
				changes += #release[category]
			end
		end

		local Row = New("Frame", {
			Name = tostring(release.Version),
			Size = UDim2.new(1, 0, 0, HeaderHeight),
			BackgroundTransparency = 1,
			ClipsDescendants = false,
			ZIndex = 2,
			LayoutOrder = index,
			Parent = Wrapper,
		})

		-- Segment to the next node; the last release draws none, which is
		-- what makes the line end exactly at the bottom node.
		local segment
		if index < #releases then
			segment = New("Frame", {
				Name = "TimelineSegment",
				Size = UDim2.new(0, 2, 0, HeaderHeight + Gap),
				Position = UDim2.new(0, 9, 0, HeaderHeight / 2),
				ZIndex = 1,
				BorderSizePixel = 0,
				BackgroundTransparency = 0.55,
				ThemeTag = { BackgroundColor3 = "Accent" },
				Parent = Wrapper,
			})
		end

		local glow = New("Frame", {
			Name = "NodeGlow",
			Size = UDim2.new(0, 20, 0, 20),
			Position = UDim2.new(0, 10, 0, HeaderHeight / 2),
			ZIndex = 2,
			AnchorPoint = Vector2.new(0.5, 0.5),
			BorderSizePixel = 0,
			BackgroundTransparency = 1,
			ThemeTag = { BackgroundColor3 = "Accent" },
			Parent = Row,
		}, {
			New("UICorner", { CornerRadius = UDim.new(1, 0) }),
		})

		local node = New("Frame", {
			Name = "Node",
			Size = UDim2.new(0, 12, 0, 12),
			Position = UDim2.new(0, 10, 0, HeaderHeight / 2),
			AnchorPoint = Vector2.new(0.5, 0.5),
			BorderSizePixel = 0,
			BackgroundTransparency = 0,
			ZIndex = 3,
			ThemeTag = { BackgroundColor3 = "Accent" },
			Parent = Row,
		}, {
			New("UICorner", { CornerRadius = UDim.new(0, 6) }),
		})
		-- Inner disc in the window background colour: closed reads as a
		-- clean hollow ring and masks the line inside the node; fading it
		-- out reveals the solid accent disc when open.
		local nodeCore = New("Frame", {
			Name = "NodeCore",
			Size = UDim2.new(0, 7, 0, 7),
			Position = UDim2.new(0.5, 0, 0.5, 0),
			AnchorPoint = Vector2.new(0.5, 0.5),
			BorderSizePixel = 0,
			BackgroundTransparency = 0,
			ZIndex = 4,
			ThemeTag = { BackgroundColor3 = "Background" },
			Parent = node,
		}, {
			New("UICorner", { CornerRadius = UDim.new(0, 4) }),
		})

		-- Glass card, same construction as the Piano Player card: a soft
		-- ElementBackground wash under a Glass-1 border, both theme tokens.
		-- The card is a plain Frame with an explicit height (header plus
		-- clip, synced below) and NO UIListLayout: MediaPlayer's card has
		-- fixed height and absolute children for the same reason. A list
		-- layout here would treat the scale-sized wash/border as layout
		-- items, swallow the whole tab height, and push the header and
		-- content out of the card.
		local Card = New("Frame", {
			Name = "ChangelogCard",
			Size = UDim2.new(1, -24, 0, HeaderHeight),
			Position = UDim2.new(0, 24, 0, 0),
			BackgroundTransparency = 1,
			ClipsDescendants = true,
			Parent = Row,
		})

		Creator.NewRoundFrame(CardRadius, "Squircle", {
			Name = "CardWash",
			Size = UDim2.new(1, 0, 1, 0),
			ZIndex = 0,
			ThemeTag = { ImageColor3 = "ElementBackground" },
			ImageTransparency = 0.93,
			Parent = Card,
		})

		Creator.NewRoundFrame(CardRadius, NewElements and "Glass-1" or "SquircleOutline", {
			Name = "CardBorder",
			Size = UDim2.new(1, 0, 1, 0),
			ZIndex = 1,
			ThemeTag = { ImageColor3 = "SectionBoxBorder" },
			ImageTransparency = 0.78,
			Parent = Card,
		})

		local Header = New("TextButton", {
			Name = "Header",
			Text = "",
			Size = UDim2.new(1, 0, 0, HeaderHeight),
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			ZIndex = 2,
			Parent = Card,
		})

		local version = label(Header, tostring(release.Version), 15, Enum.FontWeight.Bold)
		version.Position = UDim2.new(0, 14, 0, 0)
		version.Size = UDim2.new(0, 0, 1, 0)
		version.AutomaticSize = "X"

		if isLatest then
			task.defer(function()
				local latestPill = pill(Header, "LATEST", true)
				latestPill.AnchorPoint = Vector2.new(0, 0.5)
				latestPill.Position = UDim2.new(0, 14 + version.AbsoluteSize.X / math.max(Config.UIScale or 1, 0.01) + 8, 0.5, 0)
			end)
		end

		local chevron = label(Header, "›", 16, Enum.FontWeight.Medium, 0.35)
		chevron.Size = UDim2.new(0, 14, 1, 0)
		chevron.Position = UDim2.new(1, -12, 0, 0)
		chevron.AnchorPoint = Vector2.new(1, 0)
		chevron.TextXAlignment = "Center"

		local changesLabel = label(
			Header,
			changes .. (changes == 1 and " change" or " changes"),
			11,
			Enum.FontWeight.Regular,
			0.4
		)
		changesLabel.Size = UDim2.new(0, 58, 1, 0)
		changesLabel.Position = UDim2.new(1, -30, 0, 0)
		changesLabel.AnchorPoint = Vector2.new(1, 0)
		changesLabel.TextXAlignment = "Right"

		local dateLabel
		if release.Date then
			dateLabel = label(Header, tostring(release.Date), 11, Enum.FontWeight.Regular, 0.4)
			dateLabel.Size = UDim2.new(0, 72, 1, 0)
			-- Closed: right edge 6px left of the changes label. Open: the
			-- changes label hides and the date slides to its slot, flush
			-- against the chevron, same right padding on every card.
			dateLabel.Position = UDim2.new(1, -94, 0, 0)
			dateLabel.AnchorPoint = Vector2.new(1, 0)
			dateLabel.TextXAlignment = "Right"
		end

		local Clip = New("Frame", {
			Name = "ContentClip",
			Size = UDim2.new(1, 0, 0, 0),
			BackgroundTransparency = 1,
			ClipsDescendants = true,
			Position = UDim2.new(0, 0, 0, HeaderHeight),
			ZIndex = 2,
			Parent = Card,
		})

		-- Content heights are computed explicitly, never measured from
		-- AutomaticSize/AbsoluteSize: nested AutomaticSize frames inside a
		-- clipped, initially hidden tab measure against unresolved widths
		-- and inflate rows to the full tab height, and AbsoluteSize is
		-- UIScale-scaled so writing it back as an offset compounds.
		local Content = New("Frame", {
			Name = "Content",
			Size = UDim2.new(1, 0, 0, 0),
			BackgroundTransparency = 1,
			Parent = Clip,
		})

		local summary = label(
			Content,
			"Updates for this version below.",
			12,
			Enum.FontWeight.Regular,
			0.3
		)
		summary.Position = UDim2.new(0, 14, 0, -5)
		summary.Size = UDim2.new(1, -28, 0, 16)

		local groups = {}
		for _, category in ipairs(Categories) do
			local entries = release[category]
			if type(entries) == "table" and #entries > 0 then
				local group = New("Frame", {
					Name = category,
					Size = UDim2.new(1, -28, 0, 0),
					Position = UDim2.new(0, 14, 0, 0),
					BackgroundTransparency = 1,
					Parent = Content,
				})
				local headingPill = pill(group, string.upper(category), false)
				headingPill.Position = UDim2.new(0, 2, 0, 0)

				local rows = {}
				for _, entry in ipairs(entries) do
					local row = New("Frame", {
						Size = UDim2.new(1, 0, 0, 15),
						BackgroundTransparency = 1,
						Parent = group,
					})
					-- Dot left edge aligns with the pill left edge.
					New("Frame", {
						Name = "Dot",
						Size = UDim2.new(0, 6, 0, 6),
						Position = UDim2.new(0, 2, 0, 5),
						BorderSizePixel = 0,
						BackgroundTransparency = 0.35,
						ThemeTag = { BackgroundColor3 = "Accent" },
						Parent = row,
					}, {
						New("UICorner", { CornerRadius = UDim.new(1, 0) }),
					})
					local text = label(row, tostring(entry), 12, Enum.FontWeight.Regular, 0.08)
					text.Position = UDim2.new(0, 18, 0, 0)
					text.Size = UDim2.new(1, -18, 0, 15)
					text.TextWrapped = true
					text.TextYAlignment = "Top"
					text.LineHeight = 1.15
					table.insert(rows, { Frame = row, Text = text, Entry = tostring(entry) })
				end
				table.insert(groups, { Frame = group, Rows = rows })
			end
		end

		-- Pure height math: summary 11 (pulled 5px up under the header), per group padTop 8 + pill 16 +
		-- gap 3 + entries (text height, gap 3 between), bottom pad 12.
		local function layoutContent(cardWidth)
			local entryWidth = math.max(cardWidth - 28 - 18, 40)
			local y = 11
			for _, group in ipairs(groups) do
				y += 8
				group.Frame.Position = UDim2.new(0, 14, 0, y)
				local gy = 16 + 3
				for i, row in ipairs(group.Rows) do
					-- Measure with the real FontFace: pin the wrap width
					-- explicitly, then read TextBounds (not AbsoluteSize).
					row.Text.Size = UDim2.new(0, entryWidth, 0, 0)
					local textHeight = row.Text.TextBounds.Y
					local rowHeight = math.max(15, math.ceil(textHeight * 1.15))
					row.Frame.Position = UDim2.new(0, 0, 0, gy)
					row.Frame.Size = UDim2.new(1, 0, 0, rowHeight)
					row.Text.Size = UDim2.new(1, -18, 0, rowHeight)
					gy += rowHeight + (i < #group.Rows and 3 or 0)
				end
				group.Frame.Size = UDim2.new(1, -28, 0, gy)
				y += gy
			end
			local height = y + 12
			Content.Size = UDim2.new(1, 0, 0, height)
			return height
		end

		local item = {
			Release = release,
			Row = Row,
			Card = Card,
			Segment = segment,
			Clip = Clip,
			Content = Content,
			Chevron = chevron,
			Node = node,
			NodeCore = nodeCore,
			DateLabel = dateLabel,
			Glow = glow,
			ChangesLabel = changesLabel,
			Open = false,
			Height = HeaderHeight,
			ContentHeight = 0,
			LayoutContent = layoutContent,
			Tweens = {},
		}
		table.insert(items, item)

		local function syncHeight()
			local height = HeaderHeight + Clip.Size.Y.Offset
			item.Height = height
			Card.Size = UDim2.new(1, -24, 0, height)
			Row.Size = UDim2.new(1, 0, 0, height)
			layoutAll()
		end
		item.SyncHeight = syncHeight
		Clip:GetPropertyChangedSignal("Size"):Connect(syncHeight)

		local lastCardWidth = 0
		local function relayout()
			local scale = math.max(Config.UIScale or 1, 0.01)
			local cardWidth = Card.AbsoluteSize.X / scale
			if cardWidth < 80 or math.abs(cardWidth - lastCardWidth) < 1 then
				return
			end
			lastCardWidth = cardWidth
			item.ContentHeight = layoutContent(cardWidth)
			if item.Open and not item.Animating then
				Clip.Size = UDim2.new(1, 0, 0, item.ContentHeight)
			end
		end
		item.Relayout = relayout
		Card:GetPropertyChangedSignal("AbsoluteSize"):Connect(relayout)
		-- Initial layout with a sane fallback width; relayout corrects it
		-- as soon as the card has a real width.
		item.ContentHeight = layoutContent(360)

		Header.MouseButton1Click:Connect(function()
			Module:Open(index)
		end)
	end

	function Module:Open(targetIndex)
		for index, item in ipairs(items) do
			local shouldOpen = index == targetIndex
			if item.Open ~= shouldOpen or item.Animating then
				item.Open = shouldOpen
				item.Animating = true
				for _, tween in ipairs(item.Tweens) do
					tween:Cancel()
				end
				item.Tweens = {}

				item.Relayout()
				local targetHeight = shouldOpen and item.ContentHeight or 0
				local tweens = {
					Tween(item.Clip, AnimTime, {
						Size = UDim2.new(1, 0, 0, targetHeight),
					}, unpack(AnimEase)),
					Tween(item.Chevron, AnimTime, {
						Rotation = shouldOpen and 90 or 0,
					}, unpack(AnimEase)),
					Tween(item.NodeCore, AnimTime, {
						BackgroundTransparency = shouldOpen and 1 or 0,
					}, unpack(AnimEase)),
					Tween(item.Glow, AnimTime, {
						BackgroundTransparency = shouldOpen and 0.78 or 1,
					}, unpack(AnimEase)),
					Tween(item.ChangesLabel, AnimTime * 0.6, {
						TextTransparency = shouldOpen and 1 or 0.4,
					}, unpack(AnimEase)),
				}
				if item.DateLabel then
					table.insert(
						tweens,
						Tween(item.DateLabel, AnimTime, {
							Position = UDim2.new(1, shouldOpen and -30 or -94, 0, 0),
						}, unpack(AnimEase))
					)
				end
				item.Tweens = tweens
				for _, tween in ipairs(tweens) do
					tween:Play()
				end
				tweens[1].Completed:Connect(function()
					item.Animating = false
					if item.Open then
						item.Clip.Size = UDim2.new(1, 0, 0, item.ContentHeight)
					end
				end)
			end
		end
	end

	-- Latest open by default, settled without animation.
	if items[1] then
		items[1].Open = true
		items[1].Chevron.Rotation = 90
		items[1].NodeCore.BackgroundTransparency = 1
		if items[1].DateLabel then
			items[1].DateLabel.Position = UDim2.new(1, -30, 0, 0)
		end
		items[1].Glow.BackgroundTransparency = 0.78
		items[1].ChangesLabel.TextTransparency = 1
		items[1].Relayout()
		items[1].Clip.Size = UDim2.new(1, 0, 0, items[1].ContentHeight)
	end

	layoutAll()

	return Module.__type, Module
end

return Element
