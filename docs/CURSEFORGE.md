Every `/way` you set lands in an inbox, so saving a waypoint to your book is one click. Your book shows on the world map, searches, sorts by distance and shares with friends.

## Features

- **An inbox of everything you've set.** Every `/way`, `/wayb` and map pin, with its zone, title, when you set it and on which character. Setting the same spot again counts it instead of duplicating it.
- **One click to keep it.** **+** saves a waypoint to your book, **x** dismisses it. No "are you sure?" popups: everything can be undone.
- **A book for all your characters.** Grouped by zone, with names, notes, tags and icons (raid markers, treasure, rare, quest, vendor, herb, ore, fishing, inn).
- **On the world map.** Book waypoints show as pins. Click to set, Shift-click to link, right-click to edit or delete.
- **Search and filters for big lists.** `tag:`, `zone:`, `note:`, `near`, `-word`, `"phrases"`, plus filters by zone, source, date, character, tag and icon. Enter sets the top result.
- **Distances and sorting.** Every row shows how far away it is. Sort by nearest and it re-sorts as you walk.
- **Select several.** Ctrl-click and Shift-click rows to save, tag, delete, export or route them together.
- **Import and export.** Share your book as a string that keeps notes, tags and icons, or as `/way` lines for TomTom. Paste in a guide's or a Wowhead comment's `/way` lines and they're all caught.
- **TomTom routes.** Set everything shown as TomTom waypoints at once.
- **`/ww` works like `/way`** and saves straight to your book.

## Works with

- **TomTom** (recommended): catches `/way`, `/wayb`, `/ttpaste` and, if you like, waypoints other addons set.
- **Other `/way` addons** like Waypoint Tracker or GaarGpsForever.
- **No waypoint addon:** Wayward answers `/way` itself with Blizzard's map pin.

## Commands

| Command | What it does |
|---|---|
| `/ww` | Open or close Wayward |
| `/ww [zone] x y [title]` | Set a waypoint and save it to your book |
| `/ww here [title]` | Save where you're standing |
| `/ww import` | Paste a Wayward string or `/way` lines |
| `/ww export` | Copy your whole book as a string |
| `/ww undo` | Undo the last change |
| `/ww options` | Settings |
| `/ww status` | Info for bug reports |

## Good to know

- Your book is shared by all your characters. The inbox can clear waypoints you haven't set in a while (off by default).
- The chat box stops at 255 characters, so paste long import strings into `/ww import`'s window.

## Bugs and ideas

[GitHub Issues](https://github.com/nikpietanze/Wayward/issues). Include `/ww status` and any Lua errors.
