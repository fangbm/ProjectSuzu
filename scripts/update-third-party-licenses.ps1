param([switch]$Offline)

$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent $PSScriptRoot
$configPath = [IO.Path]::GetTempFileName()

Push-Location $repo
try {
    $metadataJson = cargo metadata --no-deps --format-version 1 --locked
    if ($LASTEXITCODE -ne 0) {
        throw "Could not read Cargo workspace metadata."
    }
    $metadata = $metadataJson | ConvertFrom-Json
    $licensePath = Join-Path $repo "LICENSE"
    $expression = (Get-Content -LiteralPath $licensePath -TotalCount 2)[1].Replace("SPDX-License-Identifier: ", "")
    $accepted = ConvertTo-Json -InputObject ($expression -split " OR ") -Compress
    $checksum = (Get-FileHash -LiteralPath $licensePath -Algorithm SHA256).Hash.ToLowerInvariant()

    # cargo-about needs a clarification for the workspace's custom license.
    # Keep this scoped to packages that use the shared LICENSE.
    $config = @(Get-Content -LiteralPath "about.toml" -Raw)
    foreach ($package in $metadata.packages) {
        $manifestDir = Split-Path -Parent $package.manifest_path
        if ($package.license_file -and
            [IO.Path]::GetFullPath([IO.Path]::Combine($manifestDir, $package.license_file)) -eq $licensePath) {
            $name = $package.name
            $path = $package.license_file.Replace("\", "/")
            $config += @"

[$name]
accepted = $accepted
[$name.clarify]
license = "$expression"
[[$name.clarify.files]]
path = "$path"
checksum = "$checksum"
"@
        }
    }
    [IO.File]::WriteAllText($configPath, ($config -join "`n") + "`n")

    $aboutArgs = @("generate", "about-markdown.hbs", "--config", $configPath,
        "--workspace", "--locked", "--fail", "-o", "THIRD_PARTY_LICENSES.md")
    if ($Offline) {
        $aboutArgs += "--offline"
    }
    cargo about @aboutArgs
    if ($LASTEXITCODE -ne 0) {
        throw "Could not generate the third-party license notices."
    }
}
finally {
    Pop-Location
    Remove-Item -LiteralPath $configPath
}
