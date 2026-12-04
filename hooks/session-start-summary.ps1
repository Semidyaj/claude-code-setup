#Requires -Version 7
<#
.SYNOPSIS
    SessionStart-хук (запуск и /clear): собирает данные для сводки начала сессии и кладёт их в контекст Claude.

.DESCRIPTION
    Каждый блок — только если применим к проекту, иначе пропускается:
      - git: ветка, незакоммиченные изменения, коммиты не на GitHub, отставание от GitHub;
      - доска GitHub Projects (ссылка github.com/users/<владелец>/projects/<N> в CLAUDE.md проекта):
        названия карточек в In Progress, To approve, Todo;
      - Unity CLI (если есть ProjectSettings/ProjectVersion.txt): версия утилиты, версия пакета и есть ли обновление.
    План, журнал и память хук не читает — что читать на старте, написано в разделе «Сессия» CLAUDE.md проекта.
    Как строить сводку — правило «Сессия» в ~/.claude/CLAUDE.md.
#>

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$env:GIT_TERMINAL_PROMPT = '0'

function Get-GitSection([string] $dir)
{
    if ((git -C "$dir" rev-parse --is-inside-work-tree 2>$null) -ne 'true')
    {
        return $null
    }

    git -C "$dir" fetch --quiet 2>$null
    $fetchFailed = $LASTEXITCODE -ne 0
    $lines = @('## git')
    $lines += "Ветка: $(git -C "$dir" branch --show-current)"

    $changes = @(git -C "$dir" status --short)
    $lines += if ($changes.Count -eq 0) { 'Рабочая копия чистая.' } else { "Незакоммиченные изменения ($($changes.Count)):"; $changes | Select-Object -First 30 }

    $counts = git -C "$dir" rev-list --left-right --count '@{u}...HEAD' 2>$null
    if ($LASTEXITCODE -eq 0 -and $counts)
    {
        $behind, $ahead = $counts -split '\s+'
        if ([int]$ahead -gt 0)
        {
            $lines += "Коммиты не на GitHub ($ahead):"
            $lines += git -C "$dir" log --oneline '@{u}..HEAD'
        }
        if ([int]$behind -gt 0)
        {
            $lines += "Отставание от GitHub: $behind коммит(ов)."
        }
    }
    else
    {
        $lines += 'Upstream у ветки нет.'
    }
    if ($fetchFailed)
    {
        $lines += 'git fetch не удался — сравнение с GitHub по старым данным.'
    }

    return $lines -join "`n"
}

function Get-BoardSection([string] $dir)
{
    $claudeMd = Join-Path $dir 'CLAUDE.md'
    if ((Test-Path $claudeMd) -eq $false)
    {
        return $null
    }

    $match = [regex]::Match((Get-Content $claudeMd -Raw), 'github\.com/users/([\w-]+)/projects/(\d+)')
    if ($match.Success -eq $false)
    {
        return $null
    }

    $owner = $match.Groups[1].Value
    $number = $match.Groups[2].Value
    $gh = if (Get-Command gh -ErrorAction SilentlyContinue) { 'gh' } else { 'C:\Program Files\GitHub CLI\gh.exe' }
    $json = & $gh project item-list $number --owner $owner --limit 500 --format json 2>$null
    if ($LASTEXITCODE -ne 0)
    {
        return "## Доска $owner/$number`nНе удалось получить карточки (gh) — посмотреть вручную."
    }

    $items = ($json | ConvertFrom-Json).items
    $lines = @("## Доска $owner/$number")
    foreach ($status in 'In Progress', 'To approve', 'Todo')
    {
        $cards = @($items | Where-Object { $_.status -eq $status })
        $lines += "$status ($($cards.Count)):"
        $lines += $cards | ForEach-Object { "- $($_.title) (#$($_.content.number))" }
    }

    return $lines -join "`n"
}

function Get-UnitySection([string] $dir)
{
    if ((Test-Path (Join-Path $dir 'ProjectSettings/ProjectVersion.txt')) -eq $false)
    {
        return $null
    }

    $unity = if (Get-Command unity -ErrorAction SilentlyContinue) { 'unity' } else { Join-Path $env:LOCALAPPDATA 'Unity\bin\unity.exe' }
    if ((Get-Command $unity -ErrorAction SilentlyContinue) -eq $null)
    {
        return "## Unity CLI`nУтилита unity не найдена."
    }

    $lines = @('## Unity CLI', "Утилита: $(& $unity --version 2>$null)")
    $rows = @(& $unity pipeline editors 2>$null | ConvertFrom-Csv -Delimiter "`t")
    $row = $rows | Where-Object { $_.projectPath -and (Resolve-Path $_.projectPath -ErrorAction SilentlyContinue).Path -eq (Resolve-Path $dir).Path } | Select-Object -First 1
    $lines += if ($null -eq $row) { 'Пакет com.unity.pipeline: нет данных.' }
        elseif ($row.hasPipelinePackage -ne 'true') { 'Пакет com.unity.pipeline не установлен.' }
        else { "Пакет com.unity.pipeline: $($row.pipelineVersion), обновление: $($row.updateAvailable)" }

    return $lines -join "`n"
}

try
{
    $payload = [Console]::In.ReadToEnd() | ConvertFrom-Json
    $dir = if ($payload.cwd) { $payload.cwd } else { (Get-Location).Path }

    # Блоки собираются параллельно (дольше всех — запрос к доске); сбой одного не мешает остальным
    $jobs = foreach ($getter in ${function:Get-GitSection}, ${function:Get-BoardSection}, ${function:Get-UnitySection})
    {
        Start-ThreadJob -ArgumentList $getter.ToString(), $dir -ScriptBlock {
            param([string] $body, [string] $dir)
            $ErrorActionPreference = 'Stop'
            try { & ([scriptblock]::Create($body)) $dir } catch { }
        }
    }
    $sections = @($jobs | ForEach-Object { Receive-Job $_ -Wait -AutoRemoveJob } | Where-Object { $_ })
    if ($sections.Count -eq 0)
    {
        exit 0
    }

    $context = "# Старт сессии (собрано хуком SessionStart)`n" +
        "Дочитай файлы из раздела «Сессия» CLAUDE.md проекта и дай сводку по правилу «Сессия» из ~/.claude/CLAUDE.md — в ответ на первое сообщение пользователя, каким бы оно ни было; задачу из сообщения делай после сводки.`n`n" +
        ($sections -join "`n`n")

    @{ hookSpecificOutput = @{ hookEventName = 'SessionStart'; additionalContext = $context } } |
        ConvertTo-Json -Compress -Depth 3
}
catch
{
    # Хук не должен мешать запуску: при любой ошибке молча пропускаем
    exit 0
}
