# Techloq Intune App Control policy builder 1.1.0

Builds an App Control for Business (WDAC) policy that denies the exact tested `tpd.sys` by hash, in **Audit** and **Enforced** versions, ready to import into Intune.

Tested `tpd.sys` SHA256: `94FB7DAD9A73FE9312C388D1F2207C05A2EC4BB0FF48CA1F6BA4CB681AB27275`

## Why the driver file has to be uploaded

WDAC hash rules use the file's *Authenticode* hashes (SHA1 + SHA256 of the signed image), which are different from the plain SHA256 above. `New-CIPolicyRule` computes them from the real file, so the GitHub runner needs a copy of `tpd.sys`. The plain SHA256 is only a safety check that it is the exact build you tested.

> **Make this repository private before uploading `tpd.sys`.** It is a third-party binary; in a public repo anyone can download it.

## Build in GitHub (recommended)

1. On the Techloq PC, double-click `Export-Driver-For-GitHub.cmd`. It copies the driver to `input\tpd.sys` and checks the hash.
2. On github.com: **Add file > Upload files**, drag the whole **`input` folder** (not just the file) onto the page so it lands at `input/tpd.sys`, and commit to `main`.
3. The **Build App Control policy** workflow starts automatically (or run it from **Actions > Build App Control policy > Run workflow**).
4. Open the finished run and download the **Techloq-AppControl-Policy** artifact (zip with `Audit\` and `Enforced\`).

## Build locally

Double-click `Build.cmd` (needs the ConfigCI module; if missing, run `Repair-ConfigCI.cmd` or use GitHub).

## Deploy

Import `Audit\Techloq-tpd-Audit.xml` into a one-device Intune App Control for Business pilot first. After validating expected 3076 events, switch to `Enforced\Techloq-tpd-Enforced.xml` and verify 3077 events plus `tpd` stopped/absent after reboot. Both versions share PolicyID `{7F4B188C-A522-46B9-93B9-FDCC43EC4B67}`.
