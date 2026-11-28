# Changelog

## 0.2.0

- Book waypoints show as pins on the world map, on their zone and its continent. Click to set, Shift-click to link, right-click to edit, open in Wayward or delete. The inbox can show there too, and a Wayward button sits under the map's own buttons (right-click it to choose what shows).
- Every row shows how far away it is. A new **Sort by** menu: last set or saved, name, nearest (re-sorts as you walk) and most used. Zone groups show their nearest distance and, sorted by nearest, come nearest first.
- Undo instead of "are you sure?" popups. Dismiss, delete, save, **Save all**, **Dismiss all**, tags, icons and imports happen at once, with an Undo button in the footer, an Undo item in the new gear menu and `/ww undo`.
- Export the shown rows, a selection or the whole book (gear menu or `/ww export`) as a Wayward string that keeps names, notes, tags and icons, or as `/way` lines for TomTom's `/ttpaste`.
- Import a Wayward string or a pasted list of `/way` lines into the inbox or the book (with tags). `/way` lines without a zone use the zone above them; anything that doesn't parse is listed with the reason. Importing fills in missing notes and icons and adds tags, but never overwrites what you have. Pasting a Wayward string ticks "Save straight to my book".
- **Import** and **Export** buttons in the Book tab's footer. `/ww import` opens the paste window and `/ww import <string>` imports straight from chat; `/ww export` opens the whole book as a string, already selected.
- Select several rows with Ctrl-click and Shift-click, then save, dismiss, tag, set an icon, delete, export or route them together.
- Search understands `tag:` (or `#tag`), `zone:`, `from:`, `note:`, `icon:`, `near` / `near:200`, `-word` and `"phrases"`, with a hint tooltip. Enter sets the top result.
- Filters in use show as chips under the search box; click one to remove it.
- Book entries can have an icon, chosen in the editor or the right-click menu, shown in the list and on the map, with an Icon filter.
- Waypoints within 10 yards of a known one count as the same spot (an option, on by default).
- Optionally clear inbox waypoints you haven't set again in a number of days. They stay dismissed when TomTom restores them.
- Set everything shown or selected as a TomTom route; TomTom's arrow points at the nearest.
- The gear menu by the close button: import, export, route, undo and options.

## 0.1.0

First release.

- An inbox that catches every waypoint you set with `/way`, `/wayb` or a Blizzard map pin, plus optionally the waypoints other addons set through TomTom. Setting the same spot again counts it instead of duplicating it.
- A waypoint book shared by all your characters, grouped by zone, with names, notes and tags.
- Search across title, zone, note, tags and coordinates, and filters for zone (including the zone you're in), source, when it was set, character and tag.
- Save or dismiss from each row, or **Save all** / **Dismiss all** for what the filters show. Click to set a waypoint, Shift-click to link it in chat, right-click for more.
- `/ww` takes the same input as `/way` and saves straight to the book. `/ww here` saves where you're standing.
- Works with TomTom, with other addons that provide `/way`, or on its own with Blizzard map pins.
- Options panel, addon compartment entry and a key binding.
