# Profit Hound

<img src="art/Icon-1024.png" width="96" alt="Profit Hound icon">

CraftProfit and Gold Quests in one World of Warcraft: Forever addon (client 1.60.x,
Interface 16001; Forever uses the modern game API). One window, one minimap button:

- **Profits** – the most profitable crafted items for each of your professions, from auction house prices and vendor material prices.
- **Vendor Flips** – items sold by NPC vendors that sell on the auction house for more than the vendor charges, with limited-stock tracking, learned restock times, and a ledger of what your flips spent and earned.
- **Cooldowns** – a timer for every crafting cooldown on every character, with a chat, on-screen and sound alert when one is ready.
- **Gold Quests** – quests ranked by the gold they pay on completion, #1 first, with who gives them and where. Click a quest to open it in your quest log; send the list to TomTom in ranking order.
- **Settings** – every option, also under Options > AddOns > Profit Hound.

## Look

| Crafting (gold rush, all year) | Gold Quests (Winter Veil, Dec 15 - Jan 2) |
|---|---|
| ![Profits](art/screens/gold-rush.png) | ![Gold Quests](art/screens/winter-veil-quests.png) |

Mockups with example data.

## Install

Copy the `ProfitHound` folder into `World of Warcraft\_forever_\Interface\AddOns\`, so you have
`AddOns\ProfitHound\ProfitHound.toc`. [TomTom](https://www.curseforge.com/wow/addons/tomtom) is
optional; without it, quest waypoints use the game's own map pin.

### Coming from CraftProfit or Gold Quests

Leave CraftProfit and Gold Quests turned on for your first login with Profit Hound. Profit Hound
copies their saved data (prices, recipes, cooldowns, vendor items, flip ledger, stats, recorded
quests and settings) once. Then press **Turn Off Old Addons** on the Settings tab and
**Reload Now**.

## Use

Click the Profit Hound button on the minimap. Left-click opens the window on the tab you used
last; right-click opens the cooldowns. At the auction house there is also a **Profit Hound**
button on the auction window.

1. Open each of your profession windows once so Profit Hound learns your recipes.
2. Talk to vendors as you travel; every item they sell is recorded, including limited-stock items and their restock timing.
3. At the auction house press **Full Scan** (about once every 15 minutes) or **Scan Recipes / Scan Flips** (any time).
4. Talk to quest givers and keep quests in your log; every quest with a gold reward is ranked on **Gold Quests**. **Scan Zone** records the quest markers in your zone.
5. Hover any row for the full breakdown.

On **Gold Quests**: click a quest to open it in your quest log (with its waypoint), right-click
for the waypoint only. **Send to TomTom** adds the ranked quests in order with the arrow on #1;
**Copy /way List** gives one `/way` command per quest.

`/ph` opens the window too, but nothing needs a slash command.

## How the numbers work

- **AH price** is the "market" price: the cost of buying the cheapest 15% of listed supply, so one cheap listing doesn't skew it.
- **Profit** = AH price × (1 − AH cut) − cost. Crafting cost uses the cheaper of vendor or AH for each material.
- **Flip ledger** records vendor purchases as you make them and reads "Auction successful" mails when you open your mailbox. Only items you bought from a vendor count as flips.
- **Restock time** for limited stock is learned: when you see an item sold out and later back in stock, that gap is the upper bound.
- **Quest gold** is replaced only by a more reliable figure: zone scan (*est.*), quest log, quest giver window, turn-in window, then the gold actually paid.

Prices are observations, not guarantees.

## Art

The interface textures in `ProfitHound/Media` come from CraftProfit. `art/make_icon.py` draws the
Profit Hound icon (a pitbull with a gold hammer and gold coins tattooed on him, and the green locator
marker; needs Pillow and `rsvg-convert`), and `art/make_mockup.py winter|goldrush [quests]` draws the
screenshots (needs Pillow).

## Versions

`main` is the current version. Each release is kept as a `release/vX.Y.Z` branch, and its number is
the `## Version` line in `ProfitHound/ProfitHound.toc`. See `CHANGELOG.md`.
