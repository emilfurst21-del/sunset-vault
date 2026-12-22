<div align="center">

<img src="docs/images/icon.png" width="128" alt="Sunset Vault app icon">

# Sunset Vault

**A private Mac app for your accounts, passwords and subscriptions.**<br>
It helps you move everything off an old or hacked email, one account at a time.

[Download](https://github.com/emilfurst21-del/sunset-vault/releases) · [What changed](CHANGELOG.md) · [How it keeps things private](#privacy-and-security)

macOS 27 or later · Native SwiftUI · No internet access · No third-party code

</div>

![The Home screen: a Miami sunset over a city, with subscription costs, accounts to fix and upcoming renewals](docs/images/home.png)

The sun on the Home screen is your progress. It sinks as accounts leave your old email, and the city lights come on.

> [!WARNING]
> **Still being built.** Try it with the built-in demo data, and wait for 1.0 before you trust it with real passwords.

## What it does

| | |
|---|---|
| **Home** | What you pay per month and year, what renews soon, which accounts need attention, and a security score that explains itself |
| **Accounts** | Every account with its email, sign-in method and two-factor status. Search, filter, sort, group, and undo a delete |
| **Move checklist** | Accounts still on an old or hacked email, most important first, with five steps each |
| **Passwords** | Generator, strength meter and a check for reused passwords. Hidden until you approve |
| **Subscriptions** | Prices, free trials, a chart by category, a renewal calendar, reminders and a menu bar item |
| **Family** | Mark who an account belongs to and follow a checklist to hand it over |
| **Backup** | One encrypted file with everything in it, checked as soon as it is made. Restore it on this Mac or a new one |
| **Themes** | Three built in, plus an editor for your own colors and background picture |

## Screenshots

Everything in these pictures is made up.

| Move checklist | Passwords |
|---|---|
| ![Move checklist](docs/images/move.png) | ![Passwords and the generator](docs/images/passwords.png) |
| **Subscriptions** | **Accounts** |
| ![Subscriptions with a chart and a renewal calendar](docs/images/subscriptions.png) | ![Account list](docs/images/accounts.png) |

<details>
<summary><b>Themes: Miami Sunset in light, Midnight Neon and Clean</b></summary>
<br>

![Miami Sunset in light mode](docs/images/home-light.png)
![Midnight Neon](docs/images/theme-midnight.png)
![Clean](docs/images/theme-clean.png)

</details>

## Install

1. Open [Releases](https://github.com/emilfurst21-del/sunset-vault/releases), pick a version and download the `Sunset-Vault` zip under **Assets**.
2. Double-click the zip, then drag **Sunset Vault** into your Applications folder.
3. Open it. **macOS will block it the first time**, because the app isn't checked by Apple. That check needs a paid developer membership.
4. Go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**. You do this once per downloaded version.

Only do step 4 for a zip you downloaded from this page. Apple explains it [here](https://support.apple.com/en-us/102445).

After an update, macOS may ask whether Sunset Vault can use its Keychain item. Enter your Mac password and choose **Always Allow**.

## Go back to an older version

1. In Sunset Vault, choose **File > Make a backup**, then quit the app.
2. Download the older zip from [Releases](https://github.com/emilfurst21-del/sunset-vault/releases) and replace the app in Applications.

> [!CAUTION]
> Your data is stored outside the app, so replacing the app doesn't delete it. But an older version may not understand data saved by a newer one. If that happens it says so and changes nothing. Versions before 0.6 can't open backups.

## Privacy and security

- **Passwords live only in the macOS Keychain**, each one encrypted with a key held by your Mac's Secure Enclave chip.
- **Everything else is encrypted too**, in one file on your Mac.
- **Touch ID or your Mac password** is needed to open the app, and again each time you show or copy a password.
- **It can't go online.** The app runs in Apple's App Sandbox without network permission. No server, no account, no tracking.
- **It locks itself** when you are away and when the Mac sleeps.
- **Copied passwords are cleared** from the clipboard after 30 seconds.

What it can't protect you from: someone who knows your Mac password, or harmful software already running on your Mac. The encryption key can't leave this Mac, so if the Mac breaks and you have no backup, the data is gone.

It does **not** sync with Apple's Passwords app. You can move passwords between the two with a CSV file, which the app warns you about because it holds readable passwords.

## Roadmap

- [x] **0.1** Design, themes, welcome and app lock
- [x] **0.2** Accounts, move checklist and family
- [x] **0.3** Subscriptions, calendar, reminders and menu bar
- [x] **0.4** Passwords, generator and strength meter
- [x] **0.5** Import from and export to Apple's Passwords app
- [x] **0.6** Encrypted backup and restore
- [ ] **1.0** Quick search with Cmd+K, ready for Swedish, user guide and security review

## Build it yourself

You need Xcode 27.

```bash
git clone https://github.com/emilfurst21-del/sunset-vault.git
cd sunset-vault
open SunsetVault.xcodeproj
```

Press **Cmd+R** to run and **Cmd+U** to run the tests.

<details>
<summary><b>Where things are</b></summary>

| Folder | What's inside |
|---|---|
| `SunsetVault/Model` | Accounts, subscriptions, totals, renewal dates and the security score |
| `SunsetVault/Security` | Encryption, Keychain, Touch ID and the password generator |
| `SunsetVault/Theme` | Colors, theme files and the drawn sunset |
| `SunsetVault/Views` | The screens |
| `SunsetVaultTests` | The tests |
| `scripts` | Building a release, and the check that stops private data from being pushed |

</details>

---

All artwork is original and drawn in code.
