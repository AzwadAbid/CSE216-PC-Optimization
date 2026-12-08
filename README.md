# CSE 216 PC Optimization Assignment (10 marks)

**What you will do.** Measure your own Windows PC, remove preinstalled apps with a reviewed, pinned tool (Win11Debloat), turn off as many startup apps as you can, measure again, and explain what changed and why. Marks come from following the process and from your explanations, **never** from how much your PC improved.

## 1. Requirements

- **Your own Windows 10 or 11 laptop or desktop with administrator rights.** Mac (`MAC-SETUP.md`) or Linux (`LINUX-SETUP.md`): use a Windows virtual machine.
- Not in **S mode**; not a work or school managed PC. A personal laptop that is only signed in to a university Office account is fine.
- **Smart App Control must not block the scripts.** If it says "PowerShell is in a restricted mode", use a different PC. **Do not turn off Smart App Control or Microsoft Defender**: Smart App Control may be hard to turn back on.
- Internet for about 1 GB of downloads, about 5 GB free disk space, and a laptop **plugged in**.

**Before you start**
- **Back up your coursework** (OneDrive, Google Drive or a USB drive). **Sync OneNote and To Do, and export Journal:** step 3 removes these apps, Teams, Spotify and video apps. Reinstall any you need afterwards.
- If BitLocker or device encryption is on, step 1 asks you to save the recovery key first (account.microsoft.com/devices/recoverykey).
- **The restore point is a safety net, not a guarantee.** System Restore occasionally fails; a missing app can be reinstalled from the Microsoft Store.
- **Time:** about 1-1.5 hours; allow **up to 2 hours if Windows is on a mechanical hard disk (HDD)**. You can stop and continue later. Mac or Linux: set up the virtual machine first (extra 1-3 hours; 2-3 on a Mac).
- **Only download from the Classroom link**, and check that the release code shown in step 1 matches Classroom. Running administrator scripts from the internet is normally unsafe; this one is reviewed.

## 2. Run it

**For your phone: `INSTRUCTIONS.pdf`.** The page on your PC shows the same text (click **Instructions**).

1. Download the release ZIP from the Classroom link. Right-click it and choose **Extract All**.
2. Open the inner folder and double-click **START-HERE**. If Windows warns you, choose **Run**. Then choose **Yes**.
3. A page opens in your browser and guides you. Keep the black window open. The page and the black window show the same step numbers.

| Step | What happens | Time |
|---|---|---|
| **1 Check** | Checks your PC, creates a restore point, restart 1 of 3 | 10 min |
| **2 Before** | The PC measures itself; you copy the Geekbench scores | 20 min |
| **3 Clean up** | Removes extra apps, stops background apps, sets privacy settings | 5 min |
| **4 Choose** | **You turn off as many startup apps as you can** (they stay installed); optional tweaks | 10 min |
| **5 Restart** | You write a prediction; restarts 2 and 3 of 3 | 10 min |
| **6 After** | The PC measures itself again; you answer the questions and upload your ZIP | 35 min |

**After each restart: log in straight away (within 2 minutes), do not open anything else, double-click START-HERE and choose Yes.** If you wait more than 5 minutes, it asks for another restart. The page closes while the PC measures, then opens again. If no page opens at another time, click the black window and press **T** to continue there.

**Stop and continue:** your progress is kept in `%USERPROFILE%\CSE216\<ID>_CSE216`. Double-click START-HERE to continue.
**Start again from step 1:** click **Start over** at the top of the page (in the black window, type START OVER where it asks you to type an answer). Your old files move to `%USERPROFILE%\CSE216\old-attempts`. Unless you undo the changes first, Windows stays cleaned up and the new results show little change. This does not affect your marks.

## 3. What the script changes on your PC

The assignment script itself only:
- Enables System Protection on C:, which stays on afterwards
- May enlarge restore-point storage
- Temporarily overrides the restore-point throttle (put back when the tools are removed)
- Restarts the PC (3 times)
- Installs and uninstalls Geekbench

Step 3 runs Win11Debloat (pinned version) with a fixed list, stops AI features, some Windows tasks and background apps, sets privacy settings, and removes Adobe Reader's update task (see `LIGHTER-PC.md`); you confirm the full list first. Startup apps and optional tweaks change only if you change them yourself. Animations, printing and Microsoft Defender are never touched. After step 3, Settings or your browser may show **"Some settings are managed by your organization"**: this is expected and harmless.

**Privacy.** Your ZIP contains your report, measurements, answers, hardware details (PC model, processor, RAM, graphics, motherboard, BIOS, disks, power and security settings) and a scrambled code that identifies the PC. It leaves out serial numbers, your user name, PC name and full process list. Geekbench publishes its results and hardware details on browser.geekbench.com, without your name.

## 4. What to submit

Upload the one file `<ID>_CSE216.zip` (step 6 creates it) to the Classroom assignment by **11 December 2026, 23:59**. Marking: `RUBRIC.md` (out of 10). Other computers and tools: `OTHER-COMPUTERS.md`. Optional tweaks: `OPTIONAL-TWEAKS.md`. Lighter browser and programs, after you upload: `LIGHTER-PC.md`. After you upload, the page offers to remove Geekbench and the downloaded tools.

## 5. Troubleshooting

- **The page closed or lost its connection**: double-click START-HERE. **"Restart the PC first"**: use Restart (not Shut down), log in, double-click START-HERE.
- **Something is wrong after the changes**: Start, type *Create a restore point*, **System Restore**, choose `CSE216-Before-Tweaks`. Your files are kept. Reinstall removed apps from the Microsoft Store. To do the assignment after this, use **Start over**.
- **Touchpad, sound, hotkeys or printer stopped after step 4**: Task Manager, Startup apps (Windows 10: Startup), right-click that app, **Enable**. **An app no longer notifies you**: open it, or see `LIGHTER-PC.md`.
- **Printing stopped**: press Win+R, `services.msc`, **Print Spooler**, **Start**.
- **Anything else**: reply on the Classroom assignment with a photo of the screen, before the deadline.
