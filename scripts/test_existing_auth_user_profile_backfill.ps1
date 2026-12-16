[CmdletBinding()]
param()

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$script:RepoRoot = Split-Path -Parent $PSScriptRoot
$script:Workdir = $null
$script:StackName = $null
$script:StackIdentityId = $null
$script:ContainerId = $null
$script:DatabaseEndpoint = $null
$script:LogPath = $null
$script:StackStartAttempted = $false
$script:StackOwnershipVerified = $false
$script:CurrentStep = 'Preflight'
$script:Failure = $null
$script:Steps = New-Object System.Collections.ArrayList
$script:ReservedPorts = New-Object System.Collections.ArrayList
$script:ForbiddenPorts = @(55422, 56422, 61422)
$script:PreviousTelemetryDisabled = $env:SUPABASE_TELEMETRY_DISABLED
$script:PreviousDoNotTrack = $env:DO_NOT_TRACK
$script:PreviousExperimentalStack = $env:SUPABASE_EXPERIMENTAL_STACK
$script:PortOverrideVariables = @(
  'SUPABASE_STACK',
  'SUPABASE_PROJECT_ID',
  'SUPABASE_API_PORT',
  'SUPABASE_DB_PORT',
  'SUPABASE_POOLER_PORT',
  'SUPABASE_STUDIO_PORT',
  'SUPABASE_INBUCKET_PORT',
  'SUPABASE_EDGE_RUNTIME_INSPECTOR_PORT'
)
$script:PreviousPortOverrides = @{}
foreach ($name in $script:PortOverrideVariables) {
  $script:PreviousPortOverrides[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}

function ConvertTo-SafeText {
  param([object]$Value)

  if ($null -eq $Value) {
    return ''
  }

  $text = [string]$Value
  $text = [regex]::Replace(
    $text,
    '(?i)(SECRET_KEY|SERVICE_ROLE_KEY|ANON_KEY|PUBLISHABLE_KEY|DB_PASSWORD|POSTGRES_PASSWORD|JWT_SECRET|SUPABASE_ACCESS_TOKEN|ACCESS_TOKEN|REFRESH_TOKEN|S3_PROTOCOL_ACCESS_KEY_SECRET|S3_PROTOCOL_ACCESS_KEY_ID)(\s*[=:]\s*)"?[^\s,"}]+"?',
    '$1$2[REDACTED]'
  )
  $text = [regex]::Replace(
    $text,
    '(?i)(postgres(?:ql)?://[^:\s/@]+:)[^@\s]+@',
    '$1[REDACTED]@'
  )
  $text = [regex]::Replace(
    $text,
    '\beyJ[A-Za-z0-9_-]{16,}\.[A-Za-z0-9_-]{16,}\.[A-Za-z0-9_-]{8,}\b',
    '[REDACTED_TOKEN]'
  )
  return $text
}

function ConvertTo-OutputText {
  param([object[]]$Output)

  $parts = New-Object System.Collections.Generic.List[string]
  foreach ($item in @($Output)) {
    if ($null -ne $item) {
      [void]$parts.Add([string]$item)
    }
  }
  return ($parts -join [Environment]::NewLine)
}

function Write-HarnessLog {
  param([string]$Message)

  $safe = ConvertTo-SafeText $Message
  $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $safe
  Write-Host $line
  if ($script:LogPath) {
    Add-Content -LiteralPath $script:LogPath -Value $line -Encoding UTF8
  }
}

function Add-StepResult {
  param(
    [string]$Name,
    [ValidateSet('PASS', 'FAIL', 'BLOCKED')][string]$Status,
    [string]$Detail
  )

  [void]$script:Steps.Add([pscustomobject]@{
    Name = $Name
    Status = $Status
    Detail = (ConvertTo-SafeText $Detail)
  })
  Write-HarnessLog ('{0}: {1} — {2}' -f $Status, $Name, $Detail)
}

function Invoke-NativeCommand {
  param(
    [Parameter(Mandatory = $true)][string]$Executable,
    [Parameter(Mandatory = $true)][string[]]$Arguments
  )

  $previousPreference = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  $output = @()
  $exitCode = $null
  try {
    $output = @(& $Executable @Arguments 2>&1)
    $exitCode = $LASTEXITCODE
  }
  catch {
    $output += $_
    $exitCode = 9001
  }
  finally {
    $ErrorActionPreference = $previousPreference
  }

  return [pscustomobject]@{
    ExitCode = $exitCode
    Output = $output
    Text = (ConvertTo-OutputText $output)
  }
}

function Invoke-Supabase {
  param([Parameter(Mandatory = $true)][string[]]$CommandArguments)

  if (-not $script:Workdir -or -not $script:StackName) {
    throw 'Supabase call blocked: workdir and stack identity are not initialized.'
  }
  if ($CommandArguments.Count -lt 2) {
    throw 'Supabase command wrapper requires a subcommand and action.'
  }
  $allArguments = @($CommandArguments[0], $CommandArguments[1]) + @(
    '--workdir', $script:Workdir,
    '--stack', $script:StackName
  )
  if ($CommandArguments.Count -gt 2) {
    $allArguments += @($CommandArguments[2..($CommandArguments.Count - 1)])
  }
  return Invoke-NativeCommand -Executable 'supabase.cmd' -Arguments $allArguments
}

function Invoke-Docker {
  param([Parameter(Mandatory = $true)][string[]]$CommandArguments)
  return Invoke-NativeCommand -Executable 'docker.exe' -Arguments $CommandArguments
}

function Assert-NativeSuccess {
  param(
    [Parameter(Mandatory = $true)]$Result,
    [Parameter(Mandatory = $true)][string]$Operation
  )

  if ($null -eq $Result.ExitCode -or $Result.ExitCode -ne 0) {
    $safeOutput = ConvertTo-SafeText $Result.Text
    throw ('{0} failed with exit code {1}. {2}' -f $Operation, $Result.ExitCode, $safeOutput)
  }
}

function ConvertFrom-JsonOutput {
  param(
    [Parameter(Mandatory = $true)]$Result,
    [Parameter(Mandatory = $true)][string]$Operation
  )

  Assert-NativeSuccess -Result $Result -Operation $Operation
  $text = $Result.Text
  $firstBrace = $text.IndexOf('{')
  $lastBrace = $text.LastIndexOf('}')
  if ($firstBrace -lt 0 -or $lastBrace -le $firstBrace) {
    throw ('{0} returned no parseable JSON response.' -f $Operation)
  }
  try {
    return ($text.Substring($firstBrace, $lastBrace - $firstBrace + 1) | ConvertFrom-Json)
  }
  catch {
    throw ('{0} returned malformed JSON: {1}' -f $Operation, (ConvertTo-SafeText $_.Exception.Message))
  }
}

function Get-StackStatus {
  $result = Invoke-Supabase -CommandArguments @('stack', 'status', '--output-format', 'json')
  return ConvertFrom-JsonOutput -Result $result -Operation 'stack status'
}

function Get-DatabaseContainer {
  param([Parameter(Mandatory = $true)]$Status)

  $identity = $Status.identity
  if ($null -eq $identity -or $identity.name -ne $script:StackName) {
    throw 'Identity gate failed: CLI stack name does not match the generated stack name.'
  }
  if ([IO.Path]::GetFullPath([string]$identity.project_root).TrimEnd('\') -ine
      [IO.Path]::GetFullPath($script:Workdir).TrimEnd('\')) {
    throw 'Identity gate failed: CLI project root does not match the generated TEMP workdir.'
  }
  if (-not $identity.id -or $Status.readiness -ne 'ready' -or $Status.owner -ne 'reachable') {
    throw 'Identity gate failed: stack owner, identity ID, or readiness is not verified.'
  }

  $endpointProperty = $Status.endpoints.PSObject.Properties['database.sql']
  if ($null -eq $endpointProperty) {
    throw 'Identity gate failed: database.sql endpoint is missing.'
  }
  $endpoint = $endpointProperty.Value
  if ($endpoint.protocol -ne 'tcp' -or $endpoint.address -notin @('127.0.0.1', 'localhost')) {
    throw 'Identity gate failed: database endpoint is not loopback TCP.'
  }
  $endpointPort = [int]$endpoint.port
  if ($endpointPort -le 0 -or $script:ForbiddenPorts -contains $endpointPort) {
    throw ('Identity gate failed: database endpoint port {0} is forbidden or invalid.' -f $endpointPort)
  }

  $projectName = [IO.Path]::GetFileName($script:Workdir)
  $filterName = 'supabase-{0}-' -f $projectName
  $psResult = Invoke-Docker -CommandArguments @(
    'ps', '--filter', ('name={0}' -f $filterName),
    '--filter', 'label=com.docker.compose.service=database',
    '--format', '{{.ID}}|{{.Names}}'
  )
  Assert-NativeSuccess -Result $psResult -Operation 'docker ps database identity check'
  $matchingLines = @($psResult.Text -split "`r?`n" | Where-Object { $_ -match '^([0-9a-f]+)\|(.+)$' })
  if ($matchingLines.Count -ne 1) {
    throw ('Identity gate failed: expected one database container for this stack, found {0}.' -f $matchingLines.Count)
  }
  $shortId, $containerName = $matchingLines[0] -split '\|', 2
  if ($containerName -notmatch ('^supabase-{0}-.+-database-' -f [regex]::Escape($projectName))) {
    throw 'Identity gate failed: Docker database container name does not match this stack.'
  }

  $inspectResult = Invoke-Docker -CommandArguments @('inspect', $shortId)
  Assert-NativeSuccess -Result $inspectResult -Operation 'docker inspect database identity check'
  try {
    $dockerObject = @($inspectResult.Text | ConvertFrom-Json)[0]
  }
  catch {
    throw 'Identity gate failed: Docker inspect returned malformed JSON.'
  }
  $fullId = [string]$dockerObject.Id
  $inspectedName = [string]$dockerObject.Name
  $running = [string]$dockerObject.State.Running
  $composeProject = [string]$dockerObject.Config.Labels.'com.docker.compose.project'
  $composeService = [string]$dockerObject.Config.Labels.'com.docker.compose.service'
  $identitySuffix = ([string]$identity.id).Substring(0, 12)
  if ($inspectedName.TrimStart('/') -ne $containerName -or $running -ne 'true' -or
      $composeService -ne 'database' -or $composeProject -notlike ('*-{0}' -f $identitySuffix)) {
    throw 'Identity gate failed: Docker container labels do not bind this database to the CLI stack identity.'
  }
  $portBindings = $dockerObject.NetworkSettings.Ports
  $dbBindings = $portBindings.'5432/tcp'
  if ($null -eq $dbBindings -or @($dbBindings).Count -lt 1) {
    throw 'Identity gate failed: Docker database container does not publish PostgreSQL.'
  }
  foreach ($binding in @($dbBindings)) {
    if ($binding.HostIp -ne '127.0.0.1' -or $script:ForbiddenPorts -contains [int]$binding.HostPort) {
      throw 'Identity gate failed: Docker database binding is not loopback or collides with a protected port.'
    }
  }

  $script:StackIdentityId = [string]$identity.id
  $script:ContainerId = $fullId
  $script:DatabaseEndpoint = '{0}:{1}' -f $endpoint.address, $endpointPort
  return [pscustomobject]@{
    Status = $Status
    ContainerId = $fullId
    ContainerName = $containerName
    Endpoint = $script:DatabaseEndpoint
    IdentityId = $script:StackIdentityId
  }
}

function Assert-OwnedDisposable {
  $status = Get-StackStatus
  return Get-DatabaseContainer -Status $status
}

function Get-AvailablePort {
  for ($attempt = 0; $attempt -lt 40; $attempt++) {
    $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    try {
      $listener.Start()
      $port = [int]$listener.LocalEndpoint.Port
    }
    finally {
      $listener.Stop()
    }
    if ($script:ForbiddenPorts -notcontains $port -and $script:ReservedPorts -notcontains $port) {
      [void]$script:ReservedPorts.Add($port)
      return $port
    }
  }
  throw 'Could not reserve a unique loopback port for the isolated Disposable stack.'
}

function Initialize-TemporaryProject {
  $suffix = [guid]::NewGuid().ToString('N').Substring(0, 8)
  $script:StackName = 'fbh-{0}' -f $suffix
  $script:Workdir = Join-Path $env:TEMP ('fixmatch-backfill-harness-{0}' -f $suffix)
  if (Test-Path -LiteralPath $script:Workdir) {
    throw 'Generated TEMP workdir already exists; refusing to reuse it.'
  }

  $supabaseDir = Join-Path $script:Workdir 'supabase'
  $migrationDir = Join-Path $supabaseDir 'migrations'
  $harnessDir = Join-Path $script:Workdir 'harness'
  New-Item -ItemType Directory -Path $migrationDir -Force | Out-Null
  New-Item -ItemType Directory -Path $harnessDir -Force | Out-Null
  $script:LogPath = Join-Path $script:Workdir 'harness.log'

  $config = [ordered]@{
    '$schema' = 'https://supabase.com/schemas/config/v1.json'
    project_id = $script:StackName
    api = [ordered]@{
      enabled = $true
      port = Get-AvailablePort
      schemas = @('public', 'graphql_public')
      extra_search_path = @('public', 'extensions')
      max_rows = 1000
    }
    db = [ordered]@{
      port = Get-AvailablePort
      shadow_port = Get-AvailablePort
      health_timeout = '2m'
      major_version = 17
      pooler = [ordered]@{ enabled = $false; port = Get-AvailablePort }
    }
    studio = [ordered]@{ enabled = $true; port = Get-AvailablePort }
    local_smtp = [ordered]@{ enabled = $true; port = Get-AvailablePort }
    edge_runtime = [ordered]@{ enabled = $true; inspector_port = Get-AvailablePort }
    analytics = [ordered]@{ enabled = $false; port = Get-AvailablePort }
  }
  $configPath = Join-Path $supabaseDir 'config.jsonc'
  $json = $config | ConvertTo-Json -Depth 12
  [IO.File]::WriteAllText($configPath, $json, (New-Object System.Text.UTF8Encoding($false)))
  Write-HarnessLog ('Created unique TEMP project {0} at {1}; protected ports excluded.' -f $script:StackName, $script:Workdir)
}

function Get-PrerequisiteMigrations {
  return @(
    '20261206030000_base_booking_prerequisites.sql',
    '20261206040000_booking_schema.sql',
    '20261206050000_customer_address_rpcs.sql',
    '20261206060000_customer_address_customer_role.sql',
    '20261206220229_customer_booking_history_rpc.sql',
    '20261207024958_technician_service_categories_read_rpc.sql',
    '20261207150930_admin_foundation.sql',
    '20261208120000_booking_technician_status_authorization.sql',
    '20261208130000_customer_address_location_foundation.sql',
    '20261208140000_customer_address_rpcs_coordinates.sql'
  )
}

function Get-MigrationList {
  [void](Assert-OwnedDisposable)
  $result = Invoke-Supabase -CommandArguments @('migration', 'list')
  $json = ConvertFrom-JsonOutput -Result $result -Operation 'migration list'
  return $json
}

function Get-MigrationRecord {
  param([Parameter(Mandatory = $true)]$History, [Parameter(Mandatory = $true)][string]$Version)
  return @($History.migrations | Where-Object { [string]$_.local -eq $Version })
}

function Assert-PrerequisitesApplied {
  param([Parameter(Mandatory = $true)]$History)
  foreach ($file in (Get-PrerequisiteMigrations)) {
    $version = $file.Substring(0, 14)
    $record = @(Get-MigrationRecord -History $History -Version $version)
    if ($record.Count -ne 1 -or [string]$record[0].remote -ne $version) {
      throw ('Prerequisite {0} is not confirmed Applied.' -f $version)
    }
  }
}

function Assert-TargetPending {
  param([Parameter(Mandatory = $true)]$History)
  $targetVersion = '20261209090000'
  $record = @(Get-MigrationRecord -History $History -Version $targetVersion)
  if ($record.Count -ne 1 -or -not [string]::IsNullOrEmpty([string]$record[0].remote)) {
    throw 'Target migration is not pending on the harness-owned Disposable stack.'
  }
  if ($History.target.kind -ne 'local' -or $History.target.host -notin @('127.0.0.1', 'localhost')) {
    throw 'Target gate failed: migration history does not point to a Local loopback stack.'
  }
  if ([int]$History.target.port -in $script:ForbiddenPorts) {
    throw 'Target gate failed: migration history points to a protected database port.'
  }
}

function Write-SqlFile {
  param([Parameter(Mandatory = $true)][string]$Name, [Parameter(Mandatory = $true)][string]$Sql)
  $path = Join-Path (Join-Path $script:Workdir 'harness') $Name
  [IO.File]::WriteAllText($path, $Sql, (New-Object System.Text.UTF8Encoding($false)))
  return $path
}

function Invoke-OwnedPsqlFile {
  param([Parameter(Mandatory = $true)][string]$Path)

  $owned = Assert-OwnedDisposable
  if ($owned.ContainerId -ne $script:ContainerId) {
    throw 'Database command blocked: Docker database container identity changed.'
  }
  $remoteName = 'fbh-{0}-{1}.sql' -f $script:StackName, ([guid]::NewGuid().ToString('N').Substring(0, 8))
  $containerPath = '/tmp/{0}' -f $remoteName
  $copyResult = Invoke-Docker -CommandArguments @('cp', $Path, ('{0}:{1}' -f $script:ContainerId, $containerPath))
  Assert-NativeSuccess -Result $copyResult -Operation 'copy isolated fixture SQL into owned database container'

  [void](Assert-OwnedDisposable)
  $psqlResult = Invoke-Docker -CommandArguments @(
    'exec', $script:ContainerId, 'psql', '-U', 'postgres', '-d', 'postgres',
    '-v', 'ON_ERROR_STOP=1', '-f', $containerPath
  )
  Assert-NativeSuccess -Result $psqlResult -Operation 'execute isolated fixture SQL'
}

function Get-ReadOnlyRow {
  param([Parameter(Mandatory = $true)][string]$Name, [Parameter(Mandatory = $true)][string]$Sql)

  [void](Assert-OwnedDisposable)
  $file = Write-SqlFile -Name $Name -Sql $Sql
  $result = Invoke-Supabase -CommandArguments @('db', 'query', '--read-only', '--file', $file)
  $response = ConvertFrom-JsonOutput -Result $result -Operation ('read-only query {0}' -f $Name)
  if (@($response.rows).Count -ne 1) {
    throw ('Read-only query {0} did not return exactly one row.' -f $Name)
  }
  return $response.rows[0]
}

function New-FixtureSnapshotSql {
  param([Parameter(Mandatory = $true)][string]$Id)
  return @"
SELECT
  (SELECT count(*) FROM auth.users WHERE id = '$Id'::uuid)::integer AS auth_count,
  (SELECT count(*) FROM public.profiles WHERE id = '$Id'::uuid)::integer AS profile_count,
  (SELECT role FROM public.profiles WHERE id = '$Id'::uuid) AS profile_role,
  (SELECT count(*) FROM public.technician_profiles WHERE profile_id = '$Id'::uuid)::integer AS technician_count,
  (SELECT count(*) FROM public.profiles p WHERE p.id = '$Id'::uuid AND NOT EXISTS (SELECT 1 FROM auth.users u WHERE u.id = p.id))::integer AS orphan_profile_count,
  (SELECT count(*) FROM public.technician_profiles t WHERE t.profile_id = '$Id'::uuid AND NOT EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = t.profile_id))::integer AS orphan_technician_count,
  (SELECT count(*) FROM public.profiles p WHERE p.id = '$Id'::uuid AND p.role = 'technician' AND NOT EXISTS (SELECT 1 FROM public.technician_profiles t WHERE t.profile_id = p.id))::integer AS technician_without_application_count,
  (SELECT count(*) FROM public.technician_profiles t JOIN public.profiles p ON p.id = t.profile_id WHERE t.profile_id = '$Id'::uuid AND p.role IS DISTINCT FROM 'technician')::integer AS nontechnician_with_application_count,
  (SELECT convalidated FROM pg_catalog.pg_constraint WHERE conrelid = 'public.profiles'::regclass AND conname = 'profiles_id_fkey') AS profiles_fk_valid,
  (SELECT convalidated FROM pg_catalog.pg_constraint WHERE conrelid = 'public.technician_profiles'::regclass AND conname = 'technician_profiles_profile_id_fkey') AS technician_fk_valid,
  (SELECT md5(prosrc) FROM pg_catalog.pg_proc WHERE oid = 'public.handle_new_user()'::regprocedure) AS function_hash;
"@
}

function Assert-ScenarioSnapshot {
  param([Parameter(Mandatory = $true)]$Row, [Parameter(Mandatory = $true)][string]$Scenario)

  switch ($Scenario) {
    'orphan_profiles' {
      if ([int]$Row.auth_count -ne 0 -or [int]$Row.profile_count -ne 1 -or
          [int]$Row.orphan_profile_count -ne 1 -or $Row.profiles_fk_valid -ne $false) {
        throw 'Orphan profiles fixture did not match its expected preflight state.'
      }
    }
    'orphan_technician_profiles' {
      if ([int]$Row.auth_count -ne 0 -or [int]$Row.technician_count -ne 1 -or
          [int]$Row.orphan_technician_count -ne 1 -or $Row.technician_fk_valid -ne $false) {
        throw 'Orphan technician profiles fixture did not match its expected preflight state.'
      }
    }
    'technician_without_application' {
      if ([int]$Row.auth_count -ne 1 -or [int]$Row.profile_count -ne 1 -or
          [string]$Row.profile_role -ne 'technician' -or [int]$Row.technician_count -ne 0 -or
          [int]$Row.technician_without_application_count -ne 1) {
        throw 'Technician without application fixture did not match its expected preflight state.'
      }
    }
    'nontechnician_with_application' {
      if ([int]$Row.auth_count -ne 1 -or [int]$Row.profile_count -ne 1 -or
          [string]$Row.profile_role -ne 'customer' -or [int]$Row.technician_count -ne 1 -or
          [int]$Row.nontechnician_with_application_count -ne 1) {
        throw 'Non-technician with application fixture did not match its expected preflight state.'
      }
    }
  }
}

function Invoke-PreflightScenario {
  param(
    [Parameter(Mandatory = $true)][string]$Name,
    [Parameter(Mandatory = $true)][string]$Id,
    [Parameter(Mandatory = $true)][string]$SetupSql,
    [Parameter(Mandatory = $true)][string]$CleanupSql,
    [Parameter(Mandatory = $true)][string]$ExpectedDetail
  )

  $script:CurrentStep = 'Preflight ' + $Name
  $setupCompleted = $false
  $scenarioError = $null
  try {
    $setupPath = Write-SqlFile -Name ($Name + '-setup.sql') -Sql $SetupSql
    Invoke-OwnedPsqlFile -Path $setupPath
    $setupCompleted = $true

    $before = Get-ReadOnlyRow -Name ($Name + '-before.sql') -Sql (New-FixtureSnapshotSql -Id $Id)
    Assert-ScenarioSnapshot -Row $before -Scenario $Name
    $beforeSnapshot = ($before | ConvertTo-Json -Compress -Depth 5)
    Assert-TargetPending -History (Get-MigrationList)

    [void](Assert-OwnedDisposable)
    $migrationResult = Invoke-Supabase -CommandArguments @('migration', 'up')
    if ($migrationResult.ExitCode -eq 0) {
      throw ('Preflight {0} unexpectedly succeeded; refusing to continue after Target application.' -f $Name)
    }
    if ($migrationResult.Text -notmatch 'SQLSTATE\s+23514' -or $migrationResult.Text -notmatch [regex]::Escape($ExpectedDetail)) {
      throw ('Preflight {0} failed without the expected SQLSTATE/detail: {1}' -f $Name, (ConvertTo-SafeText $migrationResult.Text))
    }

    Assert-TargetPending -History (Get-MigrationList)
    $after = Get-ReadOnlyRow -Name ($Name + '-after.sql') -Sql (New-FixtureSnapshotSql -Id $Id)
    $afterSnapshot = ($after | ConvertTo-Json -Compress -Depth 5)
    if ($beforeSnapshot -ne $afterSnapshot) {
      throw ('Preflight {0} left partial fixture/function changes after migration rollback.' -f $Name)
    }
  }
  catch {
    $scenarioError = $_
  }
  finally {
    if ($setupCompleted) {
      $cleanupPath = Write-SqlFile -Name ($Name + '-cleanup.sql') -Sql $CleanupSql
      Invoke-OwnedPsqlFile -Path $cleanupPath
    }
  }

  if ($null -ne $scenarioError) {
    throw $scenarioError
  }

  if ($Name -in @('orphan_profiles', 'orphan_technician_profiles')) {
    $fkName = if ($Name -eq 'orphan_profiles') { 'profiles_id_fkey' } else { 'technician_profiles_profile_id_fkey' }
    $fkRow = Get-ReadOnlyRow -Name ($Name + '-fk-check.sql') -Sql @"
SELECT convalidated AS fk_valid
FROM pg_catalog.pg_constraint
WHERE conrelid = 'public.$(if ($Name -eq 'orphan_profiles') { 'profiles' } else { 'technician_profiles' })'::regclass
  AND conname = '$fkName';
"@
    if ($fkRow.fk_valid -ne $true) {
      throw ('Cleanup did not restore and validate {0}.' -f $fkName)
    }
  }
  $cleanupState = Get-ReadOnlyRow -Name ($Name + '-clean-check.sql') -Sql (New-FixtureSnapshotSql -Id $Id)
  if ([int]$cleanupState.auth_count -ne 0 -or [int]$cleanupState.profile_count -ne 0 -or
      [int]$cleanupState.technician_count -ne 0) {
    throw ('Cleanup left fixture rows for preflight case {0}.' -f $Name)
  }
  Add-StepResult -Name ('Preflight ' + $Name) -Status 'PASS' -Detail ('Migration rejected with SQLSTATE 23514 and {0}; history pending, state rolled back, fixtures cleaned.' -f $ExpectedDetail)
}

function New-PreflightSql {
  $id1 = '99100000-0000-4000-8000-000000000001'
  $id2 = '99100000-0000-4000-8000-000000000002'
  $id3 = '99100000-0000-4000-8000-000000000003'
  $id4 = '99100000-0000-4000-8000-000000000004'
  $authInsert3 = @"
INSERT INTO auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data)
VALUES ('$id3', 'authenticated', 'authenticated', 'fbh-case3@example.invalid', '', now(), '{"provider":"email","providers":["email"]}', '{"role":"customer"}');
"@
  $authInsert4 = @"
INSERT INTO auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data)
VALUES ('$id4', 'authenticated', 'authenticated', 'fbh-case4@example.invalid', '', now(), '{"provider":"email","providers":["email"]}', '{"role":"customer"}');
"@
  return @(
    [pscustomobject]@{
      Name = 'orphan_profiles'; Id = $id1; Expected = 'orphan_profiles=1'
      Setup = @"
BEGIN;
DO `$guard`$ BEGIN IF EXISTS (SELECT 1 FROM public.profiles WHERE id = '$id1') OR EXISTS (SELECT 1 FROM auth.users WHERE id = '$id1') THEN RAISE EXCEPTION 'fixture collision'; END IF; END `$guard`$;
ALTER TABLE public.profiles DROP CONSTRAINT profiles_id_fkey;
INSERT INTO public.profiles(id, full_name, role) VALUES ('$id1', 'Harness orphan profile', 'customer');
ALTER TABLE public.profiles ADD CONSTRAINT profiles_id_fkey FOREIGN KEY(id) REFERENCES auth.users(id) ON DELETE CASCADE NOT VALID;
COMMIT;
"@
      Cleanup = @"
BEGIN;
DELETE FROM public.profiles WHERE id = '$id1';
ALTER TABLE public.profiles VALIDATE CONSTRAINT profiles_id_fkey;
COMMIT;
"@
    },
    [pscustomobject]@{
      Name = 'orphan_technician_profiles'; Id = $id2; Expected = 'orphan_technician_profiles=1'
      Setup = @"
BEGIN;
DO `$guard`$ BEGIN IF EXISTS (SELECT 1 FROM public.technician_profiles WHERE profile_id = '$id2') OR EXISTS (SELECT 1 FROM public.profiles WHERE id = '$id2') THEN RAISE EXCEPTION 'fixture collision'; END IF; END `$guard`$;
ALTER TABLE public.technician_profiles DROP CONSTRAINT technician_profiles_profile_id_fkey;
INSERT INTO public.technician_profiles(profile_id) VALUES ('$id2');
ALTER TABLE public.technician_profiles ADD CONSTRAINT technician_profiles_profile_id_fkey FOREIGN KEY(profile_id) REFERENCES public.profiles(id) ON DELETE CASCADE NOT VALID;
COMMIT;
"@
      Cleanup = @"
BEGIN;
DELETE FROM public.technician_profiles WHERE profile_id = '$id2';
ALTER TABLE public.technician_profiles VALIDATE CONSTRAINT technician_profiles_profile_id_fkey;
COMMIT;
"@
    },
    [pscustomobject]@{
      Name = 'technician_without_application'; Id = $id3; Expected = 'technician_roles_without_profiles=1'
      Setup = @"
BEGIN;
DO `$guard`$ BEGIN IF EXISTS (SELECT 1 FROM auth.users WHERE id = '$id3' OR email = 'fbh-case3@example.invalid') THEN RAISE EXCEPTION 'fixture collision'; END IF; END `$guard`$;
$authInsert3
UPDATE public.profiles SET role = 'technician' WHERE id = '$id3';
COMMIT;
"@
      Cleanup = @"
BEGIN;
DELETE FROM public.technician_profiles WHERE profile_id = '$id3';
DELETE FROM public.profiles WHERE id = '$id3';
DELETE FROM auth.users WHERE id = '$id3';
COMMIT;
"@
    },
    [pscustomobject]@{
      Name = 'nontechnician_with_application'; Id = $id4; Expected = 'non_technician_roles_with_technician_profiles=1'
      Setup = @"
BEGIN;
DO `$guard`$ BEGIN IF EXISTS (SELECT 1 FROM auth.users WHERE id = '$id4' OR email = 'fbh-case4@example.invalid') THEN RAISE EXCEPTION 'fixture collision'; END IF; END `$guard`$;
$authInsert4
INSERT INTO public.technician_profiles(profile_id) VALUES ('$id4');
COMMIT;
"@
      Cleanup = @"
BEGIN;
DELETE FROM public.technician_profiles WHERE profile_id = '$id4';
DELETE FROM public.profiles WHERE id = '$id4';
DELETE FROM auth.users WHERE id = '$id4';
COMMIT;
"@
    }
  )
}

