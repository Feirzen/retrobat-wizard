# Repo key (3.6, 2026-12-10): downloads from the wizard's own repo carry the
# friends key, nothing else ever does, and a turned-down key falls back to the
# old way. UpdateEngine, GameLibrary, SetupPack. PowerShell 7, Linux or Windows.
param([string]$Scripts = (Join-Path $PSScriptRoot '../../drive/Program/scripts'))
$ErrorActionPreference = 'Stop'
$script:pass = 0; $script:fail = 0
function Assert($cond, [string]$name) {
    if ($cond) { $script:pass++ } else { $script:fail++; Write-Host "FAIL: $name" -ForegroundColor Red }
}
function W([string]$p, [string]$t) { $d = Split-Path -Parent $p; if (-not (Test-Path $d)) { [void](New-Item -ItemType Directory -Path $d -Force) }; [IO.File]::WriteAllText($p, $t) }
function Scramble([string]$t) { $a = $t.ToCharArray(); [array]::Reverse($a); 'rb1:' + [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes((-join $a))) }

. (Join-Path $Scripts 'UpdateEngine.ps1')
. (Join-Path $Scripts 'GameLibrary.ps1')
. (Join-Path $Scripts 'SetupPack.ps1')

$key = 'github_pat_' + ('A1b2' * 20)
$base = Join-Path ([IO.Path]::GetTempPath()) ('repokey-' + [guid]::NewGuid().ToString('N'))
$wsNew = Join-Path $base 'new/_Wizard'
$wsOld = Join-Path $base 'old/_ClaudeWorkspace'
$wsNone = Join-Path $base 'none/_Wizard'
$wsBad = Join-Path $base 'bad/_Wizard'
W (Join-Path $wsNew 'People/social/social-token.txt') ((Scramble $key) + "`n")
W (Join-Path $wsOld 'social/social-token.txt') ($key + "`n")
[void](New-Item -ItemType Directory -Path $wsNone -Force)
W (Join-Path $wsBad 'People/social/social-token.txt') "not a key`n"

# --- reading the key ---------------------------------------------------------
foreach ($f in @('Get-UpdRepoKey', 'Get-LibRepoKey', 'Get-SpRepoKey')) {
    Assert ((& $f $wsNew) -eq $key) "$f reads the scrambled key (3.2 rooms)"
    Assert ((& $f $wsOld) -eq $key) "$f reads the plain key (old layout)"
    Assert ((& $f $wsNone) -eq '') "$f: no key file means no key"
    Assert ((& $f $wsBad) -eq '') "$f: junk in the key file means no key"
    Assert ((& $f '') -eq '') "$f: no drive path means no key"
}

# --- only the wizard's own repo ----------------------------------------------
$own = @(
    'https://raw.githubusercontent.com/Feirzen/retrobat-wizard/main/latest.ini?t=1',
    'https://raw.githubusercontent.com/feirzen/RETROBAT-WIZARD/abc/drive/version.txt',
    'https://github.com/Feirzen/retrobat-wizard/releases/download/setup-pack/art.zip')
$other = @(
    'https://raw.githubusercontent.com/Feirzen/retrobat-wizard-social/main/x.json',
    'https://raw.githubusercontent.com/Feirzen/retrobat-wizard.evil/main/x',
    'https://raw.githubusercontent.com/libretro-thumbnails/Nintendo/master/Named_Boxarts/a.png',
    'https://github.com/CkauNui/ckau-book/archive/refs/heads/master.zip',
    'https://evil.example/https://raw.githubusercontent.com/Feirzen/retrobat-wizard/main/x',
    'http://raw.githubusercontent.com/Feirzen/retrobat-wizard/main/x',
    '')
foreach ($f in @('Test-UpdKeyUrl', 'Test-LibKeyUrl', 'Test-SpKeyUrl')) {
    foreach ($u in $own) { Assert (& $f $u) "$f allows $u" }
    foreach ($u in $other) { Assert (-not (& $f $u)) "$f refuses '$u'" }
}

