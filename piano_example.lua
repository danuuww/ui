-- Piano media panel example.
-- Drop this into a tab to get the full layout: title row with search, left rail
-- (Recent / Playlist), scrollable track list and a media bar.
--
-- New elements used here: RailNav, TrackList, TrackRow (created by TrackList),
-- MediaBar, ProgressBar.

local Tab = Window:Tab({ Title = "Piano Player", Icon = "solar:music-note-bold" })

-- ── data ────────────────────────────────────────────────────────────
local SONGS = {
    { Title = "River Flows in You",       Subtitle = "Yiruma",             Duration = "3:45" },
    { Title = "Für Elise",                Subtitle = "Beethoven",          Duration = "3:12" },
    { Title = "Mariage d'Amour",          Subtitle = "Paul de Senneville", Duration = "3:34" },
    { Title = "Comptine d'un autre été",  Subtitle = "Yann Tiersen",       Duration = "2:20" },
    { Title = "Canon in D",               Subtitle = "Pachelbel",          Duration = "5:15" },
}

local PLAYLISTS = {
    Chill    = { "River Flows in You", "Comptine d'un autre été" },
    Classical = { "Für Elise", "Canon in D" },
}

-- ── header ──────────────────────────────────────────────────────────
Tab:Section({
    Title = "Piano Player",
    Desc = "V2",
})

Tab:Input({
    Title = "Search",
    Placeholder = "Cari musik…",
    Callback = function(Text)
        -- Call TrackList:SetItems with a filtered copy of SONGS.
    end,
})

-- ── left rail ───────────────────────────────────────────────────────
local Rail = Tab:RailNav({
    Default = "recent",
    Items = {
        { Id = "recent",   Title = "Recent",   Icon = "solar:clock-circle-bold" },
        { Id = "playlist", Title = "Playlist", Icon = "solar:folder-bold" },
    },
    Callback = function(Id)
        -- Switch the list contents for the selected tab.
    end,
})

Rail:SetSubItems("playlist", { "Chill", "Classical" }, function(Name)
    -- Load tracks for this playlist into the TrackList below.
end)

-- ── track list ──────────────────────────────────────────────────────
local List = Tab:TrackList({
    MaxHeight = 300,
    OnSelect = function(Item, Index)
        -- Start playback here; then drive the MediaBar.
    end,
})

List:SetItems(SONGS)
List:SetActive(1)

-- ── media bar ───────────────────────────────────────────────────────
local Bar = Tab:MediaBar({
    Title = "River Flows in You",
    Subtitle = "Yiruma",
    Duration = 225,
    Position = 84,
    Playing = true,
    Loop = true,
    OnPlayPause = function(IsPlaying) end,
    OnPrev = function() end,
    OnNext = function() end,
    OnLoop = function(IsLoop) end,
    OnSeek = function(Fraction) end,
})

-- Keep the bar in sync with your playback loop, e.g. every 0.25s:
-- Bar:SetPosition(CurrentSeconds)
-- Bar:SetDuration(TotalSeconds)
-- Bar:SetPlaying(IsPlaying)
