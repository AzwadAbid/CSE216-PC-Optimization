# CSE 216 PC Optimization Assignment (10 marks)

**What you will do.** Measure your own Windows PC, remove preinstalled apps with a reviewed, pinned tool (Win11Debloat), decide your startup apps yourself, measure again, and explain what changed and why. Marks come from following the process and from your explanations, **never** from how much your PC improved.

![Step 1-2 Check and restore point, Step 3 Measure BEFORE, Steps 4-6 Debloat and your startup choices, Step 7 Predict and restart twice, Step 8 Measure AFTER, Step 9 Report, reflect, upload](docs/README-diagram.png)

## 1. Requirements

- **Your own Windows 10 or 11 PC with administrator rights**, or a Mac (see `MAC-SETUP.md`). There is no other way to do this assignment: if your PC fails a requirement, you need a different PC.
- Not in **S mode**; not a work or school managed PC. A personal laptop that is only signed in to a university Office account is fine.
- **Smart App Control must not block the scripts.** Step 1 checks this. If it stops at "PowerShell mode", use a different PC. **Do not turn off Smart App Control or Microsoft Defender**: Smart App Control cannot be turned back on.
- Internet for about 1 GB of downloads, about 5 GB free disk space, and a laptop **plugged in**.

**Before you start**
- **Back up your coursework** (OneDrive, Google Drive or a USB drive).
- If BitLocker or device encryption is on, step 1 asks you to save the recovery key first (account.microsoft.com/devices/recoverykey).
- **The restore point is a safety net, not a guarantee.** In testing it brought back the removed apps and settings, but System Restore occasionally fails; a missing app can be reinstalled from the Microsoft Store.
- **Time:** about 1-1.5 hours, **up to 2.5 hours on older laptops**. You can stop and continue later. Mac: add 2-3 hours for setting up the VM.
- **Only download from the Classroom link**, and check that the release code shown in step 1 matches Classroom. Running administrator scripts from the internet is normally unsafe; this release is a reviewed exception for this course.

## 2. Run it

Download the release ZIP from the Classroom link, right-click it, **Extract All**. Open PowerShell as administrator (Windows 11: right-click Start, **Terminal (Admin)**; Windows 10: **Windows PowerShell (Admin)**) and `cd` to the extracted folder.

**Path A (one command):**
```
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Run-Assignment.ps1
```
Or double-click `START-HERE.cmd` and choose **Yes**: same command. (Right-click, *Run with PowerShell* does not work on Windows 11.)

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

**After each restart (3 in total): log in straight away (measuring must start within 5 minutes), open admin PowerShell in the same folder, and run the same command again.** It continues where you left off. Your progress is kept in `%USERPROFILE%\CSE216\<ID>_CSE216`, so re-downloading the release never loses it.

## 3. What the script changes on your PC

The assignment script itself only:
- Enables System Protection on C:, which stays on afterwards
- May enlarge restore-point storage
- Temporarily overrides the restore-point throttle (reverted by cleanup)
- Restarts the PC (3 times)
- Installs and uninstalls Geekbench

Nothing else. Step 4 runs Win11Debloat (pinned version) with a fixed list of app removals and settings, and stops Edge running in the background; you see the full list and type `YES` first. Startup apps and optional tweaks change only if you change them yourself. Animations, printing and Microsoft Defender are never touched. After step 4, Settings may show **"Some settings are managed by your organization"**: this is expected and harmless (it comes from the privacy settings step 4 applies).

**Privacy.** Your ZIP contains only your report, the measurements, your prediction and reflection. Your user name, PC name and full process list are removed. Geekbench results are public on browser.geekbench.com (CPU, RAM and Windows version; no name).

## 4. What to submit

Upload the one file `<ID>_CSE216.zip` (step 9 creates it) to the Classroom assignment by **9 December 2026, 23:59**. Marking: `RUBRIC.md` (out of 10). Mac users: `MAC-SETUP.md`. Other computers and tools: `OTHER-COMPUTERS.md`. Optional tweaks: `OPTIONAL-TWEAKS.md`. After uploading, step 9 offers cleanup (or run `.\steps\09-cleanup.ps1`).

## 5. Troubleshooting

- **"This step cannot run yet"**: run the command it prints. **"Restart the PC first"**: restart, log in, run the same command.
- **Something is wrong after the changes**: Start, type *Create a restore point*, **System Restore**, choose `CSE216-Before-Tweaks`. Your files and working folder are kept. If an app is still missing afterwards, reinstall it from the Microsoft Store.
- **Printing stopped**: press Win+R, `services.msc`, **Print Spooler**, **Start**.
- **A Geekbench upload failed**: type `RETRY`; check your internet connection first.
- **Anything else**: reply on the Classroom assignment with a photo of the screen, before the deadline.