# --- UpdateEngine: the header, and the fallback ------------------------------
# A function named Invoke-WebRequest wins over the real one, so nothing here
# touches the network.
$script:calls = New-Object System.Collections.ArrayList
$script:refuseKey = $false
function Invoke-WebRequest {
    param($Uri, $OutFile, [switch]$UseBasicParsing, $TimeoutSec, $Headers, $ErrorAction)
    $auth = $(if ($null -ne $Headers -and $Headers.ContainsKey('Authorization')) { [string]$Headers['Authorization'] } else { '' })
    [void]$script:calls.Add([pscustomobject]@{ Uri = [string]$Uri; Auth = $auth })
    if ($script:refuseKey -and $auth -ne '') {
        $resp = [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::NotFound)
        $ex = [Microsoft.PowerShell.Commands.HttpResponseException]::new('404', $resp)
        throw $ex
    }
    if ($OutFile) { [IO.File]::WriteAllText($OutFile, 'ok') }
}
$out = Join-Path $base 'out.txt'

$null = Get-UpdConfig $wsNew
Assert ($script:UpdKey -eq $key) 'Get-UpdConfig loads the key for the engine'
$script:calls.Clear()
Invoke-UpdFetch 'https://raw.githubusercontent.com/Feirzen/retrobat-wizard/main/latest.ini?t=1' $out
Assert ($script:calls.Count -eq 1 -and $script:calls[0].Auth -eq ('token ' + $key)) 'own repo: one call, with the key'
$script:calls.Clear()
Invoke-UpdFetch 'https://raw.githubusercontent.com/Someone/else/main/file.txt' $out
Assert ($script:calls.Count -eq 1 -and $script:calls[0].Auth -eq '') 'another repo: no key sent'

$script:refuseKey = $true; $script:calls.Clear()
Invoke-UpdFetch 'https://raw.githubusercontent.com/Feirzen/retrobat-wizard/main/latest.ini?t=2' $out
Assert ($script:calls.Count -eq 2) 'key turned down: tried twice'
Assert ($script:calls[0].Auth -ne '' -and $script:calls[1].Auth -eq '') 'key turned down: second try has no key'
Assert ((Test-Path $out) -and ([IO.File]::ReadAllText($out) -eq 'ok')) 'key turned down: the file still arrives'
$script:refuseKey = $false

$null = Get-UpdConfig $wsNone
Assert ($script:UpdKey -eq '') 'no key on the drive: the engine has none'
$script:calls.Clear()
Invoke-UpdFetch 'https://raw.githubusercontent.com/Feirzen/retrobat-wizard/main/latest.ini?t=3' $out
Assert ($script:calls.Count -eq 1 -and $script:calls[0].Auth -eq '') 'no key: exactly as before 3.6'

# --- GameLibrary: Invoke-LibFetch ---------------------------------------------
$script:libCalls = New-Object System.Collections.ArrayList
$script:libRefuse = $false
function Save-LibStream([string]$Url, [string]$OutFile, $Headers = $null, $Progress = $null) {
    $auth = $(if ($null -ne $Headers -and $Headers.ContainsKey('Authorization')) { [string]$Headers['Authorization'] } else { '' })
    [void]$script:libCalls.Add([pscustomobject]@{ Url = $Url; Auth = $auth })
    if ($script:libRefuse -and $auth -ne '') { throw 'The remote server returned an error: (404) Not Found.' }
    [IO.File]::WriteAllText($OutFile, 'lib')
}
$script:relCalls = New-Object System.Collections.ArrayList
function Get-LibReleaseFile([string]$Key, [string]$Repo, [string]$Tag, [string]$Name, [string]$OutFile, $Progress = $null) {
    [void]$script:relCalls.Add([pscustomobject]@{ Key = $Key; Repo = $Repo; Tag = $Tag; Name = $Name })
    if ($script:libRefuse) { throw 'release not found' }
    [IO.File]::WriteAllText($OutFile, 'rel')
}

