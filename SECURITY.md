# Security policy

Even Keel installs a background helper that runs as root and changes the Mac's charging controls. Security reports are taken seriously.

## Supported versions

Only the latest release gets security fixes.

## Reporting a vulnerability

Please **don't open a public issue**. Report it privately instead:

1. Go to the [Security tab](https://github.com/treasure567/evenkeel/security/advisories/new) of this repository.
2. Click **Report a vulnerability** and describe the problem, how to reproduce it, and what an attacker could do with it.

Only the maintainers can see the report. You should get a reply within 7 days. Once a fix is ready, we'll publish an advisory and credit you, unless you prefer not to be named.

## What counts

Examples of things we want to hear about:

- Another local user, or a process that isn't the installing user, talking to the helper socket (`/var/run/app.evenkeel.helper.sock`).
- Getting the helper to run code, write files or change SMC keys other than the charging ones.
- Problems with the install or uninstall steps, or with the files the helper creates, that could let someone gain root.
- Any way to make the helper drain the battery below its safety floor, or leave the charger switched off during sleep.

Bugs that need an attacker who already has root or admin rights are out of scope.
