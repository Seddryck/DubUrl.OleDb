[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $CoreRoot,
    [Parameter(Mandatory)][string] $Version,
    [Parameter(Mandatory)][string] $RepositoryRoot
)
$ErrorActionPreference = 'Stop'
$feed = Join-Path $RepositoryRoot 'artifacts/core-feed'
$projects = [ordered]@{
    'DubUrl.Parser' = 'DubUrl.Parser/DubUrl.Parser.csproj'
    'DubUrl.Core' = 'DubUrl.Core/DubUrl.Core.csproj'
    'DubUrl.Querying' = 'DubUrl.Querying/DubUrl.Querying.csproj'
    'DubUrl.MicroOrm' = 'DubUrl.MicroOrm/DubUrl.MicroOrm.csproj'
    'DubUrl' = 'DubUrl.Compatibility/DubUrl.Compatibility.csproj'
    'DubUrl.Extensions' = 'DubUrl.Extensions/DubUrl.Extensions.csproj'
}
foreach ($id in $projects.Keys) {
    dotnet pack (Join-Path $CoreRoot $projects[$id]) -c Release "-p:Version=$Version" -p:ContinuousIntegrationBuild=true -o $feed --nologo
    if ($LASTEXITCODE -or !(Test-Path (Join-Path $feed "$id.$Version.nupkg"))) { throw "Packing $id failed." }
}
$mapping = ($projects.Keys | ForEach-Object { '      <package pattern="{0}" />' -f $_ }) -join [Environment]::NewLine
$escapedFeed = [Security.SecurityElement]::Escape($feed)
@"
<configuration>
  <packageSources>
    <clear />
    <add key="candidate" value="$escapedFeed" />
    <add key="nuget.org" value="https://api.nuget.org/v3/index.json" />
  </packageSources>
  <packageSourceMapping>
    <packageSource key="candidate">
$mapping
    </packageSource>
    <packageSource key="nuget.org"><package pattern="*" /></packageSource>
  </packageSourceMapping>
</configuration>
"@ | Set-Content (Join-Path $RepositoryRoot 'NuGet.Config')
$packages = Join-Path $env:RUNNER_TEMP ('oledb-' + [Guid]::NewGuid().ToString('N'))
"DUBURLVERSION=$Version" >> $env:GITHUB_ENV
"NUGET_PACKAGES=$packages" >> $env:GITHUB_ENV
Write-Host "Testing Core commit $(git -C $CoreRoot rev-parse HEAD), version $Version"
Write-Host "Testing OLE DB commit $(git -C $RepositoryRoot rev-parse HEAD)"
