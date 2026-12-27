---
layout: post
title: Your ASP.NET Membership Provider Is Storing Passwords Like It's 2005
tags: aspnet security dotnet membership legacy
meta-description: The classic ASP.NET SqlMembershipProvider wasn't built badly. It was built for a threat model that no longer exists, and it has been quietly decaying ever since. Here's what it actually does to your passwords, measured.
---
This is the first post in a series about legacy .NET Framework applications: why they're worth modernizing, and what it costs you to leave them alone. I'm starting with the one I've seen do the most quiet damage — the classic ASP.NET Membership provider.

Here's the uncomfortable part up front: the code hasn't changed, it isn't throwing errors, and nobody's filing bugs against it. It just sits there and works, exactly as it did a decade and a half ago. That's the problem. The world around it moved, and it didn't.

### "It just works" is the trap

If you've inherited an ASP.NET WebForms or MVC app of a certain age, you've met `SqlMembershipProvider`. You ran `aspnet_regsql`, you got your `aspnet_Users` and `aspnet_Membership` tables, and login worked. It was the sensible, by-the-book choice in 2005, and Microsoft shipped it as the default for years.

Nobody rewrites the auth system that works. There's no ticket for "our login still logs people in." So it survives migration after migration, framework upgrade after framework upgrade, and keeps holding the one asset you most need to protect: everybody's password.

The reason to care isn't that it's buggy. It's that "secure enough" is not a fixed bar. It moved, and a design frozen in 2005 got left on the wrong side of it.

### What it actually does to your password

Let's not hand-wave. Here's the real hashing path, straight from Microsoft's own [reference source for `SqlMembershipProvider`](https://github.com/microsoft/referencesource/blob/main/System.Web/Security/SQLMembershipProvider.cs) (`EncodePassword`). For the default `Hashed` format with a non-keyed algorithm, it comes down to this:

```csharp
byte[] bAll = new byte[bSalt.Length + bIn.Length];
Buffer.BlockCopy(bSalt, 0, bAll, 0, bSalt.Length);
Buffer.BlockCopy(bIn,   0, bAll, bSalt.Length, bIn.Length);
bRet = hm.ComputeHash(bAll);   // hm is SHA1 by default
```

That's the whole thing. The stored password is:

```
SHA1( salt + password )
```

A single pass. Let me be scrupulously fair about the parts it gets *right*, because they matter:

- **The salt is good.** It's 16 bytes from a cryptographically secure RNG, unique per user, stored alongside the hash. That completely defeats rainbow tables and precomputed-hash attacks — which, in 2005, were the attack everyone worried about.
- **It's genuinely one-way.** With the default `Hashed` format, there's no key that turns the stored value back into the password. (The `Encrypted` format is a different, worse story — more on that below.)

So why is this a problem? Because salting solved the *old* problem. The salt stops an attacker from reusing one giant precomputed table against everyone. It does nothing to stop them from guessing each password individually, and guessing is now absurdly cheap.

SHA1 was designed to be *fast*. That's a virtue for checksums and a catastrophe for passwords. There is no work factor here — no deliberate slowness, no iteration count, no knob to make each guess expensive. One hash in, one answer out, as fast as the silicon allows.

> A quick note on a thing people get wrong: this is **not** about SHA1 being "broken." You've seen the headlines about SHA1 collisions. Those are irrelevant here. The problem isn't collisions, it's *speed*. Even if you swapped in SHA256 (which the `Framework40` compatibility mode effectively does, via HMACSHA256) you'd still have a single fast pass with no work factor. A faster-but-still-single hash doesn't save you.

### Then versus now

In 2005, the realistic threat was: someone steals your database, and they have a big lookup table of common-password hashes. Salting killed that. Job done, by the standards of the day.

Today, the realistic threat is: someone steals your database, points commodity GPUs at it, and tries billions of candidate passwords per second against each salted hash. Salting does nothing against this, because they're attacking one password at a time anyway, and each attempt is just one cheap SHA1.

The entire modern defense against this is the thing the provider doesn't have: a **work factor**. Deliberately slow, tunable hashing (PBKDF2, bcrypt, scrypt, Argon2) that makes each guess cost real time, and that you can crank up as hardware gets faster. [OWASP's current guidance](https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html) is blunt about it: "fast hashing algorithms such as SHA-256 are not suitable for password storage."

### Measuring the gap

