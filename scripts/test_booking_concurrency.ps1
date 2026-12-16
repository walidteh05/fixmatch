[CmdletBinding()]
param(
  [switch]$Worker,
  [string]$SqlPath,
  [string]$StdoutPath,
  [string]$StderrPath,
  [string]$ExitCodePath,
  [string]$Workdir = 'C:\Users\walid\AppData\Local\Temp\fixmatch-backfill-pretarget-7c20c0c4-9807-4b89-9a57-56fb908c09ec',
  [string]$Stack = 'fixmatch-backfill-pretarget-7c20c0c4',
  [string]$SupabaseHome = 'C:\Users\walid\AppData\Local\Temp\fixmatch-backfill-pretarget-home-7c20c0c4-9807-4b89-9a57-56fb908c09ec',
  [string]$ExpectedStackId = 'f1af606f452d4b5219c96fa89aabb6861ae0b8cefb7b5fe0be65eb233d11d82b',
  # Exact value read from this runtime's com.docker.compose.project label.
  # Kept mandatory to avoid guessing CLI label conventions.
  [string]$ExpectedComposeProject = '',
  # Exact value read from this runtime's com.docker.compose.service label.
  [string]$ExpectedComposeService = '',
  [string]$ExpectedContainerId = 'be8a170f5b42f2447778b2fb5487f9402c42a3f5c8b5ffe859d71f569cce4654',
  [string]$ExpectedVolume = 'supabase-db-074820ee2dbed0adc1483935a73d737c',
  [string]$ExpectedSystemIdentifier = '7717774838142242857',
  [int]$ExpectedDbPort = 58433
)

Set-StrictMode -Version 2.0

if ($Worker) {
  if ([string]::IsNullOrWhiteSpace($SqlPath) -or -not [IO.Path]::IsPathRooted($SqlPath) -or
      -not (Test-Path -LiteralPath $SqlPath -PathType Leaf) -or
      [string]::IsNullOrWhiteSpace($StdoutPath) -or [string]::IsNullOrWhiteSpace($StderrPath) -or
      [string]::IsNullOrWhiteSpace($ExitCodePath)) {
    if ($ExitCodePath) { [IO.File]::WriteAllText($ExitCodePath, '2') }
    exit 2
  }
  $env:SUPABASE_HOME = $SupabaseHome
  $env:DOCKER_CONTEXT = 'desktop-linux'
  $env:SUPABASE_TELEMETRY_DISABLED = '1'
  $env:DO_NOT_TRACK = '1'
  $previousWorkerPreference = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  $workerExitCode = 9001
  try {
    & supabase.cmd db query --workdir $Workdir --stack $Stack --file $SqlPath 1> $StdoutPath 2> $StderrPath
    $workerExitCode = $LASTEXITCODE
  }
  catch {
    $_ | Out-File -LiteralPath $StderrPath -Append -Encoding utf8
  }
  finally {
    $ErrorActionPreference = $previousWorkerPreference
  }
  [IO.File]::WriteAllText($ExitCodePath, [string]$workerExitCode)
  exit $workerExitCode
}

$ErrorActionPreference = 'Stop'
$repoRoot = 'C:\Users\walid\Documents\Project-FixMatch'
$script:ForbiddenPorts = @(55422, 56422, 61422)
$migrationVersions = @('20261206030000', '20261206040000', '20261208120000', '20261208130000')
$runId = [guid]::NewGuid().ToString('N')
$logRoot = Join-Path $env:TEMP ('fixmatch-booking-concurrency-' + $runId)
$workerProcesses = New-Object System.Collections.ArrayList
$fixtureSetupCompleted = $false

