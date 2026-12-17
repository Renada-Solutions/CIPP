function Invoke-ListNewUserDefaults {
    <#
    .FUNCTIONALITY
        Entrypoint,AnyTenant
    .ROLE
        Identity.User.Read
    .DESCRIPTION
        Lists default templates for new user creation, including default domain, usage location, and license assignments.
    #>
    [CmdletBinding()]
    param($Request, $TriggerMetadata)

    Write-Information 'Listing New User Default Templates'

    # Get the TenantFilter from query parameters
    $TenantFilter = $Request.Query.TenantFilter

    # Get the includeAllTenants flag from query or body parameters (defaults to true)
    $IncludeAllTenants = if ($Request.Query.includeAllTenants -eq $false -or $Request.Body.includeAllTenants -eq $false) {
        $false
    } else {
        $true
    }

    # Get the templates table
    $Table = Get-CippTable -tablename 'templates'
    $Filter = "PartitionKey eq 'UserDefaultTemplate'"

    # Retrieve all User Default templates
    $Templates = (Get-CIPPAzDataTableEntity @Table -Filter $Filter) | ForEach-Object {
        try {
            $row = $_
            $data = $row.JSON | ConvertFrom-Json -Depth 100 -ErrorAction Stop
            $data | Add-Member -NotePropertyMembers ([ordered]@{
                    GUID   = $row.GUID
                    RowKey = $row.RowKey
                }) -Force
            $data
        } catch {
            Write-Warning "Failed to process User Default template: $($row.RowKey) - $($_.Exception.Message)"
        }
    }

    # Templates for all tenants stay visible to everyone; a tenant's own templates only to callers with that tenant.
    $Templates = @(
        @($Templates).Where({ $_.tenantFilter -eq 'AllTenants' })
        @($Templates).Where({ $_.tenantFilter -ne 'AllTenants' }) | Select-CippAllowedTenantData -TenantProperty 'tenantFilter'
    )

    # Filter by tenant if TenantFilter is provided
    if ($TenantFilter) {
        if ($TenantFilter -eq 'AllTenants') {
            # When requesting AllTenants, return only templates stored under AllTenants
            $Templates = $Templates | Where-Object -Property tenantFilter -eq 'AllTenants'
        } else {
            # When requesting a specific tenant
            # Templates are stored against whichever tenant identifier the caller supplied - customerId,
            # default domain, or the initial .onmicrosoft.com domain - so resolve the tenant and match
            # any of them. (Get-Tenants itself accepts all three as -TenantFilter.)
            $TenantObject = Get-Tenants -TenantFilter $TenantFilter | Select-Object -First 1
            $TenantIdentifiers = @($TenantObject.defaultDomainName, $TenantObject.initialDomainName, $TenantObject.customerId) | Where-Object { $_ } | Select-Object -Unique
            if (-not $TenantIdentifiers) {
                # Tenant could not be resolved. Fall back to the raw value so we still filter on it.
                $TenantIdentifiers = @($TenantFilter)
            }
            if ($IncludeAllTenants) {
                # Include both tenant-specific and AllTenants templates
                $Templates = $Templates | Where-Object { $_.tenantFilter -in $TenantIdentifiers -or $_.tenantFilter -eq 'AllTenants' }
            } else {
                # Return only tenant-specific templates (exclude AllTenants)
                $Templates = $Templates | Where-Object { $_.tenantFilter -in $TenantIdentifiers }
            }
        }
    }

    # Sort by template name
    $Templates = $Templates | Sort-Object -Property templateName

    # If a specific ID is requested, filter to that template
    if ($Request.query.ID) {
        $Templates = $Templates | Where-Object -Property GUID -eq $Request.query.ID
    }

    $Templates = ConvertTo-Json -InputObject @($Templates) -Depth 100

    return ([HttpResponseContext]@{
            StatusCode = [HttpStatusCode]::OK
            Body       = $Templates
        })
}