Hand-waving about "fast" and "slow" is unsatisfying, so here are numbers. I measured how many password guesses a single CPU core can push through each scheme — the legacy provider's transform, versus ASP.NET Core Identity's modern default (`PasswordHasher`, which uses PBKDF2 at 100,000 iterations), versus OWASP's current PBKDF2 recommendation. Higher means *cheaper for an attacker*:

| Scheme | guesses/sec/core | relative ease |
|---|---:|---:|
| Legacy salted-SHA1 (one pass) | ~1,544,000 | baseline |
| ASP.NET Core Identity default (PBKDF2 100k) | ~55 | **~28,000× harder** |
| PBKDF2-HMAC-SHA256 600,000 (OWASP) | ~9 | **~172,000× harder** |

Caveats, because they matter: this is one CPU core, and the absolute numbers depend entirely on hardware. The **ratio** is the point, and the ratio is a property of the design, not my laptop. And it's actually generous to the old provider — a real attacker uses GPUs or ASICs, which send the legacy row into the *billions* per second while barely moving the PBKDF2 rows. The real-world gap is wider than this table, not narrower.

Translated: a password that would take a modern setup years to grind out of an Identity hash can fall out of a legacy Membership hash in a coffee break.

I put the whole thing in a [reproducible repo (link TBD)] — a tiny .NET Framework 4.8 app that seeds *synthetic* throwaway accounts through the genuine `SqlMembershipProvider` and dumps what it stores, plus a cross-platform benchmark that produces the table above. It runs on a GitHub Actions Windows runner so you can see it against the real provider, not a lookalike. No real data, no cracking of anything — just a measurement of how weak the design is.

### Two more places the years show

The hashing is the headline, but the era shows in other ways too.

**The `machineKey` footgun.** If an app was configured with `passwordFormat="Encrypted"` instead of `Hashed`, passwords are stored with *reversible* encryption keyed on the application's `machineKey`. That means a leaked `machineKey` — say, a `web.config` that found its way into source control — doesn't just let an attacker forge auth cookies. It lets them decrypt every stored password back to plaintext. Microsoft's own docs say to avoid `Clear` and `Encrypted` and only use `Hashed`, but "the docs said not to" is cold comfort when the config's already out there.

**The defenses that were never there.** The provider predates a lot of what we now consider table stakes. There's no multi-factor support. There's no check against known-breached passwords. There's no concept of rehashing a password to a stronger scheme when the user next logs in — the mechanism that makes modern upgrades painless simply doesn't exist here. Even the account lockout is a blunt instrument: tuned loose it's useless, tuned tight it hands an attacker an easy way to lock your real users out of their own accounts.

None of these are *bugs*. They're absences — the shape of a security model from before these things were expected. That's what decay looks like in software: not rot, just standing still while the ground moves.

> #### For the person who signs off on the roadmap
>
> If you're a developer forwarding this upward, here's the version without the code:
>
> - Our user passwords are stored with a method from ~2005. It was fine then. It is well below current baselines (OWASP, NIST) now.
> - If our user database is ever exposed — and databases do get exposed — those passwords can be turned back into real, usable passwords quickly and cheaply. Not "theoretically." Quickly and cheaply.
> - Most people reuse passwords. So our breach wouldn't just be our problem; it would hand attackers the keys to our users' email, banking, and everything else. That's the reputational and legal tail that outlives the incident.
> - The authentication stack is also a dead end on modern .NET: this provider doesn't exist in .NET Core / .NET 5+, so it quietly anchors us to an older platform.
>
> The fix is well-understood and doesn't require a big-bang rewrite or forcing every user to reset their password. It needs to be scheduled, not feared.

### I'm not pointing fingers — I shipped this too

I want to be honest about where I'm standing. I built systems on exactly this provider, back when it was the obvious, responsible choice. I almost certainly have code running somewhere right now — a system I handed off years ago, quietly authenticating people against salted SHA1 — that nobody has touched since and nobody is going to think about until something goes wrong.

That's not a confession, it's the whole point. This isn't about careless developers. It's about good decisions that aged badly while everyone's attention was elsewhere. The provider didn't fail you. Time did.

### What's next

I've deliberately kept this to the *problem*. The good news is that the fix is better than most people expect: you can move off the legacy provider gradually, upgrading each user's stored password to a modern hash the next time they log in, with no mass reset and no flag day. That's its own post, and it's the one I'm looking forward to writing.

For now, the ask is small: go find out what `passwordFormat` your old apps are using, and whether `aspnet_Membership` is still the thing standing between your users and an attacker. If it is, you don't have an emergency. You have something better — a known problem with a known fix, and the chance to deal with it on your schedule instead of someone else's.
