param(
    [Parameter(Mandatory)][string]$AppPath,
    [Parameter(Mandatory)][string]$OutputDirectory
)

$ErrorActionPreference = 'Stop'
$inventory = & xcrun simctl list devices available --json
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
$iPhones = ($inventory | ConvertFrom-Json).devices.PSObject.Properties |
    Where-Object { $_.Name -like 'com.apple.CoreSimulator.SimRuntime.iOS-*' } |
    Sort-Object Name -Descending |
    ForEach-Object { $_.Value } |
    Where-Object { $_.isAvailable -and $_.name -like 'iPhone*' }
$device = $iPhones | Where-Object { $_.name -match '^iPhone \d+ Pro$' } | Select-Object -First 1
if (-not $device) { $device = $iPhones | Select-Object -First 1 }
if (-not $device) { throw 'No available iPhone simulator on the runner.' }

$deviceID = $device.udid
if ($device.state -ne 'Booted') {
    & xcrun simctl boot $deviceID
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}
& xcrun simctl bootstatus $deviceID -b
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& xcrun simctl ui $deviceID appearance dark
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& xcrun simctl install $deviceID $AppPath
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
$bundleID = & /usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' (Join-Path $AppPath 'Info.plist')
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

New-Item -Path $OutputDirectory -ItemType Directory -Force | Out-Null
foreach ($screen in 'morning','morning-dark','today','night','forecast-gap','cities','settings','empty','weather-source') {
    $appearance = if ($screen -eq 'morning') { 'light' } else { 'dark' }
    & xcrun simctl ui $deviceID appearance $appearance
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $time = if ($screen -like 'morning*') { '07:20' } elseif ($screen -eq 'night') { '20:48' } else { '12:56' }
    & xcrun simctl status_bar $deviceID override --time $time --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState discharging --batteryLevel 100
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & xcrun simctl launch --terminate-running-process $deviceID $bundleID --weatherwear-preview $screen
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    Start-Sleep -Seconds 3
    & xcrun simctl io $deviceID screenshot (Join-Path $OutputDirectory "WeatherWear-iPhone-$screen.png")
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}
