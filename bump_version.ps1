# bump_version.ps1 - Increments the build number (versionCode) in pubspec.yaml
# Usage: .\bump_version.ps1
# Then build: flutter build appbundle --release --dart-define-from-file=env/dev.json

$pubspec = "D:\Lee_shop\pubspec.yaml"
$content = Get-Content $pubspec -Raw

if ($content -match 'version:\s*(\d+)\.(\d+)\.(\d+)\+(\d+)') {
    $major = [int]$Matches[1]
    $minor = [int]$Matches[2]
    $patch = [int]$Matches[3]
    $build = [int]$Matches[4]
    $newBuild = $build + 1
    $newVersion = "$major.$minor.$patch+$newBuild"
    $content = $content -replace 'version:\s*\d+\.\d+\.\d+\+\d+', "version: $newVersion"
    Set-Content $pubspec $content -NoNewline
    Write-Host "Version bumped: $major.$minor.$patch+$build -> $major.$minor.$patch+$newBuild" -ForegroundColor Green
    Write-Host "versionCode: $newBuild" -ForegroundColor Yellow
} else {
    Write-Host "ERROR: Could not find version in pubspec.yaml" -ForegroundColor Red
    exit 1
}
