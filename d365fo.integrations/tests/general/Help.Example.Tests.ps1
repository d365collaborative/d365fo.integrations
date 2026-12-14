BeforeDiscovery {
    $excludeCommands = @(
    
        "Get-D365ODataEntityData"
        , "Get-D365ODataEntityDataByKey"
        , "Get-DmfFile"
        , "Invoke-DmfAcknowledge"
        , "Remove-D365ODataEntity"
        , "Update-D365ODataEntity"
        , "Import-ModuleFile"
    )

    $commandsRaw = Get-Command -Module d365fo.integrations

    if ($excludeCommands.Count -gt 0) {
        $commands = $commandsRaw | Select-String -Pattern $excludeCommands -SimpleMatch -NotMatch

    } else {
        $commands = $commandsRaw
    }

    # Pester 5+ reads this file twice, once to find out which tests exist and once to run them, and a
    # test body sees nothing the discovery pass assigned. The examples used to be read in the Describe
    # body, and the command name and the example text were loop variables, so by the time a test ran
    # Mock had no command name and Invoke-Expression had nothing to invoke. They are collected here
    # and handed to the tests as data instead.
    $commandCases = foreach ( $commandName in $commands) {
        # command to be tested
        #$commandName = 'New-D365Bacpac'
        #$commandName = 'Get-D365PackageLabelFile'
        # get all examples from the help
        $examples = Get-Help $commandName -Examples

        # @() on purpose. The original piped into ForEach-Object, and a null pipeline input runs the
        # block once with $_ as null, which is what produced the one skipped "Example - " test for a
        # command with no examples at all. A foreach statement over $null runs zero times.
        $cases = foreach ($rawExample in @($examples.Examples.Example)) {
            # examples have different format,
            # at least the ones I used that MS provided
            # so you need to either standardize them,
            # or provide some hints about what to do
            # such as putting the code first
            # followed by
            #   #output: the desired output

            # here I am simply taking the first line and removing 'PS C:\>'
            # which makes some of the tests fail
            $example = $rawExample.Code -replace "`n.*" -replace "PS C:\\>"

            if ( ($example -like "*|*" ) -or (-not ($example -match $commandName)) -or ($example -like "*).*") -or ($example -like "*@{*}*")) {
                @{ CommandName = "$commandName"; Example = $example; VarAssignment = ''; Skipped = $true }
            } elseif ($example -like "*=*") {
                @{ CommandName = "$commandName"; Example = $example; VarAssignment = ($example -split "=")[0]; Skipped = $false }
            } else {
                @{ CommandName = "$commandName"; Example = $example; VarAssignment = ''; Skipped = $false }
            }
        }

        @{ CommandName = "$commandName"; Cases = @($cases) }
    }
}

# make a describe block that will contain tests for this
Describe "Examples from <CommandName>" -ForEach $commandCases {

    $skippedCases = @($Cases | Where-Object { $_.Skipped })
    $runCases = @($Cases | Where-Object { -not $_.Skipped })

    if ($skippedCases.Count -gt 0) {
        It "Example - <Example>" -ForEach $skippedCases -Skip { $true }
    }

    if ($runCases.Count -gt 0) {
        # for every example we want a single It block
        It "Example - <Example>" -ForEach $runCases {
            # mock the tested command so we don't actually do anything
            # because it can be unsafe and we don't have the environment setup
            # (so the only thing we are testing is that the code is semantically
            # correct and provides all the needed params)
            Mock $CommandName {
                # I am returning true here,
                # but some of the examples drill down to the returned object
                # so in strict mode we would fail
                $true
            }

            # an example that assigns to a variable has the assignment appended, so the value and
            # not the assignment is what comes back
            $exampleExtended = if ($VarAssignment) { "$Example;$VarAssignment" } else { $Example }

            # here simply invoke the example
            $result = Invoke-Expression $exampleExtended
            # and check that we got result from the mock
            $result | Should -BeTrue
        }
    }
}
