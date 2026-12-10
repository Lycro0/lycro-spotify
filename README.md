# Lycro Spotify

A free, open-source Spotify playlist toolkit: an **iPhone app** (unsigned IPA for FlareStore / AltStore / Sideloadly) and a **web version** at [lycro.net/spotify](https://lycro.net/spotify).

## What it does
Everything the popular playlist-tool sites offer, in one place:

| Area | Features |
|---|---|
| Sort | date added, release date, artist, track, album, length, popularity, tempo/BPM, energy, danceability, mood (valence), acousticness, instrumentalness, speechiness, liveness, loudness, key, genre, explicit; ascending/descending; up to 4 tie-breakers; manual drag reorder (web) |
| Save | update the playlist in place (keeps *Date Added* when only the order changes) or save as a new playlist |
| Clean | remove duplicates (exact or same song across remasters/versions), remove selected songs, like all songs |
| Shuffle | true random or artist-spread |
| Filter | text, decade, genre, mood (8), key, BPM / energy / danceability / valence ranges, explicit/clean |
| Organise | split into playlists by decade, key, genre, mood, artist; merge, common songs, difference, copy |
| Analyse | genre / decade / mood / artist breakdown, averages, length, explicit % |
| My listening history | import your Spotify data export (.zip) and sort any playlist by what you heard **first**, last, most, or longest; processed on-device, only per-song totals kept |
| Export | CSV with all audio features |
| Discover | mood playlists from a text prompt, daily discover, similar songs |
| Stats | top songs, artists, genres (4 weeks / 6 months / all time), recently played |

## Install (iPhone)
Download the `.ipa` from the [latest release](https://github.com/Lycro0/lycro-spotify/releases/latest) (every build gets its own `v1.1.N` tag) and sideload it with FlareStore, AltStore or Sideloadly.

## First-run setup (iOS and web)
Spotify only lets each developer-mode app serve a handful of users, so you bring your own app key:
1. Create an app at <https://developer.spotify.com/dashboard> (tick **Web API**).
2. Add Redirect URIs: `https://www.lycro.net/spotify/callback/` (iOS) and `https://www.lycro.net/spotify/` (web).
3. Paste the **Client ID** into the app/website. Other people must be added under *User Management* of that Spotify app.

## Known limits (Spotify's 2026 API rules)
- Only playlists you **own or collaborate on** can be read.
- Spotify removed audio features and track popularity for new apps; this project gets them from the free [ReccoBeats](https://reccobeats.com) API. Some tracks have no data and sort last.
- "Release Radar" / Spotify-made playlists and background auto-sorting aren't possible.

## Build
GitHub Actions builds the IPA on every push to `main` (XcodeGen, unsigned) and publishes it as a new release `v1.1.<build number>`. Web files live in `web/` and are copied to the website repo at `spotify/`.
