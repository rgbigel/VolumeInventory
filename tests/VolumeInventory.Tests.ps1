[CmdletBinding()]
param()

# File:       VolumeInventory.Tests.ps1
# Version:    10.0.0
# Author:     Rolf
# Created:    2026-05-27 00:00:00
# Updated:    2026-08-16 00:00:00
# Purpose:
#   Validates VolumeInventory parser, parameter, and execution contracts.
# Changelog:
#   2.6.0 - Added live execution and contract validation tests under elevated test runner.
#   2.5.0 - Added script metadata and lifecycle structure coverage.

Describe 'VolumeInventory script contracts' {
    It 'parses without syntax errors' {
        $scriptPath = Join-Path $PSScriptRoot '..\src\VolumeInventory.ps1'
        $errors = $null
        [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$null, [ref]$errors) | Out-Null
        $errors.Count | Should -Be 0
    }

    It 'contains documented parameters' {
        $scriptPath = Join-Path $PSScriptRoot '..\src\VolumeInventory.ps1'
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$null, [ref]$null)
        $paramBlock = $ast.ParamBlock
        $paramNames = @($paramBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })

        ($paramNames -contains 'IncludeShadowCopy') | Should -Be $true
        ($paramNames -contains 'OnlyBcdReferenced') | Should -Be $true
        ($paramNames -contains 'PassThru') | Should -Be $true
        ($paramNames -contains 'ExportCsvPath') | Should -Be $true
    }

    It 'keeps helper functions advanced and self-contained' {
        $scriptPath = Join-Path $PSScriptRoot '..\src\VolumeInventory.ps1'
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$null, [ref]$null)
        $functions = $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)

        foreach ($function in $functions) {
            $function.Body.ParamBlock | Should -Not -BeNullOrEmpty
            ($function.Body.ParamBlock.Attributes.TypeName.FullName -contains 'CmdletBinding') | Should -Be $true
        }
    }

    It 'executes cleanly with -PassThru and returns valid volume records' {
        $scriptPath = Join-Path $PSScriptRoot '..\src\VolumeInventory.ps1'
        $rows = & $scriptPath -PassThru
        $rows | Should -Not -BeNullOrEmpty
        @($rows).Count | Should -BeGreaterThan 0

        $firstRow = $rows | Select-Object -First 1
        ($firstRow.PSObject.Properties.Name -contains 'VolumeName') | Should -Be $true
        ($firstRow.PSObject.Properties.Name -contains 'StartOffset') | Should -Be $true
        ($firstRow.PSObject.Properties.Name -contains 'Role') | Should -Be $true
        ($firstRow.PSObject.Properties.Name -contains 'DiskNumber') | Should -Be $true
    }
}

Describe 'Set-ImageVolumeRows' {
    BeforeAll {
        $script = Join-Path $PSScriptRoot '..\src\VolumeInventory.ps1'
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($script, [ref]$null, [ref]$null)
        $function = $ast.Find({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $args[0].Name -eq 'Set-ImageVolumeRows' }, $true)
        . ([scriptblock]::Create($function.Extent.Text))
        function New-Row($Device, $Letter, $Serial) {
            [pscustomobject]@{ VolumeName = $Device; DosName = $Letter; Serial = $Serial; Role = ''; DiskNumber = 0; PartitionNumber = 6
                StartOffset = 1; PartitionType = 'Basic'; GptType = 'x'; MbrType = $null }
        }
    }

    It 'names an image after its original, gives it its letter and no disk position' {
        $rows = @((New-Row '\Device\HarddiskVolume6' 'D:' 'aa'), (New-Row '\Device\MimVolume105' $null 'aa'), (New-Row '\Device\MimVolume102' $null $null))
        $kept = @(Set-ImageVolumeRows -Rows $rows -LetterByDevice @{ '\Device\MimVolume105' = 'G:' })
        $rows[1].DosName | Should -Be 'G:'
        $rows[1].Role | Should -Be 'Image of D:'
        $rows[1].DiskNumber | Should -BeNullOrEmpty
        $kept.Count | Should -Be 2
        $rows[0].DiskNumber | Should -Be 0
    }
}

