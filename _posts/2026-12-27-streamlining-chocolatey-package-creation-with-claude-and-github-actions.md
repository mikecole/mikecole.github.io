---
layout: post
title: Streamlining Chocolatey Package Creation With Claude and GitHub Actions
date: 2026-12-27
tags: chocolatey claude github-action
meta-description: How I use Claude cloud sessions and a GitHub Actions test workflow to create and validate Chocolatey packages, and why a screenshot turned out to be one of the most useful checks.
---
In my [last post]({% post_url 2026-12-21-moving-chocolatey-package-updates-from-appveyor-to-github-actions %}) I wrote about how my [Chocolatey](https://chocolatey.org/) packages update themselves. This one is about the step before that: getting a new package ready to publish.

## The old way

Creating a package used to go something like this:

1. Download the installer and get its checksum.
2. Hack around with the nuspec and hope it passed the quality checks.
3. Hack around with the PowerShell and inevitably miss something.
4. Push everything and wait for feedback or approval.
5. Clean up the remnants on my machine.
6. Keep track of where each package stood.

It wasn't a very friendly process. The worst part was that the real feedback came last, after I had already pushed.

## The new way

Now I pick an app, and [Claude](https://claude.com/claude-code) does most of the rest:

1. Claude writes the nuspec, the install and uninstall scripts, and the update script.
2. A GitHub Actions workflow tests the package on a fresh Windows machine.
3. Claude reads the results, fixes what failed and runs the test again.
4. I get a pull request, usually with a screenshot of the app running.

The test packs the package, installs it, launches the app, installs it again over the top, uninstalls it and checks for anything left behind. If an installer is stuck waiting on a dialog, the test times out and saves a screenshot of it.

I added more than 100 packages this way in a little over a week. Some of them are still going through Chocolatey's moderation.

## Nothing on my machine

All of this happens in the cloud. Claude works in cloud sessions and the installs run on GitHub's machines, which are thrown away afterward. My dev machine never sees an installer, so there's nothing to clean up.

It also means I don't have to be at my desk. I can start a batch of packages and check on them from my phone. Claude also keeps track of where each package stands and tells me which ones need attention.

The timing helped too. I was on the go over the holidays and didn't want to be stuck at my desk, so a mostly unattended process was a good fit. A few days in, Anthropic started a [holiday offer](https://support.claude.com/en/articles/19096155-holiday-2026-usage-promotion) that made usage count half as much toward the plan limits, plus a free one-time limit reset. That left a lot more room to run packages in batches.

## The screenshot earns its keep

The first version of the test didn't launch the app. It installed the package, uninstalled it and passed. I had already pushed several packages before Claude started launching each app and capturing a screenshot of it.

So we went back and ran the new test on some of the packages I had already pushed, and found problems:

- **[CadZinho](https://community.chocolatey.org/packages/cadzinho)** installed without errors but couldn't start. The publisher's MSI was missing a DLL. The package now uses the portable zip instead.
- **[Universal Android Debloater](https://community.chocolatey.org/packages/universal-android-debloater)** opened, but said ADB wasn't installed when it was. The way Chocolatey wraps `adb.exe` made the app hang while looking for it, so the package now points the app at the real file.

Both installs had looked successful. An exit code of 0 tells you the installer finished, not that the app works.

This is what I look for now, here from the Redis Insight package:

![Redis Insight showing its first-run settings window after a test install](/images/2026-redisinsight-package-test.webp){: .img-fluid width="1004" height="713" loading="lazy" }

## When the operating system is the problem

Chocolatey runs its own install test, the [package verifier](https://docs.chocolatey.org/en-us/community-repository/moderation/package-verifier), on Windows Server 2019. Some perfectly good packages can't pass there:

- **[Docker Sandboxes](https://community.chocolatey.org/packages/docker-sandboxes)** needs Windows build 19045 or later. The verifier is on build 17763.
- **[Pokémon TCG Live](https://community.chocolatey.org/packages/pokemon-tcgl)** has an installer that refuses to run on Windows Server at all.

We aren't tied to one operating system. The workflow lets me choose Windows Server 2025 or 2022, and when Pokémon TCG Live failed, Claude suggested trying Windows 11. Docker Sandboxes passed on Server 2025, and Pokémon TCG Live passed on Windows 11. (The Windows 11 run was a one-off, so it isn't an option in the workflow linked below.)

That tells me whether a package is broken or just can't run on the verifier. It's also evidence. I linked the passing runs when I asked for the packages to be exempted from the install test, and a moderator agreed both times.

## Fix the process, not just the package

When something slips through, we fix the package and then change the test so it can't happen again:

- **GoToMeeting** reported a successful uninstall but stayed installed. The test now compares the machine before and after, and fails if programs, shortcuts or uninstall entries are left behind.
- **Orange** passed my test, then failed on Chocolatey's. GitHub's machines come with Chocolatey extensions that the verifier doesn't have, and the package was relying on one. The test now removes them first.

## What's left for me

I choose the apps, and I look at the screenshot before I approve a package. The automated test covers the rest of the install and uninstall, and Chocolatey still runs its own validation, virus scan and human review after I push.

It isn't perfect. GitHub doesn't offer Windows Server 2019, so I can't match the verifier exactly, and a pass isn't a guarantee. But most problems now show up before I publish instead of after.

If you want to try it on your own packages, here are the [workflow](https://github.com/mikecole/chocolatey-packages/blob/8c6941304cdf3b4787655ab05e5865e52e3df6bf/.github/workflows/test-package.yml) and the [test script](https://github.com/mikecole/chocolatey-packages/blob/8c6941304cdf3b4787655ab05e5865e52e3df6bf/.github/scripts/Test-Package.ps1).
