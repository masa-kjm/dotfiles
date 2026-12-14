param(
    [string] $Action
)

$ErrorActionPreference = 'Stop'

function Read-Scoopfile {
    param([string] $Json)

    $scoopfile = ConvertFrom-Json -InputObject $Json
    if ($scoopfile.buckets -isnot [array] -or $scoopfile.apps -isnot [array]) {
        throw 'Expected a Scoopfile with buckets and apps arrays.'
    }
    return $scoopfile
}

function Get-ScoopInventory {
    $LASTEXITCODE = 0
    $json = (& $scoop.Source export) -join "`n"
    if ($LASTEXITCODE -ne 0) {
        throw "Scoop export failed with exit code $LASTEXITCODE."
    }
    return Read-Scoopfile $json
}

try {
    if ($Action -notin @('observe', 'install', 'uninstall')) {
        throw 'Expected observe, install, or uninstall.'
    }

    $manifestPath = Join-Path $PSScriptRoot '../../features/scoop/files/scoop-packages.json'
    $manifestPath = (Resolve-Path -LiteralPath $manifestPath).ProviderPath
    $manifest = Read-Scoopfile (Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8)
    if ($manifest.PSObject.Properties['config'] -or $manifest.apps.Count -eq 0) {
        throw 'Expected at least one app and no Scoop configuration in the managed Scoopfile.'
    }

    $namePattern = '\A[A-Za-z0-9][A-Za-z0-9._-]*\z'
    $bucketSources = @{}
    foreach ($bucket in $manifest.buckets) {
        if ($bucket.Name -notmatch $namePattern -or $bucketSources.ContainsKey($bucket.Name) -or
            $bucket.Source -isnot [string] -or [string]::IsNullOrWhiteSpace($bucket.Source)) {
            throw 'Expected unique Scoop bucket names and nonempty sources.'
        }
        $bucketSources[$bucket.Name] = $bucket.Source
    }

    $packageNames = @{}
    foreach ($app in $manifest.apps) {
        if ($app.Name -notmatch $namePattern -or $app.Name -eq 'scoop' -or $packageNames.ContainsKey($app.Name) -or
            $app.Source -notmatch $namePattern -or -not $bucketSources.ContainsKey($app.Source) -or $app.Info) {
            throw 'Expected unique local app names, declared bucket sources, and empty Info fields.'
        }
        $packageNames[$app.Name] = $true
    }

    $scoop = Get-Command -Name scoop.ps1 -CommandType ExternalScript -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if (-not $scoop) {
        throw 'Scoop must be installed and its PowerShell shim must be on PATH.'
    }

    $LASTEXITCODE = 0
    if ($Action -eq 'install') {
        & $scoop.Source import $manifestPath
        exit $LASTEXITCODE
    }

    if ($Action -eq 'uninstall') {
        $names = @($manifest.apps | ForEach-Object { $_.Name })
        & $scoop.Source uninstall @names
        if ($LASTEXITCODE -ne 0) {
            throw "Scoop uninstall failed with exit code $LASTEXITCODE."
        }
        $remaining = @((Get-ScoopInventory).apps | Where-Object {
            $_.Name -in $names -and ($_.Info -split ', ') -notcontains 'Global install'
        })
        if ($remaining.Count -gt 0) {
            throw "Scoop did not uninstall: $($remaining.Name -join ', ')."
        }
        exit 0
    }

    $inventory = Get-ScoopInventory
    $missing = $false
    foreach ($bucket in $manifest.buckets) {
        $installed = @($inventory.buckets | Where-Object Name -eq $bucket.Name)
        if ($installed.Count -eq 0) {
            $missing = $true
        } elseif ($installed.Count -ne 1 -or
            ($installed[0].Source -replace '(?:\.git)?/?\z') -ne ($bucket.Source -replace '(?:\.git)?/?\z')) {
            [Console]::Error.WriteLine("Scoop bucket '$($bucket.Name)' has an unexpected source.")
            exit 2
        }
    }
    foreach ($app in $manifest.apps) {
        $installed = @($inventory.apps | Where-Object Name -eq $app.Name)
        if ($installed.Count -eq 0) {
            $missing = $true
        } elseif ($installed.Count -ne 1 -or $installed[0].Source -ne $app.Source -or
            ($installed[0].Info -split ', ') -contains 'Global install' -or
            ($installed[0].Info -split ', ') -contains 'Install failed') {
            [Console]::Error.WriteLine("Scoop app '$($app.Name)' has an unexpected installation.")
            exit 2
        }
    }
    if ($missing) {
        exit 1
    }
    exit 0
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 3
}
