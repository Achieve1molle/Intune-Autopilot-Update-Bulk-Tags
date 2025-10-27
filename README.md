# Autopilot Group Tag Updater

Bulk add or update **Windows Autopilot Group Tags** in Microsoft Intune using PowerShell.

## Features
- Runs in PowerShell 5.1 and 7+
- Auto-installs required modules (Microsoft.Graph, WindowsAutopilotIntune)
- Ensures TLS 1.2, NuGet provider, and PowerShell Gallery trust
- Connects to Microsoft Graph with required scopes
- Validates CSV headers and updates Group Tags
- Provides clear logging and transcript

## Prerequisites
- Windows PowerShell 5.1 or PowerShell 7+
- Internet access to PowerShell Gallery
- Microsoft Graph permissions for Intune device management
- CSV file with headers: `Serial,GroupTag`

## CSV Format

Serial,GroupTag
HE6LE7HO,Sales
CC3UDS1B,IT
YA03LDB7,Finance
```

## Usage
powershell
# Run the script with CSV path
.\AutopilotGroupTags.ps1 -CsvFile "C:\Staging\tags.csv"

# Or let the script prompt for file
.\AutopilotGroupTags.ps1


### Parameters
-CsvFile`: Full path to CSV file
-LogPath`: Optional transcript log path
-InstallScope`: Module install scope (AllUsers or CurrentUser)

## Required Graph Scopes
- Device.ReadWrite.All
- DeviceManagementServiceConfig.ReadWrite.All
- DeviceManagementManagedDevices.ReadWrite.All
- Group.ReadWrite.All
- GroupMember.ReadWrite.All

## Troubleshooting
- **Module install fails**: Ensure PSGallery is trusted and NuGet provider installed
- **Proxy issues**: Configure proxy credentials using `[System.Net.WebRequest]::DefaultWebProxy.Credentials`
- **Device not found**: Verify device exists in Autopilot and serial matches

## Repository Structure

.
├─ AutopilotGroupTags.ps1
├─ README.md
├─ docs/
│  └─ Autopilot_GroupTag_Update_SOP.docx
├─ samples/
│  └─ tags.sample.csv
└─ LICENSE
```

## Contributing
Issues and PRs welcome. Include PowerShell version and transcript snippets.

## License
MIT License
