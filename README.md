# DubUrl.OleDb

Windows OLE DB connectivity and provider discovery for DubUrl. Install `DubUrl.OleDb` using NuGet. See the [DubUrl documentation](https://seddryck.github.io/DubUrl/docs/oledb-provider-locators/).

Build and test on Windows with `dotnet test DubUrl.OleDb.sln -c Release`. Live database-specific tests are owned by DubUrl.Providers and consume candidate OLE DB packages in CI.

Publishing is enabled after the Core extraction merges and NuGet trusted publishing is configured, using the repository variable `ENABLE_NUGET_PUBLISHING`.

During the coordinated cutover, CI uses the pinned Core source candidate until the first release of the separated Core/Querying packages is available. Enabling publishing switches ordinary builds to the pinned published dependency version.
