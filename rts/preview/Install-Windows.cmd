@echo off
setlocal
pushd "%~dp0"
echo Installing the LoreWars and StarCraft 64X preview in a new folder...
powershell.exe -NoProfile -Command "$ErrorActionPreference = 'Stop'; $dir = (Get-Location).Path; $work = Join-Path $dir ([guid]::NewGuid().ToString()); [void][IO.Directory]::CreateDirectory($work); try { $name = 'lorewars-Windows-x64.zip'; $zip = Join-Path $dir $name; if (!(Test-Path -LiteralPath $zip)) { Write-Host 'Downloading the Windows package from GitHub...'; $zip = Join-Path $work $name; [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; (New-Object Net.WebClient).DownloadFile(('https://github.com/PKMN2K/lorewars/releases/download/v0.1.0/' + $name), $zip) }; if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne '33f1bdb8a3b99d31e41d57bc94e66544f6c33dfc4931560bf7f03343e21738ef') { throw 'Unexpected desktop archive. Check the v0.1.0 ZIP.' }; Add-Type -AssemblyName System.IO.Compression.FileSystem; [IO.Compression.ZipFile]::ExtractToDirectory($zip, $work); $python = Join-Path $work 'lorewars-Windows-x64\backend\python\python.exe'; & $python -I -B (Join-Path $dir 'install.py') $zip; if ($LASTEXITCODE -ne 0) { throw 'Install failed.' } } finally { Remove-Item -LiteralPath $work -Recurse -Force }"
if errorlevel 1 echo The preview could not be installed.
popd
pause