function Invoke-CapturedNative {
  param([string]$Executable, [string[]]$Arguments)
  $prior = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  $output = @()
  $code = 9001
  try {
    $output = @(& $Executable @Arguments 2>&1)
    $code = $LASTEXITCODE
  }
  catch {
    $output += $_
  }
  finally { $ErrorActionPreference = $prior }
  [pscustomobject]@{ ExitCode = $code; Text = (($output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine) }
}

function Assert-ExitZero {
  param($Result, [string]$Label)
  if ($Result.ExitCode -ne 0) { throw "$Label failed (exit $($Result.ExitCode)): $($Result.Text)" }
}

function Invoke-DbQuery {
  param([string]$Name, [string]$Sql, [switch]$ReadOnly)
  $path = Join-Path $logRoot ($Name + '.sql')
  [IO.File]::WriteAllText($path, $Sql, (New-Object System.Text.UTF8Encoding($false)))
  $args = @('db', 'query', '--workdir', $Workdir, '--stack', $Stack, '--file', $path)
  if ($ReadOnly) { $args += '--read-only' }
  $result = Invoke-CapturedNative -Executable 'supabase.cmd' -Arguments $args
  Assert-ExitZero $result "Supabase query $Name"
  $start = $result.Text.IndexOf('{')
  $end = $result.Text.LastIndexOf('}')
  if ($start -lt 0 -or $end -le $start) { throw "Query $Name did not return parseable JSON. See $logRoot" }
  $json = $result.Text.Substring($start, $end - $start + 1) | ConvertFrom-Json
  if (@($json.rows).Count -ne 1) { throw "Query $Name returned an unexpected row count. See $logRoot" }
  return $json.rows[0]
}

function Assert-RuntimeIdentity {
  $statusResult = Invoke-CapturedNative 'supabase.cmd' @('stack', 'status', '--workdir', $Workdir, '--stack', $Stack, '--output-format', 'json')
  Assert-ExitZero $statusResult 'Supabase stack status'
  $statusStart = $statusResult.Text.IndexOf('{')
  $statusEnd = $statusResult.Text.LastIndexOf('}')
  if ($statusStart -lt 0 -or $statusEnd -le $statusStart) { throw 'Stack status returned no JSON identity.' }
  $status = $statusResult.Text.Substring($statusStart, $statusEnd - $statusStart + 1) | ConvertFrom-Json
  if ($status.identity.name -ne $Stack -or $status.identity.id -ne $ExpectedStackId -or
      $status.readiness -ne 'ready' -or $status.owner -ne 'reachable' -or
      [IO.Path]::GetFullPath([string]$status.identity.project_root).TrimEnd('\') -ine
        [IO.Path]::GetFullPath($Workdir).TrimEnd('\')) {
    throw 'Stack identity/readiness/project-root gate failed.'
  }
  $endpoint = $status.endpoints.PSObject.Properties['database.sql'].Value
  if ($endpoint.protocol -ne 'tcp' -or $endpoint.address -notin @('127.0.0.1', 'localhost') -or [int]$endpoint.port -ne $ExpectedDbPort) {
    throw 'CLI database endpoint is not the expected loopback endpoint.'
  }
  if ([string]::IsNullOrWhiteSpace($ExpectedComposeProject) -or [string]::IsNullOrWhiteSpace($ExpectedComposeService)) {
    throw 'Exact Docker Compose project and service label values are required; supply values observed from this runtime container.'
  }

  $dbInspect = Invoke-CapturedNative 'docker.exe' @('--context', 'desktop-linux', 'inspect', $ExpectedContainerId)
  Assert-ExitZero $dbInspect 'Docker inspect Disposable database'
  $db = @($dbInspect.Text | ConvertFrom-Json)[0]
  if ($db.Id -ne $ExpectedContainerId -or -not $db.State.Running) { throw 'Expected database container is absent or not running.' }
  $labels = $db.Config.Labels
  $composeProject = [string]$labels.'com.docker.compose.project'
  if ([string]$labels.'com.docker.compose.service' -cne $ExpectedComposeService -or
      $composeProject -cne $ExpectedComposeProject) {
    throw 'Disposable container service/Compose project labels do not exactly match the supplied runtime values.'
  }
  $mounts = @($db.Mounts | Where-Object { $_.Type -eq 'volume' -and $_.Name -eq $ExpectedVolume })
  if ($mounts.Count -ne 1) { throw 'Disposable database does not mount exactly the expected volume.' }
  $inspectBindings = @($db.NetworkSettings.Ports.'5432/tcp')
  if ($inspectBindings.Count -ne 1 -or $inspectBindings[0].HostIp -ne '127.0.0.1') {
    throw 'Docker PostgreSQL published binding must be one loopback binding.'
  }
  $publishedPort = [int]$inspectBindings[0].HostPort
  if ($publishedPort -le 0 -or $script:ForbiddenPorts -contains $publishedPort) {
    throw 'Docker PostgreSQL published port is invalid or collides with a protected port.'
  }
  $dockerPort = Invoke-CapturedNative 'docker.exe' @('--context', 'desktop-linux', 'port', $ExpectedContainerId, '5432/tcp')
  Assert-ExitZero $dockerPort 'Docker published-port lookup'
  $portLines = @($dockerPort.Text -split "`r?`n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
  if ($portLines.Count -ne 1 -or $portLines[0].Trim() -cne ('127.0.0.1:{0}' -f $publishedPort)) {
    throw 'docker port output does not exactly match the inspected loopback binding.'
  }

  $volumeInspect = Invoke-CapturedNative 'docker.exe' @('--context', 'desktop-linux', 'volume', 'inspect', $ExpectedVolume)
  Assert-ExitZero $volumeInspect 'Docker inspect expected database volume'
  $volume = @($volumeInspect.Text | ConvertFrom-Json)[0]
  if ($volume.Name -ne $ExpectedVolume) { throw 'Expected named volume identity mismatch.' }

  $mainList = Invoke-CapturedNative 'docker.exe' @('--context', 'desktop-linux', 'ps', '-a', '--no-trunc', '--filter', 'name=supabase_db_fixmatch-local', '--format', '{{.ID}}|{{.Names}}')
  Assert-ExitZero $mainList 'Docker inventory Main Local'
  $mainRows = @($mainList.Text -split "`r?`n" | Where-Object { $_ -match '\|supabase_db_fixmatch-local$' })
  if ($mainRows.Count -ne 1) { throw 'Could not uniquely identify Main Local database container.' }
  $mainId = ($mainRows[0] -split '\|')[0]
  if ($mainId -eq $ExpectedContainerId) { throw 'Main Local and Disposable container IDs collide.' }
  $mainInspect = Invoke-CapturedNative 'docker.exe' @('--context', 'desktop-linux', 'inspect', $mainId)
  Assert-ExitZero $mainInspect 'Docker inspect Main Local metadata'
  $main = @($mainInspect.Text | ConvertFrom-Json)[0]
  if (@($main.Mounts | Where-Object { $_.Type -eq 'volume' -and $_.Name -eq $ExpectedVolume }).Count -gt 0) {
    throw 'Main Local references the proposed Disposable volume.'
  }

  $identity = Invoke-DbQuery -Name 'database-identity' -ReadOnly -Sql @'
SELECT current_database() AS database_name,
       current_setting('transaction_read_only') AS transaction_read_only,
       inet_server_port() AS server_port,
       (pg_catalog.pg_control_system()).system_identifier::text AS system_identifier;
'@
  if ($identity.database_name -ne 'postgres' -or $identity.transaction_read_only -ne 'on' -or
      [int]$identity.server_port -ne 5432 -or $identity.system_identifier -ne $ExpectedSystemIdentifier) {
    throw 'PostgreSQL identity did not match the approved Disposable runtime.'
  }
  Write-Host "IDENTITY PASS stack=$Stack stack_id=$ExpectedStackId compose_project=$composeProject container=$ExpectedContainerId volume=$ExpectedVolume cli_endpoint=$($endpoint.address):$($endpoint.port) docker_published=127.0.0.1:$publishedPort system_identifier=$ExpectedSystemIdentifier"
}

function Start-RacePair {
  param([string]$Race, [string]$AFile, [string]$BFile, [string]$ExpectedEvidence)
  $pairDir = Join-Path $logRoot $Race
  New-Item -ItemType Directory -Path $pairDir | Out-Null
  $scriptPath = Join-Path $repoRoot 'scripts\test_booking_concurrency.ps1'
  $children = @()
  foreach ($side in @('a', 'b')) {
    $sql = Join-Path $repoRoot ('supabase\tests\' + $(if ($side -eq 'a') { $AFile } else { $BFile }))
    $stdout = Join-Path $pairDir ($side + '.stdout.log')
    $stderr = Join-Path $pairDir ($side + '.stderr.log')
    $exitFile = Join-Path $pairDir ($side + '.exitcode')
    $argLine = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Worker -SqlPath "{1}" -StdoutPath "{2}" -StderrPath "{3}" -ExitCodePath "{4}" -Workdir "{5}" -Stack "{6}" -SupabaseHome "{7}"' -f $scriptPath,$sql,$stdout,$stderr,$exitFile,$Workdir,$Stack,$SupabaseHome
    $process = Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $argLine -PassThru
    $children += [pscustomobject]@{ Side=$side; Process=$process; Stdout=$stdout; Stderr=$stderr; ExitFile=$exitFile }
  }
  [void]$workerProcesses.AddRange($children)
  foreach ($child in $children) {
    if (-not $child.Process.WaitForExit(125000)) {
      throw "Race $Race $($child.Side) process remains active (PID $($child.Process.Id)); do not run cleanup. Logs: $pairDir"
    }
  }
  $combined = ''
  foreach ($child in $children) {
    $child.Process.Refresh()
    $nativeCode = if (Test-Path -LiteralPath $child.ExitFile) { [int](Get-Content -Raw -LiteralPath $child.ExitFile) } else { -1 }
    $combined += (Get-Content -Raw -LiteralPath $child.Stdout -ErrorAction SilentlyContinue) + "`n" +
      (Get-Content -Raw -LiteralPath $child.Stderr -ErrorAction SilentlyContinue) + "`n"
    Write-Host "RACE $Race session=$($child.Side.ToUpper()) process_exit=$($child.Process.ExitCode) cli_exit=$nativeCode stdout=$($child.Stdout) stderr=$($child.Stderr)"
    if ($child.Process.ExitCode -ne 0 -or $nativeCode -ne 0) { throw "Race $Race session $($child.Side) failed. Preserve fixtures; see $pairDir" }
  }
  if ($combined -notmatch $ExpectedEvidence) { throw "Race $Race lacks expected lock/SQLSTATE output evidence. See $pairDir" }
}

if ($env:FIXMATCH_BOOKING_RACE_WORKER -eq '1') { throw 'Internal runner invocation mode is invalid.' }
$requiredSqlFiles = @(
  'booking_concurrency_setup.sql', 'booking_concurrency_cleanup.sql',
  'booking_concurrency_accept_cancel_a.sql', 'booking_concurrency_accept_cancel_b.sql',
  'booking_concurrency_accept_delete_a.sql', 'booking_concurrency_accept_delete_b.sql',
  'booking_concurrency_cancel_delete_a.sql', 'booking_concurrency_cancel_delete_b.sql',
  'booking_concurrency_duplicate_accept_a.sql', 'booking_concurrency_duplicate_accept_b.sql'
)
foreach ($name in $requiredSqlFiles) {
  if (-not (Test-Path -LiteralPath (Join-Path $repoRoot ('supabase\tests\' + $name)) -PathType Leaf)) {
    throw "Required Booking concurrency SQL file is missing: $name"
  }
}
$raceApplicationPrefixes = @(
  @('booking_concurrency_accept_cancel_a.sql', 'fixmatch-ac-94000000-0000-4000-8000-000000000001-a-ready-', 'fixmatch-ac-%'),
  @('booking_concurrency_accept_cancel_b.sql', 'fixmatch-ac-94000000-0000-4000-8000-000000000001-b-', 'fixmatch-ac-%'),
  @('booking_concurrency_accept_delete_a.sql', 'booking-concurrency-v2-accept-delete-a-ready-', 'booking-concurrency-v2-accept-delete-%'),
  @('booking_concurrency_accept_delete_b.sql', 'booking-concurrency-v2-accept-delete-b-', 'booking-concurrency-v2-accept-delete-%'),
  @('booking_concurrency_cancel_delete_a.sql', 'booking-concurrency-v2-cancel-delete-a-ready-', 'booking-concurrency-v2-cancel-delete-%'),
  @('booking_concurrency_cancel_delete_b.sql', 'booking-concurrency-v2-cancel-delete-b-', 'booking-concurrency-v2-cancel-delete-%'),
  @('booking_concurrency_duplicate_accept_a.sql', 'fixmatch-duplicate-accept-a-', 'fixmatch-duplicate-accept-%'),
  @('booking_concurrency_duplicate_accept_b.sql', 'fixmatch-duplicate-accept-b-', 'fixmatch-duplicate-accept-%')
)
$cleanupSql = Get-Content -Raw -LiteralPath (Join-Path $repoRoot 'supabase\tests\booking_concurrency_cleanup.sql')
foreach ($entry in $raceApplicationPrefixes) {
  $raceSql = Get-Content -Raw -LiteralPath (Join-Path $repoRoot ('supabase\tests\' + $entry[0]))
  if (-not $raceSql.Contains($entry[1]) -or -not $cleanupSql.Contains($entry[2])) {
    throw "A/B application_name or cleanup guard mismatch in $($entry[0]); refusing to set up fixtures."
  }
}
New-Item -ItemType Directory -Path $logRoot -ErrorAction Stop | Out-Null
$env:SUPABASE_HOME = $SupabaseHome
$env:DOCKER_CONTEXT = 'desktop-linux'
$env:SUPABASE_TELEMETRY_DISABLED = '1'
$env:DO_NOT_TRACK = '1'
$env:SUPABASE_EXPERIMENTAL_STACK = '1'

try {
  if (-not [IO.Path]::IsPathRooted($Workdir) -or -not [IO.Path]::IsPathRooted($repoRoot)) { throw 'Absolute paths are required.' }
  if (-not (Test-Path -LiteralPath (Join-Path $Workdir 'supabase\config.jsonc'))) { throw 'Expected existing TEMP Disposable workdir is missing.' }
  if ([string]::IsNullOrWhiteSpace($ExpectedComposeProject) -or [string]::IsNullOrWhiteSpace($ExpectedComposeService)) {
    throw 'Pass exact -ExpectedComposeProject and -ExpectedComposeService values obtained from Docker inspect of the approved runtime.'
  }
  Assert-RuntimeIdentity

  $historyResult = Invoke-CapturedNative 'supabase.cmd' @('migration','list','--workdir',$Workdir,'--stack',$Stack)
  Assert-ExitZero $historyResult 'Migration history check'
  $historyStart = $historyResult.Text.IndexOf('{'); $historyEnd = $historyResult.Text.LastIndexOf('}')
  if ($historyStart -lt 0 -or $historyEnd -le $historyStart) { throw 'Migration history returned no JSON.' }
  $history = $historyResult.Text.Substring($historyStart,$historyEnd-$historyStart+1) | ConvertFrom-Json
  foreach ($version in $migrationVersions) {
    $record = @($history.migrations | Where-Object { [string]$_.local -eq $version })
    if ($record.Count -ne 1 -or [string]$record[0].remote -ne $version) { throw "Required Booking migration $version is not applied." }
  }

  $preflight = Invoke-DbQuery -Name 'schema-and-fixture-preflight' -ReadOnly -Sql @'
SELECT to_regprocedure('public.transition_booking(uuid,text,text)') IS NOT NULL AS has_transition,
       to_regprocedure('public.booking_account_delete_redact()') IS NOT NULL AS has_delete_trigger_function,
       EXISTS (SELECT 1 FROM pg_catalog.pg_trigger t WHERE t.tgname='booking_account_delete_redact' AND t.tgrelid='public.bookings'::regclass AND t.tgenabled='O' AND NOT t.tgisinternal) AS has_delete_trigger,
       (SELECT count(*) FROM auth.users WHERE id BETWEEN '91000000-0000-4000-8000-000000000001'::uuid AND '91000000-0000-4000-8000-000000000004'::uuid OR email LIKE 'booking-concurrency-v2-%@example.invalid') AS auth_collision,
       (SELECT count(*) FROM public.profiles WHERE id BETWEEN '91000000-0000-4000-8000-000000000001'::uuid AND '91000000-0000-4000-8000-000000000004'::uuid) AS profile_collision,
       (SELECT count(*) FROM public.technician_profiles WHERE profile_id BETWEEN '91000000-0000-4000-8000-000000000001'::uuid AND '91000000-0000-4000-8000-000000000004'::uuid) AS technician_collision,
       (SELECT count(*) FROM public.bookings WHERE id BETWEEN '94000000-0000-4000-8000-000000000001'::uuid AND '94000000-0000-4000-8000-000000000004'::uuid) AS booking_collision,
       (SELECT count(*) FROM public.addresses WHERE id BETWEEN '93000000-0000-4000-8000-000000000001'::uuid AND '93000000-0000-4000-8000-000000000003'::uuid) AS address_collision,
       (SELECT count(*) FROM public.service_categories WHERE id='92000000-0000-4000-8000-000000000001'::uuid OR slug='booking-concurrency-v2-fixture') AS category_collision;
'@
  if (-not $preflight.has_transition -or -not $preflight.has_delete_trigger_function -or -not $preflight.has_delete_trigger -or
      [int]$preflight.auth_collision -ne 0 -or [int]$preflight.profile_collision -ne 0 -or
      [int]$preflight.technician_collision -ne 0 -or [int]$preflight.booking_collision -ne 0 -or
      [int]$preflight.address_collision -ne 0 -or [int]$preflight.category_collision -ne 0) {
    throw 'Schema prerequisite or fixture collision preflight failed; no setup/cleanup attempted.'
  }

  $setup = Invoke-CapturedNative 'supabase.cmd' @('db','query','--workdir',$Workdir,'--stack',$Stack,'--file',(Join-Path $repoRoot 'supabase\tests\booking_concurrency_setup.sql'))
  Assert-ExitZero $setup 'Booking concurrency fixture setup'
  $fixtureSetupCompleted = $true

  Start-RacePair 'accept-cancel' 'booking_concurrency_accept_cancel_a.sql' 'booking_concurrency_accept_cancel_b.sql' 'Verified lock wait:|Verified Session B is blocked'
  $state1 = Invoke-DbQuery 'race-accept-cancel-state' -ReadOnly -Sql "SELECT status, cancellation_reason_code, accepted_at IS NOT NULL AS accepted_at_set, cancelled_at IS NOT NULL AS cancelled_at_set FROM public.bookings WHERE id='94000000-0000-4000-8000-000000000001';"
  if ($state1.status -ne 'cancelled' -or $state1.cancellation_reason_code -ne 'other' -or -not $state1.accepted_at_set -or -not $state1.cancelled_at_set) { throw 'Accept/cancel final state assertion failed.' }

  Start-RacePair 'accept-delete' 'booking_concurrency_accept_delete_a.sql' 'booking_concurrency_accept_delete_b.sql' 'Verified Session B is blocked'
  $state2 = Invoke-DbQuery 'race-accept-delete-state' -ReadOnly -Sql "SELECT NOT EXISTS(SELECT 1 FROM auth.users WHERE id='91000000-0000-4000-8000-000000000002') AS user_deleted, status, cancellation_reason_code, customer_profile_id IS NULL AS customer_redacted, pii_redacted_at IS NOT NULL AS pii_redacted FROM public.bookings WHERE id='94000000-0000-4000-8000-000000000002';"
  if (-not $state2.user_deleted -or $state2.status -ne 'cancelled' -or $state2.cancellation_reason_code -ne 'account_deleted' -or -not $state2.customer_redacted -or -not $state2.pii_redacted) { throw 'Accept/delete final state assertion failed.' }

  Start-RacePair 'cancel-delete' 'booking_concurrency_cancel_delete_a.sql' 'booking_concurrency_cancel_delete_b.sql' 'Verified Session B is blocked'
  $state3 = Invoke-DbQuery 'race-cancel-delete-state' -ReadOnly -Sql "SELECT NOT EXISTS(SELECT 1 FROM auth.users WHERE id='91000000-0000-4000-8000-000000000003') AS user_deleted, status, cancellation_reason_code, customer_profile_id IS NULL AS customer_redacted, pii_redacted_at IS NOT NULL AS pii_redacted FROM public.bookings WHERE id='94000000-0000-4000-8000-000000000003';"
  if (-not $state3.user_deleted -or $state3.status -ne 'cancelled' -or $state3.cancellation_reason_code -ne 'other' -or -not $state3.customer_redacted -or -not $state3.pii_redacted) { throw 'Cancel/delete final state assertion failed.' }

  Start-RacePair 'duplicate-accept' 'booking_concurrency_duplicate_accept_a.sql' 'booking_concurrency_duplicate_accept_b.sql' 'Duplicate accept rejected with 42501'
  $state4 = Invoke-DbQuery 'race-duplicate-accept-state' -ReadOnly -Sql "SELECT status, accepted_at IS NOT NULL AS accepted_at_set FROM public.bookings WHERE id='94000000-0000-4000-8000-000000000004';"
  if ($state4.status -ne 'accepted' -or -not $state4.accepted_at_set) { throw 'Duplicate accept final state assertion failed.' }

  Assert-RuntimeIdentity
  $active = Invoke-DbQuery 'active-session-pre-cleanup' -ReadOnly -Sql @'
SELECT count(*) AS active_race_sessions FROM pg_catalog.pg_stat_activity
WHERE pid <> pg_catalog.pg_backend_pid() AND (
  application_name LIKE 'fixmatch-ac-%'
  OR application_name LIKE 'booking-concurrency-v2-accept-delete-%'
  OR application_name LIKE 'booking-concurrency-v2-cancel-delete-%'
  OR application_name LIKE 'fixmatch-duplicate-accept-%');
'@
  if ([int]$active.active_race_sessions -ne 0) { throw 'Race sessions remain; cleanup is blocked and fixtures are preserved.' }

  $cleanup = Invoke-CapturedNative 'supabase.cmd' @('db','query','--workdir',$Workdir,'--stack',$Stack,'--file',(Join-Path $repoRoot 'supabase\tests\booking_concurrency_cleanup.sql'))
  Assert-ExitZero $cleanup 'Booking concurrency cleanup'
  $counts = Invoke-DbQuery 'fixture-counts-after-cleanup' -ReadOnly -Sql @'
SELECT (SELECT count(*) FROM auth.users WHERE id BETWEEN '91000000-0000-4000-8000-000000000001'::uuid AND '91000000-0000-4000-8000-000000000004'::uuid) AS users,
       (SELECT count(*) FROM public.profiles WHERE id BETWEEN '91000000-0000-4000-8000-000000000001'::uuid AND '91000000-0000-4000-8000-000000000004'::uuid) AS profiles,
       (SELECT count(*) FROM public.technician_profiles WHERE profile_id BETWEEN '91000000-0000-4000-8000-000000000001'::uuid AND '91000000-0000-4000-8000-000000000004'::uuid) AS technician_profiles,
       (SELECT count(*) FROM public.addresses WHERE id BETWEEN '93000000-0000-4000-8000-000000000001'::uuid AND '93000000-0000-4000-8000-000000000003'::uuid) AS addresses,
       (SELECT count(*) FROM public.bookings WHERE id BETWEEN '94000000-0000-4000-8000-000000000001'::uuid AND '94000000-0000-4000-8000-000000000004'::uuid) AS bookings,
       (SELECT count(*) FROM public.service_categories WHERE id='92000000-0000-4000-8000-000000000001'::uuid OR slug='booking-concurrency-v2-fixture') AS categories;
'@
  if (@('users','profiles','technician_profiles','addresses','bookings','categories' | Where-Object { [int]$counts.$_ -ne 0 }).Count -ne 0) { throw 'Cleanup verification found residual fixtures.' }
  Write-Host "PASS: four Booking races, lock evidence, final states, and cleanup verified. Logs: $logRoot"
}
catch {
  Write-Error "BLOCKED/FAIL: $($_.Exception.Message)"
  if ($fixtureSetupCompleted) { Write-Error 'Fixtures are intentionally preserved; do not rerun setup or cleanup until their state and all sessions are inspected.' }
  Write-Error "Logs: $logRoot"
  exit 1
}
