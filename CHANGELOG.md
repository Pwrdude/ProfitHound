# Changelog

## 1.1.2 – 2026-12-18
- A true pitbull face, looking at you: flat, extra-wide blocky head with big cheeks, square muzzle
  with jowls, big wide nose, almond eyes under heavy brows, furrows between the eyes, small high-set
  rose ears and the wide pitbull grin.

## 1.1.1 – 2026-12-18
- The hound is now a pitbull: broad wedge-shaped head, folded rose ears, wide white muzzle with a
  grin, blue-gray coat with a white chest, stocky legs and a studded gold collar. Same gold hammer
  and gold coin tattoos, same green locator marker in the lower right.

## 1.1.0 – 2026-12-18
- New icon: the Profit Hound himself, a sitting hound with a gold collar and a gold hammer and gold
  coins tattooed on his shoulder and side, in the bronze ring, with the green locator marker in the
  lower right corner. Shown on the minimap button, the window banner and the AddOns list.
- `art/make_icon.py` draws the hound as SVG (rendered with `rsvg-convert`) and composites it with Pillow.

## 1.0.0 – 2026-12-18
CraftProfit 0.4.2 and Gold Quests 1.4.1 combined into one addon.

- One window with five tabs: Profits, Vendor Flips, Cooldowns, Gold Quests and Settings.
- **Gold Quests tab**: quests ranked by gold paid with gold, silver and bronze medals on the top
  three, who gives each quest and where, filters (this zone only, hide too-high level, hide
  completed), click to open the quest in the quest log (with its waypoint), right-click for the
  waypoint only, Send to TomTom in ranking order, Copy /way List, Scan Zone. Trophy bar shows quest
  gold earned, turn-ins and best payday; record paydays get the celebration.
- **Settings tab**, also under Options > AddOns > Profit Hound: Winter Veil look, snow, sounds,
  minimap button; open next to the auction house, hide unpriced items, auction house cut; quest
  filters, level range, how many waypoints to send, clear waypoints; clear auction prices, flip
  ledger or recorded quests (each asks by turning red first); turn off the old addons.
  "Hide unpriced" moved here from the top of the window.
- One minimap button with a new icon: CraftProfit's hammer coin standing in Gold Quests' pile of
  gold, with the green locator badge. Left-click opens the tab you used last; right-click the
  cooldowns.
- One-time import of CraftProfit's and Gold Quests' saved data on the first login (they are
  optional dependencies so their data loads first), then **Turn Off Old Addons** and **Reload Now**.
- Everything uses CraftProfit's guarded event system, so an event the client doesn't offer is
  skipped and an error is shown once in chat instead of stopping the addon.
- `/ph` (or `/profithound`) opens the window; slash commands are no longer needed for anything.
