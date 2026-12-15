BeforeDiscovery {
	# The file lists and the token data decide which tests exist, so they are built in this pass.
	# The exceptions file defines $global:BannedCommands and $global:MayContainCommand.
	$moduleRoot = (Resolve-Path "$PSScriptRoot\..\..").Path
	. "$PSScriptRoot\FileIntegrity.Exceptions.ps1"
	
	function Get-FileData {
		param ([System.IO.FileInfo] $File, [string] $ModuleRoot)
		
		$tokens = $null
		$parseErrors = $null
		$null = [System.Management.Automation.Language.Parser]::ParseFile($File.FullName, [ref]$tokens, [ref]$parseErrors)
		
		@{
			Name        = $File.FullName.Replace("$ModuleRoot\", '')
			File        = $File
			FullName    = $File.FullName
			Tokens      = $tokens
			ParseErrors = $parseErrors
		}
	}
	
	$scriptFiles = @(
		Get-ChildItem -Path $moduleRoot -Recurse |
			Where-Object Name -like "*.ps1" |
			Where-Object FullName -NotLike "$moduleRoot\tests\*" |
			ForEach-Object { Get-FileData -File $_ -ModuleRoot $moduleRoot }
	)
	
	# One test per file and banned command, as before, so the names are unchanged.
	$bannedCommandsPerFile = @(
		foreach ($scriptFile in $scriptFiles) {
			foreach ($command in $global:BannedCommands) {
				if ($global:MayContainCommand["$command"] -notcontains $scriptFile.File.Name) {
					@{
						Name    = $scriptFile.Name
						Command = $command
						Tokens  = $scriptFile.Tokens
					}
				}
			}
		}
	)
	
	$helpFiles = @(
		Get-ChildItem -Path $moduleRoot -Recurse |
			Where-Object Name -like "*.help.txt" |
			Where-Object FullName -NotLike "$moduleRoot\tests\*" |
			ForEach-Object { @{ Name = $_.FullName.Replace("$moduleRoot\", ''); File = $_; FullName = $_.FullName } }
	)
}

Describe "Verifying integrity of module files" {
	BeforeAll {
		# The test bodies call this, so it has to be defined in the run pass, not at file level.
		function Get-FileEncoding
		{
		<#
			.SYNOPSIS
				Tests a file for encoding.
			
			.DESCRIPTION
				Tests a file for encoding.
			
			.PARAMETER Path
				The file to test
		#>
			[CmdletBinding()]
			Param (
				[Parameter(Mandatory = $True, ValueFromPipelineByPropertyName = $True)]
				[Alias('FullName')]
				[string]
				$Path
			)
			
			[byte[]]$byte = get-content -Encoding byte -ReadCount 4 -TotalCount 4 -Path $Path
			
			if ($byte[0] -eq 0xef -and $byte[1] -eq 0xbb -and $byte[2] -eq 0xbf) { 'UTF8' }
			elseif ($byte[0] -eq 0xfe -and $byte[1] -eq 0xff) { 'Unicode' }
			elseif ($byte[0] -eq 0 -and $byte[1] -eq 0 -and $byte[2] -eq 0xfe -and $byte[3] -eq 0xff) { 'UTF32' }
			elseif ($byte[0] -eq 0x2b -and $byte[1] -eq 0x2f -and $byte[2] -eq 0x76) { 'UTF7' }
			else { 'Unknown' }
		}
	}
	
	Context "Validating PS1 Script files" {
		It "[<Name>] Should have UTF8 encoding" -ForEach $scriptFiles {
			Get-FileEncoding -Path $FullName | Should -Be 'UTF8'
		}
		
		It "[<Name>] Should have no trailing space" -ForEach $scriptFiles {
			($File | Select-String "\s$" | Where-Object { $_.Line.Trim().Length -gt 0}).LineNumber | Should -BeNullOrEmpty
		}
		
		It "[<Name>] Should have no syntax errors" -ForEach $scriptFiles {
			$ParseErrors | Should -Be $Null
		}
		
		It "[<Name>] Should not use <Command>" -ForEach $bannedCommandsPerFile -AllowNullOrEmptyForEach {
			$Tokens | Where-Object Text -EQ $Command | Should -BeNullOrEmpty
		}
		
		It "[<Name>] Should not contain aliases" -ForEach $scriptFiles {
			$Tokens | Where-Object TokenFlags -eq CommandName | Where-Object { Test-Path "alias:\$($_.Text)" } | Measure-Object | Select-Object -ExpandProperty Count | Should -Be 0
		}
	}
	
	Context "Validating help.txt help files" {
		It "[<Name>] Should have UTF8 encoding" -ForEach $helpFiles -AllowNullOrEmptyForEach {
			Get-FileEncoding -Path $FullName | Should -Be 'UTF8'
		}
		
		It "[<Name>] Should have no trailing space" -ForEach $helpFiles -AllowNullOrEmptyForEach {
			($File | Select-String "\s$" | Where-Object { $_.Line.Trim().Length -gt 0 } | Measure-Object).Count | Should -Be 0
		}
	}
}
