# Are PC drivers worth the space?

Short answer: **yes, but leave out the graphics drivers.** That keeps about 3% of the size and almost all of the value.

## What I measured

I exported every third-party driver from a typical gaming desktop (AMD motherboard with integrated graphics, an NVIDIA RTX card, Realtek network and Bluetooth, phone drivers): 106 packages, **4.1 GB**.

| Driver type | Packages | Size |
|---|---:|---:|
| **Display (NVIDIA + AMD graphics)** | 2 | **4,064 MB** |
| Media (audio, HDMI audio) | 9 | 55 MB |
| Audio processing | 3 | 35 MB |
| USB | 31 | 30 MB |
| Software components | 4 | 25 MB |
| Network (Ethernet, Wi-Fi) | 10 | 7 MB |
| Everything else (chipset, Bluetooth, ports, phones, security chip...) | 47 | 20 MB |

Two graphics packages take **97%** of the space. The rest of the drivers together come to about **175 MB**.

## Why keep the small ones

The one situation drivers solve is **a fresh Windows install with no internet**. If Windows doesn't have your network driver built in, you can't download it, because downloading needs the network. A 7 MB network driver on the USB drive breaks that loop. Chipset, USB, storage and Bluetooth drivers are just as small and make the rest of the PC usable.

## Why skip graphics

- Windows always ships a basic display driver, so the screen works without it.
- Once the network driver is in, the graphics driver is one download away.
- Graphics drivers go stale fast. A copy from months ago is one you'd replace anyway.
- On a 64-128 GB drive, 4 GB is a whole offline library (iFixit is 3.3 GB).

## Other ways to get online, with no drivers at all

- **Phone USB tethering**: plug in an Android phone, then Settings → Hotspot → USB tethering. Windows has this driver built in.
- A cheap **USB Ethernet adapter** with a common chip (Realtek RTL8153 or ASIX). Windows has those drivers built in too.

## So the build does this

`backup-drivers.ps1` exports the PC's drivers, skips the Display class and any package over 150 MB, and saves the rest to `Drivers\<PC name>_<board>` with an install note. Run it once on each PC you care about: each one adds about 100-200 MB. Use `-IncludeGraphics` if you really want everything.
