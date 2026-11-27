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

- **An inbox of everything you've set.** Every `/way`, `/wayb` and map pin lands in the inbox with its zone, coordinates, title, when you set it and on which character. Setting the same spot again counts it instead of adding a duplicate.
- **One click to keep it.** Click **+** on an inbox row to save it to your book, or **x** to dismiss it. **Save all** and **Dismiss all** act on whatever the search and filters show.
- **A book shared by all your characters.** Saved waypoints are grouped by zone and can have a name, a note and tags.
- **Filters.** Search matches every word you type, in any order, across title, zone, note, tags and coordinates. The filter menu narrows by zone (including the zone you're in), source, when it was set, character and tag.
- **`/ww` works like `/way`.** It takes the same input (`/ww Elwynn Forest 42.1 65.3 Goldshire inn`) and saves the waypoint straight to your book, pointing your arrow at it too.
- **Native look.** The window uses the client's own frame, tabs, scroll list, search box, filter dropdown and right-click menus, so it picks up Forever's art.

Click a row to set its waypoint, Shift-click it to paste its `/way` line into chat, or right-click it for everything else.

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
| Inbox | Skip waypoints already in your book, inbox size (50 to 1000, oldest fall off), announce in chat |
| Window | `/ww` also sets the waypoint, tooltips, plus **Open** and **Clear inbox** |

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

`test_ui.lua` runs every code path in the window, editor and options against stand-in frames. It catches typos and nil calls, not layout. [docs/TESTING.md](docs/TESTING.md) is the in-game checklist to run before a release.

## License

MIT. See [LICENSE](LICENSE).
