# Contributing

Thanks for helping out. A few ground rules keep Wayward small and dependable:

- **Scope.** Catching waypoints and keeping a book of them. Routing, quest databases, treasure lists, sharing over addon channels and a waypoint arrow of its own are out of scope. TomTom and friends already do those well.
- **Never get in the way of `/way`.** Wayward follows the `/way` command with `hooksecurefunc`, after the owning addon has run, and never changes what it receives. Wayward only provides `/way` itself when nothing else does.
- **Local only.** No chat output unless the player asked for it, no addon messages, no network.
- **Run the tests.** `lua5.1 tests/test_wayward.lua .` and `lua5.1 tests/test_ui.lua .` must pass. Logic changes need a test in `test_wayward.lua`; new window code should be reached by `test_ui.lua`.
- **Test in game.** Say in your PR what you tested, on which client build, with which waypoint addon, and what you couldn't verify. [docs/TESTING.md](docs/TESTING.md) has the checklist.
- **No copied code** from addons with incompatible licenses.
- Use tabs for indentation in Lua.

## Layout

| File | What's in it |
|---|---|
| `Core.lua` | Saved variables, events, `/ww`, addon compartment |
| `Coords.lua` | `/way` parsing, zone lookup, `/way` lines |
| `Book.lua` | Inbox and book: capture, save, dismiss, filters |
| `Providers.lua` | Catching from TomTom, other `/way` addons and map pins; setting waypoints |
| `UI.lua`, `Editor.lua`, `Templates.xml` | The window and the edit dialog |
| `Options.lua` | Esc → Options → AddOns → Wayward |
