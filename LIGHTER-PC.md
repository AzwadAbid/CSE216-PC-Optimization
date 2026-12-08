# Keep your PC light (after you upload)

**Optional, no marks.** Do this after you have uploaded your ZIP, so it does not change your results. You can undo everything here.

## 1. Your browser

Your browser is often the program that uses the most memory.

| Browser | What to change |
|---|---|
| Chrome | Settings > Performance > turn on **Memory Saver**. Step 3 stops Chrome running after you close it. If you installed Chrome later: Settings > System > turn off **Continue running background apps when Google Chrome is closed**. |
| Edge | Settings > System and performance > Performance > choose a shorter time for **Put inactive tabs to sleep**. |
| Both | Remove extensions you do not use. Add **uBlock Origin Lite** from the browser's own extension store to block ads. |

**Or try Brave.** It blocks ads from the start. In one test on an 8 GB PC with 10 websites open, Brave used 739 MB, Chrome 1,461 MB and Edge 1,827 MB. Your numbers will differ. Keep Edge as a backup: Google does not list Brave as supported for Meet.

## 2. Lighter free programs

Open PowerShell and run the line for the program you want. Each line installs one program by its exact name.

| Instead of | Try | Command |
|---|---|---|
| Chrome or Edge | Brave | `winget install --id Brave.Brave -e` |
| Adobe Reader | SumatraPDF | `winget install --id SumatraPDF.SumatraPDF -e` |
| VS Code, for small programs | Notepad++ | `winget install --id Notepad++.Notepad++ -e` |
| A large Python editor | Thonny | `winget install --id AivarAnnamaa.Thonny -e` |
| Windows Photos | ImageGlass | `winget install --id DuongDieuPhap.ImageGlass -e` |

Keep Adobe Reader if you fill in or sign PDF forms. Uninstall the old program only when you are sure you do not need it.

**Chat, meeting and music apps:** closing them saves more than replacing them. If you left WhatsApp, Discord, Teams, Zoom or Spotify on in step 4, turn it off in **Task Manager > Startup apps** (Windows 10: **Startup**). Your programs stay installed; open them when you need them.

## 3. Adobe Reader updates

Step 3 removes the scheduled task that starts Adobe's updater. **If you keep Adobe Reader, open it once a month and choose Help > Check for updates**, because old versions can have security problems. Adobe may put the task back when Reader is updated.

To put the task back yourself: open **Task Scheduler** as administrator > Action > **Import Task**, and choose the file in `%USERPROFILE%\CSE216\<ID>_CSE216\local-only\adobe-tasks` (after Start over, look in `%USERPROFILE%\CSE216\old-attempts`).

## 4. Fewer interruptions

- Windows 11: press **Win+N** and turn on **Do Not Disturb** while you study. Windows 10: use **Focus assist**.
- In your browser's notification settings, block websites you do not know.
- Keep security alerts and Google Classroom notifications on.

**An app no longer notifies you?** Step 3 stops Store apps running while they are closed. To allow them again, open PowerShell as administrator, run this line and restart:

`Remove-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy' LetAppsRunInBackground`

## 5. Programs from your laptop maker

Open Settings > Apps and remove trial programs and registration or welcome apps you do not use. **Keep** anything for hotkeys, fans, battery charging, audio, drivers or BIOS updates. If you are not sure, keep it.

If you remove a trial antivirus, restart and check in **Windows Security** that virus protection is on.

## Do not use

Registry cleaners, "driver booster" programs, or scripts that remove Windows Update, Microsoft Defender or parts of Windows.
