# hygiene-test.ps1 - the rules CI enforces, enforced here too, before a push.
#
# docs/BOOTSTRAP.md section 8 lists what must be true before this is mergeable: no machine paths in
# the tree, no weight bytes or binaries, nothing oversized, no credentials, PowerShell 5.1 only. The
# workflow checks those on GitHub, which means a person finds out *after* pushing. This script reads
# the rules out of .github/workflows/ci.yml itself - the same trick profile-test.ps1 plays with
# $script:ProfileNames - and runs them over `git ls-files`, so the local answer and the CI answer are
# produced from one list of patterns and cannot drift apart. If CI ever renames a variable, the
# scraping checks below fail loudly rather than quietly checking nothing.
#
# It reads only. Nothing is downloaded, nothing is written, no engine is touched, no GPU is needed.

$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path

$script:Pass = 0
$script:Fail = 0
$script:Skip = 0

function T([string]$m) { [Console]::WriteLine($m) }

function Check([string]$name, $cond, [string]$got) {
    if ($cond) { $script:Pass++; T ('PASS  ' + $name) }
    else {
        $script:Fail++
        $tail = ''
        if ($got) { $tail = '   got: ' + $got }
        T ('FAIL  ' + $name + $tail)
    }
}

function Skip([string]$name, [string]$why) {
    $script:Skip++
    T ('SKIP  ' + $name + '   (' + $why + ')')
}

function SameSet($a, $b, [string]$got) {
    $x = @($a | ForEach-Object { [string]$_ })
    $y = @($b | ForEach-Object { [string]$_ })
    $d = @(Compare-Object $x $y)
    Check ('same set: ' + $got) ($d.Count -eq 0) $(if ($d.Count) { ($d | ForEach-Object { $_.SideIndicator + ' ' + $_.InputObject }) -join ', ' } else { '' })
}

# Every rule below is lifted out of a single-quoted PowerShell string inside ci.yml. Strip any
# trailing comment first, because the comments use apostrophes ("someone's home folder") and an odd
# quote would otherwise pair with the next real one and invent a pattern.
function Quoted([string]$text) {
    $out = @()
    foreach ($line in ($text -split "`n")) {
        $body = $line
        if ($body.TrimStart().StartsWith('#')) { continue }
        $h = $body.IndexOf(' #')
        if ($h -ge 0) { $body = $body.Substring(0, $h) }
        foreach ($m in [regex]::Matches($body, "'([^']*)'")) { $out += $m.Groups[1].Value }
    }
    return , $out
}

function Assigned([string]$var, [string]$text) {
    # one line shaped like:  $badExt = '....'   (a doubled '' inside is one quote)
    $name = $var
    if ($name.StartsWith('$')) { $name = $name.Substring(1) }
    $m = [regex]::Match($text, ('(?m)^\s*' + [regex]::Escape('$' + $name) + '\s*=\s*' + "'(?<v>.*)'" + '\s*$'))
    if (-not $m.Success) { return '' }
    return $m.Groups['v'].Value.Replace("''", "'")
}

$CiPath = Join-Path $Repo '.github\workflows\ci.yml'
$GitignorePath = Join-Path $Repo '.gitignore'
$AttrsPath = Join-Path $Repo '.gitattributes'
$RunPath = Join-Path $PSScriptRoot 'run.ps1'
$InstallPath = Join-Path $Repo 'install.ps1'
$DocsPath = Join-Path $Repo 'docs\BOOTSTRAP.md'

T 'HYGIENE: what CI checks by hand, checked from the same rules'
T ''

# ---------------------------------------------------------------- 1. read CI's own rules
$Ci = ''
if (Test-Path -LiteralPath $CiPath) { $Ci = Get-Content -LiteralPath $CiPath -Raw -Encoding UTF8 }
Check 'the workflow file is where the docs say it is' ($Ci.Length -gt 500) ('bytes ' + $Ci.Length)

