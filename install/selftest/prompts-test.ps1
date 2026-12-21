$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path   # repo root: two levels up from install\selftest
. (Join-Path $Repo 'install\prompts.ps1')

# prompts.ps1 refuses to ask when stdin is redirected, so the interactive branch cannot be
# reached by piping answers into install.ps1. It is reached here instead: the module is loaded
# directly, told nobody redirected its input, and Read-Host is replaced with a script that
# replays a scripted conversation. Everything above Read-Host is the real code.
$script:Script = New-Object System.Collections.Queue
function Read-Host {
    param([Parameter(Position = 0)][string]$Prompt = '')
    $a = if ($script:Script.Count -gt 0) { $script:Script.Dequeue() } else { '' }
    Write-Host ('      Q| ' + $Prompt) -ForegroundColor DarkCyan
    Write-Host ('      A| ' + $a) -ForegroundColor DarkCyan
    return $a
}

Remove-Item -LiteralPath (Join-Path $env:TEMP 'tela_prompts_log.txt') -Force -ErrorAction SilentlyContinue
Initialize-Ui -LogPath (Join-Path $env:TEMP 'tela_prompts_log.txt')
$script:Ui.NonInteractive = $false
$script:Ui.AutoYes = $false

$fails = 0
$checks = 0
function Check($name, $cond, $got) {
    $script:checks++
    if ($cond) { Write-Host ('PASS  ' + $name) }
    else { $script:fails++; Write-Host ('FAIL  ' + $name + '   got: ' + $got) }
}
function Ask { param([string[]]$answers) $script:Script = New-Object System.Collections.Queue; foreach ($a in $answers) { $script:Script.Enqueue($a) } }

Write-Host "`n== free-text answers =="
Ask @('', 'D:\my\models')
$a1 = Read-Answer 'Where should the models go?' 'G:\tela\models' 'md1'
Check 'Enter takes the default' ($a1 -eq 'G:\tela\models') $a1
$a2 = Read-Answer 'And the spill folder?' 'G:\tela\spill' 'sp1'
Check 'a typed answer wins over the default' ($a2 -eq 'D:\my\models') $a2
Ask @('never asked again')
$a3 = Read-Answer 'Where should the models go?' 'other' 'md1'
Check 'the same key is never asked twice' ($a3 -eq 'G:\tela\models' -and $script:Script.Count -eq 1) ($a3 + ' queue=' + $script:Script.Count)

Write-Host "`n== yes / no =="
Ask @('', 'y', 'no', 'YES')
Check 'Enter on a y/N question means no'  (-not (Test-Yes 'Run the engine installer now?' $false 'k1')) 'true'
Check 'y means yes' ((Test-Yes 'Run the engine installer now?' $false 'k2')) 'false'
Check 'no means no' (-not (Test-Yes 'Run the engine installer now?' $false 'k3')) 'true'
Check 'YES means yes' ((Test-Yes 'Run the engine installer now?' $false 'k4')) 'false'
Ask @('')
Check 'Enter on a Y/n question means yes' ((Test-Yes 'Continue?' $true 'k5')) 'false'
Ask @('waffle')
Check 'an answer that is not yes or no is no' (-not (Test-Yes 'Continue?' $true 'k6')) 'true'

Write-Host "`n== picking from a list =="
$items = @(
    @{ id = 'video';   label = 'make videos';  detail = 'the reason to be here'; gb = 34.0; on = $true },
    @{ id = 'stills';  label = 'make stills';  detail = 'one photo at a time';  gb = 21.0; on = $false },
    @{ id = 'upscale'; label = 'upscale';      detail = 'bigger pictures';      gb = 2.0;  on = $true }
)
Ask @('2')
$p = @(Select-FromList 'Pick one' -Items $items)
Check 'a number picks that line' ($p.Count -eq 1 -and $p[0].id -eq 'stills') ($p | ForEach-Object { $_.id })
Ask @('99')
$p = @(Select-FromList 'Pick one' -Items $items)
Check 'a number off the end keeps the ticked one' ($p.Count -eq 1 -and $p[0].id -eq 'video') ($p | ForEach-Object { $_.id })
Ask @('1,3')
$p = @(Select-FromList 'What do you want to make?' -Items $items -Multi)
Check 'two numbers pick those two' ((@($p | ForEach-Object { $_.id }) -join ',') -eq 'video,upscale') ($p | ForEach-Object { $_.id })
Ask @('all')
$p = @(Select-FromList 'What do you want to make?' -Items $items -Multi)
Check 'all picks everything' (@($p).Count -eq 3) (@($p).Count)
Ask @('none')
$p = @(Select-FromList 'What do you want to make?' -Items $items -Multi)
Check 'none picks nothing' (@($p).Count -eq 0) (@($p).Count)
Ask @('')
$p = @(Select-FromList 'What do you want to make?' -Items $items -Multi)
Check 'Enter keeps the ticked boxes' ((@($p | ForEach-Object { $_.id }) -join ',') -eq 'video,upscale') ($p | ForEach-Object { $_.id })
Ask @('2 3')
$p = @(Select-FromList 'What do you want to make?' -Items $items -Multi)
Check 'spaces separate numbers too' ((@($p | ForEach-Object { $_.id }) -join ',') -eq 'stills,upscale') ($p | ForEach-Object { $_.id })

