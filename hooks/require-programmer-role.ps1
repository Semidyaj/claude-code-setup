# PreToolUse (Edit|Write|MultiEdit): правка .cs — только с включённой ролью программиста (/programmer) в этой сессии.
# Роль включена, если в записи сессии есть настоящий вызов скилла programmer:
#  - сообщение пользователя, которое начинается с команды /programmer;
#  - вызов инструмента Skill с skill = programmer.
# Проверяется структура записи, а не просто текст: упоминание /programmer в разговоре или коде роль не включает.
$payload = [Console]::In.ReadToEnd() | ConvertFrom-Json
$path = $payload.tool_input.file_path
if ([string]::IsNullOrEmpty($path) -or $path -notmatch '\.cs$') { exit 0 }

$transcript = $payload.transcript_path
if ([string]::IsNullOrEmpty($transcript) -or (Test-Path $transcript) -eq $false) { exit 0 }

function Test-RoleLoaded([string] $file)
{
    foreach ($match in Select-String -Path $file -SimpleMatch -Pattern 'programmer')
    {
        try { $entry = $match.Line | ConvertFrom-Json -ErrorAction Stop } catch { continue }
        $content = $entry.message.content
        if ($entry.type -eq 'user' -and $content -is [string] -and $content.TrimStart().StartsWith('<command-name>/programmer</command-name>'))
        {
            return $true
        }
        if ($entry.type -eq 'assistant')
        {
            foreach ($part in @($content))
            {
                if ($part.type -eq 'tool_use' -and $part.name -eq 'Skill' -and $part.input.skill -eq 'programmer') { return $true }
            }
        }
    }
    return $false
}

if (Test-RoleLoaded $transcript) { exit 0 }

[Console]::Error.WriteLine('Blocked: editing .cs requires the programmer role. Do not load it yourself: ask the user whether to enable the programmer role (or they type /programmer); load it only after they agree.')
exit 2