$patternsBlock = ''
# Stop at the line that is only a closing bracket: the patterns themselves contain brackets
# ('https?://(192\.168\.|10\.\d+\.)'), so a lazy match to the first ')' would cut one in half.
$pm = [regex]::Match($Ci, '(?s)\$patterns\s*=\s*@\((.*?)\r?\n\s*\)')
if ($pm.Success) { $patternsBlock = $pm.Groups[1].Value }
$PathPats = Quoted $patternsBlock
Check 'the machine-path rules were read out of the workflow' ($PathPats.Count -ge 4) ($PathPats.Count.ToString() + ' patterns')
$haveUsers = @($PathPats | Where-Object { $_ -match 'Users' }).Count
Check '  one of them is about a home folder' ($haveUsers -ge 1) ''
$haveLan = @($PathPats | Where-Object { $_ -match '192' }).Count
Check '  and one is about a private network address' ($haveLan -ge 1) ''

$BadExt = Assigned '$badExt' $Ci
Check 'the forbidden-extension rule was read out of the workflow' ($BadExt.Length -gt 20) $BadExt
Check '  it refuses a weight file and an executable, and allows a document' ([bool]('weights\video.safetensors' -match $BadExt) -and [bool]('tools\tela.exe' -match $BadExt) -and -not ('docs\INSTALL.md' -match $BadExt)) $BadExt

$MaxMb = 0
$mm = [regex]::Match($Ci, '\$item\.Length\s*-gt\s*(\d+)\s*MB')
if ($mm.Success) { $MaxMb = [int]$mm.Groups[1].Value }
Check 'the size limit was read out of the workflow' ($MaxMb -ge 1 -and $MaxMb -le 50) ('' + $MaxMb + ' MB')

$DataDirs = @()
$dm = [regex]::Match($Ci, "\$item\.FullName -match '\(\^\\|\|/\)\(([^)]+)\)/'")
if (-not $dm.Success) { $dm = [regex]::Match($Ci, "'\(\^\|/\)\(([^)]+)\)/'") }
if ($dm.Success) { $DataDirs = @($dm.Groups[1].Value -split '\|') }
Check 'the working-data folder names were read out of the workflow' ($DataDirs.Count -ge 7) ($DataDirs -join ', ')

$CredPat = Assigned '$pat' $Ci
Check 'the credential rule was read out of the workflow' ($CredPat.Length -gt 60) ('length ' + $CredPat.Length)

# A rule nobody proved works is decoration. Match each scraped rule against a sample built on this
# line, so neither this file nor the workflow has to hold the literal string that would trip it.
$samplePath = 'C:' + [char]92 + 'Users' + [char]92 + 'someone'
$sampleToken = 'hf_' + ('q' * 24)
$hitPath = $false
foreach ($p in $PathPats) { if ($samplePath -match $p) { $hitPath = $true } }
Check 'the scraped path rule really matches a home folder' ($PathPats.Count -ge 4 -and $hitPath) $samplePath
Check 'the scraped credential rule really matches a made-up token' ($CredPat.Length -gt 20 -and ($sampleToken -match $CredPat)) 'a 27-character token'
Check '  and finds nothing in the word it is named after' ($CredPat.Length -gt 20 -and -not ('api_key' -match $CredPat)) 'plain field name'

