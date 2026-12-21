param(
    [Parameter(Mandatory)]
    [string] $OutputDirectory
)

if (-not $IsMacOS) { throw 'Building a device IPA requires Xcode on macOS.' }
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

function Get-BundleValue {
    param([string] $Bundle, [string] $Key)
    & /usr/libexec/PlistBuddy -c "Print :$Key" (Join-Path $Bundle 'Info.plist')
}

function Confirm-DeviceExecutable {
    param([string] $Bundle, [string] $Platform)
    $executable = Join-Path $Bundle (Get-BundleValue $Bundle 'CFBundleExecutable')
    $architectures = ((& xcrun lipo -archs $executable) -split '\s+') | Where-Object { $_ }
    if (-not $architectures) { throw "No architectures found in $executable" }
    foreach ($architecture in $architectures) {
        $metadata = (& xcrun vtool -arch $architecture -show-build $executable) -join "`n"
        if ($architecture -notlike 'arm*' -or $metadata -notmatch "(?m)^\s*platform\s+$Platform\s*$") {
            throw "Expected $Platform device code in $executable ($architecture)."
        }
    }
    Write-Host "$(Split-Path -Leaf $Bundle) $Platform $($architectures -join ', ')"
}

$project = Join-Path (Split-Path -Parent $PSScriptRoot) 'WeatherWear.xcodeproj'
$work = Join-Path ([IO.Path]::GetTempPath()) "weatherwear-ipa-$([Guid]::NewGuid())"
$derived = Join-Path $work 'DerivedData'
$payload = Join-Path $work 'Payload'
New-Item -Path $payload -ItemType Directory -Force | Out-Null
try {
    & xcodebuild -project $project -scheme WeatherWear -configuration Release `
        -destination 'generic/platform=iOS' -derivedDataPath $derived `
        CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO -quiet build

    $phone = Join-Path $payload 'WeatherWear.app'
    & /usr/bin/ditto (Join-Path $derived 'Build/Products/Release-iphoneos/WeatherWear.app') $phone
    $watch = Join-Path $phone 'Watch/WeatherWearWatch.app'
    $phoneWidget = Join-Path $phone 'PlugIns/WeatherWearPhoneWidget.appex'
    $widget = Join-Path $watch 'PlugIns/WeatherWearWidget.appex'

    Confirm-DeviceExecutable $phone 'IOS'
    Confirm-DeviceExecutable $phoneWidget 'IOS'
    Confirm-DeviceExecutable $watch 'WATCHOS'
    Confirm-DeviceExecutable $widget 'WATCHOS'

    $phoneID = Get-BundleValue $phone 'CFBundleIdentifier'
    if ((Get-BundleValue $phoneWidget 'CFBundleIdentifier') -ne "$phoneID.phonewidget" -or
        (Get-BundleValue $watch 'WKCompanionAppBundleIdentifier') -ne $phoneID -or
        (Get-BundleValue $watch 'CFBundleIdentifier') -ne "$phoneID.watchkitapp" -or
        (Get-BundleValue $widget 'CFBundleIdentifier') -ne "$phoneID.watchkitapp.widget") {
        throw 'The embedded Watch app and widget identifiers must follow the host app identifier.'
    }
    $group = Get-BundleValue $watch 'WeatherWearSharedGroup'
    if ($group -ne "group.$phoneID" -or (Get-BundleValue $widget 'WeatherWearSharedGroup') -ne $group) {
        throw 'The Watch app and widget must declare the same App Group.'
    }
    $buildNumber = Get-BundleValue $phone 'CFBundleVersion'
    if ((Get-BundleValue $phone 'WeatherWearSharedGroup') -ne $group -or
        (Get-BundleValue $phoneWidget 'WeatherWearSharedGroup') -ne $group) {
        throw 'The iPhone app and widget must declare the same App Group.'
    }
    foreach ($bundle in $phone,$phoneWidget,$watch,$widget) {
        if ((Get-BundleValue $bundle 'CFBundleVersion') -ne $buildNumber -or
            (Test-Path -LiteralPath (Join-Path $bundle 'embedded.mobileprovision'))) {
            throw "Inconsistent build number or unexpected provisioning profile in $bundle."
        }
    }

    $archive = Join-Path $work 'WeatherWear-WatchBridge.ipa'
    & /usr/bin/ditto -c -k --norsrc --keepParent $payload $archive
    & /usr/bin/unzip -tq $archive
    New-Item -Path $OutputDirectory -ItemType Directory -Force | Out-Null
    Copy-Item -LiteralPath $archive -Destination $OutputDirectory
    Write-Host "Packaged WeatherWear-WatchBridge.ipa ($(Get-BundleValue $phone 'CFBundleShortVersionString') build $buildNumber)."
} finally {
    Remove-Item -LiteralPath $work -Recurse -Force
}
