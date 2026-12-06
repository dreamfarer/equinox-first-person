# Equinox: Homecoming First Person

This client-side mod introduces a first-person view for [Equinox: Homecoming](https://store.steampowered.com/app/3258290/Equinox_Homecoming/).

https://github.com/user-attachments/assets/1fc85426-ec41-4a1b-8ee3-502f407b487c

## Getting Started

> [!CAUTION]
> This mod runs code in an online game. Use it at your own risk. It doesn't read, change, or send account or player data, and it doesn't affect other players.

You need to own the game on [Steam](https://store.steampowered.com/app/3258290/Equinox_Homecoming/).

1. Download `equinox-first-person-v….zip` from the latest release ([here](https://github.com/dreamfarer/equinox-first-person/releases/latest)) and unzip it anywhere, for example, in `Downloads`.
2. Open the folder of the game: in Steam, right-click the game and choose **Manage**, then **Browse local files**.
3. Close the game and copy the `ThunderHorse` folder of the release into the folder of the game, so that it merges with the `ThunderHorse` folder that is there. If Windows shows the **Replace or Skip Files** dialog, choose **Replace the files in the destination**. This happens if you already have another mod that uses UE4SS installed.
4. Start the game and press **N** to ride in first person, and again for the camera of the game.

To remove the mod, delete `EquinoxFirstPerson` from `ThunderHorse/Binaries/Win64/ue4ss/Mods`. To remove UE4SS as well, delete `dwmapi.dll` and `ue4ss` from `ThunderHorse/Binaries/Win64`. This removes every other mod in there too.

To use another key, open the settings of the game, go to **Controls** and then **Keybinding**: the key is **Toggle First Person** under **Gameplay**.

The mod works together with [Equinox: Homecoming Show Jumping](https://github.com/dreamfarer/equinox-show-jumping). Both come with the same UE4SS, so install them in any order.

The mod is made for one version of the game. After an update of the game, it asks in the main menu whether to load it anyway: it may still work, but it may also crash the game. Choose **Keep mod off** to play as without the mod, or **Load mod** to try it. You are asked at every start of the game until you install a release that is made for the updated game, so download the latest release then.

## Help, Feedback, Issues, Suggestions

Have feedback, found a bug, have a feature request, or need help? Open an [issue](https://github.com/dreamfarer/equinox-first-person/issues/new/choose) on GitHub.

## Acknowledgements

This project wouldn't be possible without [Blue Scarab Entertainment](https://www.bluescarab.se/), the studio behind _Equinox: Homecoming_, and the people behind [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) modding API.

## Disclaimer

This is an unofficial fan project. It is not affiliated with, endorsed by, or made with the permission of [Blue Scarab Entertainment](https://www.bluescarab.se/). _Equinox: Homecoming_ and everything in it belong to the studio. If you represent the studio and want this project taken down, open an [issue](https://github.com/dreamfarer/equinox-first-person/issues/new/choose) or contact me, and I will take it down.
