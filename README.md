<h1 align="center">Wayward</h1>

<p align="center">
  A World of Warcraft: Forever addon that keeps every <code>/way</code> you set. Your waypoints land in an inbox on their own, and saving one to your waypoint book is one click.
</p>

<p align="center">
  <a href="https://github.com/nikpietanze/Wayward/releases/latest"><img src="https://img.shields.io/github/v/release/nikpietanze/Wayward?color=e0b45a" alt="Latest release"></a>
  <a href="https://github.com/nikpietanze/Wayward/actions/workflows/tests.yml"><img src="https://img.shields.io/github/actions/workflow/status/nikpietanze/Wayward/tests.yml?label=tests" alt="Tests"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/nikpietanze/Wayward?color=b48352" alt="MIT license"></a>
</p>

Waypoint books make you enter a spot by hand, even though you probably typed a `/way` to get there in the first place. Wayward catches those waypoints for you.

- **An inbox of everything you've set.** Every `/way`, `/wayb` and map pin lands in the inbox with its zone, coordinates, title, when you set it and on which character. Setting the same spot again, or one within 10 yards of it, counts it instead of adding a duplicate.
- **One click to keep it.** Click **+** on an inbox row to save it to your book, or **x** to dismiss it. Nothing asks "are you sure?": every dismiss, delete, save, tag and import can be undone from the footer, the More menu or `/ww undo`.
- **A book shared by all your characters.** Saved waypoints are grouped by zone and can have a name, a note, tags and an icon (raid markers, treasure, rare, quest, vendor, herb, ore, fishing, inn).
- **On the world map.** Book waypoints show as pins on the world map, on their zone and on the continent. Click one to set it, Shift-click to link it, right-click for more. The inbox can show there too.
- **Search and filters for big lists.** Search matches every word, anywhere, and understands `tag:`, `zone:`, `from:`, `note:`, `icon:`, `near` (within 500 yards) or `near:200`, `-word` and `"phrases"`. Enter sets the top result. The filter menu narrows by zone (including the zone you're in), source, when it was set, character, tag and icon. Filters in use show as chips under the search box, each removable with a click.
- **Distances and sorting.** Each row shows how far away it is. Sort by last set, name, nearest or most used, grouped by zone or not. Nearest re-sorts as you walk.
- **Select several.** Ctrl-click to select rows, Shift-click to select a range. Footer buttons and the right-click menu then act on the selection: save, dismiss, tag, set an icon, delete, export or route.
- **Import and export.** Export your whole book, the rows shown or a selection as a Wayward string (`!WW1!...`) that keeps names, notes, tags and icons, for backing up or sharing with a friend, or as `/way` lines for TomTom's `/ttpaste`. Import reads both: paste a Wayward string, or `/way` lines from a guide or a Wowhead comment, into the inbox or straight into your book with tags. `/way` lines without a zone use the zone above them. Importing never overwrites a name, note or icon you already have; it fills in what's missing and adds tags.
- **TomTom routes.** Set everything shown (or selected) as TomTom waypoints at once. TomTom's arrow points at the nearest.
- **`/ww` works like `/way`.** It takes the same input (`/ww Elwynn Forest 42.1 65.3 Goldshire inn`) and saves the waypoint straight to your book, pointing your arrow at it too.
- **Native look.** The window uses the client's own frame, tabs, scroll list, search box, filter dropdown and right-click menus, so it picks up Forever's art.

The Book tab's footer has **Import** and **Export** buttons that open the same windows; Export copies what's shown, which is the whole book unless you've searched or filtered.

Click a row to set its waypoint, Shift-click it to paste its `/way` line into chat, Ctrl-click to select it, or right-click it for everything else. The gear beside the close button holds import, export, routes, undo and options.

### Search

| Type | Finds |
|---|---|
| `goldshire inn` | Both words, anywhere: name, zone, note, tags, coordinates, source or icon |
| `"sentinel hill"` | That exact phrase |
| `-elwynn` | Leaves out anything that matches |
| `tag:herbs` or `#herbs` | Waypoints with a tag containing "herbs" |
| `zone:dun` | Waypoints in a zone whose name contains "dun" |
| `from:pin`, `from:way` | Waypoints set that way |
| `note:stew`, `icon:skull` | Matches in the note, or that icon |
| `near`, `near:200` | Within 500 yards, or 200 |

## Works with

| Setup | Catches | Sets waypoints with |
|---|---|---|
| **TomTom** (recommended) | `/way`, `/wayb`, `/ttpaste`, and optionally waypoints other addons set through TomTom | TomTom's arrow |
| **Another addon that provides `/way`** (Waypoint Tracker, GaarGpsForever and others) | `/way` and `/wayb`, by reading the same text that addon receives | That addon's TomTom stand-in if it has one, else Blizzard's map pin |
| **No waypoint addon** | Wayward answers `/way` itself | Blizzard's map pin |

Map pins you place on Blizzard's world map are caught in every setup.

When TomTom restores its saved waypoints at login, new ones are imported quietly. Ones you've dismissed stay dismissed, and nothing counts as newly set.

## Commands

| Command | What it does |
|---|---|
| `/ww` | Open or close Wayward |
| `/ww [zone] x y [title]` | Set a waypoint like `/way` and save it to your book |
| `/ww here [title]` | Save where you're standing |
| `/ww inbox` / `/ww book` | Open a tab |
| `/ww import` | Open a window to paste a Wayward string or a list of `/way` lines into |
| `/ww import <string>` | Import a Wayward string (into your book) or `/way` lines (into your inbox) straight from chat. The chat box stops at 255 characters, so paste longer strings into the window |
| `/ww export` | Open your whole book as a Wayward string, already selected for Ctrl-C (or tick "As /way lines") |
| `/ww undo` | Undo the last dismiss, delete, save, tag or import |
| `/ww list`, `local`, `arrow`, `block`, `reset` | Passed on to TomTom's `/way` |
| `/ww options` | Open the options |
| `/ww status` | Print client, waypoint addon and inbox details for bug reports |

`/wayward` works as well as `/ww`. You can also bind a key to open Wayward under **Keybindings → AddOns**, or click Wayward in the minimap's addons menu.

### What `/ww` (and `/way`) accept

- `x y [title]`: a spot in the zone you're in.
- `zone x y [title]`: the zone is every word before the first number. Case, spaces and punctuation don't matter, and part of a name is enough when only one zone matches (`/ww elwynn 42 65`).
- `#mapID x y [title]`: an exact map.
- `Name:Parent x y`: picks between two zones with the same name. Wayward lists the choices when a name is ambiguous.
- Coordinates go from 0 to 100, written as `42.1 65.3`, `42,1 65,3`, `42.1, 65.3` or `42.1,65.3`.

## Settings

Everything else is under **Esc → Options → AddOns → Wayward** (or `/ww options`):

| Section | Settings |
|---|---|
| Catch waypoints from | `/way`, `/wayb`, map pins, other addons (off by default, since quest guides can set many) |
| Inbox | Skip waypoints already in your book, merge waypoints within 10 yards, inbox size (50 to 1000, oldest fall off), clear waypoints not set again in N days (off by default), announce in chat |
| World map | Show your book, show your inbox (off by default), the Wayward button on the map |
| Window | `/ww` also sets the waypoint, tooltips, plus **Open**, **Clear inbox** and **Import** |

The panel's **Defaults** button restores everything. Your inbox and book are saved per account in `WaywardDB`.

## Install

Download the latest release and extract it into your AddOns folder:

```
World of Warcraft/_forever_/Interface/AddOns/Wayward/Wayward.toc
```

You can also clone this repo into that folder as `Wayward`. Target client: WoW Forever, Interface `16001`. TomTom is optional but recommended.

## Tests

The inbox, book, filters, `/way` parsing and capture logic run against a fake client:

```
lua5.1 tests/test_wayward.lua .
lua5.1 tests/test_ui.lua .
```

`test_ui.lua` runs every code path in the window, editor, import and export dialog, world map pins and options against stand-in frames. It catches typos and nil calls, not layout. [docs/TESTING.md](docs/TESTING.md) is the in-game checklist to run before a release.

## License

MIT. See [LICENSE](LICENSE).
