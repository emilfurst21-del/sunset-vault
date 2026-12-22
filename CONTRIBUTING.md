# Contributing

Bug reports, translations and fixes are welcome.

## Before you start

- **Use made-up data only.** Never put real passwords, email addresses, backups or CSV files in an issue, a test or a screenshot. Addresses in code and tests end in `example.com`.
- **Found a security problem?** Don't open a public issue. See [the security review](docs/SECURITY.md#found-something).
- For anything bigger than a small fix, open an issue first, so nobody does work in vain.

## The rules of the app

These are what make it safe to use, so changes that break them can't go in:

1. No internet access, no tracking and no third-party code.
2. Passwords live only in the Keychain. Never in the data file, settings, logs, notifications or error messages.
3. Showing, copying or exporting a password always asks for Touch ID or the Mac password.
4. Encryption comes only from Apple's own frameworks.
5. Data saved by an older version must still open. Add a test when you change what is stored.
6. Artwork is original.

## Set up

```bash
git config core.hooksPath scripts/hooks
```

This turns on a check that stops a commit or push that holds private data. Then open `SunsetVault.xcodeproj` in Xcode 27 and press **Cmd+U** to run the tests. Run them again before you open a pull request, and say in plain words what changed.

New texts in the app: build once, then run `scripts/update-strings.sh`.
