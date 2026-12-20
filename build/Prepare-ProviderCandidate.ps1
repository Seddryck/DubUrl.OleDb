$ErrorActionPreference = 'Stop'
$workspace = $env:GITHUB_WORKSPACE
if ([string]::IsNullOrWhiteSpace($workspace)) { throw 'GITHUB_WORKSPACE is required.' }

$feed = Join-Path $workspace 'artifacts/core-candidate-feed'
$tempRoot = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { [IO.Path]::GetTempPath() }
$packages = Join-Path $tempRoot ('dqa-' + [Guid]::NewGuid().ToString('N').Substring(0,8))
$coreRoot = Join-Path $workspace '.qa-core'
$version = $env:QA_CORE_VERSION
Write-Host "Core candidate: $(git -C $coreRoot rev-parse HEAD); OLE DB candidate: $(git -C (Join-Path $workspace '.qa-oledb') rev-parse HEAD); version: $version"
$candidateProjects = [ordered]@{
    'DubUrl.Parser' = 'DubUrl.Parser/DubUrl.Parser.csproj'
    'DubUrl.Core' = 'DubUrl.Core/DubUrl.Core.csproj'
    'DubUrl.Querying' = 'DubUrl.Querying/DubUrl.Querying.csproj'
    'DubUrl.MicroOrm' = 'DubUrl.MicroOrm/DubUrl.MicroOrm.csproj'
    'DubUrl' = 'DubUrl.Compatibility/DubUrl.Compatibility.csproj'
    'DubUrl.Extensions' = 'DubUrl.Extensions/DubUrl.Extensions.csproj'
}

foreach ($id in $candidateProjects.Keys) {
    $project = Join-Path $coreRoot $candidateProjects[$id]
    dotnet pack $project -c Release "-p:Version=$version" -p:PackageIcon= -p:ContinuousIntegrationBuild=true -o $feed --nologo
    if ($LASTEXITCODE -or !(Test-Path -LiteralPath (Join-Path $feed "$id.$version.nupkg"))) {
        throw "Could not pack candidate package '$id'."
    }
}

# Exact package ID mappings take precedence over wildcard mappings.
$candidateMapping = ((@($candidateProjects.Keys) + 'DubUrl.OleDb') | ForEach-Object { '      <package pattern="{0}" />' -f $_ }) -join [Environment]::NewLine
$schemaMapping = '<packageSource key="schema"><package pattern="DubUrl.Schema" /><package pattern="DubUrl.Schema.Documents" /></packageSource>'
$escapedFeed = [Security.SecurityElement]::Escape($feed)
$schemaFeed = Join-Path $workspace 'artifacts/schema-feed'
New-Item -ItemType Directory -Force $schemaFeed | Out-Null
$escapedSchemaFeed = [Security.SecurityElement]::Escape($schemaFeed)
$config = @"
<?xml version="1.0" encoding="utf-8"?>
<configuration>
  <packageSources>
    <clear />
    <add key="candidate" value="$escapedFeed" />
    <add key="schema" value="$escapedSchemaFeed" />
    <add key="nuget.org" value="https://api.nuget.org/v3/index.json" />
  </packageSources>
  <packageSourceMapping>
    <clear />
    <packageSource key="candidate">
$candidateMapping
    </packageSource>
    $schemaMapping
    <packageSource key="nuget.org"><package pattern="*" /></packageSource>
  </packageSourceMapping>
</configuration>
"@
Set-Content -LiteralPath (Join-Path $workspace 'NuGet.Config') -Value $config

# A fresh global package folder prevents restore from reusing the published package with the same ID and version.
$env:NUGET_PACKAGES = $packages
Add-Content -LiteralPath $env:GITHUB_ENV -Value "NUGET_PACKAGES=$packages"
& (Join-Path $workspace 'build/Initialize-SchemaQa.ps1')
if (!(Get-ChildItem -LiteralPath $schemaFeed -Filter 'DubUrl.Schema.*.nupkg' -File)) {
    # Provider checkouts using published Schema packages leave the candidate feed empty.
    Set-Content -LiteralPath (Join-Path $workspace 'NuGet.Config') -Value $config.Replace($schemaMapping, '')
}

# Restore and pack the exact extracted OLE DB checkout against the candidate Core feed.
$oleDbProject = Join-Path $workspace '.qa-oledb/DubUrl.OleDb/DubUrl.OleDb.csproj'
dotnet restore $oleDbProject --configfile (Join-Path $workspace 'NuGet.Config') "-p:DubUrlVersion=$version" --nologo
if ($LASTEXITCODE) { throw 'OLE DB candidate restore failed.' }
dotnet pack $oleDbProject --no-restore -c Release "-p:Version=$version" "-p:DubUrlVersion=$version" -o $feed --nologo
if ($LASTEXITCODE -or !(Test-Path (Join-Path $feed "DubUrl.OleDb.$version.nupkg"))) { throw 'OLE DB candidate pack failed.' }
$qaProject = Join-Path $workspace $env:QA_PROVIDER_PROJECT
if (!(Test-Path -LiteralPath $qaProject)) {
    throw 'Provider QA project was not found.'
}
dotnet restore $qaProject --nologo
if ($LASTEXITCODE) { throw 'Could not restore the candidate QA dependencies.' }

foreach ($id in (@($candidateProjects.Keys) + 'DubUrl.OleDb')) {
    $packed = Join-Path $feed "$id.$version.nupkg"
    $packageId = $id.ToLowerInvariant()
    $restored = Join-Path $packages "$packageId/$version/$packageId.$version.nupkg"
    if ((Get-FileHash -LiteralPath $packed).Hash -ne (Get-FileHash -LiteralPath $restored).Hash) {
        throw "Restored package '$id' does not match the candidate."
    }
}