# ---------------------------------------------------------------- 2. run them over the tree
$tracked = @()
$listedBy = 'git ls-files'
try {
    Push-Location -LiteralPath $Repo
    $tracked = @(& git -C $Repo ls-files)
    $gitCode = $LASTEXITCODE
} catch {
    $gitCode = -1
} finally {
    Pop-Location
}
if ($gitCode -ne 0 -or @($tracked).Count -lt 1) {
    # No git here: this is a folder somebody unzipped to try on another PC, which is exactly when the
    # rules are worth running and there is nobody to push to. Same patterns, list taken off the disk -
    # minus what .gitignore keeps out of the repository anyway. One of those exclusions matters more
    # than the others: install-log.txt is full of this machine's real paths by design, and reading it
    # as source would report a machine path that is nowhere in the code.
    $listedBy = 'the folder listing'
    # The names are normalised to forward slashes below, because that is the shape git prints and the
    # shape the skip list further down is written in - so these two patterns match against that shape.
    $skipDirs = '(^|/)(\.git|models|output|spill|uploads|downloads|bin|logs)(/|$)'
    $skipFiles = '(?i)(\.log$|\.safetensors$|\.exe$|^\.env$|install-log\.txt$|models-dir\.txt$|tela-home\.txt$|profile\.txt$)'
    $tracked = @(Get-ChildItem -LiteralPath $Repo -Recurse -File -ErrorAction SilentlyContinue |
        ForEach-Object { $_.FullName.Substring($Repo.Length + 1).Replace('\', '/') } |
        Where-Object { $_ -notmatch $skipDirs -and $_ -notmatch $skipFiles })
}
Check ('the tree has a list to work through (' + $listedBy + ')') (@($tracked).Count -ge 40) ('exit ' + $gitCode + ', ' + @($tracked).Count.ToString() + ' files')

$SkipFile = '.github/workflows/ci.yml'      # defines the patterns, so it matches them by construction
$IsImage = '\.(png|jpg|jpeg|gif|webp|ico)$'
$textExt = '\.(ps1|bat|cmd|html|json|md|yml|yaml|txt|VERSION)$'

$scanned = 0
$pathHits = @()
if ($PathPats.Count -lt 1) {
    $pathHits += 'the path rules could not be read out of the workflow, so nothing was scanned'
} else {
    foreach ($f in $tracked) {
        if ($f -eq $SkipFile) { continue }
        if ($f -match $IsImage) { continue }
        if (-not ($f -match $textExt -or $f -notmatch '\.')) { continue }
        $full = Join-Path $Repo $f
        if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }
        $scanned++
        $found = Select-String -LiteralPath $full -Pattern $PathPats -List -ErrorAction SilentlyContinue
        if ($found) { $pathHits += ($f + ':' + $found.LineNumber + '  ' + $found.Line.Trim()) }
    }
}
Check 'the path scan actually looked at the tree' ($scanned -ge 40) ($scanned.ToString() + ' text files')
Check 'no machine-specific path anywhere in the tracked tree' ($pathHits.Count -eq 0) ($pathHits -join ' | ')

$offenders = @()
$oversize = @()
if (-not $BadExt) { $offenders += 'the extension rule was not scraped, so nothing was scanned' }
if ($DataDirs.Count -lt 1) { $offenders += 'the working-folder rule was not scraped, so nothing was scanned' }
foreach ($f in $tracked) {
    $full = Join-Path $Repo $f
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }
    $item = Get-Item -LiteralPath $full
    $forward = $item.FullName.Replace('\', '/')
    if ($DataDirs.Count -ge 1 -and $forward -match ('(^|/)(' + ($DataDirs -join '|') + ')/')) {
        $offenders += ('working data: ' + $f)
    } elseif ($BadExt -and $f -match $BadExt) {
        $offenders += ('binary payload: ' + $f)
    } elseif ($item.Length -gt ($MaxMb * 1MB)) {
        $oversize += ('{0} ({1:N1} MB)' -f $f, ($item.Length / 1MB))
    }
}
Check 'no weight file, engine binary or working folder is committed' ($offenders.Count -eq 0) ($offenders -join ' | ')
Check ('nothing tracked is over ' + $MaxMb + ' MB') ($oversize.Count -eq 0) ($oversize -join ' | ')

$credHits = @()
if ($CredPat.Length -lt 20) {
    $credHits += 'the credential rule was not scraped, so nothing was scanned'
} else {
    foreach ($f in $tracked) {
        if ($f -eq $SkipFile) { continue }
        if ($f -match $IsImage) { continue }
        $full = Join-Path $Repo $f
        if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }
        $found = Select-String -LiteralPath $full -Pattern $CredPat -List -ErrorAction SilentlyContinue
        if ($found) { $credHits += ($f + ':' + $found.LineNumber) }
    }
}
Check 'no credential-shaped string in the tracked tree' ($credHits.Count -eq 0) ($credHits -join ' | ')

