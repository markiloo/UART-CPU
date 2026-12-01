$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$build = New-Item -ItemType Directory -Force -Path (Join-Path $root 'build/questa')
$rtlNames = @('alu', 'control_unit', 'register_file', 'cpu_core',
    'instruction_receiver', 'uart_rx', 'uart_tx', 'vga', 'top')
$rtl = $rtlNames | ForEach-Object { Join-Path $root "$_.v" }
$benchNames = $rtlNames | ForEach-Object { "tb_$_" }
$benches = $benchNames | ForEach-Object { Join-Path $PSScriptRoot "$_.v" }

function Invoke-Bench {
    param(
        [string] $Name,
        [string[]] $SimulatorOptions = @()
    )
    $log = & vsim -c -nolog @SimulatorOptions "work.$Name" -do 'do ../../tests/run_bench.do'
    $result = $LASTEXITCODE
    if ($result -ne 0 -or -not ($log -match "^# PASS $Name$")) {
        $log | Write-Output
        throw "$Name did not pass"
    }
    $log -match '^# (PASS |Demo UART reply:)'
}

Push-Location $build.FullName
try {
    if (-not (Test-Path -LiteralPath work)) {
        & vlib work
        if ($LASTEXITCODE -ne 0) { throw 'Questa vlib failed' }
    }

    & vlog -vlog01compat "+incdir+$PSScriptRoot" @rtl @benches
    if ($LASTEXITCODE -ne 0) { throw 'Questa vlog failed' }

    foreach ($bench in ($benchNames | Where-Object { $_ -ne 'tb_top' })) {
        Invoke-Bench -Name $bench
    }
    Invoke-Bench -Name tb_top -SimulatorOptions @('-voptargs=+acc')
    Write-Output 'Running tb_top at 25 MHz and 1 Mbaud'
    Invoke-Bench -Name tb_top -SimulatorOptions @(
        '-voptargs=+acc', '-gCLK_HZ=25000000', '-gBAUD_RATE=1000000'
    )
}
finally {
    Pop-Location
}
