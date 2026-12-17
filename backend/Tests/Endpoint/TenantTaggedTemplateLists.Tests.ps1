BeforeAll {
    $RepoRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSCommandPath))
    class HttpResponseContext { [object]$StatusCode; [object]$Body }
    $Accelerators = [psobject].Assembly.GetType('System.Management.Automation.TypeAccelerators')
    if (-not $Accelerators::Get.ContainsKey('HttpStatusCode')) {
        $Accelerators::Add('HttpStatusCode', [System.Net.HttpStatusCode])
    }

    function Get-CippTable { param($tablename) @{ TableName = $tablename } }
    function Get-CIPPAzDataTableEntity { param($TableName, $Filter) $script:Rows }
    function Write-LogMessage { param($headers, $API, $message, $sev) }
    function Select-CippAllowedTenantData {
        param([Parameter(ValueFromPipeline = $true)]$InputObject, [string[]]$TenantProperty)
        process { if ($null -eq $script:TenantAccess -or $script:TenantAccess -contains $InputObject.($TenantProperty[0])) { $InputObject } }
    }
    function Get-Tenants {
        param($TenantFilter)
        @($script:Tenants).Where({ $_ -and $TenantFilter -in @($_.customerId, $_.defaultDomainName, $_.initialDomainName) })
    }
    $UsersPath = Join-Path $RepoRoot 'Modules/CIPPHTTP/Public/Entrypoints/HTTP Functions/Identity/Administration/Users'
    . (Join-Path $UsersPath 'Invoke-ListJITAdminTemplates.ps1')
    . (Join-Path $UsersPath 'Invoke-ListNewUserDefaults.ps1')

    function New-TemplateRow($Name, $Tenant) {
        [pscustomobject]@{ GUID = $Name; RowKey = $Name; JSON = (@{ templateName = $Name; tenantFilter = $Tenant } | ConvertTo-Json) }
    }

    function Get-TemplateNames($Endpoint, $Query) {
        $Response = & $Endpoint -Request ([pscustomobject]@{ Params = @{}; Headers = @{}; Query = $Query; Body = $null })
        @(($Response.Body | ConvertFrom-Json).templateName | Sort-Object)
    }
}

Describe '<Endpoint> tenant scope' -ForEach @(
    @{ Endpoint = 'Invoke-ListJITAdminTemplates' }
    @{ Endpoint = 'Invoke-ListNewUserDefaults' }
) {
    BeforeEach {
        $script:Rows = @(
            New-TemplateRow 'shared' 'AllTenants'
            New-TemplateRow 'mine' 'contoso.onmicrosoft.com'
            New-TemplateRow 'theirs' 'fabrikam.onmicrosoft.com'
        )
        $script:TenantAccess = @('contoso.onmicrosoft.com')
    }

    It 'lists all-tenant templates and the caller''s own tenant templates' {
        Get-TemplateNames $Endpoint @{} | Should -Be @('mine', 'shared')
        Get-TemplateNames $Endpoint @{ TenantFilter = 'contoso.onmicrosoft.com' } | Should -Be @('mine', 'shared')
    }

    It 'hides another tenant''s templates when that tenant is requested directly' {
        Get-TemplateNames $Endpoint @{ TenantFilter = 'fabrikam.onmicrosoft.com' } | Should -Be @('shared')
    }

    It 'lists every template for an unrestricted caller' {
        $script:TenantAccess = $null
        Get-TemplateNames $Endpoint @{} | Should -Be @('mine', 'shared', 'theirs')
    }
}

Describe 'Invoke-ListNewUserDefaults tenant identifiers' {
    BeforeEach {
        $script:Rows = @(
            New-TemplateRow 'shared' 'AllTenants'
            New-TemplateRow 'byDomain' 'contoso.com'
            New-TemplateRow 'byId' '11111111-1111-1111-1111-111111111111'
            New-TemplateRow 'theirs' 'fabrikam.onmicrosoft.com'
        )
        $script:TenantAccess = $null
        $script:Tenants = @(
            [pscustomobject]@{
                customerId        = '11111111-1111-1111-1111-111111111111'
                defaultDomainName = 'contoso.com'
                initialDomainName = 'contoso.onmicrosoft.com'
            }
        )
    }

    AfterEach {
        $script:Tenants = @()
    }

    It 'lists a tenant''s templates when asked by <Name>' -ForEach @(
        @{ Name = 'tenant id'; TenantFilter = '11111111-1111-1111-1111-111111111111' }
        @{ Name = 'default domain'; TenantFilter = 'contoso.com' }
        @{ Name = 'initial domain'; TenantFilter = 'contoso.onmicrosoft.com' }
    ) {
        Get-TemplateNames 'Invoke-ListNewUserDefaults' @{ TenantFilter = $TenantFilter } | Should -Be @('byDomain', 'byId', 'shared')
    }

    It 'leaves out all-tenant templates when includeAllTenants is false' {
        Get-TemplateNames 'Invoke-ListNewUserDefaults' @{ TenantFilter = '11111111-1111-1111-1111-111111111111'; includeAllTenants = $false } | Should -Be @('byDomain', 'byId')
    }

    It 'filters on the value as given when the tenant cannot be resolved' {
        Get-TemplateNames 'Invoke-ListNewUserDefaults' @{ TenantFilter = 'fabrikam.onmicrosoft.com' } | Should -Be @('shared', 'theirs')
    }
}