function New-HistoricalSeedSql {
  return @'
BEGIN;
DO $guard$
BEGIN
  IF EXISTS (
    SELECT 1 FROM auth.users
    WHERE id BETWEEN '99800000-0000-4000-8000-000000000001'::uuid AND '99800000-0000-4000-8000-000000000004'::uuid
       OR email IN (
         'historical-customer@example.invalid',
         'historical-technician@example.invalid',
         'historical-admin@example.invalid',
         'historical-incomplete@example.invalid'
       )
  ) THEN
    RAISE EXCEPTION 'historical fixture collision';
  END IF;
END
$guard$;
INSERT INTO auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data)
VALUES
('99800000-0000-4000-8000-000000000001','authenticated','authenticated','historical-customer@example.invalid','',now(),'{}','{"full_name":"Historical Customer","phone":"0800009801","role":"customer"}'),
('99800000-0000-4000-8000-000000000002','authenticated','authenticated','historical-technician@example.invalid','',now(),'{}','{"full_name":"Historical Technician Metadata","phone":"0800009802","role":"technician","status":"approved"}'),
('99800000-0000-4000-8000-000000000003','authenticated','authenticated','historical-admin@example.invalid','',now(),'{}','{"full_name":"Historical Admin","role":"admin","is_admin":true}'),
('99800000-0000-4000-8000-000000000004','authenticated','authenticated','historical-incomplete@example.invalid','',now(),'{}','{}');
DO $trigger_assert$
BEGIN
  IF (SELECT count(*) FROM public.profiles WHERE id BETWEEN '99800000-0000-4000-8000-000000000001'::uuid AND '99800000-0000-4000-8000-000000000004'::uuid) <> 4 THEN
    RAISE EXCEPTION 'pre-target signup trigger did not create all fixture profiles';
  END IF;
  IF EXISTS (SELECT 1 FROM private.admin_users WHERE user_id BETWEEN '99800000-0000-4000-8000-000000000001'::uuid AND '99800000-0000-4000-8000-000000000004'::uuid) THEN
    RAISE EXCEPTION 'pre-target trigger created an unexpected admin entitlement';
  END IF;
