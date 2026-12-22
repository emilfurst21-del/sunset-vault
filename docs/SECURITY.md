# Security review

What protects your data, and what could still go wrong. This was written by the same AI that wrote the app. **No independent security expert has checked it.**

## What protects you

| Part | How |
|---|---|
| Passwords | Each one is encrypted to a key inside your Mac's Secure Enclave, and stored in one Keychain item. The chip won't use the key without Touch ID or your Mac password |
| Accounts, notes, subscriptions | One file encrypted with AES-256-GCM. Its key is locked by the same chip |
| Backups | AES-256-GCM. The key comes from your backup password through PBKDF2-HMAC-SHA256, one million rounds |
| Internet | The app runs in Apple's App Sandbox without network permission, so macOS blocks any connection |
| Code | Only Apple's own frameworks. No third-party code |

## What could still go wrong

### Things you can do something about

1. **No backup.** The key can't leave this Mac. If the Mac breaks, is erased or is replaced, a backup is the only way back. Make one, and keep a copy somewhere else.
2. **CSV files.** Import and export files hold readable passwords. A copy can end up in Time Machine, iCloud Drive or another cloud folder, and deleting a file does not always wipe it from the disk. Delete the file, empty the Trash, and turn on FileVault.
3. **A weak or lost backup password.** Someone with the file can guess for as long as they like. A lost password can't be reset.
4. **Someone who knows your Mac password** can open the app. Touch ID always has the Mac password as its fallback.
5. **Passwords in notes.** Notes are encrypted, but they show as soon as the app is unlocked. Notes imported from Passwords come along, so check them for secrets.
6. **Names in reminders and the menu bar.** They can be seen on the lock screen or by someone next to you, and macOS stores planned reminders itself. Use the switch that hides them. Reminders never hold passwords.

### Things the app can't fully stop

7. **Harmful software on your Mac.** It could read the screen, record keys or read the clipboard during the 30 seconds a password is there. No password app can fully prevent this.
8. **Screen sharing and screenshots** show a password while it is visible.
9. **Passwords in memory.** After you show, copy, export or back up a password, traces can stay in the app's memory until macOS reuses it.
10. **Old copies on purpose.** A deleted password stays, encrypted, until the app locks. After a restore, the old data stays, encrypted, so you can undo it. **Delete all data** removes both.
11. **Settings and themes are not encrypted.** That covers colors, your background picture, reminder choices and the date of your last backup.
12. **An older data file can be put back.** Software that can write to your files could swap in an earlier encrypted copy. It can't read it, but the app can't tell that it is old.
13. **Force-quitting within 30 seconds of copying** leaves the password in the clipboard. Locking or quitting normally clears it.

### Because there is no paid Apple membership

14. **Apple has not checked the app.** macOS warns about every download. Only open zips from this project's Releases page. Whoever controls its GitHub account could swap a zip, so building the app yourself is the safest choice.
15. **macOS asks about the Keychain after each update,** because it can't tie versions together. Only choose Always Allow right after you updated the app yourself.
16. **The signing certificate** lives in your login Keychain. If it is lost, new versions still work, but macOS asks again.

## What was tested

Automated tests cover: nothing readable in the data file, the Keychain item or a backup; swapped or damaged data is refused; the real Secure Enclave refuses without approval; wrong backup password, damaged backup, failed restore and a lock in the middle of a restore change nothing; setup never overwrites existing data; easy backup passwords are refused; restoring on a "new Mac"; clipboard clearing; password generation; CSV reading with bad, huge and tricky files.

## Found something?

Please report security problems in private: open the **Security** tab of this repository and choose **Report a vulnerability**. If that button is missing, open an issue that says only that you found a security problem, without details.

Never put real passwords, backups or CSV files in a report. Describe what happened in words.
