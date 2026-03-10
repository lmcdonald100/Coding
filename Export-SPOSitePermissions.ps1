# -----------------------------
# Export SharePoint Site Permissions (PnP.PowerShell)
# Includes: Site admins, groups, group members, direct permissions
# -----------------------------

param(
    [Parameter(Mandatory = $true)]
    [string]$SiteUrl,

    [Parameter(Mandatory = $false)]
    [string]$OutputPath = ".\SharePointSitePermissions.csv"
)

# Ensure module exists
if (-not (Get-Module -ListAvailable -Name PnP.PowerShell)) {
    Write-Host "PnP.PowerShell not found. Install with: Install-Module PnP.PowerShell -Scope CurrentUser" -ForegroundColor Yellow
    exit
}

# Connect (Interactive supports MFA)
Connect-PnPOnline -Url $SiteUrl -Interactive

Write-Host "Connected to $SiteUrl" -ForegroundColor Green

$results = @()

# -----------------------------
# 1) Site Collection Administrators
# -----------------------------
$siteAdmins = Get-PnPSiteCollectionAdmin
foreach ($admin in $siteAdmins) {
    $results += [PSCustomObject]@{
        Scope              = "Site Collection"
        PrincipalType      = "User"
        PrincipalName      = $admin.Title
        PrincipalLogin     = $admin.LoginName
        AssignmentType     = "Site Collection Administrator"
        Roles              = "Full Control"
        Source             = "Site Collection Admins"
    }
}

# -----------------------------
# 2) SharePoint Groups + Members
# -----------------------------
$spGroups = Get-PnPGroup
foreach ($group in $spGroups) {

    # Group role assignments on the web
    $groupRoles = (Get-PnPGroupPermissions -Identity $group.Title -ErrorAction SilentlyContinue) | ForEach-Object {
        $_.RoleDefinitions.Name -join "; "
    }

    # Add group itself
    $results += [PSCustomObject]@{
        Scope              = "Web"
        PrincipalType      = "SharePoint Group"
        PrincipalName      = $group.Title
        PrincipalLogin     = $group.LoginName
        AssignmentType     = "Group Permission"
        Roles              = if ($groupRoles) { $groupRoles } else { "Unknown/Not Returned" }
        Source             = "SharePoint Group"
    }

    # Group members
    $members = Get-PnPGroupMembers -Identity $group.Title -ErrorAction SilentlyContinue
    foreach ($m in $members) {
        $results += [PSCustomObject]@{
            Scope              = "Web"
            PrincipalType      = $m.PrincipalType
            PrincipalName      = $m.Title
            PrincipalLogin     = $m.LoginName
            AssignmentType     = "Member of Group: $($group.Title)"
            Roles              = if ($groupRoles) { $groupRoles } else { "Inherited via Group" }
            Source             = "Group Membership"
        }
    }
}

# -----------------------------
# 3) Direct Role Assignments on the Web (non-group, direct users)
# -----------------------------
$web = Get-PnPWeb -Includes RoleAssignments
$roleAssignments = Get-PnPProperty -ClientObject $web -Property RoleAssignments

foreach ($ra in $roleAssignments) {

    $member = Get-PnPProperty -ClientObject $ra -Property Member
    $bindings = Get-PnPProperty -ClientObject $ra -Property RoleDefinitionBindings

    $roles = ($bindings | Select-Object -ExpandProperty Name) -join "; "

    # Skip SharePoint Groups here (already covered above)
    if ($member.PrincipalType -ne "SharePointGroup") {
        $results += [PSCustomObject]@{
            Scope              = "Web"
            PrincipalType      = $member.PrincipalType
            PrincipalName      = $member.Title
            PrincipalLogin     = $member.LoginName
            AssignmentType     = "Direct Permission"
            Roles              = $roles
            Source             = "Direct Role Assignment"
        }
    }
}

# Export to CSV
$results | Sort-Object Scope, PrincipalType, PrincipalName | Export-Csv -Path $OutputPath -NoTypeInformation -Encoding UTF8

Write-Host "`nPermissions exported to: $OutputPath" -ForegroundColor Cyan
