# In-game test checklist

Run through this list before tagging a release. Note your client build from `/ww status` and keep BugSack open.

Wayward's logic is covered by the fake-client tests in `tests/`, but TomTom's callbacks, other addons' `/way`, the map pin events and how the window looks all need a real client. Nothing below has been verified in game yet.

## Load and window

| Check | Expected result |
|---|---|
| Load | No Lua errors on login or `/reload`. Wayward appears in the AddOns list with its map icon. |
| Open | `/ww` opens the window with Forever's frame art, a map portrait, a search box, a Filter button and Inbox and Book tabs along the bottom. `/ww` again or Esc closes it. |
| Move and size | Drag the window by its frame; drag the bottom-right corner to resize. Both survive `/reload`. |
| Empty | A fresh inbox shows "Nothing caught yet". A fresh book shows "Your book is empty". |
| Compartment | The minimap addons menu entry opens Wayward on left-click and options on right-click; its tooltip shows inbox and book counts. |
| Binding | Keybindings → AddOns → Wayward → "Open or close Wayward" works. |
| Status | `/ww status` prints the version, client build, waypoint addon, how it catches waypoints and counts. |

## With TomTom

| Check | Expected result |
|---|---|
| `/way` | `/way Elwynn Forest 42.1 65.3 Goldshire inn` sets TomTom's arrow and adds one inbox row: "Goldshire inn", "Elwynn Forest 42.1, 65.3 · /way · just now". |
| Same spot | The same `/way` with a new title updates the row's title and shows "x2". |
| `/wayb` | `/wayb Camp` adds a row at your position with source `/wayb`. |
| `/ttpaste` | Pasting two `/way` lines adds two rows. |
| Other addons | With "Other addons" off (default), a quest addon's TomTom waypoints don't appear. Turned on, they appear with source "Other addons". |
| Login | `/reload` with TomTom waypoints saved: no duplicates, counts unchanged, the inbox tab shows no new-item dot for them. |
| Dismissed | Dismiss a row, `/reload`: it doesn't come back. `/way` the same spot again: it does. |
| Click | Clicking a row points TomTom's arrow at it. Wayward's own waypoints never show up in the inbox. |

## With another `/way` addon (Waypoint Tracker or GaarGpsForever), no TomTom

| Check | Expected result |
|---|---|
| Status | `/ww status` names that addon's `/way` command. |
| `/way` | That addon still sets its waypoint as usual, and the inbox gets one row with source `/way` (not a second "Map pins" row). |
| Click | Clicking a row sets a waypoint through that addon's TomTom stand-in, or a Blizzard map pin. |

## With no waypoint addon

| Check | Expected result |
|---|---|
| `/way` | Wayward answers `/way` (status says "Wayward's own /way"): a Blizzard map pin is placed and tracked, and the inbox gets a row. |
| Errors | `/way Nowhere 1 2` prints "No zone called "Nowhere"." |
| Map pin | Placing a pin on Blizzard's world map adds a "Map pins" row. Turning "Map pins" off stops that. |
| No pin allowed | Clicking a book entry on a continent or instance map prints a reason instead of failing silently. |

## Book

| Check | Expected result |
|---|---|
| Save | **+** on an inbox row moves it to the Book tab, grouped under its zone header. The tabs show counts. |
| Collapse | Clicking a zone header collapses it; it stays collapsed after `/reload`. |
| Edit | The pencil (or right-click → Edit...) opens the edit dialog beside the window. Tab moves between fields, Enter saves, Esc cancels. Notes and tags show in the row and tooltip. |
| Delete | The delete button asks first. |
| `/ww` | `/ww Westfall 56 47 Sentinel Hill` prints "Saved Sentinel Hill (Westfall 56.0, 47.0) to your book." and sets the arrow. |
| `/ww here` | Saves your position. **Add my location** does too, named after your target, and opens the editor. |
| Ambiguous | `/ww` with a zone name shared by two maps lists `Name:Parent` choices. |
| Alts | Log into another character: the book is the same. The inbox shows who set each waypoint in the tooltip. |
| Link | Shift-click a row: its `/way` line goes into the chat box. Pasting it into `/way` sets the same spot. |

## Filters

| Check | Expected result |
|---|---|
| Search | Typing filters as you type; every word must match. The footer shows "N of M shown". |
| Menu | Filter → Zone, Source, Last set / Saved, Character, Tag (book only) and Group by zone all work and keep the menu open. |
| Reset | Any filter shows the red reset button on the Filter dropdown; clicking it restores everything except grouping. |
| Save all | **Save all** and **Dismiss all** only act on the rows the filters show, after asking. |

## Coexistence

| Check | Expected result |
|---|---|
| WayBook | With WayBook installed too, `/wb` still opens WayBook and `/ww` opens Wayward. |
| Combat | Opening the window, saving and setting waypoints in combat cause no errors (no protected calls are involved). |
