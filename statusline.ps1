[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$raw = [Console]::In.ReadToEnd()
# Последний полученный JSON — для отладки
try { Set-Content -Path "$env:USERPROFILE\.claude\statusline-last.json" -Value $raw -Encoding UTF8 } catch {}

try { $d = $raw | ConvertFrom-Json } catch { Write-Output "statusline: bad json"; exit 0 }

$esc = [char]27
function Color($pct) {
    if ($pct -ge 90) { return "$esc[31m" }   # красный
    if ($pct -ge 70) { return "$esc[33m" }   # жёлтый
    return "$esc[32m"                         # зелёный
}

function ResetTime($v) {
    if ($null -eq $v -or "$v" -eq '') { return $null }
    try {
        if ("$v" -match '^\d+(\.\d+)?$') {
            $dt = [DateTimeOffset]::FromUnixTimeSeconds([int64][double]$v).LocalDateTime
        } else {
            $dt = ([DateTimeOffset]::Parse("$v")).LocalDateTime
        }
    } catch { return $null }
    $now = Get-Date
    $when = if ($dt.Date -eq $now.Date) { $dt.ToString('HH:mm') } else { $dt.ToString('dd.MM HH:mm') }
    $left = Remaining ($dt - $now)
    if ($left) { return "$when, через $left" }
    return $when
}

# Оставшееся время: «2д 3ч 15м», нулевые старшие единицы опускаются
function Remaining($span) {
    if ($span.TotalMinutes -lt 1) { return $null }
    $s = @()
    if ($span.Days -gt 0) { $s += "$($span.Days)д" }
    if ($span.Days -gt 0 -or $span.Hours -gt 0) { $s += "$($span.Hours)ч" }
    $s += "$($span.Minutes)м"
    return $s -join ' '
}

function Limit($label, $obj) {
    if ($null -eq $obj) { return $null }
    $pct = $obj.used_percentage
    if ($null -eq $pct) { return $null }
    $pct = [math]::Round([double]$pct)
    $s = "$(Color $pct)$label ${pct}%$esc[0m"
    $r = ResetTime $obj.resets_at
    if ($r) { $s += " (сброс $r)" }
    return $s
}

$parts = @()
if ($d.model.display_name) { $parts += "$esc[36m$($d.model.display_name)$esc[0m" }
$rl = $d.rate_limits
$p5 = Limit '5ч' $rl.five_hour
$p7 = Limit 'неделя' $rl.seven_day
if ($p5) { $parts += $p5 }
if ($p7) { $parts += $p7 }
if (-not $p5 -and -not $p7) { $parts += "лимиты: нет данных" }

# Заполненность контекста текущей сессии
$ctx = $d.context_window.used_percentage
if ($null -ne $ctx) {
    $ctx = [math]::Round([double]$ctx)
    $parts += "$(Color $ctx)контекст ${ctx}%$esc[0m"
}

# Git: ветка + кружок (зелёный — всё закоммичено, красный — есть незакоммиченные изменения)
$dir = if ($d.workspace.current_dir) { $d.workspace.current_dir } else { $d.cwd }
if ($dir) {
    $branch = git -C "$dir" rev-parse --abbrev-ref HEAD 2>$null
    if ($LASTEXITCODE -eq 0 -and $branch) {
        # --no-optional-locks: фоновая проверка не берёт .git/index.lock; без Select-Object -First — он обрывает git и оставляет блокировку
        $dirty = git --no-optional-locks -C "$dir" status --porcelain 2>$null
        $dot = if ($dirty) { "$esc[31m●$esc[0m" } else { "$esc[32m●$esc[0m" }
        $parts += "$esc[35m$branch$esc[0m $dot"
    }
}

Write-Output ($parts -join ' | ')
