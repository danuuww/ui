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

	local Wrapper = New("Frame", {
		Name = "Changelog",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = "Y",
		BackgroundTransparency = 1,
		Parent = Config.Parent,
	}, {
		New("UIListLayout", {
			FillDirection = "Vertical",
			Padding = UDim.new(0, Gap),
			SortOrder = "LayoutOrder",
		}),
	})
	Module.ElementFrame = Wrapper
	Module.UIElements.Wrapper = Wrapper

	local items = {}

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

	local function pill(parent, text, solid)
		local width = #text * 6 + 18
		local frame = New("Frame", {
			Name = text .. "Pill",
			Size = UDim2.new(0, width, 0, 16),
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
			9,
			Enum.FontWeight.Bold,
			0,
			solid and "White" or "Icon"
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
				Position = UDim2.new(0, 6, 0, HeaderHeight / 2),
				BorderSizePixel = 0,
				BackgroundTransparency = 0.55,
				ThemeTag = { BackgroundColor3 = "Accent" },
				Parent = Row,
			})
		end

		local glow = New("Frame", {
			Name = "NodeGlow",
			Size = UDim2.new(0, 22, 0, 22),
			Position = UDim2.new(0, 7, 0, HeaderHeight / 2),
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
			Position = UDim2.new(0, 7, 0, HeaderHeight / 2),
			AnchorPoint = Vector2.new(0.5, 0.5),
			BorderSizePixel = 0,
			BackgroundTransparency = 1,
			ThemeTag = { BackgroundColor3 = "Accent" },
			Parent = Row,
		}, {
			New("UICorner", { CornerRadius = UDim.new(1, 0) }),
			New("UIStroke", {
				Thickness = 2,
				Transparency = 0.25,
				ThemeTag = { Color = "Accent" },
			}),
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
				latestPill.Position = UDim2.new(0, 14 + version.AbsoluteSize.X + 8, 0.5, 0)
			end)
		end

		local chevron = label(Header, "›", 16, Enum.FontWeight.Medium, 0.35)
		chevron.Size = UDim2.new(0, 16, 1, 0)
		chevron.Position = UDim2.new(1, -8, 0, 0)
		chevron.AnchorPoint = Vector2.new(1, 0)
		chevron.TextXAlignment = "Center"

		local changesLabel = label(
			Header,
			changes .. (changes == 1 and " change" or " changes"),
			11,
			Enum.FontWeight.Regular,
			0.4
		)
		changesLabel.Size = UDim2.new(0, 74, 1, 0)
		changesLabel.Position = UDim2.new(1, -26, 0, 0)
		changesLabel.AnchorPoint = Vector2.new(1, 0)
		changesLabel.TextXAlignment = "Right"

		if release.Date then
			local date = label(Header, tostring(release.Date), 11, Enum.FontWeight.Regular, 0.4)
			date.Size = UDim2.new(0, 86, 1, 0)
			date.Position = UDim2.new(1, -104, 0, 0)
			date.AnchorPoint = Vector2.new(1, 0)
			date.TextXAlignment = "Right"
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

		local Content = New("Frame", {
			Name = "Content",
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = "Y",
			BackgroundTransparency = 1,
			Parent = Clip,
		}, {
			New("UIListLayout", {
				FillDirection = "Vertical",
				SortOrder = "LayoutOrder",
			}),
			New("UIPadding", {
				PaddingLeft = UDim.new(0, 14),
				PaddingRight = UDim.new(0, 14),
				PaddingBottom = UDim.new(0, 12),
			}),
		})

		local summary = label(
			Content,
			"Updates for this version below.",
			12,
			Enum.FontWeight.Regular,
			0.3
		)
		summary.Size = UDim2.new(1, 0, 0, 16)
		summary.LayoutOrder = 1

		local order = 1
		for _, category in ipairs(Categories) do
			local entries = release[category]
			if type(entries) == "table" and #entries > 0 then
				order += 1
				local group = New("Frame", {
					Name = category,
					Size = UDim2.new(1, 0, 0, 0),
					AutomaticSize = "Y",
					BackgroundTransparency = 1,
					LayoutOrder = order,
					Parent = Content,
				}, {
					New("UIListLayout", {
						FillDirection = "Vertical",
						Padding = UDim.new(0, 3),
						SortOrder = "LayoutOrder",
					}),
					New("UIPadding", { PaddingTop = UDim.new(0, 8) }),
				})

				local heading = New("Frame", {
					Size = UDim2.new(1, 0, 0, 16),
					BackgroundTransparency = 1,
					LayoutOrder = 1,
					Parent = group,
				})
				local headingPill = pill(heading, string.upper(category), false)
				headingPill.Position = UDim2.new(0, 2, 0, 0)

				for entryIndex, entry in ipairs(entries) do
					local row = New("Frame", {
						Size = UDim2.new(1, 0, 0, 0),
						AutomaticSize = "Y",
						BackgroundTransparency = 1,
						LayoutOrder = entryIndex + 1,
						Parent = group,
					})
					-- Dot left edge aligns with the pill left edge.
					New("Frame", {
						Name = "Dot",
						Size = UDim2.new(0, 6, 0, 6),
						Position = UDim2.new(0, 2, 0, 7),
						BorderSizePixel = 0,
						BackgroundTransparency = 0.35,
						ThemeTag = { BackgroundColor3 = "Accent" },
						Parent = row,
					}, {
						New("UICorner", { CornerRadius = UDim.new(1, 0) }),
					})
					local text = label(row, tostring(entry), 12, Enum.FontWeight.Regular, 0.08)
					text.Position = UDim2.new(0, 18, 0, 0)
					text.Size = UDim2.new(1, -18, 0, 0)
					text.AutomaticSize = "Y"
					text.TextWrapped = true
					text.TextYAlignment = "Top"
					text.LineHeight = 1.15
				end
			end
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
			Glow = glow,
			ChangesLabel = changesLabel,
			Open = false,
			Tweens = {},
		}
		table.insert(items, item)

		local function syncHeight()
			local height = HeaderHeight + Clip.AbsoluteSize.Y
			Card.Size = UDim2.new(1, -24, 0, height)
			Row.Size = UDim2.new(1, 0, 0, height)
			if segment then
				segment.Size = UDim2.new(0, 2, 0, height - HeaderHeight / 2 + Gap)
			end
		end
		item.SyncHeight = syncHeight
		Clip:GetPropertyChangedSignal("AbsoluteSize"):Connect(syncHeight)

		Content:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			if item.Open and not item.Animating then
				Clip.Size = UDim2.new(1, 0, 0, Content.AbsoluteSize.Y)
			end
		end)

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

				local targetHeight = shouldOpen and item.Content.AbsoluteSize.Y or 0
				local tweens = {
					Tween(item.Clip, AnimTime, {
						Size = UDim2.new(1, 0, 0, targetHeight),
					}, unpack(AnimEase)),
					Tween(item.Chevron, AnimTime, {
						Rotation = shouldOpen and 90 or 0,
					}, unpack(AnimEase)),
					Tween(item.Node, AnimTime, {
						BackgroundTransparency = shouldOpen and 0 or 1,
					}, unpack(AnimEase)),
					Tween(item.Glow, AnimTime, {
						BackgroundTransparency = shouldOpen and 0.78 or 1,
					}, unpack(AnimEase)),
					Tween(item.ChangesLabel, AnimTime * 0.6, {
						TextTransparency = shouldOpen and 1 or 0.4,
					}, unpack(AnimEase)),
				}
				item.Tweens = tweens
				for _, tween in ipairs(tweens) do
					tween:Play()
				end
				tweens[1].Completed:Connect(function()
					item.Animating = false
					if item.Open then
						item.Clip.Size = UDim2.new(1, 0, 0, item.Content.AbsoluteSize.Y)
					end
				end)
			end
		end
	end

	-- Latest open by default, settled without animation.
	if items[1] then
		items[1].Open = true
		items[1].Chevron.Rotation = 90
		items[1].Node.BackgroundTransparency = 0
		items[1].Glow.BackgroundTransparency = 0.78
		items[1].ChangesLabel.TextTransparency = 1
		task.defer(function()
			if items[1].Open and not items[1].Animating then
				items[1].Clip.Size = UDim2.new(1, 0, 0, items[1].Content.AbsoluteSize.Y)
			end
		end)
	end

	return Module.__type, Module
end

return Element
