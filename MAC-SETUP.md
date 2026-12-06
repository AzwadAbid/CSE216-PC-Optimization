# Mac users: run the assignment in a Windows virtual machine

> **Status:** these steps follow the tools' published instructions but have **not been tested on a real Mac** for this release. If a step does not match what you see, reply on the Classroom assignment with a photo of the screen, early.

The assignment needs Windows. On a Mac you run Windows in a virtual machine (VM). Allow an extra **2-3 hours** for this setup, and a 5-7 GB download.

## Which Mac do you have?

Apple menu > **About This Mac**:
- **Chip: Apple M1, M2, M3, M4 ...** (Apple Silicon) -> use **UTM** with **Windows 11 for ARM**.
- **Processor: Intel** -> use an **x64 Windows VM** in UTM or VirtualBox. **Never use Boot Camp**: it repartitions your disk and officially supports only Windows 10.

## Set up the VM

1. Install **UTM** from **getutm.app** (free, no account) or from the Mac App Store.
2. Download Windows **only from microsoft.com**:
   - Apple Silicon: the **Windows 11 ARM64** disk image (ISO) from microsoft.com/software-download/windows11arm64.
   - Intel Mac: the **Windows 11** (x64) ISO from microsoft.com/software-download/windows11.
3. In UTM: **Create a New Virtual Machine > Virtualize > Windows**. Select the ISO. Tick **Install drivers and SPICE tools** if UTM offers it (this fixes the network screen during setup).
4. Give the VM at least **4 GB RAM, 2 CPU cores and 64 GB disk**.
5. Install Windows. **Unactivated Windows is fine** for this assignment; choose "I don't have a product key".
6. If setup stops at the network screen, finish installing the guest drivers (UTM's SPICE tools) and try again. Windows 11 Home asks for a Microsoft account during setup; use your own.
7. Inside Windows, sign in, open the Classroom link in Edge and download the release.

## Before you start the assignment

- **Copy the VM first** (in UTM: right-click the VM > **Clone**). The copy is your real undo, better than a restore point.
- Keep the Mac plugged in.

## What to expect

- A fresh VM has little to remove, so changes will be small. That is a valid result; explain it in Q1 and Q3. "Disabling nothing" is a valid startup choice when the VM has no startup apps to disable.
- Your report is marked as "VM". It is graded exactly like a physical PC.
- On Apple Silicon, Geekbench runs under Windows' x64 emulation; scores are lower than a native Mac result. Compare only your own BEFORE and AFTER.
