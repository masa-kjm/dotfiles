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

    $query = '^' + [regex]::Escape($Package) + '$'
    $results = @(& $scoop.Source list $query 6>&1)
    # Scoop list exits 1 when the entire inventory is empty.
    if ($LASTEXITCODE -eq 1 -and $results.Count -eq 1 -and
        $results[0] -is [System.Management.Automation.InformationRecord] -and
        $results[0].ToString() -eq "WARN  There aren't any apps installed.") {
        exit 1
    }
    if ($LASTEXITCODE -ne 0) {
        throw "Scoop list failed with exit code $LASTEXITCODE."
    }

    $installed = @($results | Where-Object { $_ -isnot [System.Management.Automation.InformationRecord] })
    foreach ($app in $installed) {
        if ($app.Name -ne $Package -or -not $app.PSObject.Properties['Info']) {
            throw "Scoop list returned an unexpected result for '$Package'."
        }
    }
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
