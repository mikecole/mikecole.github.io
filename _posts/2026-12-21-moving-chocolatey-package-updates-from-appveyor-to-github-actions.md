---
layout: post
title: Moving Chocolatey Package Updates From AppVeyor to GitHub Actions
date: 2026-12-21
tags: chocolatey appveyor github-action
meta-description: How I moved my Chocolatey community packages' automatic updates from an AppVeyor scheduled build to a GitHub Actions workflow, and the problems I found along the way.
---
I maintain a handful of [Chocolatey](https://chocolatey.org/) community packages on [GitHub](https://github.com/mikecole/chocolatey-packages). Most of them update themselves: a scheduled job checks each vendor's site for a new version, and when it finds one it updates the package, pushes it to the community repository and commits the change back to the repo.

### Where it started

That job ran on an [AppVeyor](https://www.appveyor.com/) scheduled build (I [wrote about it before]({% post_url 2024-07-05-resolving-chocolatey-au-not-updating-issues %})). The build ran the original [AU](https://github.com/majkinetor/au) PowerShell module, posted a report to a gist, and was supposed to email me through SendGrid when something failed.

### The problem

A few things had quietly gone wrong:

- **The AU module was no longer maintained.** Its successor is [Chocolatey-AU](https://github.com/chocolatey-community/chocolatey-au).
- **Failure emails never arrived.** The mail plugin sent the email *to* the SMTP username, which for SendGrid is the literal string `apikey`, not an email address. On top of that, port 465 uses implicit TLS, which .NET's `SmtpClient` doesn't support. So when a package broke, nobody heard about it.
- **The build lived in a separate service** with its own encrypted secrets, away from the code it was building.

### The fix

1. **Switch to Chocolatey-AU.** Install it with `choco install chocolatey-au` and change `Import-Module AU` to `Import-Module Chocolatey-AU` in the update scripts.
2. **Add a GitHub Actions workflow** on a `windows-2025` runner that runs `update_all.ps1` daily, on every push to master, and on demand. I kept the `[AU package]` and `[PUSH package]` commit message commands from the AppVeyor build.
3. **Run it as a dry run first.** Pushing is controlled by a repository variable, so the new workflow ran next to AppVeyor without publishing anything until I trusted it:

   ```yaml
   env:
     au_push: ${{ vars.AU_PUSH == 'true' && github.ref == 'refs/heads/master' }}
   ```

4. **Fix what the first runs found.** On the newer runner, `Invoke-WebRequest` without `-UseBasicParsing` shows a security prompt, which left one package's update hanging. I also had to tighten the commit command regex: a commit message that only *mentioned* `[PUSH ...]` was being read as a command.
5. **Delete AppVeyor and SendGrid.** A failed workflow run now sends GitHub's own notification, so no mail setup is needed.

### One last gotcha

The first runs were green even when a package failed. My failure check read an error count from AU's summary object, but `updateall` returns the list of package results instead, so the count was always empty. The workflow now fails if any package result has an error:

```powershell
$failed = @($global:au_Results | Where-Object { $_.Error })
if ($failed) { exit 1 }
```

I tested it by breaking one package on purpose, watching the run go red, and reverting. The workflow has been publishing updates since.
