$ErrorActionPreference = "Stop"
$build = Join-Path $PSScriptRoot "../build.py"
$jobs = foreach ($target in @("server-cores", "android-core")) {
    Start-Job -ArgumentList $build, $target -ScriptBlock {
        param($BuildScript, $Target)
        & py -3 $BuildScript $Target
        if ($LASTEXITCODE -ne 0) { throw "$Target failed with exit code $LASTEXITCODE" }
    }
}
try {
    $jobs | Receive-Job -Wait
}
finally {
    $jobs | Remove-Job -Force
}
