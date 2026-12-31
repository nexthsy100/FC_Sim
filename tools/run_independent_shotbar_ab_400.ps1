param(
    [Parameter(Mandatory = $true)]
    [string]$OutputPath
)

# Stream both native process pipes and retain only useful lines. This avoids
# PowerShell ErrorRecord conversion and avoids creating multi-GB raw log files.
$ErrorActionPreference = "Stop"
$fullPath = [System.IO.Path]::GetFullPath($OutputPath)
$parent = [System.IO.Path]::GetDirectoryName($fullPath)
if (-not (Test-Path -LiteralPath $parent)) {
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
}

$source = @'
using System;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;

public static class FcSimShotbarProcessRunner
{
    private static readonly Regex[] Patterns = new Regex[] {
        new Regex(@"^\[FC_SIM_PLAYER_SHOT\]"),
        new Regex(@"^\[FC_SIM_SHOT_"),
        new Regex(@"^\[FC_SIM_HALFTIME_BALANCE_INDEPENDENT_(MATCH|SUMMARY)\]"),
        new Regex(@"^test result:"),
        new Regex(@"^error:"),
        new Regex(@"error\[E[0-9]+\]"),
        new Regex(@"panicked at"),
        new Regex(@"FAILED"),
        new Regex(@"^\s*-->"),
        new Regex(@"^\s*=\s*(note|help|warning|error):")
    };

    public static int Run(string executable, string arguments, string workingDirectory, string outputPath)
    {
        using (StreamWriter writer = new StreamWriter(outputPath, false, new UTF8Encoding(false)))
        using (Process process = new Process())
        {
            object gate = new object();
            Action<string> capture = delegate(string line) {
                if (line == null) return;
                for (int i = 0; i < Patterns.Length; i++)
                {
                    if (Patterns[i].IsMatch(line))
                    {
                        lock (gate) { writer.WriteLine(line); }
                        return;
                    }
                }
            };

            process.StartInfo = new ProcessStartInfo();
            process.StartInfo.FileName = executable;
            process.StartInfo.Arguments = arguments;
            process.StartInfo.WorkingDirectory = workingDirectory;
            process.StartInfo.UseShellExecute = false;
            process.StartInfo.CreateNoWindow = true;
            process.StartInfo.RedirectStandardOutput = true;
            process.StartInfo.RedirectStandardError = true;
            process.OutputDataReceived += delegate(object sender, DataReceivedEventArgs e) { capture(e.Data); };
            process.ErrorDataReceived += delegate(object sender, DataReceivedEventArgs e) { capture(e.Data); };

            writer.WriteLine("[RUNNER] CARGO_START");
            writer.Flush();
            process.Start();
            process.BeginOutputReadLine();
            process.BeginErrorReadLine();
            process.WaitForExit();
            process.WaitForExit();
            int result = process.ExitCode;
            lock (gate)
            {
                writer.WriteLine("[RUNNER] CARGO_EXIT_CODE=" + result);
                writer.Flush();
            }
            return result;
        }
    }
}
'@

$exitCode = 1
try {
    Add-Type -TypeDefinition $source -Language CSharp
    $cargoCommand = Get-Command "cargo.exe" -ErrorAction Stop
    $cargoPath = $cargoCommand.Source
    if ([string]::IsNullOrWhiteSpace($cargoPath)) {
        throw "Could not resolve cargo.exe path."
    }

    $repoRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
    $arguments = "test --quiet --release --manifest-path native/Cargo.toml --lib -- --ignored --exact fc_sim_halftime_balance_ab::run_10_matches_shotbar_0820_vs_0920 --nocapture --test-threads=1"
    $exitCode = [FcSimShotbarProcessRunner]::Run($cargoPath, $arguments, $repoRoot, $fullPath)
}
catch {
    [System.IO.File]::AppendAllText($fullPath, "[RUNNER] POWERSHELL_RUNNER_ERROR: " + $_.Exception.ToString() + [Environment]::NewLine, [System.Text.UTF8Encoding]::new($false))
    $exitCode = 1
}

exit $exitCode
