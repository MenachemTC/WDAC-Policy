# Techloq Intune App Control policy builder 1.0.3

Double-click `Build.cmd`. If the window is not elevated, the launcher automatically displays a Windows UAC prompt and relaunches itself as Administrator.

The builder requires the tested `tpd.sys` hash:
`94FB7DAD9A73FE9312C388D1F2207C05A2EC4BB0FF48CA1F6BA4CB681AB27275`

It creates Audit and Enforced XML policies plus compiled CIP files under `Output`. Import Audit into a one-device Intune App Control for Business pilot first. After validating expected 3076 evidence, update to Enforced and verify 3077 plus `tpd` stopped/absent after reboot.


Version 1.0.2 fixes Windows PowerShell parameter binding by resolving the script directory after parameter binding and also passing the Output path explicitly from Build.cmd.


## If Build.cmd says ConfigCI is missing

Run `Repair-ConfigCI.cmd`, approve UAC, and follow its status. The repair checks for the inbox ConfigCI module and attempts to enable the Windows `Microsoft-Windows-DeviceGuard-Tools` optional feature when the feature exists. Restart if Windows reports that a restart is required, then run `Build.cmd` again.

Do not run `Install-Module ConfigCI`; this is an inbox Windows component, not a PowerShell Gallery module.
