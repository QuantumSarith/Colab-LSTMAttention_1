# ==========================================
# 1. File Paths
# ==========================================
$SourceFile = ".\BTCUSD_Transformer_Direction_Minimal_2.py"
$ResultsCsv = ".\btc_grid_search_results.csv"
$TempScript = ".\_temp_grid_run.py"
$PythonExe = "python"   # Change to your venv python path if needed

# ==========================================
# 2. Define Parameter Grid to Test
# ==========================================
$use_class_weights_list = @("True", "False")
$neutral_vol_mults = @(0.25, 0.35)
$seq_lens = @(16, 24)
$d_models = @(64, 128)
$nheads = @(4, 8)
$num_layers = @(1, 2)
$lrs = @(0.0005, 0.0001)
$dropouts = @(0.1, 0.2)

# ==========================================
# 3. Load Source (.py or .ipynb / JSON)
# ==========================================
if (-not (Test-Path $SourceFile)) {
    Write-Error "File not found: $SourceFile"
    exit 1
}

$rawContent = Get-Content -Path $SourceFile -Raw -Encoding UTF8
$trimmed = $rawContent.TrimStart()

if ($SourceFile.EndsWith(".ipynb", [System.StringComparison]::OrdinalIgnoreCase) -or $trimmed.StartsWith("{")) {
    try {
        $nb = $rawContent | ConvertFrom-Json
        $codeBlocks = $nb.cells |
        Where-Object { $_.cell_type -eq "code" } |
        ForEach-Object { ($_.source -join "") }
        $baseCode = $codeBlocks -join "`n`n"
        Write-Host "Loaded notebook JSON from: $SourceFile" -ForegroundColor Cyan
    }
    catch {
        Write-Error "Failed to parse notebook JSON: $_"
        exit 1
    }
}
else {
    $baseCode = $rawContent
    Write-Host "Loaded Python script from: $SourceFile" -ForegroundColor Cyan
}

# ==========================================
# 4. Prepare Results CSV
# ==========================================
if (Test-Path $ResultsCsv) {
    Remove-Item -Path $ResultsCsv -Force
}


$totalRuns = $use_class_weights_list.Count * $neutral_vol_mults.Count * $seq_lens.Count *
$d_models.Count * $nheads.Count * $num_layers.Count * $lrs.Count * $dropouts.Count

Write-Host "Total combinations to run: $totalRuns" -ForegroundColor Yellow

$results = [System.Collections.Generic.List[object]]::new()
$runIndex = 0

# Helper to replace CONFIG dictionary values cleanly
function Set-ConfigValue {
    param(
        [string]$Code,
        [string]$Key,
        [string]$Value
    )
    $pattern = "(`"$Key`"\s*:\s*)[^,\r\n]+"
    return [regex]::Replace($Code, $pattern, "`${1}$Value")
}

# ==========================================
# 5. Run Grid Search (Summary Output Only)
# ==========================================
try {
    foreach ($cw in $use_class_weights_list) {
        foreach ($nv in $neutral_vol_mults) {
            foreach ($sl in $seq_lens) {
                foreach ($dm in $d_models) {
                    foreach ($nh in $nheads) {
                        foreach ($nl in $num_layers) {
                            foreach ($lr in $lrs) {
                                foreach ($do in $dropouts) {
                                    $runIndex++

                                    $runCode = $baseCode
                                    $runCode = Set-ConfigValue $runCode "use_class_weights" $cw
                                    $runCode = Set-ConfigValue $runCode "neutral_vol_mult"  $nv
                                    $runCode = Set-ConfigValue $runCode "seq_len"           $sl
                                    $runCode = Set-ConfigValue $runCode "d_model"           $dm
                                    $runCode = Set-ConfigValue $runCode "nhead"             $nh
                                    $runCode = Set-ConfigValue $runCode "num_layers"        $nl
                                    $runCode = Set-ConfigValue $runCode "lr"                $lr
                                    $runCode = Set-ConfigValue $runCode "dropout"           $do

                                    Set-Content -Path $TempScript -Value $runCode -Encoding UTF8

                                    # Execute silently, capturing all output (stdout + stderr)
                                    $output = & $PythonExe $TempScript 2>&1
                                    $exitCode = $LASTEXITCODE

                                    # Extract only the RESULT_SUMMARY line
                                    $summaryLine = $output | Where-Object { $_ -match "^RESULT_SUMMARY\|" } | Select-Object -Last 1

                                    if ($exitCode -eq 0 -and $summaryLine) {
                                        $parts = $summaryLine -split "\|"
                                        $testAcc = $parts[1]
                                        $valLoss = $parts[2]
                                        $status = "OK"
                                        Write-Host "[$runIndex/$totalRuns] $summaryLine | cw=$cw nv=$nv seq=$sl dm=$dm nh=$nh nl=$nl lr=$lr do=$do" -ForegroundColor Green
                                    }
                                    else {
                                        $testAcc = "ERR"
                                        $valLoss = "ERR"
                                        $status = "FAIL (exit $exitCode)"
                                        Write-Host "[$runIndex/$totalRuns] FAILED (exit $exitCode) | cw=$cw nv=$nv seq=$sl dm=$dm nh=$nh nl=$nl lr=$lr do=$do" -ForegroundColor Red
                                    }

                                    $row = [PSCustomObject]@{
                                        Run               = $runIndex
                                        Status            = $status
                                        TestAcc           = $testAcc
                                        ValLoss           = $valLoss
                                        use_class_weights = $cw
                                        neutral_vol_mult  = $nv
                                        seq_len           = $sl
                                        d_model           = $dm
                                        nhead             = $nh
                                        num_layers        = $nl
                                        lr                = $lr
                                        dropout           = $do
                                    }

                                    $results.Add($row)
                                    # Write incrementally so progress is saved if interrupted
                                    $row | Export-Csv -Path $ResultsCsv -Append -NoTypeInformation
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
finally {
    if (Test-Path $TempScript) {
        Remove-Item -Path $TempScript -Force -ErrorAction SilentlyContinue
    }
}

Write-Host "`nDone! Results saved to: $ResultsCsv" -ForegroundColor Cyan