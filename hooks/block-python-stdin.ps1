$payload = [Console]::In.ReadToEnd() | ConvertFrom-Json
$command = $payload.tool_input.command
if ([string]::IsNullOrEmpty($command)) { exit 0 }

$python = '(?<![\w./-])(python3?|py)(\.exe)?'
$flags = '(\s+-[A-Za-z]+)*'
$patterns = @(
    "$python$flags\s+-(?=\s|$|[;&|)])",
    "$python$flags\s*<<",
    "\|\s*$python$flags\s*(?=$|[;&|)])"
)

foreach ($pattern in $patterns) {
    if ($command -match $pattern) {
        [Console]::Error.WriteLine("Blocked: Python reading a script from stdin (python -, heredoc or pipe) hangs the shell. Write the script to a file in the scratchpad and run 'python <file>' as a separate command, then delete it in the next command.")
        exit 2
    }
}

exit 0
