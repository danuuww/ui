-- Piano MediaPlayer example (1 unified card inside WindUI).

local Tab = Window:Tab({ Title = "Piano", Icon = "solar:music-note-bold" })

local SONGS = {
    { Id = 1, Title = "River Flows in You",      Subtitle = "Yiruma",             Duration = "3:05", Seconds = 185 },
    { Id = 2, Title = "Für Elise",               Subtitle = "Beethoven",          Duration = "3:12", Seconds = 192 },
    { Id = 3, Title = "Clair de Lune",           Subtitle = "Debussy",            Duration = "4:45", Seconds = 285 },
    { Id = 4, Title = "Nocturne Op. 9 No. 2",    Subtitle = "Chopin",             Duration = "4:30", Seconds = 270 },
    { Id = 5, Title = "Canon in D",              Subtitle = "Pachelbel",          Duration = "5:15", Seconds = 315 },
    { Id = 6, Title = "Mariage d'Amour",         Subtitle = "Paul de Senneville", Duration = "3:34", Seconds = 214 },
    { Id = 7, Title = "Comptine d'un autre été", Subtitle = "Yann Tiersen",       Duration = "2:20", Seconds = 140 },
}

local PLAYLISTS = {
    { Name = "Chill Piano", Songs = { SONGS[1], SONGS[3], SONGS[7] } },
    { Name = "Classical",   Songs = { SONGS[2], SONGS[4], SONGS[5], SONGS[6] } },
}

local Player = Tab:MediaPlayer({
    Title = "Piano Player",
    SearchPlaceholder = "Cari musik...",
    VisibleRows = 5,
    Songs = SONGS,
    Playlists = PLAYLISTS,
    ActiveId = 1,
    NowTitle = "River Flows in You",
    NowSubtitle = "Yiruma",
    Duration = 185,
    Position = 84,
    Playing = true,
    Loop = false,
    OnSelect = function(Song, Index)
        -- Start piano engine playback here
    end,
    OnPlayPause = function(IsPlaying) end,
    OnPrev = function() end,
    OnNext = function() end,
    OnLoop = function(IsLoop) end,
})
