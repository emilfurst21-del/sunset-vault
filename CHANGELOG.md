# Changelog

What changed in each version, in plain words.

## 1.1

**Safer**

- A restore that is interrupted because the app locks no longer replaces your data
- Setup can never overwrite saved passwords when macOS refuses to open the Keychain
- If a restore fails halfway, the old data and its key are put back
- A password on screen can no longer be selected and copied past the 30 second clearing
- Locking the app clears a copied password at once
- Export files are closed to other users of the Mac before any password is written
- Backups no longer accept a password that is easy to guess
- Very long import files and huge theme pictures can't freeze the app
- Apple's Writing Tools are turned off in notes, so notes stay in the app

**Better looking**

- The sunset is redrawn: softer clouds, fuller palms, a glow around the sun and a city that mirrors in the water
- Home says what is left to do, and shows the steps done for each account
- Every screen has a strip of evening sky, and lists are easier to scan
- Titles are readable on the sky in every built-in theme

**Open source**

- MIT license and a guide for contributors

## 1.0

- Quick search with Cmd+K: jump to any account, subscription, screen or action
- Every screen now works in a small window
- Every button and menu on the main screens has a name for VoiceOver
- Costs on Home open the subscription they belong to
- All texts collected in one place, ready for a Swedish translation
- A user guide and a security review

## 0.6

- Encrypted backups, protected by a password you choose
- Every backup is opened again right away, to prove that it can be restored
- Restore with a preview, on this Mac or a new one, and undo the last restore
- A reminder on Home when you have no recent backup
- If your data is ever damaged, the lock screen offers a restore instead of leaving you stuck

## 0.5

- Import the file you export from Apple's Passwords app, with a preview before anything is saved
- Finds duplicates and matches passwords to accounts you already have
- Export new or changed passwords to a file that Passwords can import
- Warnings about readable passwords, and a reminder to delete the file

## 0.4

- Passwords: save, show, copy and change, each time with Touch ID or your Mac password
- Password generator with length and character choices, and a strength meter
- Copied passwords leave the clipboard after 30 seconds
- A check for passwords used on more than one account

## 0.3

- Subscriptions with price, billing period, free trials, status and how to cancel
- Totals per month and year, a chart by category and a renewal calendar
- Reminders before renewals and before free trials end
- The next renewal in the menu bar, with a switch that hides names and prices

## 0.2

- Accounts: add, edit, archive and delete with undo, search, filters, sorting and grouping by email
- Move checklist: every account on an old or hacked email, most important first, with five steps each
- When everything is moved, the sun sets and the city lights up
- Family: mark accounts as Dad's or Brother's and follow a handover checklist

## 0.1

- The look: three themes (Miami Sunset, Midnight Neon, Clean) in light and dark
- A sunset that sinks as you move accounts off your old email
- Welcome that explains what stays private, takes your email addresses and sets up unlock
- Touch ID or your Mac password to open the app, and locking when you are away
- Home with costs, renewals, accounts to fix and an explained security score
- Theme editor with your own colors and picture, plus theme import and export
- Demo data you can remove with one button
