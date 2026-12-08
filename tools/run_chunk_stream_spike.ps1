param(
    [switch]$HeadlessTest,
    [switch]$CaptureBoundaries,
    [switch]$MeasureTraverse,
    [string]$Godot = 'godot'
)

$ErrorActionPreference = 'Stop'
$prototypePath = Join-Path ([System.IO.Path]::GetTempPath()) ('workshop-chunk-spike-' + [guid]::NewGuid())
$prototypeTools = Join-Path $prototypePath 'tools'
$prototypeWorld = Join-Path $prototypePath 'scripts/world'
New-Item -ItemType Directory -Path $prototypeTools, $prototypeWorld -Force | Out-Null

foreach ($sourceName in 'chunk_spike_stream.gd', 'chunk_stream_spike.gd', 'chunk_stream_spike.tscn', 'chunk_stream_spike_test.gd') {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot $sourceName) -Destination $prototypeTools
}
Copy-Item -LiteralPath (Join-Path $PSScriptRoot '../scripts/world/chunk_gen.gd') -Destination $prototypeWorld

@'
config_version=5

[application]
config/name="Mining Workshop Chunk Spike"
run/main_scene="res://tools/chunk_stream_spike.tscn"

[display]
window/size/viewport_width=480
window/size/viewport_height=270
window/size/window_width_override=960
window/size/window_height_override=540
window/stretch/mode="viewport"

[rendering]
renderer/rendering_method="gl_compatibility"
'@ | Set-Content -LiteralPath (Join-Path $prototypePath 'project.godot') -Encoding utf8

Write-Host "Isolated Godot project: $prototypePath"
$originalAppData = $env:APPDATA
$env:APPDATA = Join-Path $prototypePath 'appdata'
try {
    if ($HeadlessTest) {
        & $Godot --headless --path $prototypePath --script res://tools/chunk_stream_spike_test.gd
    } elseif ($CaptureBoundaries) {
        $capturePath = Join-Path $prototypePath 'boundary.png'
        & $Godot --path $prototypePath --write-movie $capturePath --fixed-fps 60 -- --capture-boundaries
    } elseif ($MeasureTraverse) {
        $exe = (Get-Command $Godot -ErrorAction Stop).Source
        $arguments = '--path "{0}" --max-fps 60 -- --measure-traverse' -f $prototypePath
        $process = Start-Process -FilePath $exe -ArgumentList $arguments -PassThru -WindowStyle Hidden
        $peakBytes = 0L
        $peakCorePercent = 0.0
        $previousCpu = $process.TotalProcessorTime.TotalMilliseconds
        $timer = [System.Diagnostics.Stopwatch]::StartNew()
        $previousWall = $timer.Elapsed.TotalMilliseconds
        while (-not $process.WaitForExit(250)) {
            $process.Refresh()
            $cpu = $process.TotalProcessorTime.TotalMilliseconds
            $wall = $timer.Elapsed.TotalMilliseconds
            $peakBytes = [Math]::Max($peakBytes, $process.PeakWorkingSet64)
            $peakCorePercent = [Math]::Max($peakCorePercent, 100 * ($cpu - $previousCpu) / ($wall - $previousWall))
            $previousCpu = $cpu
            $previousWall = $wall
        }
        Write-Host ('Traverse peak: {0:N1} MiB working set; {1:N1}% of one logical CPU, sampled at 250 ms' -f ($peakBytes / 1MB), $peakCorePercent)
    } else {
        & $Godot --path $prototypePath
    }
    $engineExitCode = if ($MeasureTraverse -and -not $HeadlessTest -and -not $CaptureBoundaries) { $process.ExitCode } else { $LASTEXITCODE }
} finally {
    $env:APPDATA = $originalAppData
}
exit $engineExitCode
