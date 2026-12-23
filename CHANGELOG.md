# Changelog

## 1.0.0 – 2026-12-17

First release of **SFT MDM**.

SFT MDM is a fork of the open-source [OMDM](https://github.com/Benicio-vonFelten/omdm)
project (MIT), rebranded and maintained under the SFT MDM name. This initial release
corresponds to the upstream feature set at the time of the fork:

- **Devices** — enroll Macs, iPhones/iPads (enrollment link) and Windows 10/11 PCs (one-time code);
  device list with online/asleep/offline state, labels, compliance, public IP and approximate location;
  actions: lock, restart, shut down, erase, refresh inventory, unenroll (one or many at once).
- **Enforced OS updates** for iPhones/iPads and Macs via declarative device management (version + deadline, with progress).
- **Supervised iPhones/iPads** — restart/shut down, Lost Mode (message, sound, location on a map), App Store apps with managed settings, Bluetooth.
- **Configuration** — profile library (passcode, restrictions, Wi-Fi incl. WPA2/3 Enterprise, certificates, VPN, mail, Exchange, web clips, custom `.mobileconfig`); Windows Policy CSP (3600+ settings); deploy/edit/re-push/remove; optional auto-deploy; signed `.pkg` installers for Macs.
- **Overview & control** — dashboard with charts and compliance rules, app inventory with CSV export, audit log, health page, REST API (read-only or read + actions tokens), the `sftmdm` command-line tool, and admin roles (viewer/helpdesk/admin) with passkeys and TOTP.

For the detailed history prior to the fork, see the upstream OMDM changelog.
