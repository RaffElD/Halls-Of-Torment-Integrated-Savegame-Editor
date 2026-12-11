# HoT Integrated Savegame Editor

This is an integrated savegame editor for Halls of Torment as a game-integrated addon.

## Why I made this

I somehow corrupted my savegame and lost ~4 hours of progress. 
Instead of unlocking the quests and collecting potion ingredients again,
I spent WAAAAY more time to make this. xD

If it helps just one other person, I'm happy.

`The Lost Archives` DLC is untested, as I'm currently too broke for even the four bucks it costs.
If anyone finds this useful and has some money to spare, here's may steam wishlist link:
https://store.steampowered.com/wishlist/profiles/76561198032239119/

This is free, though, and you can use it as you wish. If you find any bugs or have suggestions, 
please open an issue on GitHub. I may fix/add them, but no promises.

## Installation

Download `HoT-Integrated-Savegame-Editor.zip` from the [Releases](/releases) page and extract it into your Halls of Torment installation directory. The archive places `dlc_saveeditor.pck` in the game's `dlcs` folder.
This makes the game's DLC_manager automatically load the editor when you launch the game.

## Use

Ingame, press **F1** to toggle the save editor. Make your changes and click the **Save** button to save the profile.
This will overwrite the existing active player profile.

**This repository and its code contain none of the game's code, files or data. 
The addon directly loads everything it needs from the game.**

**It should be safe to use on any savegame, as it keeps any unknown values as is.
You should back up your save data before editing anyway, just to be sure.**

## What it does:

### General

![General profile view](Screenshots/1_General.png)

Shows profile and version fields, including editable profile values and currencies.

### Quests

![Quest board unlock details](Screenshots/2_Quests_unlock.png)

Shows quest board unlock requirements and rewards. Left-click to toggle quest unlock state.
Quest boards will be unlocked automatically based on the unlocked quests. They will not be re-locked
if you toggle the unlock state back.

Right-click to set the quest as tracked. Tracked quests are highlighted in red.

### Quest search

![Tracked quests and reward search](Screenshots/3_Quests_tracked_and_reward_search.png)

Search matches rewards (unlocks, gold, and artifacts) and required characters, but only for quests
whose saved completed state is false. Matching quests are highlighted in cyan, and a board is marked
when it contains a matching locked quest. Ctrl-F selects the search box. Separate terms with `+` to
match any term; terms are trimmed and matched case-insensitively. An empty search has no matches.

### Items

![Items view](Screenshots/4_Items.png)

Shows items currently in stash and not in stash. Items can be moved between them with the arrow buttons.
Search filters both lists by item description only, while retaining the selected item category. Separate
terms with `+` to match any term; terms are trimmed and matched case-insensitively. Ctrl-F selects the
search box. A blank search shows all items in the selected category.

### Artifacts

![Artifacts view](Screenshots/5_Artifacts.png)

Shows all available artifacts. Acquired artifacts are shown with the background highlighted.
Click on the icon to toggle.

### Blessings, Potions, and Ingredients

![Blessings, potions, and ingredients view](Screenshots/6_Blessings_bottles_ingredients.png)

Left side: Shows blessing ranks and required quests required for unlocking.
Locked blessings have a button to set the required quest as tracked.

Right side: potion quantities and ingredients. Potions will only be available ingame if
all required ingredients are set as collected.