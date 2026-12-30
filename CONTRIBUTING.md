# Contributing to Clipshelf

Bug reports and pull requests are welcome. Windows and Linux testers are especially useful.

## Report a problem

Open an [issue](../../issues/new/choose) with your system version, what you did and what happened. Do not paste real clipboard contents or passwords.

## Change the code

| Part | Where | Test |
| --- | --- | --- |
| Mac app (Swift) | `Sources/` | `./build.sh` runs the core tests; `./uitest.sh` drives the real app |
| Windows and Linux app (Electron) | `desktop/` | `npm ci && npm test`; `test/linux.sh` needs Docker |

Keep each pull request to one change and say how you tested it.
