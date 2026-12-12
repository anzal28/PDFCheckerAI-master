FRAMEFORGE FN - Fortnite tweaks for higher FPS and lower input delay
====================================================================

HOW TO USE
1. Unzip the folder anywhere (for example your Desktop).
2. Double-click "Start FrameForge.bat" and press Yes when Windows asks for admin.
   If a blue "Windows protected your PC" box appears: More info -> Run anyway.
   (It shows for any new download that isn't signed.)
3. Hover over an option to see what it does. The recommended ones are already ticked.
4. Close Fortnite, pick your frame cap, press APPLY SELECTED.
5. Restart your PC.

TO UNDO EVERYTHING
Open it again and press UNDO ALL, then restart. It puts back every setting it
changed, your old power plan and your old Fortnite settings file.
A Windows restore point is also made the first time you apply (if System Restore is on).

WHAT IT CHANGES
Windows
- Ultimate Performance power plan, CPU core parking off, CPU kept at full speed
  (more power and heat; plug laptops in)
- Game Mode on
- Xbox Game Bar background recording off
- Games get higher CPU/GPU scheduling priority
- Mouse acceleration off (1:1 aim)
- Cleans temp files
- USB power saving off (stops mouse/controller hiccups)
- Optional: block background Store apps, snappier Windows (no menu delay,
  animations and transparency off), Widgets and Copilot off,
  hardware GPU scheduling
Fortnite
- Fortnite starts with High CPU priority
- Fortnite uses your dedicated graphics card
- Optional: fullscreen optimizations off
- Optional: Multi-Plane Overlay fix (only if you get flicker or stutter)
- Competitive settings file: your frame cap, VSync off, motion blur off,
  low shadows / effects / post-processing / foliage / anti-aliasing
- Optional: Performance rendering mode (best for low-end PCs and laptops)
Network / ping
- Network adapter power saving off (Green Ethernet / Wi-Fi power saving cause ping spikes)
- Windows Update stops uploading updates to other PCs (frees your upload)
- Fortnite traffic marked high priority (only helps if your router supports QoS)
- Lists apps that are using your internet while you play
- TEST PING button: pings every Fortnite region and tells you the fastest one
  to pick in Fortnite (Settings > Game > Matchmaking Region)

CHECK MY PC button (read-only, changes nothing)
- Tells you if your RAM is running slower than it should (XMP/EXPO off in BIOS)
- Warns if you only have one RAM stick (single channel costs a lot of FPS)
- Shows how old your graphics driver is
- Warns if your monitor is stuck at 60 Hz
- Warns if your laptop is on battery or your disk is nearly full

MOUSE section
- MEASURE POLLING RATE: click it and move your mouse in fast circles for a few
  seconds; it shows the real polling rate your mouse sends (125-8000 Hz).
- OPEN MOUSE APP: finds and opens your mouse software (G HUB, Synapse, iCUE,
  SteelSeries GG, Aula and others) so you can change the polling rate there.
  The rate is stored inside the mouse, so it can only be changed by the mouse's
  own app or a button on the mouse.
- 1000 Hz is great. 2000 Hz if your mouse supports it. 4000-8000 only on a strong
  CPU; lower it if Fortnite stutters.

ABOUT PING
Ping is mostly the distance to the server and your internet connection. No tweak
can make the server closer. The things that really lower it:
- Use an Ethernet cable instead of Wi-Fi (the biggest win, also fixes spikes)
- Pick the matchmaking region with the lowest ping
- Pause downloads, cloud sync and streaming on every device in the house
The network tweaks above mainly remove spikes and lag caused by your own PC.

IS IT SAFE FOR MY ACCOUNT?
It only changes Windows settings and Fortnite's own settings file (the same file
the in-game settings menu writes). It does not touch game files, inject anything
or go near anti-cheat.

WHAT TO EXPECT
Gains depend on your PC. Most of the FPS comes from the in-game settings and the
power plan; the rest mainly makes frame times smoother and cuts background stutter.
For the lowest delay also do this in Fortnite:
- NVIDIA Reflex Low Latency: On + Boost
- Window Mode: Fullscreen
- Frame cap = your monitor's refresh rate
- NVIDIA Control Panel > Manage 3D settings > Program settings > Fortnite >
  Power management mode: Prefer maximum performance
- AMD cards: turn on Radeon Anti-Lag in AMD Adrenalin
- Mouse: set polling rate to 1000 Hz (or higher) in your mouse's software
And keep your graphics driver up to date.

EXTRA TWEAKS button (all optional, all reversed by UNDO ALL)
- NTFS last-access updates + search indexing off
- Telemetry, Cortana and web search off
- DNS -> Cloudflare 1.1.1.1 (website lookups only, not game ping)
- Network card: LSO off, interrupt moderation off, buffers 2048
- High priority for 24 game executables
- Memory compression off (bad idea on 8 GB RAM or less)
- GPU driver timeout 10 s + Fast Startup off
- Windows Update active hours 08:00-02:00
- BIOS guide
Most of these give little or no FPS. Apply them, restart, and if anything feels
worse press UNDO ALL and restart.

NOT INCLUDED
- Antivirus (Defender) exclusions: they switch off malware scanning for those
  folders, for no FPS gain.
- Disk write caching: already on by default for internal drives.
- GPU interrupt tweaks (MSI mode): modern drivers already do this; forcing it
  can stop Windows from starting.

BIOS GUIDE (press Delete or F2 while the PC starts; names differ per brand)
- XMP (Intel) or EXPO (AMD): runs your RAM at its rated speed. Biggest BIOS win.
- Resizable BAR / Above 4G Decoding: turn on (RTX 30+, RX 6000+, Arc).
- Update the BIOS only from your motherboard maker's website, and never
  switch the PC off during an update.
Use the CHECK MY PC button first to see if your RAM needs XMP/EXPO.

Log and backups are saved in C:\ProgramData\FrameForgeFN