# ---------------------------------------------------------------- 3. bytes the shells choke on
function Peek-Bytes([string]$path) {
    try { return , [System.IO.File]::ReadAllBytes($path) } catch { return $null }
}

$shipped = @('install.ps1', 'install.bat', 'install\catalog.json', 'hub\telamisu-server.ps1', 'hub\telamisu.bat')
foreach ($m in (Get-ChildItem -LiteralPath (Join-Path $Repo 'install') -Filter *.ps1 -File)) {
    $shipped += ('install\' + $m.Name)
}
foreach ($m in (Get-ChildItem -LiteralPath $PSScriptRoot -Filter *.ps1 -File)) {
    $shipped += ('install\selftest\' + $m.Name)
}
Check 'the byte rules have a real list to work through' ($shipped.Count -ge 14) ($shipped.Count.ToString() + ' files')

$badBytes = @()
$bytesKnown = $true
foreach ($rel in $shipped) {
    $full = Join-Path $Repo $rel
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }
    $bytes = Peek-Bytes $full
    if ($null -eq $bytes) { $bytesKnown = $false; break }
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        $badBytes += ($rel + ' has a byte-order mark')
    }
    $isBat = $rel.EndsWith('.bat')
    $crlf = $false
    for ($i = 0; $i -lt ($bytes.Length - 1); $i++) {
        if ($bytes[$i] -eq 13 -and $bytes[$i + 1] -eq 10) { $crlf = $true; break }
    }
    if ($isBat -and -not $crlf) { $badBytes += ($rel + ' is not CRLF, which cmd.exe reads badly') }
    if (-not $isBat -and $crlf) { $badBytes += ($rel + ' has CRLF line endings') }
    if (-not $isBat) {
        for ($i = 0; $i -lt $bytes.Length; $i++) {
            if ($bytes[$i] -gt 127) { $badBytes += ($rel + ' holds non-ASCII byte ' + $bytes[$i]); break }
        }
        if ($bytes.Length -gt 0 -and $bytes[$bytes.Length - 1] -ne 10) { $badBytes += ($rel + ' has no final newline') }
    }
}
if ($bytesKnown) {
    Check 'scripts and catalog are ASCII, LF, no byte-order mark, one final newline' ($badBytes.Count -eq 0) ($badBytes -join ' | ')
} else {
    Skip 'scripts and catalog are ASCII, LF, no byte-order mark' 'this shell will not open files as bytes'
}

# ---------------------------------------------------------------- 4. nothing added but never run
$testsBlock = ''
$tm = [regex]::Match((Get-Content -LiteralPath $RunPath -Raw -Encoding UTF8), '(?s)\$tests\s*=\s*@\((.*?)\)')
if ($tm.Success) { $testsBlock = $tm.Groups[1].Value }
$Wired = Quoted $testsBlock
Check 'the list run.ps1 runs was read out of run.ps1' ($Wired.Count -ge 8) ($Wired.Count.ToString() + ' entries')

$OnDisk = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter *.ps1 -File | ForEach-Object { $_.Name } | Where-Object { $_ -ne 'run.ps1' } | Sort-Object)
SameSet @($Wired | Sort-Object) $OnDisk 'every check in this folder is wired into run.ps1'
$missing = @($Wired | Where-Object { -not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $_)) })
Check '  and no wired check points at a file that is gone' ($missing.Count -eq 0) ($missing -join ', ')

