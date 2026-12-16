# CraftGlance 0.6.1 in WoW Forever

Tested on 16 December 2026 with four saved characters, including two with the same given name. The seven installed files matched the 0.6.1 ZIP. All three package tests and both Lua 5.1 suites passed.

## First Aid

| Check | Observed in game |
| --- | --- |
| Linen Bandage | WoW showed 1/1 Linen Cloth and Create All [1]. CraftGlance showed 1 craft now and 10 from known stock. The first Birt had 8 cloth in bags and 1 in the bank on the last scan. Tolo’s bank showed `0*` and a rescan warning. |
| Batch planning | The preset planned 20 with 10 short. Two increments raised the target to 22. The material row showed “1 in bags, 9 elsewhere” and “12 short (check scans)”. The WoW craft quantity stayed at 1. |
| Only alts with stock | Enabling the filter hid two empty rows. Tolo and #1 Birt remained visible. Known stock stayed at 10 and the shortage stayed at 12. |
| Characters | The roster showed live bags, a bank needing a rescan, dated observations and banks marked “Not scanned”. The active character had no exclusion checkbox. |
| Excluding an alt | Unticking #1 Birt kept #2 Birt included. The button showed 3/4, known stock dropped to 1 and the plan was 21 short. Restoring #1 Birt immediately returned the saved 8 and 1, the total of 10 and the shortage of 12. |
| All Materials | The filtered list contained 14 materials. Searching `boar` returned three ingredients held by #2 Birt. Searching `linen` returned only Linen Cloth with the same counts as the recipe. Clearing the search restored all 14 materials. |
| Returning to the recipe | The 22-craft target and stock filter survived switching tabs. Reset returned to 1. |
| UI reload | Reopening First Aid after `/reload` kept the stock filter ticked and showed 1 craft now and 10 known. Clearing the filter brought back all four rows. The combined backpack showed a single Linen Cloth. The tooltip for #1 Birt showed 8 in bags from 13 days ago and 1 in the bank from 18 days ago. |
| Window behaviour | The collapsed frame retained its top edge and corners. Expanding restored all four rows and both counts. Closing First Aid also closed CraftGlance. |

## Cooking

| Check | Observed in game |
| --- | --- |
| Roasted Boar Meat | WoW showed 0/1 Chunk of Boar Meat. The panel showed 0 craftable, 3 known and “3 on alts” with #2 Birt holding all three. The compact label shortened the name and the tooltip showed it in full. A batch of two showed “Covered by recorded stock” with zero available now. |
| Herb Baked Egg | Selecting a different recipe reset the target to 1. Small Egg and Mild Spices each matched WoW’s 0/1. Both rows fitted without scrolling, with one short and a scan warning for each. |
| Craftable only | Enabling the checkbox gave an empty native Cooking list. Clearing it brought the list back with Herb Baked Egg selected. |

## Ironforge bank transfer

The first deposit reproduced a scan failure. WoW showed the linen in the bank while CraftGlance retained `0*`. Known stock dropped to 9 and the plan incorrectly showed 13 short. The client reported two purchased character bank containers. Container 6 was the permanent 48-slot bank. Container 7 mapped to unlocked inventory slot 65, which had no bag equipped and zero storage slots.

After installing the correction and reloading, opening the bank replaced the old warning with a live count. The repeat test used Tolo’s single Linen Cloth, a plan of 22 Linen Bandages and nine saved cloth on #1 Birt.

| Stage | Bags | Bank | WoW Create All | Craft now | Known stock | Short |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Before deposit | 1 | 0 | 1 | 1 | 10 | 12 |
| In bank slot one | 0 | 1 | 0 | 0 | 10 | 12 |
| Back in the original bag slot | 1 | 0 | 1 | 1 | 10 | 12 |

While the cloth was banked, resetting the plan to one showed “1 in bank, 9 on alts”. Typing 22 restored the same batch totals. After withdrawal the saved bank scan showed an age of less than a minute on close and switched back to live on reopen. Two other banks still showed “Not scanned”. The plan was reset to one, both filters were off and all four characters were included. No cloth was consumed.

The regression test in `tests/materials.lua` reproduces this bank layout and transfer. It also verifies that a missing or unavailable main bank, an equipped bag reporting zero slots, a failed equipment lookup or an unreadable regular tab retains the last count as stale.

## Character switch

Both the simulated switch and the in-game check passed. The screenshot from Birt Tirb shows one result for `linen` in All Materials. Tolo’s saved row still shows 1 in bags and 0 in the bank without a rescan marker, matching the withdrawal. The open bank belongs to Birt Tirb. The live scan on that character left Tolo’s saved values intact.

| Character | Linen in bags | Linen in bank |
| --- | ---: | ---: |
| #2 You (Birt Tirb) | 0 | 0 |
| #1 Birt | 8 | 1 |
| Tirb | 0 | Not scanned |
| Tolo | 1 | 0 |

The rows add up to 10 known cloth. First Aid showed 0/1 Linen Cloth and Create All [0] for the active character. The two characters named Birt retained their distinct numbers and inventories. Tirb’s bank remains unscanned.
