<p align="center">
  <img src="media/icon.svg" width="96" alt="MacTweaks"/>
</p>

<h1 align="center">MacTweaks</h1>

Graphics tuning for World of Warcraft (retail). It measures what each setting costs on your machine, then picks the best-looking combination that holds your frame rate with room to spare, so the GPU isn't flat out and the fans stay down.

Written with Apple Silicon Macs in mind. Nothing in it is Mac-only.

## The check

Stand still somewhere typical, turn VSync off, and run `/mtw check`. It takes a couple of minutes. Your settings go back when it ends, or if you move, enter combat or stop it. Nothing changes for good until you press **Apply**, and that asks you to confirm within 20 seconds.

- **Cap**: the frame rate the game is held to, 30 to 500.
- **Headroom**: the uncapped frame rate to aim for, as a percentage of the cap. A 120 cap with 125% headroom looks for settings that could make 150.
- **Tune**: which settings the check may change. Render scale is off by default, so it stays exactly where you have it.

You can change the cap or headroom afterwards and the result is worked out again without another check. Changing what's ticked needs a new one.

## Hidden settings and picture

Two more pages hold settings the game's menu doesn't show, and brightness, contrast, gamma and bloom with a few looks to start from. They're yours to set by hand: one spot can't fairly price things like water or draw distance. MacTweaks writes them again after applying a result, because the quality sliders overwrite many of them.

## Limits

- A check only knows the spot it ran in. Busy fights are often limited by the processor, which graphics settings barely help.
- Raid settings are optional and estimated from the same check with more headroom. They aren't measured in a raid.
- Depth Effects and Secondary Lighting are unticked because changing them live has been reported to crash WoW: Forever on some Macs. That's untested on retail.
- If the game crashes during a check, the saved settings may not have reached disk. `/mtw original` goes back to how things were before MacTweaks first ran, provided you've logged out or reloaded once since installing it.

## Commands

| Command | Action |
|---|---|
| `/mtw` | Open the window |
| `/mtw check`, `/mtw stop` | Run or stop a check |
| `/mtw cap 240` | Set the cap |
| `/mtw headroom 125` | Set the headroom |
| `/mtw apply`, `/mtw undo` | Apply the result, or undo it |
| `/mtw original` | Back to before MacTweaks |

`/mactweaks` works too.

## Development

`./download_deps.sh` fetches the libraries. `luajit tests/run.lua` runs the tests against a simulated client.

## Thanks

The idea comes from [Mac-Ever](https://www.curseforge.com/wow/addons/mac-ever) by Doakus and the Mac-Ever Enhanced fork, both for WoW: Forever. MacTweaks shares no code with either.
