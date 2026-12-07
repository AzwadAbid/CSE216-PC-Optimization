# Optional tweaks (step 6)

These are **optional**. They are **not required** and earn **no extra marks**. The assignment scripts never apply them: step 6 shows each one, you type `YES` for any you intend to use, and then you apply it yourself with the built-in Windows setting named below. Step 8 records whether each one is on or off.

If you are unsure, type `SKIP`. Skipping everything is completely fine.

> **Not offered, ever:** turning off Microsoft Defender or Smart App Control, turning off Memory Integrity / Core isolation, removing Microsoft Edge, undervolting or overclocking.

---

### 1. Turn off animations

| | |
|---|---|
| **What it disables** | Window and menu animations. |
| **Risk** | No security risk. Windows looks less smooth. |
| **How to apply** | Settings > Accessibility > Visual effects > Animation effects: **Off**. Windows 10: Settings > Ease of Access > Display > Show animations: **Off**. |
| **How to undo** | Switch the same setting back **On**. |
| **Default** | Animations stay **ON** unless you choose this. |

### 2. Turn off transparency effects

| | |
|---|---|
| **What it disables** | The see-through look of the taskbar, Start and some windows. |
| **Risk** | No security risk. Only the look changes. |
| **How to apply** | Settings > Personalization > Colors > Transparency effects: **Off**. |
| **How to undo** | Switch the same setting back **On**. |
| **Default** | Transparency stays as it is unless you choose this. |

### 3. Disable Windows Search indexing

| | |
|---|---|
| **What it disables** | The Windows Search service that indexes your files and mail. |
| **Risk** | No security risk. Searching files, Start and Outlook becomes slow and may miss file contents. |
| **How to apply** | Press Win+R, type `services.msc`, open **Windows Search**, set Startup type to **Disabled**, click **Stop**. |
| **How to undo** | Same place: Startup type **Automatic (Delayed Start)**, click **Start**. |
| **Default** | Search indexing stays **ON** unless you choose this. |

### 4. Disable SysMain

| | |
|---|---|
| **What it disables** | SysMain (formerly Superfetch), which preloads apps you use often. |
| **Risk** | No security risk. Apps may open more slowly, especially on a hard disk. |
| **How to apply** | `services.msc` > **SysMain** > Startup type **Disabled** > **Stop**. |
| **How to undo** | Startup type **Automatic** > **Start**. |
| **Default** | SysMain stays **ON** unless you choose this. |

### 5. Pause Windows Update for 7 days

| | |
|---|---|
| **What it disables** | Windows Update downloads, for **7 days only**. |
| **Risk** | Security fixes arrive a week later. Never pause for longer than 7 days. |
| **How to apply** | Settings > Windows Update > **Pause for 1 week**. |
| **How to undo** | Settings > Windows Update > **Resume updates**. |
| **Default** | Updates keep running unless you choose this. |

### 6. Ultimate Performance power plan (desktops only)

Step 6 does not show this on laptops.

| | |
|---|---|
| **What it disables** | Power saving: the CPU and disks never slow down when idle. |
| **Risk** | No security risk. More electricity and heat. The plan may not exist on some PCs. |
| **How to apply** | In admin PowerShell: `powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61`, then Control Panel > Power Options > choose **Ultimate Performance**. |
| **How to undo** | Control Panel > Power Options > choose **Balanced**. |
| **Default** | Your current power plan stays unless you choose this. |