END
$trigger_assert$;
DELETE FROM public.profiles
WHERE id BETWEEN '99800000-0000-4000-8000-000000000001'::uuid AND '99800000-0000-4000-8000-000000000004'::uuid;
COMMIT;
'@
}

function Get-HistoricalPrecondition {
  return Get-ReadOnlyRow -Name 'historical-precondition.sql' -Sql @'
SELECT
  (SELECT count(*) FROM auth.users WHERE id BETWEEN '99800000-0000-4000-8000-000000000001'::uuid AND '99800000-0000-4000-8000-000000000004'::uuid)::integer AS auth_users,
  (SELECT count(*) FROM public.profiles WHERE id BETWEEN '99800000-0000-4000-8000-000000000001'::uuid AND '99800000-0000-4000-8000-000000000004'::uuid)::integer AS profiles,
  (SELECT count(*) FROM public.technician_profiles WHERE profile_id BETWEEN '99800000-0000-4000-8000-000000000001'::uuid AND '99800000-0000-4000-8000-000000000004'::uuid)::integer AS technician_profiles,
  (SELECT count(*) FROM private.admin_users WHERE user_id BETWEEN '99800000-0000-4000-8000-000000000001'::uuid AND '99800000-0000-4000-8000-000000000004'::uuid)::integer AS admin_entitlements;
'@
}

