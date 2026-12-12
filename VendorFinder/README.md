# VendorFinder

A World of Warcraft **3.3.5a (WotLK, Interface 30300)** addon that answers one
question quickly: *where can I find this vendor or buy this item?*

Open one window to see the current zone's vendors on a map-book style zone map,
search every vendor and sold item in the game, then track a target with a
floating arrow. No server-side addon messages, no coordinates to type in.

![Zone view](mockup/ui-main.png)

## Features

- **Zone map with live pins** – high-resolution zone art for the Classic
  continents (supplied 1002 × 668 maps, converted to BLP2/DXT1), falling back to
  the client's own `Interface\WorldMap\<Folder>\1..12` tiles for Outland,
  Northrend and the two zones where the supplied art differs from 3.3.5. Vendor
  pins are coloured by service (repair, inn, auction, bank, stable, flight,
  trainer, weapons, armour, food, reagents, trade goods), with a green player
  marker that shows facing and a dotted route to the tracked vendor.
- **Vendor list for the zone** – name, sub-role, distance and sold-item hints,
  sorted by distance. Scrolls with the mouse wheel; click a row to select it,
  double-click to track it.
- **Detail panel** – faction, zone and coordinates, services offered, up to
  five sold items coloured by rarity, and buttons for Track and TomTom.
- **Search everything** – matches vendor names, sub-roles ("weaponsmith"),
  services ("repair", "inn"), item names and item categories. Category terms
  are inclusive: "ammo" also finds arrows and bullets, "sword" also finds
  swords whose names do not say sword. Results include vendors in every zone,
  not just the one on screen. An autocomplete list under the search box
  suggests matching items (with the number of vendors that sell them), vendors
  and service filters. Pick one with the mouse, Tab or the arrow keys; a plain
  Enter searches exactly what is typed.
- **Service filter and faction toggle** – restrict the list and the map to a
  service type, or to vendors that serve your faction.
- **Tracking HUD** – a movable arrow with the vendor name and distance.
  Right-click stops tracking. When TomTom is installed a waypoint is created
  automatically.
- **Zone picker** – searchable, alphabetical list of all 77 mapped zones with
  vendor counts.
- **Minimap button** and `/vf` slash commands.
- Works with **or without** TomTom. Saved variables remember the filter,
  faction toggle, follow-zone setting, window/arrow position and tracked vendor.

## Install

1. Copy the `VendorFinder` folder into:
   `World of Warcraft\Interface\AddOns\VendorFinder`
2. Restart the client, or type `/console reloadui` at the character screen.
3. The addon is enabled from the AddOns list like any other.

There are no libraries to install. TomTom is optional.

## Usage

| Action | How |
| --- | --- |
| Open / close the window | Click the minimap button or type `/vf` |
| Search a vendor, service or item | Type in the search box and pick a suggestion, or press Enter |
| Show all vendors of a zone | Clear the search box |
| Filter by service | Use the **Show** dropdown |
| Only my faction | Tick **Only my faction** |
| Select a vendor | Click a list row or a map pin |
| Track a vendor | Double-click a pin or row, or press **Track** |
| Stop tracking | Right-click the HUD arrow, or press **Untrack** |
| Create a TomTom waypoint | Press **Waypoint** (requires TomTom) |
| Change zone | Press **Zone: …**, or tick **Follow player** to follow automatically |

Slash commands:

```
/vf                     open or close the window
/vf find <text>         open the window with a search
/vf track <name>        track the first vendor whose name contains <name>
/vf follow              toggle following the player's zone
/vf arrow               toggle the tracking arrow
/vf minimap             toggle the minimap button
/vf reset               reset the window position
```

The window is movable (drag the title bar) and closable with Escape. The HUD
arrow is movable too (drag it) and its position is saved.

## How it works

All data is compiled into Lua tables at build time, so the addon does no
inventory scanning and makes no network calls:

- `Data/Zones.lua` – 77 mapped zones: art folder, English name, continent,
  WorldMapArea bounds, map ID and WorldMapArea ID.
- `Data/MapFiles.lua` – the 45 zones that ship with a supplied high-resolution
  map (`Maps\<name>.blp`); all other zones render the client's world-map tiles.
- `Data/Vendors.lua` – 2,985 NPC records with name, sub-role, NPC flags, home
  zone, faction, spawn coordinates by zone (4,113 pin positions) and sold item
  IDs.
- `Data/Items.lua` – 6,990 items with name, quality, class, subclass, item
  level and required level.

At login `Core.lua` builds reverse indexes (zone → vendors, item → vendors) and
resolves the player's map position through the client's world-map API, saving
and restoring the map the user had open. Zones without a supplied texture are
drawn from the game client's own world-map tiles.

`Map.lua` renders a 501 × 334 canvas (the client's 1002 × 668 map area at half
scale) and reuses a pool of pin buttons. Supplied maps are stored as 1024 ×
1024 BLP2/DXT1 textures; `SetTexCoord` crops back to the 1002 × 668 visible
area, so pins stay pixel-aligned. `UI.lua` builds the window, list, detail
panel, zone picker, suggestion dropdown, HUD arrow and slash commands.

### Rebuilding the zone maps

The supplied maps are converted to WoW textures with:

```
python tools/build_maps.py
```

It reads the 1002 × 668 JPGs from
`Assets\Maps\wowclassic_illus_maps\WoW Classic Maps\Explored zones`, writes
`Maps\<name>.blp` and regenerates `Data/MapFiles.lua`. Each texture is
1024 × 1024 (the visible area at top-left, edge-extended), DXT1 with a full mip
chain, and is verified by decoding it back and measuring PSNR (34–39 dB).

### Rebuilding the data

The generator needs Python 3 and the source data described in `NOTICE`:

```
python tools/build_data.py
```

It expects the cached downloads in
`%TEMP%\vendorfinder-data` (AzerothCore SQL and DBC CSVs) and the Questie-335
addon in `World of Warcraft\Interface\AddOns\Questie-335`. It writes the three
`Data/*.lua` files. Map bounds are only taken from DBCs and Astrolabe's
calibration for Dalaran.

### Tests

A headless smoke test loads the real data, `Core.lua` and `UI.lua` against a
small WoW API stub, then exercises search, suggestions, filtering, tracking,
zone lookup and bearing maths:

```
lua tools/test_ui.lua
```

## Notes and limitations

- The supplied map pack is drawn from a different game revision for
  **Stormwind** and **Eastern Plaguelands** (the building layout does not match
  3.3.5). Those two zones deliberately use the client's 3.3.5 tiles so vendor
  pins stay accurate; every other supplied map aligns with the 3.3.5
  WorldMapArea bounds at pixel offset (0, 0).
- Outland and Northrend zones have no art in the supplied pack and use the
  client's tiles.
- Dungeon/instance maps without a `WorldMapArea` art folder (Blackrock
  Depths, Old Hillsbrad, Champions' Hall, etc.) are not shown; vendors in those
  areas are folded into their parent zone where Questie provides one.
- Dalaran uses Astrolabe's calibrated bounds because the DBC row is rotated.
- Vendors without a spawn point from Questie or AzerothCore appear in the list
  but cannot get a pin.
- TomTom waypoints are only created for zones present in the client's
  continent/zone list.
- The mockup in `mockup/` is a design preview drawn with CSS/SVG, not an
  in-game screenshot.

## License and credits

VendorFinder is distributed under the GNU General Public License v3.0; see
`LICENSE`. The compiled data is derived from Questie-335 (GPLv3) and
AzerothCore data, so the addon as a whole is GPLv3. See `NOTICE` for the full
attribution list.
