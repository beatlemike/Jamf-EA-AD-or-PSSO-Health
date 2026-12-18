<img src="AD%20PSSO%20Health%20EA%20Icon.png" alt="AD PSSO Health EA" width="128">

# AD or PSSO Health Extension Attribute
![platform][platform-jamf-shield] ![language][language-zshell-shield]

A **Jamf Pro** Extension Attribute written in zsh that returns the **Active Directory bind health or Platform SSO status** for a Mac. For PSSO devices it also reports the registered **username**, **login type**, and **token status**. Useful for building Smart Groups targeting computers with broken trust, unregistered PSSO devices, or expired PSSO tokens.

---

## Script Overview

| Script | AD Bind Check | Connectivity Check | Trust Validation | PSSO Detection | PSSO User Details | Login Window Cache | Jamf EA Output |
|--------|--------------|-------------------|-----------------|----------------|-------------------|--------------------|----------------|
| [AD or PSSO Health EA](AD%20or%20PSSO%20Health%20EA.zsh) | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |

---

## What It Does

- Checks if the Mac is bound to Active Directory via `dsconfigad`
- If bound, verifies AD connectivity via DNS resolution and LDAP port reachability
- Validates machine trust using **Directory Services membership** and **Kerberos authentication**
- If not bound, checks for **Platform SSO** registration via `app-sso`, run as the logged-in user
- Reports the PSSO **username**, **login type** (Password Sync or Secure Enclave), and **token status** (last refresh or expiration date in local time)
- Caches PSSO user details while a user is logged in, and reports them when the Mac is at the login window

---

## Requirements

- Run via **Jamf Pro** as an Extension Attribute
  - Data Type: **String**
  - Input Type: **Script**

---

## Example Output

The first line of the result is the status, which is what Smart Groups should match on using **like**.

| Scenario | First Line |
|----------|------------|
| AD bound, trust healthy | `Healthy` |
| AD bound, offline (DNS failure) | `Bound / Offline (DNS)` |
| AD bound, offline (LDAP unreachable) | `Bound / Offline (LDAP)` |
| AD bound, both trust checks failed | `Bound / Trust Broken` |
| PSSO registered, token valid | `PSSO Registered` |
| PSSO registered, token expired | `PSSO Registered / Token Expired` |
| Not bound, no PSSO | `Not Bound / PSSO Not Registered` |

PSSO registered Macs include detail lines below the status:

```
PSSO Registered
Username: user@example.com
Login Type: Password Sync
Token Status: Refreshed 2026-10-12 09:16:00
```

When no one is logged in, the details come from the cache and a `Cached` line is added:

```
PSSO Registered
Username: user@example.com
Login Type: Password Sync
Token Status: Refreshed 2026-10-12 09:16:00
Cached: 2026-10-13 12:05:09
```

### Token Status Values

| Value | Meaning |
|-------|---------|
| `Refreshed <date>` | Token is valid; date is the last token refresh |
| `Expired <date>` | Token is expired; date is when it expired |
| `No Tokens` | Registered, but the user has no PSSO tokens |

---

## Notes

- Uses `dsconfigad` to detect the bound domain and computer account
- LDAP reachability is checked once with a 5-second timeout
- Trust is reported as broken only when **both** `dsmemberutil` and `kinit` fail
- `kinit` uses a temporary ticket cache that is removed after the check
- `app-sso` is run once as the logged-in user, since PSSO user details and tokens are per-user
- Token dates are read from `app-sso` in UTC and displayed in the Mac's local time
- Token expiration is checked on every run, including when reporting from the cache
- Cache location: `/Library/Application Support/Jamf/ORG/PSSOStatus/psso_status.cache` (root owned, readable by all)
- The cache is only updated when a PSSO user is logged in, so local account logins don't overwrite it
- If no one is logged in and there is no cache, only `PSSO Registered` is reported

<!-- LINKS AND IMAGES -->
[platform-jamf-shield]: https://img.shields.io/badge/platform-jamf-blue
[language-zshell-shield]: https://img.shields.io/badge/language-zshell-green
