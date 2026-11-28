# In-game test checklist

Run through this list before tagging a release. Note your client build from `/ww status` and keep BugSack open.

Wayward's logic is covered by the fake-client tests in `tests/`, but TomTom's callbacks, other addons' `/way`, the map pin events and how the window looks all need a real client. Nothing below has been verified in game yet.

## Load and window

| Check | Expected result |
|---|---|
| Load | No Lua errors on login or `/reload`. Wayward appears in the AddOns list with its map icon. |
| Open | `/ww` opens the window with Forever's frame art, a map portrait, a search box, a Filter button, a gear button beside the close button and Inbox and Book tabs along the bottom. `/ww` again or Esc closes it. |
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
| Delete | The delete button removes the row at once; the footer shows "Deleted ..." with an **Undo** button for 10 seconds, which brings it back. |
| Icon | The editor's icon row and right-click → Icon both set an icon. It shows in the row and on the map pin; Filter → Icon narrows to it. |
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
| Save all | **Save all** and **Dismiss all** only act on the rows the filters show, at once, with **Undo** beside the footer message. |
| Chips | With a filter on, a row of chips appears under the search box and the list moves down to make room. Clicking a chip removes that filter; "Clear all" removes all. Resizing the window narrower hides chips that don't fit instead of overlapping. |
| Search syntax | `tag:`, `#tag`, `zone:`, `from:pin`, `note:`, `icon:`, `near`, `near:200`, `-word` and `"two words"` all narrow as described in the search box tooltip. Enter sets the top row's waypoint. |
| Sort | Filter → Sort by: Last set / Last saved, Name, Nearest, Most used. With Nearest, walk 20+ yards: the order updates by itself within a second or two. |
| Distance | Rows show "NNN yd" first in the detail line, and it updates as you move. Rows on another continent show no distance. Grouped headers show the nearest distance on the right. In a dungeon nothing breaks; distances just disappear. |

## Selection and undo

| Check | Expected result |
|---|---|
| Select | Ctrl-click rows: each gets a gold bar and tint, the list doesn't move, the footer reads "N of M selected" with a **Clear** button, and the buttons read **Save N** / **Dismiss N** (inbox) or **Tag N...** / **Delete N** (book). |
| Range anchor | Ctrl-click a row, let the list change (a new `/way`, or walk with Nearest sort), then Shift-click: the range starts at the row you Ctrl-clicked, wherever it moved. |
| Range | With something selected, Shift-click another row: everything between is selected. With nothing selected (or the chat box open), Shift-click still links in chat. |
| Selection menu | Right-click a selected row: the menu acts on all of them (save or tag, icon, route, export, clear, dismiss or delete). |
| Tag popup | **Tag N...** opens a popup with a text box; Enter or Accept adds the tags to all of them. |
| Undo | After each dismiss, delete, save, tag, icon and import, `/ww undo` and gear → Undo reverse it, newest first. |

## Import and export

| Check | Expected result |
|---|---|
| Open | Gear → Import..., `/ww import` or Options → Import open the dialog with the cursor in the text box. |
| Paste | Pasting a Wowhead-style list (some lines with `/way #1429 ...`, some with just `/way 40 50 ...`) imports them all; zone-less lines use the zone of the line above. A bad line is reported with its line number in the dialog and in chat, and the dialog stays open. |
| To book | Ticking "Save straight to my book" and typing tags imports into the Book tab with those tags. |
| Export | Gear → Export N shown, gear → Export whole book, right-click a selection → Export, or `/ww export` shows a selected `!WW1!...` string; Ctrl-C copies it. Ticking "As /way lines" switches to `/way` lines; pasting those into TomTom's `/ttpaste` sets them all. |
| Book buttons | The Book tab's footer shows **Add my location**, **Import** and **Export** side by side without overlapping the count, even at the narrowest window. Import opens the paste window with the cursor in it; Export opens the string already selected, so Ctrl-C copies it straight away. They give way to Tag/Delete while rows are selected, and the Inbox tab doesn't show them. |
| Slash import | `/ww import` alone opens the paste window. `/ww import !WW1!...` with a short string (one or two waypoints) imports into the book and says so in chat; `/ww import /way Duskwood 73 44` puts one in the inbox. A string longer than the chat box allows prints that it was cut off and to use the window. |
| Big book | Export a book of a few hundred waypoints: the string appears at once, the box scrolls, and Ctrl-C copies all of it. Pasting it back into Import doesn't freeze the client. |
| Round trip | Export a Wayward string on one character (or machine), import it on another: names, notes, tags and icons come back. Pasting it ticks "Save straight to my book" by itself. Importing over your own book keeps your names and notes and adds the tags. |
| Bad string | Paste half a string: the dialog says to copy all of it, from `!WW` to the end. |
| Route | Gear → Set N as TomTom route sets every shown waypoint in TomTom, and the arrow points at the nearest. More than 10 asks first. Without TomTom it explains why it can't. |

## World map

| Check | Expected result |
|---|---|
| Pins | Open the map on a zone with book waypoints: each shows as a pin (its icon, or the map-pin atlas). Zoom out to the continent: they still show, smaller. The world (Azeroth) view shows none. |
| Combat | Open the map in combat with book pins showing, and `/way` something while it's open: no "Wayward has been blocked" message. |
| Pin clicks | Hover shows the same tooltip as the list, with distance. Click sets the waypoint, Shift-click links it, right-click opens Set waypoint / Edit / Link / Open in Wayward / Delete. Delete prints a chat line mentioning `/ww undo`. Right-clicking a pin doesn't zoom the map out. |
| Updates | Saving, deleting or editing an entry while the map is open updates its pins right away. |
| Inbox pins | Options → World map → Show your inbox adds fainter inbox pins with Save / Dismiss in their menu. |
| Button | A round Wayward button sits under the map's top-right buttons (tracking options and map pin) without overlapping them, in both the small and maximized map. Click opens Wayward; right-click toggles Book and Inbox pins. Turning the option off hides it. |
| Show on map | Right-click a row → Show on world map opens the map on that zone. |
| Load order | No errors if the map is opened before or after Wayward's window, or never. |

## Inbox upkeep

| Check | Expected result |
|---|---|
| Merge | `/way` a spot, then `/way` a spot two or three yards away: one row with "x2". Turn "Merge nearby waypoints" off: two rows. |
| Old waypoints | Set "Clear old waypoints after" to 1 day; dragging the slider clears nothing. Rows not set again in a day go at login or when the window opens (the footer says how many, with **Undo**), and don't come back when TomTom restores them. |

## Coexistence

| Check | Expected result |
|---|---|
| WayBook | With WayBook installed too, `/wb` still opens WayBook and `/ww` opens Wayward. |
| Combat | Opening the window, saving and setting waypoints in combat cause no errors (no protected calls are involved). |