function Invoke-DbTest {
  param([Parameter(Mandatory = $true)][string]$Name, [Parameter(Mandatory = $true)][string]$Path, [int]$ExpectedTests = 0)

  $script:CurrentStep = 'Test ' + $Name
  [void](Assert-OwnedDisposable)
  $result = Invoke-Supabase -CommandArguments @('test', 'db', $Path)
  $testCount = 0
  if ($result.Text -match 'Tests=(\d+)') {
    $testCount = [int]$Matches[1]
  }
  if ($result.ExitCode -ne 0 -or $result.Text -notmatch 'Result:\s*PASS') {
    throw ('Test {0} failed with exit code {1}: {2}' -f $Name, $result.ExitCode, (ConvertTo-SafeText $result.Text))
  }
  if ($ExpectedTests -gt 0 -and $testCount -ne $ExpectedTests) {
    throw ('Test {0} reported {1} assertions; expected {2}.' -f $Name, $testCount, $ExpectedTests)
  }
  Add-StepResult -Name ('Test ' + $Name) -Status 'PASS' -Detail ('{0} assertions.' -f $testCount)
}

function Assert-Postconditions {
  $row = Get-ReadOnlyRow -Name 'target-postconditions.sql' -Sql @'
SELECT
  current_database() AS database_name,
  current_setting('transaction_read_only') AS transaction_read_only,
  (SELECT count(*) FROM auth.users u LEFT JOIN public.profiles p ON p.id=u.id WHERE p.id IS NULL)::integer AS auth_without_profile,
  (SELECT count(*) FROM public.profiles p WHERE NOT EXISTS(SELECT 1 FROM auth.users u WHERE u.id=p.id))::integer AS orphan_profiles,
  (SELECT count(*) FROM public.technician_profiles t WHERE NOT EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=t.profile_id))::integer AS orphan_technician_profiles,
  (SELECT count(*) FROM public.profiles p WHERE p.role='technician' AND NOT EXISTS(SELECT 1 FROM public.technician_profiles t WHERE t.profile_id=p.id))::integer AS technicians_without_application,
  (SELECT count(*) FROM public.technician_profiles t JOIN public.profiles p ON p.id=t.profile_id WHERE p.role IS DISTINCT FROM 'technician')::integer AS nontechnicians_with_application,
  (SELECT count(*) FROM auth.users u JOIN private.admin_users a ON a.user_id=u.id WHERE u.raw_user_meta_data->>'role'='admin' OR u.raw_user_meta_data->>'is_admin'='true')::integer AS metadata_admin_entitlements,
  (SELECT p.prosecdef FROM pg_catalog.pg_proc p WHERE p.oid='public.handle_new_user()'::regprocedure) AS security_definer,
  (SELECT p.proconfig @> ARRAY['search_path=""']::text[] FROM pg_catalog.pg_proc p WHERE p.oid='public.handle_new_user()'::regprocedure) AS empty_search_path,
  (SELECT r.rolname FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_roles r ON r.oid=p.proowner WHERE p.oid='public.handle_new_user()'::regprocedure) AS function_owner,
  has_function_privilege('anon','public.handle_new_user()','EXECUTE') AS anon_execute,
  has_function_privilege('authenticated','public.handle_new_user()','EXECUTE') AS authenticated_execute,
  has_function_privilege('service_role','public.handle_new_user()','EXECUTE') AS service_role_execute,
  (SELECT EXISTS(SELECT 1 FROM pg_catalog.pg_proc p CROSS JOIN LATERAL pg_catalog.aclexplode(COALESCE(p.proacl,pg_catalog.acldefault('f',p.proowner))) a WHERE p.oid='public.handle_new_user()'::regprocedure AND a.grantee=0 AND a.privilege_type='EXECUTE')) AS public_execute,
  (SELECT count(*) FROM pg_catalog.pg_trigger t WHERE t.tgrelid='auth.users'::regclass AND t.tgfoid='public.handle_new_user()'::regprocedure AND NOT t.tgisinternal)::integer AS handler_triggers,
  (SELECT count(*) FROM pg_catalog.pg_trigger t WHERE t.tgrelid='auth.users'::regclass AND t.tgfoid='public.handle_new_user()'::regprocedure AND t.tgenabled='O' AND NOT t.tgisinternal)::integer AS enabled_handler_triggers;
