![CraftGlance](https://raw.githubusercontent.com/Birt-tirb/CraftGlance/a9d185e744de05b305c462fa692e919b65d9f810/docs/images/craftglance-banner.png)

**Planning 22 Linen Bandages?** Your bags are empty, but CraftGlance finds 21 Linen Cloth across your bank and alts. That leaves **just 1 cloth to find**.

CraftGlance adds a collapsible panel beside your **WoW Forever** profession window. Pick a recipe to see how much you can make right now, which character has the rest and what you still need to gather or buy.

**Forever 1.60.1** · [Download 0.6.4](https://github.com/Birt-tirb/CraftGlance/releases/download/v0.6.4/CraftGlance-0.6.4.zip) · [Releases](https://github.com/Birt-tirb/CraftGlance/releases) · [CurseForge](https://www.curseforge.com/wow/addons/craftglance) · [Report a bug](https://github.com/Birt-tirb/CraftGlance/issues)

## What can I craft now?

**This Recipe** opens automatically. **Craft now** counts the materials in your bags, including your reagent bag, and any required currency. **Known stock** adds the supplies you could collect from your bank and alts. The table shows each character’s bag and bank counts side by side.

## Plan a batch

Gold borders mark the clickable counts. Click **Craft now** to plan what your bags cover, or **Known stock** to include your bank and alts. If you have 4 Linen Cloth in your bags and 10 elsewhere, those clicks set your plan to 4 or 14 Linen Bandages. Neither click starts crafting.

You can also use **x20** or enter a target from 1 to 9,999 in **Plan crafts**. Green shows how many crafts you can make now. Gold shows how many more your recorded supplies cover. Hover over a material to compare the cost of one craft with the total for your batch.

For those 22 bandages, the Linen Cloth row reads **0 in bags, 21 elsewhere**. If a bank still needs checking, you’ll see **1 short (check scans)**. You might already own that last cloth.

Your plan stays put when you switch tabs. Pick another recipe or click **Reset** to return to one craft. Planning leaves WoW’s **Create** quantity alone.

## Which alt has it?

If your bags are empty and you have enough Linen Cloth in the bank, the recipe shows the full amount in blue, such as **4 in your bank**. When supplies are split, you might see **4 in bank, 9 on alts**. A shortage only appears when the recorded stock falls short.

Use the **X** beside a search to clear it. Hover over a character in the materials table for local scan times, or over the CraftGlance title for the installed version.

Search **All Materials** with words in any order, an item ID or a pasted item link. Try **cloth lin** or **#2589** to find Linen Cloth.

The **Stock** column adds up your bags, bank and included alts. Hover over a material for the breakdown. A gold total means some inventories still need scanning. A **?** means every recorded stack needs a fresh scan.

Tick **Only alts with stock** on either tab to hide empty rows. Your row stays visible, the totals stay the same and the setting carries over between sessions.

Open **Characters** to see bag and bank scan times. Untick an alt to exclude its materials from both tabs and all plans. Tick it again to restore its saved counts. The character you are playing always counts. Click **Done** to return to your recipe or search.

## Record your stock

Log in on each character to record their bags. Open their bank once to record its contents. **Not scanned** means the quantity is unknown. A star next to a count means it needs a fresh scan. CraftGlance leaves starred counts out of **Known stock**.

Saved counts reflect your last visit. CraftGlance tracks characters on the same account, region, realm and faction using local saves. Guild banks and shared account banks are outside its scope.

## Install and use

Extract the [release ZIP](https://github.com/Birt-tirb/CraftGlance/releases) into `World of Warcraft/_forever_/Interface/AddOns/`. Check that `AddOns/CraftGlance/CraftGlance_Camelot.toc` sits beside the Lua files. Restart WoW after the first install and enable CraftGlance in the AddOns menu. For updates, `/reload` usually suffices.

Open First Aid or another crafting profession and select a recipe. Click the title bar button to collapse or expand the panel. With the profession open, `/cg` or `/craftglance` also expands it.

- **Batch size** counts uses of the recipe. One craft may produce several items. Use the arrows or mouse wheel to change the target by one. Shift-scroll changes it by ten.
- **Need** shows the cost of one craft. **Total** shows the full batch cost. **Covered by stock** means you own enough after collecting supplies. **Still needed** is the remaining shortage when all recorded inventories have been scanned.
- **Craftable only** uses WoW’s own recipe filter. Required tools, locations and cooldowns still apply.
- **Character details** include class and level on hover. Log in on each alt with 0.6.1 or later to add class colours. Numbered labels distinguish characters with the same name, even when one is excluded.
- **Material search** includes only items the client identifies as Crafting Reagents. Some items appear once WoW has loaded their information.

## In game

These screenshots show the original panel in 0.5.1, before the batch controls were added.

![First Aid and CraftGlance showing the Linen Bandage recipe](https://raw.githubusercontent.com/Birt-tirb/CraftGlance/3a3e1844bfac1e4483d368a44f3813f88948f1ee/docs/images/01-this-recipe.png)

**This Recipe** shows enough Linen Cloth for 4 bandages now or 14 after collecting the rest.

![Searching for linen across three characters](https://raw.githubusercontent.com/Birt-tirb/CraftGlance/3a3e1844bfac1e4483d368a44f3813f88948f1ee/docs/images/02-material-search.png)

**Search** finds 8 Linen Cloth in Birt’s bags and 1 in Birt’s bank.

![All Materials beside Cooking with bag and bank counts for each character](https://raw.githubusercontent.com/Birt-tirb/CraftGlance/3a3e1844bfac1e4483d368a44f3813f88948f1ee/docs/images/03-all-materials.png)

**All Materials** lists crafting reagents across professions. The star beside 11 Light Leather means it’s time to check the bank again.

<details>
<summary>Client APIs, inventory scope and recipe limitations</summary>

Targets Forever **1.60.1**, interface **16001**.
Uses the modern `C_TradeSkillUI`, `C_Container`, `C_Item` and
`C_Bank` APIs and purchased character-bank container IDs. It does not use legacy
bank-container numbering or modify the native crafting controls.

Character inventories are kept separate by region, realm identity and faction.
Forever exposes no verified ruleset identifier in this client, so the addon
conservatively limits stock comparisons to the current realm and faction. Guild
and shared account banks are not scanned. Characters that have never logged in
with CraftGlance cannot be listed. The footer prompts you to scan alts.
Inventory scope uses the realm component of a valid Player GUID with region
and faction boundaries. Legacy keys migrate to this stable identity, including
the blank realm names and zero realm IDs observed in the Forever client.
Temporary realm or faction lookup failures preserve known identity. A
character with no known faction sees only its own inventory until resolved.
Incomplete backpack or bank data cannot replace the last complete observation.

CraftGlance flags required reagent choices separately from missing recipe data,
unavailable inventory counts and recipes with no listed materials.
Optional reagents are excluded from the basic material plan. Item names may
briefly show an item ID until the client loads them.

</details>

## Development and tests

Run these commands from the repository root.

```text
lua5.1 tests/materials.lua
lua5.1 tests/fixtures.lua
python -B -m unittest discover -s tests -p "test_package.py" -v
python package.py
```

The inventory and planning regression suite covers bags-only API flags, reagent
bags, duplicate ingredient aggregation, bank persistence and delayed scans,
alt ownership, scanned-zero holdings, stale-bank planning, realm-key migration,
known-stock planning, valid and unavailable currency quantities, and unsupported
reagent choices. Panel fixtures exercise refresh fallback and recovery alongside
the compact layout. Live-client verification is tracked separately.
The build compares each archived file with the source before replacing
`dist/CraftGlance-0.6.4.zip`. See [TESTING.md](TESTING.md) for the automated
results and live-client checklist.

## License

[MIT](LICENSE), copyright 2026 Birt-tirb. The same license and attribution notice
are included inside the installable ZIP. Fonts and textures are supplied by WoW
at runtime and are not redistributed.

## Image credits

The project owner supplied the three unedited screenshots. Game artwork belongs to its respective owners and is outside the MIT licence. The [project icon](docs/curseforge/icon-prompt.txt) and [banner](docs/curseforge/banner-prompt.txt) were created with built-in image generation. The installable ZIP contains no artwork.
