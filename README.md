# cc-fusion-stabiliser

A [CC: Tweaked](https://tweaked.cc) program that keeps a Mekanism fusion reactor running at peak efficiency with the **Better Fusion Reactor** (BFR) addon, plus a live status display on a monitor.

- Locks onto the reactor's hidden target reactivity in about 2 adjustments (~11 s)
- Re-locks automatically every time the target shifts
- **Never changes your injection rate by itself**: fuel use and power output stay steady
- Touch buttons to change injection rate (−10 / −2 / +2 / +10)
- Works with the computer touching the reactor or over a wired modem network
- Optional monitor display with colour bars for efficiency and error level

Supports BFR for Minecraft **1.20.x** and **1.21.x**.

---

## Quick start

On the in-game computer:

```
wget https://raw.githubusercontent.com/OmgItsDylan/cc-fusion-stabiliser/main/fusion.lua fusion.lua
fusion
```

That's it. The reactor and monitor are detected automatically.

---

## Setup

### What you need

- Mekanism, Mekanism Generators and Better Fusion Reactor
- CC: Tweaked
- A formed fusion reactor with a **Fusion Reactor Logic Adapter**
- A computer (Advanced Computer recommended for colour)
- Optional: an **Advanced Monitor**
- For installing with `wget`: HTTP enabled on the server (`http.enabled = true` in the CC: Tweaked config)

### Connecting the computer to the reactor

**Option A: direct.** Place the computer touching the Logic Adapter.

**Option B: wired modem** (computer anywhere):

1. Put a **Wired Modem** on the **Logic Adapter** (not on a casing or frame block; those aren't peripherals).
2. Put a **Wired Modem** on the computer.
3. Join them with **Networking Cable**.
4. **Right-click both modems.** They turn red and chat says `Peripheral "fusionReactorLogicAdapter_0" connected to network`.

To check what the computer can see:

```
lua
peripheral.call("top", "getNamesRemote")   -- replace "top" with your modem's side
exit
```

You should see `fusionReactorLogicAdapter_0` in the list.

### Adding a monitor

Place an Advanced Monitor touching the computer, or put a wired modem on it, connect it to the same cable and right-click the modem. The script finds it automatically.

| Monitor (blocks) | Text scale | Shows |
|---|---|---|
| 1×1 | 0.5 | Cramped; bars hidden. Not recommended |
| 2×1, 2×2 | 0.5 | Everything (small text) |
| **3×2** | **1** | **Everything (recommended)** |
| 3×1 | 1 | Bars and status only |
| 4×3 and larger | 1 | Everything, with spare space |

A normal (non-advanced) monitor works too, in black and white.

The display shows:

```
BFR Fusion Stabiliser

Eff     88.4% ██████████████░░
Error    0.0% ░░░░░░░░░░░░░░░░

Output  1.25 MJ/t
Fuel    20 mB/t
Plasma  450.00 MK
Case    120.00 MK

 -10   -2   +2   +10
Locked on
```

The same view is shown on the computer's own screen.

### Changing injection rate

The button row appears on screens at least 11 lines tall (3×2 monitor or bigger, and the computer screen):

| Input | Change |
|---|---|
| `-10` / `+10` button, or **Page Down / Page Up** | ±10 |
| `-2` / `+2` button, or **↓ / ↑** | ±2 |

Tap the buttons on the monitor (right-click it), or click them on the computer screen. Values stay even and between `INJ_MIN` (2) and 500. The script never changes injection rate on its own.

### Run on boot

Save the script as `startup.lua` instead and it starts every time the computer turns on (or the chunk loads):

```
wget https://raw.githubusercontent.com/OmgItsDylan/cc-fusion-stabiliser/main/fusion.lua startup.lua
```

### Updating

`wget` won't overwrite a file, so delete the old one first:

```
delete fusion.lua
wget https://raw.githubusercontent.com/OmgItsDylan/cc-fusion-stabiliser/main/fusion.lua fusion.lua
```

### Installing without HTTP

Open the computer's screen in-game and drag `fusion.lua` from your desktop onto the Minecraft window (CC: Tweaked 1.97+).

---

## Usage

Start the script **before** firing the ignition laser.

The script is built to survive server restarts: it waits for the reactor and monitor to appear instead of exiting, picks up a monitor that connects late, and if anything crashes it logs the error to `fusion.log` and restarts itself after 5 s. Only **Ctrl+T** stops it. It shows `Not ignited` and waits, then starts correcting the moment the reactor lights.

| Status | Meaning |
|---|---|
| `Reactor not formed` | The multiblock is incomplete (e.g. while swapping a casing for a port). Resumes automatically once it forms. |
| `Reactor disconnected` | The adapter dropped off the network (modem off, chunk unloaded). |
| `Not ignited` | Reactor isn't burning. Waiting. |
| `Correcting +12.3` | Moving reactivity toward the target (direction and amount). |
| `Locked on` | Efficiency ≥ 88%. Nothing to do. |
| `Waiting for reactor...` | Startup: the reactor isn't visible yet (normal right after a server restart). Starts automatically when it appears. |
| `Err: ...` | A reactor call failed. The script keeps retrying; details in `fusion.log`. |

Stop it with **Ctrl+T** (hold).

---

## Configuration

Edit the top of the file with `edit fusion.lua`:

| Setting | Default | Meaning |
|---|---|---|
| `SIDE` | `nil` | Logic adapter's side or network name, e.g. `"fusionReactorLogicAdapter_0"`. `nil` = auto-detect. |
| `MONITOR` | `nil` | Monitor's side or network name, e.g. `"monitor_0"`. `nil` = auto-detect (no monitor is fine). |
| `EFF_OK` | `88` | Efficiency (%) at which it stops adjusting. The maximum possible is 90. |
| `ADJUST_WAIT` | `5.5` | Seconds to wait for an adjustment to finish (the mod applies it over 100 ticks = 5 s). |
| `INJ_MIN` | `2` | Lowest injection rate the buttons allow (0 would put the reactor out). |
| `INJ_MAX` | `500` | Highest injection rate the buttons allow (the mod's cap). |

---

## How it works

BFR adds a hidden **Target Reactivity** (0–100) that jumps to a new random value every so often. Your **Current Reactivity** has to stay close to it:

- Efficiency **below 50%** → **Error Level rises**. At 100% error the reactor shuts down (and can melt down if enabled in the BFR config).
- Efficiency **above 50%** → Error Level falls.

Computers can't read either reactivity value. The only control is `adjustReactivity(delta)`, which shifts current reactivity by `delta` over 100 ticks. But efficiency depends **only** on the distance `d` between current and target reactivity (from the mod's source):

```
eff = min(100, 22 / (d/100 + 0.2)) - 10      -- max 90%, reached when d <= 2
```

So the script inverts the formula to get the exact distance from the efficiency reading:

```
d = 100 * (22 / (eff + 10) - 0.2)
```

Then the only unknown is the direction:

1. Read efficiency → compute `d`.
2. `adjustReactivity(±d)`, wait 5.5 s.
3. If efficiency didn't improve, the target is the other way: flip direction.
4. Repeat until efficiency ≥ `EFF_OK`, then hold.

In simulation against the mod's formula, it reaches 88% or more within **2 adjustments** from any starting point.

Injection rate is only changed when you press a button or key.

### Performance

Each Mekanism computer call waits for a server tick, so the script reads the reactor in **one place** (~6 calls per second) and shares the result between the controller and the display. The method list is cached and only refreshed when the reactor forms/unforms or a peripheral is attached/detached. The screens are only redrawn when a visible value changes, which keeps monitor network traffic down.

### Does higher efficiency mean more power?

No (BFR 1.20): efficiency only affects the **Error Level**. Power output is calculated from casing temperature and doesn't use efficiency. Holding 88–90% is purely for safety margin.

---

## Computer methods

Exposed by the Fusion Reactor Logic Adapter in BFR:

| Method | 1.20 | 1.21 | Notes |
|---|:-:|:-:|---|
| `getEfficiency()` | ✓ | ✓ | 0–90, 0 when not burning |
| `getErrorLevel()` | ✓ | ✓ | 0–100 |
| `adjustReactivity(delta)` | ✓ | ✓ | −100..100, applied over 100 ticks; ignored while one is in progress |
| `isIgnited()` | ✗ | ✓ | 1.20 fallback: `getEfficiency() > 0` |
| `getInjectionRate()` / `setInjectionRate(n)` | ✓ | ✓ | `n` must be even |
| `getPlasmaTemperature()` / `getCaseTemperature()` | ✓ | ✓ | Kelvin |
| `getProductionRate()` | ✓ | ✓ | J/t |
| `getPassiveGeneration(waterCooled)` | ✓ | ✓ | |
| `getMinInjectionRate(waterCooled)` | ✓ | ✓ | |
| `getMaxPlasmaTemperature(waterCooled)` / `getMaxCasingTemperature(waterCooled)` | ✓ | ✓ | |
| `getIgnitionTemperature(waterCooled)` | ✓ | ✓ | |
| `getEnvironmentalLoss()` / `getTransferLoss()` | ✗ | ✓ | |

Target and current reactivity can't be read by computers.

---

## Troubleshooting

**Stuck on `Waiting for reactor...`**
After a server restart this is normal for a few seconds while the modem network and chunks load; the script waits and starts by itself. If it's still waiting after 30 s, it saves `methods.txt` and the computer can't reach the Logic Adapter. Check the modems are right-clicked (red) and the modem is on the adapter itself, not a casing block. Open the saved list with `edit methods.txt` (scroll with the arrow keys). If only your own modem is listed, nothing is connected on the other end. If the adapter is listed but still not found, set `SIDE` to its name.

**`attempt to call field 'isIgnited'`**
You have an old copy of the script. Update it (see [Updating](#updating)).

**`No such method getEfficiency`**
The reactor isn't formed: Mekanism hides its methods until the multiblock is complete. Check the controller GUI. Current versions of the script show `Reactor not formed` and wait instead of erroring.

**Stuck on `Not ignited`**
The reactor isn't burning. Make sure the controller has a fully filled D-T Hohlraum and the Laser Amplifier fires **at least 1 GJ** into the **Laser Focus Matrix** in one shot (from the BFR source: plasma must reach 100 MK, and a cold reactor heats 1 K per 10 J).

**Stuck on `Correcting` without improving**
Increase `ADJUST_WAIT` (server lag can stretch the 100-tick adjustment).

**Monitor is blank**
Make sure it touches the computer or its wired modem is right-clicked, or set `MONITOR` to its name.

**Error message cut off on screen**
Errors are saved to `fusion.log`. Run `edit fusion.log` to read them in full.

**`wget` fails**
The server has HTTP disabled or blocks GitHub. Use [drag and drop](#installing-without-http) instead.
