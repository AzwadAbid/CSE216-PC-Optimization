# Linux users: run the assignment in a Windows virtual machine

> **Status:** these steps follow the tools' published instructions but have **not been tested on a real Linux PC** for this release. If a step does not match what you see, reply on the Classroom assignment with a photo of the screen, early.

The assignment needs Windows. On Linux you run Windows in a virtual machine (VM). Set it up **before** you start: allow an extra **1-3 hours**, and a 6-9 GB download. If your PC also has Windows installed (dual boot), start Windows and do the assignment there instead.

Your PC needs about **8 GB RAM and 70 GB free disk space**. Virtualization (Intel VT-x or AMD-V) must be on in the BIOS/UEFI settings.

## Set up the VM

1. Install **VirtualBox 7 or newer**, from your distribution's software centre or from **virtualbox.org**.
2. Download the **Windows 11** (x64) disk image (ISO) **only from microsoft.com/software-download/windows11**.
3. In VirtualBox: **New**, choose the ISO, and choose **Windows 11 (64-bit)** as the type. Tick **Skip Unattended Installation**.
4. Give the VM **4 GB RAM, 2 CPU cores and 64 GB disk** (more RAM if your PC has 16 GB).
5. Start the VM and install Windows. **Unactivated Windows is fine**; choose "I don't have a product key". Windows 11 Home asks for a Microsoft account; use your own.
6. Inside Windows, open the Classroom link in Edge, download the release, and follow `README.md`.

If VirtualBox says that virtualization is already in use, close other virtual machine programs (for example GNOME Boxes), restart Linux and try again.

## Before you start the assignment

- **Take a snapshot of the VM first** (VirtualBox: select the VM > **Snapshots** > **Take**). It is your real undo, better than a restore point.
- Let Windows finish its first updates, then restart the VM once.
- Close other programs in Linux, and keep a laptop plugged in.

## What to expect

- A fresh VM has little to remove, so changes will be small. That is a valid result; explain it in Q1 and Q3. "Disabling nothing" is a valid startup choice when the VM has no startup apps to disable.
- Your report is marked as "VM". It is graded exactly like a physical PC.
