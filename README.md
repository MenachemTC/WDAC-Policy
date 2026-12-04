# Techloq Intune App Control policy builder 1.3.0

Builds an App Control for Business (WDAC) policy that denies the exact tested `tpd.sys` by hash, in **Audit** and **Enforced** versions, ready to import into Intune.

Tested `tpd.sys` SHA256: `94FB7DAD9A73FE9312C388D1F2207C05A2EC4BB0FF48CA1F6BA4CB681AB27275`

## Why the driver file has to be uploaded

WDAC hash rules use the file's *Authenticode* hashes (SHA1 + SHA256 of the signed image), which are different from the plain SHA256 above. `New-CIPolicyRule` computes them from the real file, so the GitHub runner needs a copy of `tpd.sys`. The plain SHA256 is only a safety check that it is the exact build you tested.

> **Make this repository private before uploading `tpd.sys`.** It is a third-party binary; in a public repo anyone can download it.

## Build in GitHub (recommended)

1. On the Techloq PC, double-click `Export-Driver-For-GitHub.cmd`. It copies the driver to `input\tpd.sys` and checks the hash.
2. On github.com: **Add file > Upload files**, drag the whole **`input` folder** (not just the file) onto the page so it lands at `input/tpd.sys`, and commit to `main`.
3. The **Build App Control policy** workflow starts automatically (or run it from **Actions > Build App Control policy > Run workflow**). It has two jobs:
   - **Validate** - parse-checks the scripts and does a self-test build against Windows' own `null.sys`, so you can see the pipeline works even before uploading.
   - **Build** - builds the real policy from `input/tpd.sys`.
4. Open the finished run and download the **`Techloq-AppControl-Policy-run<N>`** artifact (`Audit\`, `Enforced\`, `DEPLOY.txt`).

Every XML is checked before it is published: correct PolicyID and version, the deny rule is wired into the **kernel-mode** scenario (the one that governs drivers), Audit mode on/off as expected, and the XML validates against Windows' `cipolicy.xsd`.

## Build locally

Double-click `Build.cmd` (no admin needed; needs the ConfigCI module - if missing, run `Repair-ConfigCI.cmd` or use GitHub).

## Deploy

1. Create **one** Intune App Control for Business profile, upload `Audit\Techloq-tpd-Audit.xml`, assign to a one-device pilot group. Check for 3076 (audit) events for `tpd.sys`.
2. To enforce, **edit that same profile** and replace the XML with `Enforced\Techloq-tpd-Enforced.xml`.
3. After reboot, verify 3077 (block) events and that `tpd` is not running (`sc.exe query tpd`).

Why the same profile: both XMLs share PolicyID `{7F4B188C-A522-46B9-93B9-FDCC43EC4B67}`, and Windows keys App Control policies by that ID. Two separate Intune profiles with the same ID would compete for one slot, and unassigning one could remove the policy the other just installed. (Reasoned from how the ApplicationControl CSP keys policies by ID; not lab-tested here.) The Enforced version number is always higher than Audit, so the swap is an upgrade.

## Rollback

Unassign or delete the Intune policy, then **reboot**. Removing a base policy only takes full effect after a restart.

## If Techloq updates tpd.sys

The build refuses any file whose SHA256 doesn't match the tested one. After re-testing a new version, upload it and run the workflow manually with the new hash in **expected_sha256**.
