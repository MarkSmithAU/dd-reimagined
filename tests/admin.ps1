# Helpers for the suites that attach virtual disks, dot-sourced after their
# param() block:
#   . (Join-Path $PSScriptRoot 'admin.ps1')
#   Enter-Admin $PSCommandPath $PSBoundParameters     # relaunches elevated if need be
#   $autoplay = Suspend-AutoPlay
#   try { ... } finally { ...; Resume-AutoPlay $autoplay }

function Test-Admin {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Not elevated: runs the script again elevated (one UAC prompt), shows its
# output here as it comes, and exits with its exit code.  Elevated: returns.
# The elevated copy cannot write to this console, so it writes to a file
# that is read back as it grows.
function Enter-Admin([string]$script, [hashtable]$params) {
    if (Test-Admin) { return }
    function Quote([string]$s) { "'" + ($s -replace "'", "''") + "'" }
    $log = Join-Path ([IO.Path]::GetTempPath()) ("dd-elevated-" + [Guid]::NewGuid() + '.log')
    $argText = foreach ($k in $params.Keys) {
        $v = $params[$k]
        if ($v -is [Management.Automation.SwitchParameter]) { if ($v.IsPresent) { "-$k" } }
        else { "-$k $(Quote "$v")" }
    }
    $cmd = "Set-Location $(Quote (Get-Location).Path); `$global:LASTEXITCODE = 0; " +
           "try { & $(Quote $script) $($argText -join ' ') *> $(Quote $log) } " +
           "catch { `"$`_`" | Out-File -Append $(Quote $log); exit 1 }; exit `$LASTEXITCODE"
    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
    Write-Host "$(Split-Path -Leaf $script) needs an elevated prompt: asking Windows for one (UAC)"
    try {
        $p = Start-Process powershell -Verb RunAs -WindowStyle Hidden -PassThru `
                -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', $enc
    } catch {
        Write-Host "not elevated, so not run: $($_.Exception.Message)" -ForegroundColor Red
        exit 1
    }
    $null = $p.Handle       # keeps the exit code once it ends
    $rd = $null; $buf = ''
    try {
        do {
            $done = $p.HasExited
            if (-not $rd -and (Test-Path $log)) {
                $fs = [IO.File]::Open($log, 'Open', 'Read', 'ReadWrite, Delete')
                $rd = New-Object IO.StreamReader($fs, $true)
            }
            if ($rd) {
                $buf += $rd.ReadToEnd()
                $i = $buf.LastIndexOf("`n")
                if ($i -ge 0) {
                    $buf.Substring(0, $i).TrimEnd("`r") -split "`r?`n" | ForEach-Object { Write-Host $_ }
                    $buf = $buf.Substring($i + 1)
                }
            }
            if (-not $done) { Start-Sleep -Milliseconds 200 }
        } while (-not $done)
        if ($buf) { Write-Host $buf }
    } finally {
        if ($rd) { $rd.Dispose() }
        Remove-Item $log -ErrorAction SilentlyContinue
    }
    exit $p.ExitCode
}

# Windows' Shell Hardware Detection service offers to format every new
# volume it does not recognise, and the suites make many.  It is stopped
# while they run; Resume-AutoPlay starts it again only if this stopped it,
# so nested suites (run-all) leave it to the outermost.
function Suspend-AutoPlay {
    $s = Get-Service ShellHWDetection -ErrorAction SilentlyContinue
    if (-not $s -or $s.Status -ne 'Running') { return $false }
    Stop-Service ShellHWDetection -Force -ErrorAction SilentlyContinue
    return $true
}

function Resume-AutoPlay([bool]$stopped) {
    if ($stopped) { Start-Service ShellHWDetection -ErrorAction SilentlyContinue }
}
