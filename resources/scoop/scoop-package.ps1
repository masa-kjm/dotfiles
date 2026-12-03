param(
    [string] $Action,
    [string] $Package
)

$ErrorActionPreference = 'Stop'

try {
    if ($Action -notin @('observe', 'install', 'uninstall')) {
        throw 'Expected observe, install, or uninstall.'
    }
    if ($Package -notmatch '\A[A-Za-z0-9][A-Za-z0-9._-]*\z' -or $Package -eq 'scoop') {
        throw 'Expected a Scoop package name other than Scoop itself.'
    }

    $scoop = Get-Command -Name scoop.ps1 -CommandType ExternalScript -ErrorAction SilentlyContinue
    if (-not $scoop) {
        throw 'Scoop must be installed and its PowerShell shim must be on PATH.'
    }

    $LASTEXITCODE = 3
    if ($Action -ne 'observe') {
        & $scoop.Source $Action $Package
        exit $LASTEXITCODE
    }

    $export = & $scoop.Source export
    if ($LASTEXITCODE -ne 0) {
        throw "Scoop export failed with exit code $LASTEXITCODE."
    }
    $inventory = ($export -join "`n") | ConvertFrom-Json
    if ($inventory.apps -isnot [array]) {
        throw 'Scoop export did not return an app inventory.'
    }

    $installed = @($inventory.apps | Where-Object { $_.Name -eq $Package })
    if ($installed.Count -eq 0) {
        exit 1
    }
    if ($installed.Count -ne 1 -or
        ($installed[0].Info -split ', ') -contains 'Global install' -or
        ($installed[0].Info -split ', ') -contains 'Install failed') {
        [Console]::Error.WriteLine("Scoop package '$Package' has a global, ambiguous, or failed installation.")
        exit 2
    }
    if (-not $installed[0].Version) {
        throw "Scoop did not report a version for '$Package'."
    }
    exit 0
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 3
}
