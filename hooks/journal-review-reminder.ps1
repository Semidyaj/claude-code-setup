#Requires -Version 7
<#
.SYNOPSIS
    UserPromptSubmit-хук: раз в неделю напоминает Claude попросить пользователя разобрать журнал наблюдений.

.DESCRIPTION
    Срабатывает, если:
      - сессия идёт в git-репозитории (разработка, а не «теория»);
      - до недельного сброса лимита осталось меньше 24 часов
        (rate_limits.seven_day.resets_at из statusline-last.json, его пишет statusline.ps1);
      - в этом недельном цикле напоминания ещё не было (отметка в journal-review-reminded.txt).
    Тогда добавляет в контекст Claude текст напоминания (hookSpecificOutput.additionalContext).
#>

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$claudeDir = Join-Path $env:USERPROFILE '.claude'
$statusPath = Join-Path $claudeDir 'statusline-last.json'
$statePath = Join-Path $claudeDir 'hooks/journal-review-reminded.txt'
$journalPath = Join-Path $claudeDir 'journal.md'

try
{
    $payload = [Console]::In.ReadToEnd() | ConvertFrom-Json
    $cwd = if ($payload.cwd) { $payload.cwd } else { (Get-Location).Path }

    $isGitRepo = (git -C "$cwd" rev-parse --is-inside-work-tree 2>$null) -eq 'true'
    if ($isGitRepo -eq $false -or (Test-Path $statusPath) -eq $false)
    {
        exit 0
    }

    $resetsAt = (Get-Content $statusPath -Raw | ConvertFrom-Json).rate_limits.seven_day.resets_at
    if ($null -eq $resetsAt)
    {
        exit 0
    }

    $resetTime = [DateTimeOffset]::FromUnixTimeSeconds([int64][double]$resetsAt)
    $hoursLeft = ($resetTime - [DateTimeOffset]::UtcNow).TotalHours
    if ($hoursLeft -le 0 -or $hoursLeft -gt 24)
    {
        exit 0
    }

    $cycleId = "$([int64][double]$resetsAt)"
    if ((Test-Path $statePath) -and (Get-Content $statePath -Raw).Trim() -eq $cycleId)
    {
        exit 0
    }

    Set-Content -Path $statePath -Value $cycleId -NoNewline

    $resetLocal = $resetTime.LocalDateTime.ToString('dd.MM HH:mm')
    $context = "Еженедельный разбор журнала наблюдений: до сброса недельного лимита меньше суток (сброс $resetLocal). " +
        "В начале ответа напомни пользователю и предложи разобрать журнал ${journalPath}: " +
        "что подтвердилось — перенести в ~/.claude/CLAUDE.md (в нужный раздел: общие правила или разработка игр), " +
        "заготовки для нового проекта — решить, какие включить в автоматическую настройку, " +
        "что оказалось частным — оставить или вычеркнуть. Если пользователь занят другим — не настаивай, разбор можно отложить."

    @{ hookSpecificOutput = @{ hookEventName = 'UserPromptSubmit'; additionalContext = $context } } |
        ConvertTo-Json -Compress -Depth 3
}
catch
{
    # Напоминание не должно ломать работу: при любой ошибке молча пропускаем
    exit 0
}