Write-Host "`n== the one Start gate =="
Ask @('')
$v = Read-Choice 'Start?  [y/N/e(dit the goals)]' 'n'
Check 'Enter at the Start gate means no' ($v -eq 'n') $v
Ask @('E')
$v = Read-Choice 'Start?  [y/N/e(dit the goals)]' 'n'
Check 'a capital E still means edit' ($v -eq 'e') $v
Ask @('  Y  ')
$v = Read-Choice 'Start?  [y/N/e(dit the goals)]' 'n'
Check 'stray spaces are forgiven' ($v -eq 'y') $v
Ask @('y', 'never asked')
$v1 = Read-Choice 'Start again?' 'n' 'gate'
$v2 = Read-Choice 'Start again?' 'n' 'gate'
Check 'a keyed choice is asked once' ($v1 -eq 'y' -and $v2 -eq 'y' -and $script:Script.Count -eq 1) ($v1 + '/' + $v2 + ' queue=' + $script:Script.Count)

Write-Host "`n== a command we would run for you =="
$script:Ui.DryRun = $true
Ask @('y')
$ok = Invoke-ConsentedCommand -Title 'the engine installer' -Command 'Write-Output should-not-run' -Explain 'the engine, from its own site'
Check 'a dry run never runs the command' ($ok -eq $false -and $script:Ui.Commands[-1].run -eq $false) ($ok)
Check 'but it is remembered for later' ($script:Ui.Commands[-1].command -eq 'Write-Output should-not-run') $script:Ui.Commands[-1].command

$script:Ui.DryRun = $false
Ask @('n')
$ok = Invoke-ConsentedCommand -Title 'winget needs a reboot maybe' -Command 'Write-Output nope' -Key 'decline1'
Check 'declining is allowed and says so' ($ok -eq $false -and $script:Ui.Commands[-1].run -eq $false) ($ok)
Ask @('y')
$ok = Invoke-ConsentedCommand -Title 'a harmless line' -Command 'Write-Output hello-from-child' -Key 'run1'
$last = $script:Ui.Commands[-1]
Check 'saying yes runs exactly that line' ($ok -eq $true -and $last.run -eq $true -and $last.code -eq 0) ($ok)
Ask @('y')
$ok = Invoke-ConsentedCommand -Title 'a line that fails' -Command 'exit 3' -Key 'run2'
$last = $script:Ui.Commands[-1]
Check 'a failing command is reported, not swallowed' ($ok -eq $false -and $last.code -eq 3) ($ok)

$log = Get-Content -LiteralPath (Join-Path $env:TEMP 'tela_prompts_log.txt') -Raw
Check 'the log holds decisions, not secrets' ($log -match 'RUN \(a harmless line\): Write-Output hello-from-child' -and $log -match 'exit code 3') 'see log'
Check 'the log records a declined command too' ($log -match 'DECLINED \(winget needs a reboot maybe\): Write-Output nope') 'see log'
Remove-Item -LiteralPath (Join-Path $env:TEMP 'tela_prompts_log.txt') -Force -ErrorAction SilentlyContinue

Write-Host ''
Write-Host $(if ($fails -eq 0) { ('PROMPTS: all ' + $script:checks + ' checks passed') } else { 'PROMPTS: ' + $fails + ' FAILED' })
exit $(if ($fails -eq 0) { 0 } else { 1 })
