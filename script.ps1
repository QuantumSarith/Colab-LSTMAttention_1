# ==========================================
# 1. File Paths
# ==========================================
$NotebookFile = ".\BTCUSD_Transformer_Direction_Minimal_2.ipynb"
$GeneratedPy  = ".\_temp_train_runner.py"
$ResultsCsv   = ".\btc_grid_search_results.csv"

# ==========================================
# 2. Define Parameter Grid to Test
# ==========================================
$d_models   = @(64)
$nheads     = @(4)
$num_layers = @(1)
$lrs        = @(0.0005)
$dropouts   = @(0.1)
$seq_lens   = @(16)

# ==========================================
# 3. Convert Notebook to Python Script
# ==========================================
if (-not (Test-Path $NotebookFile)) {
    Write-Error "Notebook not found: $NotebookFile"
    exit 1
}

Write-Host "Converting notebook to clean Python script..." -ForegroundColor Cyan
jupyter nbconvert --to script $NotebookFile --output "_temp_train_runner"

if (-not (Test-Path $GeneratedPy)) {
    Write-Error "Failed to convert notebook. Ensure 'jupyter nbconvert' is installed."
    exit 1
}

# Remove the TensorBoard browser popup block from the generated .py script
$BaseCode = Get-Content -Path $GeneratedPy -Raw
$BaseCode = $BaseCode -replace "(?s)# Open TensorBoard in a browser tab.*", ""
Set-Content -Path $GeneratedPy -Value $BaseCode

# Initialize Results CSV
"RunID,seq_len,d_model,nhead,num_layers,lr,dropout,TestAcc,ValLoss,DurationSec,Status" | Out-File -FilePath $ResultsCsv -Encoding utf8

$RunID = 0

try {
    foreach ($seq in $seq_lens) {
        foreach ($d_model in $d_models) {
            foreach ($nhead in $nheads) {
                
                # Skip invalid Transformer head splits
                if ($d_model % $nhead -ne 0) { continue }

                foreach ($layers in $num_layers) {
                    foreach ($lr in $lrs) {
                        foreach ($drop in $dropouts) {
                            $RunID++
                            $dim_ff = $d_model * 2

                            Write-Host "`n=======================================================" -ForegroundColor Cyan
                            Write-Host "Run #$RunID | seq:$seq | d_model:$d_model | head:$nhead | layers:$layers | lr:$lr | drop:$drop" -ForegroundColor Yellow
                            Write-Host "=======================================================" -ForegroundColor Cyan

                            # Modify the CONFIG dictionary values in memory
                            $RunCode = $BaseCode
                            $RunCode = $RunCode -replace '"seq_len":\s*\d+', "`"seq_len`": $seq"
                            $RunCode = $RunCode -replace '"d_model":\s*\d+', "`"d_model`": $d_model"
                            $RunCode = $RunCode -replace '"dim_feedforward":\s*\d+', "`"dim_feedforward`": $dim_ff"
                            $RunCode = $RunCode -replace '"nhead":\s*\d+', "`"nhead`": $nhead"
                            $RunCode = $RunCode -replace '"num_layers":\s*\d+', "`"num_layers`": $layers"
                            $RunCode = $RunCode -replace '"lr":\s*[0-9.eE-]+', "`"lr`": $lr"
                            $RunCode = $RunCode -replace '"dropout":\s*[0-9.]+', "`"dropout`": $drop"
                            
                            # Give each run a unique checkpoint name so they don't overwrite each other
                            $RunCode = $RunCode -replace '"ckpt_filename":\s*".*?"', "`"ckpt_filename`": `"run_${RunID}_best`""

                            Set-Content -Path $GeneratedPy -Value $RunCode

                            # Run training and capture console output
                            $StartTime = Get-Date
                            $Output = python $GeneratedPy 2>&1 | Tee-Object -Variable ConsoleLog
                            $ExitCode = $LASTEXITCODE
                            $Duration = [math]::Round(((Get-Date) - $StartTime).TotalSeconds, 1)

                            # Parse Overall Accuracy & RESULT_SUMMARY from stdout
                            $TestAcc = "N/A"
                            $ValLoss = "N/A"

                            foreach ($line in $ConsoleLog) {
                                if ($line -match "Overall Accuracy:\s*([0-9.]+)") {
                                    $TestAcc = $Matches[1]
                                }
                                if ($line -match "RESULT_SUMMARY\|([0-9.]+)\|([0-9.]+)") {
                                    $TestAcc = $Matches[1]
                                    $ValLoss = $Matches[2]
                                }
                            }

                            $Status = if ($ExitCode -eq 0) { "OK" } else { "ERR($ExitCode)" }
                            "$RunID,$seq,$d_model,$nhead,$layers,$lr,$drop,$TestAcc,$ValLoss,$Duration,$Status" | Out-File -FilePath $ResultsCsv -Append -Encoding utf8
                        }
                    }
                }
            }
        }
    }
}
finally {
    # Clean up temporary python file
    if (Test-Path $GeneratedPy) {
        Remove-Item $GeneratedPy -Force
    }
    Write-Host "`nGrid search complete! Results saved to $ResultsCsv" -ForegroundColor Green
}