# ---------------------------------------------------------------- 5. the modules BOOTSTRAP promises
$Docs = Get-Content -LiteralPath $DocsPath -Raw -Encoding UTF8
$sec5 = [regex]::Match($Docs, '(?s)## 5\. Files it adds.*?```(.*?)```')
$Promised = @()
if ($sec5.Success) {
    foreach ($m in [regex]::Matches($sec5.Groups[1].Value, 'install/([A-Za-z0-9_-]+)\.ps1')) { $Promised += ($m.Groups[1].Value + '.ps1') }
}
Check 'the module list was read out of docs/BOOTSTRAP.md section 5' ($Promised.Count -eq 5) ($Promised -join ', ')

$modSrc = Get-Content -LiteralPath $InstallPath -Raw -Encoding UTF8
$Loaded = @()
$lm = [regex]::Match($modSrc, "(?s)foreach \(\`$m in @\((.*?)\)\)")
if ($lm.Success) { foreach ($m in [regex]::Matches($lm.Groups[1].Value, "'([^']+)'")) { $Loaded += ($m.Groups[1].Value + '.ps1') } }
Check 'the module list install.ps1 loads was read out of install.ps1' ($Loaded.Count -eq 5) ($Loaded -join ', ')
SameSet $Loaded $Promised 'install.ps1 loads exactly the modules the design names'

$modOnDisk = @(Get-ChildItem -LiteralPath (Join-Path $Repo 'install') -Filter *.ps1 -File | ForEach-Object { $_.Name } | Sort-Object)
SameSet @($Promised | Sort-Object) $modOnDisk 'install\ holds exactly those modules and nothing else'
foreach ($p in @('install.bat', 'install.ps1', 'install/catalog.json')) {
    $rel = $p.Replace('/', '\')
    Check ('  ' + $p + ' exists as written in the design') (Test-Path -LiteralPath (Join-Path $Repo $rel)) ''
}

# ---------------------------------------------------------------- 6. what must never be committed
$Ignore = @(Get-Content -LiteralPath $GitignorePath -Encoding UTF8 | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') })
Check '.gitignore was readable' ($Ignore.Count -ge 20) ($Ignore.Count.ToString() + ' rules')
foreach ($need in @('/models/', '/output/', '/spill/', '/uploads/', '/downloads/', '/bin/', '/logs/')) {
    Check ('  ' + $need + ' is ignored') ($Ignore -contains $need) ''
}
foreach ($need in @('hub/profile.txt', 'tela-home.txt', 'models-dir.txt', 'install-log.txt', '*.safetensors', '*.exe', '*.log', '.env')) {
    Check ('  ' + $need + ' is ignored') ($Ignore -contains $need) ''
}
$unguarded = @($DataDirs | Where-Object { $Ignore -notcontains ('/' + $_ + '/') -and $Ignore -notcontains ($_ + '/') })
Check 'every folder CI would reject is also git-ignored' ($unguarded.Count -eq 0) ($unguarded -join ', ')

$Attrs = Get-Content -LiteralPath $AttrsPath -Raw -Encoding UTF8
Check 'line endings are pinned, so a contributor cannot rewrite the scripts' ($Attrs -match '\*\.ps1\s+text eol=lf') ''
Check '  and the batch wrappers are pinned to CRLF' ($Attrs -match '\*\.bat\s+text eol=crlf') ''

# ---------------------------------------------------------------- summary
T ''
if ($script:Fail -eq 0) {
    $extra = ''
    if ($script:Skip -gt 0) { $extra = ', ' + $script:Skip.ToString() + ' skipped on this shell' }
    T ('HYGIENE: all ' + $script:Pass.ToString() + ' checks passed' + $extra)
    exit 0
}
T ('HYGIENE: ' + $script:Fail.ToString() + ' FAILED of ' + ($script:Pass + $script:Fail).ToString())
exit 1
