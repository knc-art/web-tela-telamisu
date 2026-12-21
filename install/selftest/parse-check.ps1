$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path   # repo root: two levels up from install\selftest
$root = $Repo  # the folder the checks look at, two levels up from install\selftest
$files = @((Join-Path $root 'install.ps1'))
$files += @(Get-ChildItem (Join-Path $root 'install\*.ps1') | ForEach-Object { $_.FullName })
$files += @((Join-Path $root 'hub\telamisu-server.ps1'))
foreach ($f in $files) {
    $err = $null
    [System.Management.Automation.PSParser]::Tokenize((Get-Content -Raw -LiteralPath $f), [ref]$err) | Out-Null
    $n = @($err).Count
    Write-Host ('PARSE  ' + (Split-Path $f -Leaf) + '  ->  ' + $n + ' errors')
    foreach ($e in @($err)) { Write-Host ('    line ' + $e.Token.StartLine + ': ' + $e.Message) }
}
$c = (Get-Content -Raw -LiteralPath (Join-Path $root 'install\catalog.json')) | ConvertFrom-Json
Write-Host ('CATALOG  files=' + @($c.files).Count + '  video_model.options=' + @($c.video_model.options).Count + '  goals=' + @($c.goals).Count)
foreach ($o in @($c.video_model.options)) {
    Write-Host ('    option ' + $o.id + '  gb=' + $o.gb + '  pull_quant=' + (@($o.pull_quant) -join ',') + '  warning=' + [bool]$o.warning)
}
foreach ($f in @($c.files)) {
    if ($f.variant) { Write-Host ('    variant row ' + $f.id + ' -> ' + $f.variant + '  role=' + $f.role + '  enabled=' + $f.enabled + '  tier=' + $f.pull_tier + '  gb=' + $f.approx_gb) }
}
Write-Host ('    default_for small=' + $c.video_model.default_for.small + ' lite=' + $c.video_model.default_for.lite + ' dedicated=' + $c.video_model.default_for.dedicated)
Write-Host ('    disk keys: ' + (($c.disk | Get-Member -MemberType NoteProperty | ForEach-Object { $_.Name }) -join ' '))
