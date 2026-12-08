# Other computers and other tools

This page helps with **Q2** (a computer different from yours). Nothing here is needed to complete the assignment, and nothing here earns extra marks.

## Which changes suit which computer

```
Is it a work or school PC (managed by an organization)?
  yes -> change nothing; ask the IT department.
  no  -> How much RAM does it have?
           4 GB or less   -> debloat and disabling startup apps help most (every 100 MB matters).
                             Has a hard disk (HDD)? keep SysMain ON: it preloads apps from the slow disk.
           8 GB           -> debloat and startup apps give a smaller but visible gain at sign-in.
           16 GB or more  -> idle RAM rarely matters; disable only launchers and updaters you do not need.
         Is it shared with family?
           yes -> agree first; removed apps and startup changes affect everyone who uses it.
         Is it a laptop on battery most of the day?
           yes -> never use the Ultimate Performance plan; fewer startup apps also saves battery.
         Is it a virtual machine (for example on a Mac or Linux PC)?
           yes -> little to remove; expect small changes. That is a valid result.
```

**What does not help a CPU benchmark:** removing idle apps. A benchmark loads the CPU fully; apps that sit idle use almost no CPU, so Geekbench usually changes less than the gap between two runs. What does change is memory in use, the number of processes, and the work done in the first minutes after sign-in.

**Never, on any computer:** turn off Microsoft Defender or Smart App Control, turn off Memory Integrity (Core isolation), remove Microsoft Edge, or download "optimizer" scripts from unknown sites.

## Other tools (alternatives only; not used by this assignment)

| Tool | What it is | Note |
|---|---|---|
| Sysinternals **Autoruns** (Microsoft) | Shows every program that starts automatically | Read-only use is safe; unticking entries you do not understand can break drivers |
| Sysinternals **Process Explorer** (Microsoft) | A detailed Task Manager | Good for exploring what a process is |
| **Win11Debloat** | The tool step 3 uses (pinned version, reviewed settings only) | Its other options were not reviewed for this course |
| **Winhance** | Debloat and settings tool with a graphical interface | Review every switch before applying |
| **Optimizer** (hellzerg) | Settings and debloat tool | Some options disable security features; avoid those |
| **O&O ShutUp10++** | Privacy settings tool | Not needed after step 3, which already sets its safe settings (ads, usage data, activity history, clipboard sync, search, Copilot, Recall). Some of its other settings weaken Defender or stop updates |
| **WinUtil** (Chris Titus Tech) | Large tweak and install utility | Runs a live, unpinned script; dangerous toggles are one click away |

Whatever tool you use: make a restore point first, read what each switch does, and change one thing at a time so you can tell what helped.
