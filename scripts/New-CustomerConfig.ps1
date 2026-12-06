<#
.SYNOPSIS
    Creates the Terraform configuration for a new customer's dev and prod environments.

.DESCRIPTION
    Writes local files only. It does not run Terraform, call AWS, or touch GitHub.
    It copies templates/customer-environment into customers/<customer>/dev and
    customers/<customer>/prod and fills in the customer name, environment and
    state key. You then fill in terraform.tfvars and follow
    docs/CUSTOMER_ONBOARDING.md.

.PARAMETER CustomerName
    Lowercase letters, numbers and single hyphens, 40 characters or fewer.
    It becomes part of every resource name, for example brinovax-<name>-prod-<suffix>.

.PARAMETER Domain
    Optional production hostname, for example www.example.com. Dev uses dev.<Domain>.
    Only written into the example tfvars file.

.PARAMETER StateBucket
    Name of the Terraform state bucket. Defaults to the bucket the existing
    environments use, read from customers\brandon_portfolio\prod\providers.tf.

.EXAMPLE
    .\scripts\New-CustomerConfig.ps1 -CustomerName acme-bakery -Domain www.acmebakery.com
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[a-z0-9]+(-[a-z0-9]+)*$')]
    [ValidateLength(1, 40)]
    [string]$CustomerName,

    [ValidatePattern('^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$')]
    [string]$Domain = 'www.example.com',

    [string]$StateBucket
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$templateDir = Join-Path $repoRoot 'templates\customer-environment'
# Directory names use underscores, matching customers\brandon_portfolio
$customerDir = $CustomerName -replace '-', '_'
$targetRoot = Join-Path $repoRoot (Join-Path 'customers' $customerDir)

if (-not (Test-Path $templateDir)) {
    throw "Template folder not found: $templateDir"
}
if (Test-Path $targetRoot) {
    throw "customers\$customerDir already exists. Nothing was changed."
}

if (-not $StateBucket) {
    $reference = Join-Path $repoRoot 'customers\brandon_portfolio\prod\providers.tf'
    $match = Select-String -Path $reference -Pattern '^\s*bucket\s*=\s*"([^"]+)"' | Select-Object -First 1
    if (-not $match) { throw "Could not read the state bucket from $reference. Pass -StateBucket." }
    $StateBucket = $match.Matches[0].Groups[1].Value
}

# UTF-8 without a byte-order mark and with LF line endings, as Terraform expects
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

foreach ($environment in @('dev', 'prod')) {
    if ($environment -eq 'dev') { $other = 'prod'; $envDomain = "dev.$Domain" } else { $other = 'dev'; $envDomain = $Domain }
    $envDir = Join-Path $targetRoot $environment
    New-Item -ItemType Directory -Path (Join-Path $envDir 'tests') -Force | Out-Null

    Get-ChildItem -Path $templateDir -Recurse -File -Filter '*.tpl' | ForEach-Object {
        $relative = $_.FullName.Substring($templateDir.Length + 1) -replace '\.tpl$', ''
        $content = [System.IO.File]::ReadAllText($_.FullName)
        $content = $content.Replace('__CUSTOMER_NAME__', $CustomerName)
        $content = $content.Replace('__CUSTOMER_DIR__', $customerDir)
        $content = $content.Replace('__OTHER_ENV__', $other)
        $content = $content.Replace('__ENV__', $environment)
        $content = $content.Replace('__STATE_BUCKET__', $StateBucket)
        $content = $content.Replace('__DOMAIN__', $envDomain)
        $content = $content -replace "`r`n", "`n"
        [System.IO.File]::WriteAllText((Join-Path $envDir $relative), $content, $utf8NoBom)
    }
}

Write-Output "Created customers\$customerDir\dev and customers\$customerDir\prod"
Write-Output "State keys: customers/$customerDir/dev/terraform.tfstate and customers/$customerDir/prod/terraform.tfstate in $StateBucket"
Write-Output ''
Write-Output 'Nothing has been provisioned. Next steps:'
Write-Output "  1. In each folder, copy terraform.tfvars.example to terraform.tfvars and fill it in."
Write-Output "  2. Add both folders to the matrices in .github\workflows\terraform-ci.yml and terraform-plan.yml."
Write-Output '  3. Follow docs\CUSTOMER_ONBOARDING.md from step 3.'
