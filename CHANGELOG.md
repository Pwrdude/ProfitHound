# Changelog

## 1.2.0 – 2026-12-19
Reset Hound joins Profit Hound as the **Resets** tab.

- **Buy Queue**: auctions priced well under the market. For each item Profit Hound walks up the
  listings from the cheapest and finds the most profitable reset: buy everything under a price
  wall and repost 1 silver below it, after the auction house cut. It only queues resets that clear
  your minimum margin, minimum profit, quantity and session budget, never buys your own listings,
  and never resets above a cap (150% of the item's usual price by default).
- **Find Resets** checks your watchlist and the best 25 finds from the last **Full Scan** live.
  One full scan now feeds both auction prices and resets.
- **Buy Next** buys one queued reset per click. For stackable goods the first click gets the real
  price from the server and the second confirms; if the price moved it is skipped.
  Right-click a row to skip it.
- **To Post** lists what you bought; **Post Next** posts one item per click at its reset price
  (collect your purchases from the mailbox first).
- **Watchlist**: shift-click an item into the box on the Resets tab, with an optional max buy price
  and a fixed reset price (blank = automatic). Right-click a row to stop watching.
- **Price graph**: click any item on the Resets tab to see its lowest price and market median over
  time, with the sellers seen resetting it.
- **Rivals**: sellers spotted resetting the same markets (the cheap stock vanished between two of
  your checks and their stock grew near the new price) or controlling them (half of an item's
  listings on a full scan). You get a chat alert when a reset by someone else is spotted.
- New **Auction resets** section on the Settings tab: session budget, minimum profit and margin,
  most units per item, reset cap, posting time (12/24/48h) and whether full scans include gear.
- `/ph resets` opens the tab.

## 1.1.3 – 2026-12-18
- Back to the original 1.0.0 icon: CraftProfit's hammer coin standing in Gold Quests' pile of gold,
  with the green locator marker. The dog icons tried in 1.1.0 to 1.1.2 are dropped.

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