'@
  if ([string]$row.database_name -ne 'postgres' -or [string]$row.transaction_read_only -ne 'on' -or
      [int]$row.auth_without_profile -ne 0 -or [int]$row.orphan_profiles -ne 0 -or
      [int]$row.orphan_technician_profiles -ne 0 -or [int]$row.technicians_without_application -ne 0 -or
      [int]$row.nontechnicians_with_application -ne 0 -or [int]$row.metadata_admin_entitlements -ne 0 -or
      $row.security_definer -ne $true -or $row.empty_search_path -ne $true -or
      [string]$row.function_owner -ne 'postgres' -or $row.anon_execute -ne $false -or
      $row.authenticated_execute -ne $false -or $row.service_role_execute -ne $false -or
      $row.public_execute -ne $false -or [int]$row.handler_triggers -ne 1 -or
      [int]$row.enabled_handler_triggers -ne 1) {
    throw 'Target postconditions/security verification failed; see individual predicate values in the query response.'
  }
  Add-StepResult -Name 'Target postconditions and security' -Status 'PASS' -Detail 'Auth/profile consistency, metadata entitlement, function security, grants, and trigger checks passed.'
}

try {
  $env:SUPABASE_TELEMETRY_DISABLED = '1'
  $env:DO_NOT_TRACK = '1'
  $env:SUPABASE_EXPERIMENTAL_STACK = '1'
  foreach ($name in $script:PortOverrideVariables) {
    [Environment]::SetEnvironmentVariable($name, $null, 'Process')
  }

  $script:CurrentStep = 'Repository preflight'
  $migrationSource = Join-Path $script:RepoRoot 'supabase\migrations'
  $targetMigration = Join-Path $migrationSource '20261209090000_existing_auth_user_profile_backfill.sql'
  $targetTest = Join-Path $script:RepoRoot 'supabase\tests\existing_auth_user_profile_backfill.sql'
  $historicalTest = Join-Path $script:RepoRoot 'supabase\tests\existing_auth_user_profile_backfill_historical.sql'
  $regressionTests = @(
    'admin_foundation.sql',
    'booking_runtime_validation.sql',
    'booking_technician_status_authorization.sql',
    'customer_address_coordinates_rpc.sql',
    'customer_address_rpcs.sql',
    'customer_booking_history_rpc.sql',
    'technician_service_categories_read_rpc.sql'
  )
  if (-not (Test-Path -LiteralPath $targetMigration -PathType Leaf) -or
      -not (Test-Path -LiteralPath $targetTest -PathType Leaf) -or
      -not (Test-Path -LiteralPath $historicalTest -PathType Leaf)) {
    throw 'Repository preflight failed: a required Backfill migration or test file is missing.'
  }
  foreach ($testName in $regressionTests) {
    if (-not (Test-Path -LiteralPath (Join-Path $script:RepoRoot ('supabase\tests\' + $testName)) -PathType Leaf)) {
      throw ('Repository preflight failed: regression test {0} is missing.' -f $testName)
    }
  }
  Add-StepResult -Name 'Repository files' -Status 'PASS' -Detail 'Target migration, both Backfill tests, ten prerequisites, and seven regression tests found.'

  $script:CurrentStep = 'Create isolated TEMP project'
  Initialize-TemporaryProject
  $script:StackStartAttempted = $true
  $start = Invoke-Supabase -CommandArguments @('stack', 'start', '--eager')
  if ($start.ExitCode -ne 0) {
    throw ('Disposable stack start failed with exit code {0}: {1}' -f $start.ExitCode, (ConvertTo-SafeText $start.Text))
  }
  $owned = Assert-OwnedDisposable
  $script:StackOwnershipVerified = $true
  Add-StepResult -Name 'Disposable identity gate' -Status 'PASS' -Detail ('Stack {0}, project root verified, DB endpoint {1}, Docker container identity bound to stack ID.' -f $script:StackName, $owned.Endpoint)

  $script:CurrentStep = 'Initial database identity'
  $identityRow = Get-ReadOnlyRow -Name 'initial-database-identity.sql' -Sql @'
SELECT current_database() AS database_name,
       current_setting('transaction_read_only') AS transaction_read_only,
       inet_server_port() AS postgres_internal_port;
'@
  if ([string]$identityRow.database_name -ne 'postgres' -or
      [string]$identityRow.transaction_read_only -ne 'on' -or
      [int]$identityRow.postgres_internal_port -ne 5432) {
    throw 'Initial read-only database identity query did not match the expected Disposable PostgreSQL identity.'
  }
  Add-StepResult -Name 'Initial database identity' -Status 'PASS' -Detail ('database=postgres, internal port=5432, CLI endpoint={0}, transaction read-only.' -f $script:DatabaseEndpoint)

  $script:CurrentStep = 'Apply ten prerequisites'
  $prerequisiteFiles = Get-PrerequisiteMigrations
  foreach ($file in $prerequisiteFiles) {
    $source = Join-Path $migrationSource $file
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
      throw ('Prerequisite migration is missing: {0}' -f $file)
    }
    Copy-Item -LiteralPath $source -Destination (Join-Path (Join-Path $script:Workdir 'supabase') 'migrations')
  }
  $stagedMigrations = @(Get-ChildItem -LiteralPath (Join-Path (Join-Path $script:Workdir 'supabase') 'migrations') -Filter '*.sql' | Select-Object -ExpandProperty Name | Sort-Object)
  $expectedMigrations = @($prerequisiteFiles | Sort-Object)
  if (($stagedMigrations -join '|') -ne ($expectedMigrations -join '|')) {
    throw 'Prerequisite staging gate failed: TEMP migration directory is not exactly the ten approved files.'
  }
  $beforePrerequisites = Get-MigrationList
  foreach ($file in $prerequisiteFiles) {
    $version = $file.Substring(0, 14)
    $record = @(Get-MigrationRecord -History $beforePrerequisites -Version $version)
    if ($record.Count -ne 1 -or -not [string]::IsNullOrEmpty([string]$record[0].remote)) {
      throw ('Prerequisite apply gate failed: expected only the staged prerequisite set pending; {0} was unexpected.' -f $version)
    }
  }
  [void](Assert-OwnedDisposable)
  $prerequisiteApply = Invoke-Supabase -CommandArguments @('migration', 'up')
  if ($prerequisiteApply.ExitCode -ne 0) {
    throw ('Prerequisite migration up failed with exit code {0}: {1}' -f $prerequisiteApply.ExitCode, (ConvertTo-SafeText $prerequisiteApply.Text))
  }
  $afterPrerequisites = Get-MigrationList
  Assert-PrerequisitesApplied -History $afterPrerequisites
  if (@($afterPrerequisites.migrations | Where-Object { [string]$_.remote -and [string]$_.local -notin ($prerequisiteFiles | ForEach-Object { $_.Substring(0, 14) }) }).Count -gt 0) {
    throw 'Unexpected migration history exists outside the ten prerequisite migrations.'
  }
  Add-StepResult -Name 'Prerequisite migrations' -Status 'PASS' -Detail 'Exactly ten approved prerequisite migrations applied; Target is not yet staged.'

  $script:CurrentStep = 'Stage and gate Target'
  Copy-Item -LiteralPath $targetMigration -Destination (Join-Path (Join-Path $script:Workdir 'supabase') 'migrations')
  $sourceHash = (Get-FileHash -LiteralPath $targetMigration -Algorithm SHA256).Hash
  $stagedTarget = Join-Path (Join-Path (Join-Path $script:Workdir 'supabase') 'migrations') '20261209090000_existing_auth_user_profile_backfill.sql'
  $stagedHash = (Get-FileHash -LiteralPath $stagedTarget -Algorithm SHA256).Hash
  if ($sourceHash -ne $stagedHash) {
    throw 'Target migration staging hash does not match the Repository source.'
  }
  $targetPendingHistory = Get-MigrationList
  Assert-PrerequisitesApplied -History $targetPendingHistory
  Assert-TargetPending -History $targetPendingHistory
  Add-StepResult -Name 'Target pending gate' -Status 'PASS' -Detail 'Target staged unchanged in TEMP and is the only pending migration.'

  $script:CurrentStep = 'Preflight rollback tests'
  foreach ($scenario in (New-PreflightSql)) {
    Invoke-PreflightScenario -Name $scenario.Name -Id $scenario.Id -SetupSql $scenario.Setup -CleanupSql $scenario.Cleanup -ExpectedDetail $scenario.Expected
  }

  $script:CurrentStep = 'Historical fixture setup'
  $seedPath = Write-SqlFile -Name 'seed-historical-users.sql' -Sql (New-HistoricalSeedSql)
  Invoke-OwnedPsqlFile -Path $seedPath
  $historicalState = Get-HistoricalPrecondition
  if ([int]$historicalState.auth_users -ne 4 -or [int]$historicalState.profiles -ne 0 -or
      [int]$historicalState.technician_profiles -ne 0 -or [int]$historicalState.admin_entitlements -ne 0) {
    throw 'Historical pre-Apply state failed: expected four Auth users with no profiles, technician apps, or admin entitlements.'
  }
  Assert-TargetPending -History (Get-MigrationList)
  Add-StepResult -Name 'Historical fixture precondition' -Status 'PASS' -Detail 'Four Auth users exist without profiles before Target Apply.'

  $script:CurrentStep = 'Apply Target to harness-owned Disposable'
  [void](Assert-OwnedDisposable)
  $targetApply = Invoke-Supabase -CommandArguments @('migration', 'up')
  if ($targetApply.ExitCode -ne 0) {
    throw ('Target migration up failed with exit code {0}: {1}' -f $targetApply.ExitCode, (ConvertTo-SafeText $targetApply.Text))
  }
  $appliedHistory = Get-MigrationList
  Assert-PrerequisitesApplied -History $appliedHistory
  $appliedTarget = @(Get-MigrationRecord -History $appliedHistory -Version '20261209090000')
  if ($appliedTarget.Count -ne 1 -or [string]$appliedTarget[0].remote -ne '20261209090000') {
    throw 'Target migration history does not confirm the Target applied on the harness-owned stack.'
  }
  Add-StepResult -Name 'Target apply' -Status 'PASS' -Detail 'Target applied once to the new Disposable stack.'

  $script:CurrentStep = 'Historical Test'
  Invoke-DbTest -Name 'existing_auth_user_profile_backfill_historical' -Path $historicalTest -ExpectedTests 17
  $script:CurrentStep = 'Target Test'
  Invoke-DbTest -Name 'existing_auth_user_profile_backfill' -Path $targetTest -ExpectedTests 50
  $script:CurrentStep = 'Prerequisite Regression Tests'
  foreach ($testName in $regressionTests) {
    Invoke-DbTest -Name ([IO.Path]::GetFileNameWithoutExtension($testName)) -Path (Join-Path $script:RepoRoot ('supabase\tests\' + $testName))
  }

  $script:CurrentStep = 'Final history and postconditions'
  $finalHistory = Get-MigrationList
  Assert-PrerequisitesApplied -History $finalHistory
  $finalTarget = @(Get-MigrationRecord -History $finalHistory -Version '20261209090000')
  if ($finalTarget.Count -ne 1 -or [string]$finalTarget[0].remote -ne '20261209090000') {
    throw 'Final migration history does not confirm Target and prerequisites applied.'
  }
  Assert-Postconditions
  Add-StepResult -Name 'Final migration history' -Status 'PASS' -Detail 'All ten prerequisites and Target are recorded as applied on the isolated stack.'
}
catch {
  $script:Failure = ConvertTo-SafeText $_.Exception.Message
  Add-StepResult -Name $script:CurrentStep -Status 'FAIL' -Detail $script:Failure
}
finally {
  if ($script:StackStartAttempted -and $script:Workdir -and $script:StackName) {
    try {
      $owned = Assert-OwnedDisposable
      $script:StackOwnershipVerified = $true
      if ($owned.ContainerId -ne $script:ContainerId -and $script:ContainerId) {
        throw 'Cleanup blocked: Docker database container identity changed; leaving stack running.'
      }
      $stop = Invoke-Supabase -CommandArguments @('stack', 'stop')
      if ($stop.ExitCode -ne 0) {
        throw ('Owned stack stop failed with exit code {0}: {1}' -f $stop.ExitCode, (ConvertTo-SafeText $stop.Text))
      }
      Add-StepResult -Name 'Owned stack cleanup' -Status 'PASS' -Detail 'Stopped only the newly created, identity-verified stack; TEMP workdir retained.'
    }
    catch {
      $script:Failure = if ($script:Failure) { $script:Failure } else { ConvertTo-SafeText $_.Exception.Message }
      Add-StepResult -Name 'Owned stack cleanup' -Status 'BLOCKED' -Detail ('Ownership/stop could not be confirmed; resources and TEMP workdir were retained. {0}' -f $_.Exception.Message)
    }
  }
  elseif ($script:StackStartAttempted) {
    $script:Failure = if ($script:Failure) { $script:Failure } else { 'Stack was created or partially started but ownership could not be verified; resources were retained.' }
    Add-StepResult -Name 'Owned stack cleanup' -Status 'BLOCKED' -Detail 'Stack ownership could not be verified; no stop or removal command was issued.'
  }

  $env:SUPABASE_TELEMETRY_DISABLED = $script:PreviousTelemetryDisabled
  $env:DO_NOT_TRACK = $script:PreviousDoNotTrack
  $env:SUPABASE_EXPERIMENTAL_STACK = $script:PreviousExperimentalStack
  foreach ($name in $script:PortOverrideVariables) {
    [Environment]::SetEnvironmentVariable($name, $script:PreviousPortOverrides[$name], 'Process')
  }

  Write-Host ''
  Write-Host '=== Existing Auth User Profile Backfill Harness Summary ==='
  foreach ($step in $script:Steps) {
    Write-Host ('{0,-7} {1}: {2}' -f $step.Status, $step.Name, $step.Detail)
  }
  if ($script:Workdir) {
    Write-Host ('Workdir retained: {0}' -f $script:Workdir)
  }
  if ($script:Failure) {
    Write-Host ('FINAL: FAIL — {0}' -f (ConvertTo-SafeText $script:Failure))
  }
  elseif (@($script:Steps | Where-Object { $_.Status -ne 'PASS' }).Count -eq 0) {
    Write-Host 'FINAL: PASS'
  }
  else {
    Write-Host 'FINAL: BLOCKED'
    $script:Failure = 'At least one harness step did not pass.'
  }
}

if ($script:Failure) {
  exit 1
}
exit 0