$script:libCalls.Clear()
Invoke-LibFetch 'https://raw.githubusercontent.com/Feirzen/retrobat-wizard/main/library/library.json?t=1' $out $wsNew
Assert ($script:libCalls.Count -eq 1 -and $script:libCalls[0].Auth -eq ('token ' + $key)) 'library list: with the key'
$script:libCalls.Clear()
Invoke-LibFetch 'https://raw.githubusercontent.com/Feirzen/retrobat-wizard/main/library/library.json?t=1' $out $wsNone
Assert ($script:libCalls.Count -eq 1 -and $script:libCalls[0].Auth -eq '') 'library list, no key: as before'
$script:libCalls.Clear()
Invoke-LibFetch 'https://raw.githubusercontent.com/libretro-thumbnails/Nintendo/master/a.png' $out $wsNew
Assert ($script:libCalls.Count -eq 1 -and $script:libCalls[0].Auth -eq '') 'other repo: never the key'
$script:libCalls.Clear(); $script:relCalls.Clear()
Invoke-LibFetch 'https://github.com/Feirzen/retrobat-wizard/releases/download/library/Some%20Game.zip' $out $wsNew
Assert ($script:relCalls.Count -eq 1 -and $script:relCalls[0].Name -eq 'Some Game.zip' -and $script:relCalls[0].Tag -eq 'library' -and $script:relCalls[0].Repo -eq 'Feirzen/retrobat-wizard') 'release file: through the API, name decoded'
Assert ($script:libCalls.Count -eq 0 -and [IO.File]::ReadAllText($out) -eq 'rel') 'release file: no plain download needed'

$script:libRefuse = $true; $script:libCalls.Clear(); $script:relCalls.Clear()
Invoke-LibFetch 'https://github.com/Feirzen/retrobat-wizard/releases/download/library/Game.zip' $out $wsNew
Assert ($script:relCalls.Count -eq 1 -and $script:libCalls.Count -eq 1 -and $script:libCalls[0].Auth -eq '') 'release refused: plain link, no key'
$script:libCalls.Clear()
Invoke-LibFetch 'https://raw.githubusercontent.com/Feirzen/retrobat-wizard/main/library/art/a.png' $out $wsNew
Assert ($script:libCalls.Count -eq 2 -and $script:libCalls[1].Auth -eq '' -and [IO.File]::ReadAllText($out) -eq 'lib') 'raw refused: plain retry arrives'
$script:libRefuse = $false

# --- SetupPack: Save-SpFile ----------------------------------------------------
$script:spCalls = New-Object System.Collections.ArrayList
$script:spRefuse = $false
function Save-SpStream([string]$Url, [string]$OutFile, $OnBytes = $null, $Headers = $null) {
    $auth = $(if ($null -ne $Headers -and $Headers.ContainsKey('Authorization')) { [string]$Headers['Authorization'] } else { '' })
    [void]$script:spCalls.Add([pscustomobject]@{ Url = $Url; Auth = $auth })
    if ($script:spRefuse -and $auth -ne '') { throw '(401) Unauthorized' }
    [IO.File]::WriteAllText($OutFile, 'sp')
}
$script:spCalls.Clear()
Save-SpFile ($script:SpPackUrl + '?t=1') $out $null $wsNew
Assert ($script:spCalls.Count -eq 1 -and $script:spCalls[0].Auth -eq ('token ' + $key)) 'pack.json: with the key'
$script:spCalls.Clear()
Save-SpFile ($script:SpPackUrl + '?t=1') $out $null $wsNone
Assert ($script:spCalls.Count -eq 1 -and $script:spCalls[0].Auth -eq '') 'pack.json, no key: as before'
$script:spCalls.Clear()
Save-SpFile ($script:SpPackUrl + '?t=1') $out
Assert ($script:spCalls.Count -eq 1 -and $script:spCalls[0].Auth -eq '') 'old callers without a drive path: as before'
$script:spRefuse = $true; $script:spCalls.Clear()
Save-SpFile ($script:SpPackUrl + '?t=1') $out $null $wsNew
Assert ($script:spCalls.Count -eq 2 -and $script:spCalls[1].Auth -eq '' -and [IO.File]::ReadAllText($out) -eq 'sp') 'pack.json refused: plain retry arrives'
$script:spRefuse = $false

# --- the key never shows up in a log -------------------------------------------
$logs = @(Get-ChildItem -LiteralPath $base -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '*.log' })
$leak = $false
foreach ($l in $logs) { if ([IO.File]::ReadAllText($l.FullName).Contains($key)) { $leak = $true } }
Assert (-not $leak) 'no log holds the key'

Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
Write-Host ("repokey: {0} passed, {1} failed" -f $script:pass, $script:fail)
if ($script:fail -gt 0) { exit 1 }
