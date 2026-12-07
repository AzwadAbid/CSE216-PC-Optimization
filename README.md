# CSE 216 PC Optimization Assignment (10 marks)

**What you will do.** Measure your own Windows PC, remove preinstalled apps with a reviewed, pinned tool (Win11Debloat), decide your startup apps yourself, measure again, and explain what changed and why. Marks come from following the process and from your explanations, **never** from how much your PC improved.

![Step 1-2 Check and restore point, Step 3 Measure BEFORE, Steps 4-6 Debloat and your startup choices, Step 7 Predict and restart twice, Step 8 Measure AFTER, Step 9 Report, reflect, upload](docs/README-diagram.png)

## 1. Requirements

- **Your own Windows 10 or 11 laptop or desktop with administrator rights.** Mac (`MAC-SETUP.md`) or Linux (`LINUX-SETUP.md`): use a Windows virtual machine. If your PC fails a requirement, you need a different PC.
- Not in **S mode**; not a work or school managed PC. A personal laptop that is only signed in to a university Office account is fine.
- **Smart App Control must not block the scripts.** Step 1 checks this. If it stops at "PowerShell mode", use a different PC. **Do not turn off Smart App Control or Microsoft Defender**: Smart App Control may be hard to turn back on.
- Internet for about 1 GB of downloads, about 5 GB free disk space, and a laptop **plugged in**.

**Before you start**
- **Back up your coursework** (OneDrive, Google Drive or a USB drive). **Sync OneNote and To Do, and export Journal:** step 4 removes these apps, Teams, Spotify and video apps. Reinstall any you need afterwards.
- If BitLocker or device encryption is on, step 1 asks you to save the recovery key first (account.microsoft.com/devices/recoverykey).
- **The restore point is a safety net, not a guarantee.** System Restore occasionally fails; a missing app can be reinstalled from the Microsoft Store.
- **Time:** about 1-1.5 hours; allow **up to 2 hours if Windows is on a mechanical hard disk (HDD)**. You can stop and continue later. Mac or Linux: set up the virtual machine first (extra 1-3 hours).
- **Only download from the Classroom link**, and check that the release code shown in step 1 matches Classroom. Running administrator scripts from the internet is normally unsafe; this one is reviewed.

## 2. Run it

**Short version for your phone: `INSTRUCTIONS.pdf`.** Download the release ZIP from the Classroom link, right-click it, **Extract All**.

**Path A (easiest): open the extracted folder, double-click `START-HERE.cmd`, and choose Yes.** If Windows warns you first, choose **Run**. A page opens in your browser and guides you. Keep the black window open. The page closes while it measures, then opens again. No page? Press **T** in the black window.

Or, in admin PowerShell (right-click Start, **Terminal (Admin)**), from that folder:
```
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Run-Assignment.ps1
```

**Path B (one step at a time; same result):**
```
Set-ExecutionPolicy -Scope Process Bypass -Force     # this window only; nothing permanent
.\steps\00-check.ps1
.\steps\01-restore-point.ps1        # restarts the PC
.\steps\02-measure.ps1 -Stage Before
.\steps\03-benchmark.ps1 -Stage Before
.\steps\04-debloat.ps1
.\steps\05-startup.ps1
.\steps\06-optional.ps1
.\steps\07-predict.ps1              # restarts the PC
.\steps\02-measure.ps1 -Stage After # first time: restarts the PC. After logging in, run this same line again
.\steps\03-benchmark.ps1 -Stage After
.\steps\08-report.ps1
```

**After each restart (3 in total): log in straight away (measuring must start within 5 minutes) and double-click `START-HERE.cmd` again (or run the same command).** Your progress is kept in `%USERPROFILE%\CSE216\<ID>_CSE216`, so re-downloading the release never loses it.

## 3. What the script changes on your PC

The assignment script itself only:
- Enables System Protection on C:, which stays on afterwards
- May enlarge restore-point storage
- Temporarily overrides the restore-point throttle (reverted by cleanup)
- Restarts the PC (3 times)
- Installs and uninstalls Geekbench

Step 4 runs Win11Debloat (pinned version) with a fixed list, turns off AI features, some Windows tasks and Edge's background running, and removes Adobe Reader's update task (see `LIGHTER-PC.md`); you see the full list and confirm first. Startup apps and optional tweaks change only if you change them yourself. Animations, printing and Microsoft Defender are never touched. After step 4, Settings may show **"Some settings are managed by your organization"**: this is expected and harmless.

**Privacy.** Your ZIP contains your report, measurements, answers, hardware details (PC model, processor, RAM, graphics, motherboard, BIOS, disks, power and security settings) and a scrambled code that identifies the PC. It leaves out serial numbers, your user name, PC name and full process list. Geekbench publishes its results and hardware details on browser.geekbench.com, without your name.

## 4. What to submit

Upload the one file `<ID>_CSE216.zip` (step 9 creates it) to the Classroom assignment by **10 December 2026, 23:59**. Marking: `RUBRIC.md` (out of 10). Other computers and tools: `OTHER-COMPUTERS.md`. Optional tweaks: `OPTIONAL-TWEAKS.md`. Lighter browser and programs, after you upload: `LIGHTER-PC.md`. After uploading, step 9 offers cleanup.

## 5. Troubleshooting

- **"This step cannot run yet"**: run the command it prints. **"Restart the PC first"**: restart, log in, run the same command.
- **Something is wrong after the changes**: Start, type *Create a restore point*, **System Restore**, choose `CSE216-Before-Tweaks`. Your files and working folder are kept.
- **Printing stopped**: press Win+R, `services.msc`, **Print Spooler**, **Start**.
- **Anything else**: reply on the Classroom assignment with a photo of the screen, before the deadline.
