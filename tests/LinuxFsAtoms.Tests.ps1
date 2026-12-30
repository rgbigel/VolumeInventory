# Module:  LinuxFsAtoms.Tests
# Purpose: Superblock recognition of VolumeInventory on built byte images (CRP-490).
# Path:    VolumeInventory/tests/LinuxFsAtoms.Tests.ps1
# Authors: Rolf, Claude
# Version: 1.0.0
# Date:    2026-12-30 11:58:29

Describe 'ConvertFrom-LinuxSuperblock' {
    BeforeAll {
        Import-Module -Name (Join-Path $PSScriptRoot '..\src\LinuxFsAtoms.psm1') -Force

        function New-Image {
            param([hashtable]$Parts)
            $bytes = [byte[]]::new(69632)
            foreach ($offset in $Parts.Keys) {
                $part = [byte[]]$Parts[$offset]
                [Array]::Copy($part, 0, $bytes, [int]$offset, $part.Length)
            }
            , $bytes
        }
        $script:magic = [byte[]](0x53, 0xEF)
    }

    It 'recognizes <Name> with its label' -ForEach @(
        @{ Name = 'ext2'; Flags = @{} }
        @{ Name = 'ext3'; Flags = @{ 1116 = 4 } }
        @{ Name = 'ext4'; Flags = @{ 1116 = 4; 1120 = 0x40 } }
    ) {
        $parts = @{ 1080 = $magic; 1144 = [Text.Encoding]::ASCII.GetBytes('root') }
        foreach ($offset in $Flags.Keys) { $parts[$offset] = [BitConverter]::GetBytes([uint32]$Flags[$offset]) }
        $result = ConvertFrom-LinuxSuperblock -Bytes (New-Image $parts)
        $result.FileSystem | Should -Be $Name
        $result.VolumeLabel | Should -Be 'root'
    }

    It 'recognizes xfs' {
        $image = New-Image @{ 0 = [Text.Encoding]::ASCII.GetBytes('XFSB'); 108 = [Text.Encoding]::ASCII.GetBytes('data') }
        $result = ConvertFrom-LinuxSuperblock -Bytes $image
        $result.FileSystem | Should -Be 'xfs'
        $result.VolumeLabel | Should -Be 'data'
    }

    It 'recognizes btrfs' {
        $image = New-Image @{ 65600 = [Text.Encoding]::ASCII.GetBytes('_BHRfS_M'); 65835 = [Text.Encoding]::ASCII.GetBytes('pool') }
        $result = ConvertFrom-LinuxSuperblock -Bytes $image
        $result.FileSystem | Should -Be 'btrfs'
        $result.VolumeLabel | Should -Be 'pool'
    }

    It 'reports anything else as Unknown without a label' {
        $result = ConvertFrom-LinuxSuperblock -Bytes (New-Image @{})
        $result.FileSystem | Should -Be 'Unknown'
        $result.VolumeLabel | Should -BeNullOrEmpty
    }
}
