# Cek kondisi laptop bekas sebelum dibeli (COD) - HANYA MEMBACA, tidak mengubah apa pun di laptop ini.
# Jalankan di PowerShell:  irm https://saranaisa09.github.io/supply-xs/cek/laptop.ps1 | iex
# Hasil: ringkasan HIJAU/KUNING/MERAH + kode teks (otomatis tersalin) untuk dikirim ke pembeli.

$ErrorActionPreference = 'SilentlyContinue'
$hasil = New-Object System.Collections.Generic.List[string]
$skor = @{ merah = 0; kuning = 0 }

function Tulis($label, $nilai, $status) {
    $warna = @{ OK = 'Green'; CEK = 'Yellow'; BURUK = 'Red'; INFO = 'Gray' }[$status]
    Write-Host ("[{0,-5}] " -f $status) -ForegroundColor $warna -NoNewline
    Write-Host ("{0,-22}: {1}" -f $label, $nilai)
    $hasil.Add("$status | $label | $nilai")
    if ($status -eq 'BURUK') { $skor.merah++ } elseif ($status -eq 'CEK') { $skor.kuning++ }
}

Clear-Host
Write-Host "=== CEK KONDISI LAPTOP (hanya membaca) ===" -ForegroundColor Cyan
Write-Host "Mohon tunggu 1-2 menit..." -ForegroundColor Gray
Write-Host ""

# --- Identitas ---
$cs   = Get-CimInstance Win32_ComputerSystem
$bios = Get-CimInstance Win32_BIOS
$os   = Get-CimInstance Win32_OperatingSystem
Tulis 'Merek / Model'   ("{0} {1}" -f $cs.Manufacturer, $cs.Model) 'INFO'
Tulis 'Nomor seri'      ($bios.SerialNumber + '  (cocokkan dengan stiker bawah)') 'INFO'
Tulis 'Windows'         ("{0} build {1}" -f $os.Caption, $os.BuildNumber) 'INFO'
$pasang = $os.InstallDate
if ($pasang) {
    $hari = [int]((Get-Date) - $pasang).TotalDays
    Tulis 'Windows dipasang' ("{0:dd MMM yyyy} ({1} hari lalu)" -f $pasang, $hari) 'INFO'
}

# --- Aktivasi Windows ---
$lic = Get-CimInstance SoftwareLicensingProduct -Filter "Name like 'Windows%' and PartialProductKey is not null" | Select-Object -First 1
if ($lic) {
    $st = @{0='Tidak berlisensi';1='Aktif (asli)';2='Masa tenggang';3='Masa tenggang';4='Tidak asli';5='Notifikasi';6='Masa tenggang'}[[int]$lic.LicenseStatus]
    $desc = "$($lic.Description)"
    if ([int]$lic.LicenseStatus -ne 1) { Tulis 'Aktivasi Windows' $st 'CEK' }
    elseif ($desc -match 'VOLUME_KMSCLIENT') { Tulis 'Aktivasi Windows' "Aktif tapi lewat KMS (sering = aktivator bajakan)" 'CEK' }
    else { Tulis 'Aktivasi Windows' $st 'OK' }
}

# --- CPU & RAM ---
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
Tulis 'Prosesor' ("{0} ({1} inti/{2} utas)" -f $cpu.Name.Trim(), $cpu.NumberOfCores, $cpu.NumberOfLogicalProcessors) 'INFO'
$ram = Get-CimInstance Win32_PhysicalMemory
$totGB = [math]::Round(($ram | Measure-Object Capacity -Sum).Sum / 1GB)
$keping = ($ram | ForEach-Object { [math]::Round($_.Capacity / 1GB) }) -join ' + '
$slot = (Get-CimInstance Win32_PhysicalMemoryArray | Measure-Object MemoryDevices -Sum).Sum
$ramTxt = "$totGB GB ($keping GB; slot total $slot)"
if ($totGB -lt 16) { Tulis 'RAM' $ramTxt 'CEK' } else { Tulis 'RAM' $ramTxt 'OK' }

# --- GPU ---
$gpus = Get-CimInstance Win32_VideoController
foreach ($g in $gpus) {
    $st = if ($g.Status -eq 'OK' -and ($g.ConfigManagerErrorCode -eq 0 -or $null -eq $g.ConfigManagerErrorCode)) { 'OK' } else { 'BURUK' }
    $hz = if ($g.CurrentRefreshRate) { ", layar $($g.CurrentHorizontalResolution)x$($g.CurrentVerticalResolution) $($g.CurrentRefreshRate)Hz" } else { '' }
    Tulis 'Kartu grafis' ("{0} (driver {1}, status {2}{3})" -f $g.Name, $g.DriverVersion, $g.Status, $hz) $st
}
$smi = @("$env:SystemRoot\System32\nvidia-smi.exe", "$env:ProgramFiles\NVIDIA Corporation\NVSMI\nvidia-smi.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($smi) {
    $q = & $smi --query-gpu=name,temperature.gpu,memory.total,power.max_limit,pstate --format=csv,noheader 2>$null
    if ($q) {
        $p = $q -split ',\s*'
        $suhu = [int]($p[1] -replace '\D', '')
        $stSuhu = if ($suhu -ge 75) { 'CEK' } else { 'OK' }
        Tulis 'NVIDIA (nvidia-smi)' ("{0}, suhu diam {1}C, VRAM {2}, daya maks {3}" -f $p[0], $p[1], $p[2], $p[3]) $stSuhu
    } else { Tulis 'NVIDIA (nvidia-smi)' 'ada tapi tidak merespons - cek driver/GPU' 'BURUK' }
} elseif ($gpus.Name -match 'NVIDIA|RTX|GTX') {
    Tulis 'NVIDIA (nvidia-smi)' 'tidak ditemukan - driver NVIDIA mungkin belum terpasang' 'CEK'
}

# --- Baterai ---
$xml = Join-Path $env:TEMP ("bat_" + [guid]::NewGuid().ToString('N') + ".xml")
powercfg /batteryreport /xml /output $xml | Out-Null
if (Test-Path $xml) {
    [xml]$b = Get-Content $xml
    Remove-Item $xml -Force
    foreach ($bt in $b.BatteryReport.Batteries.Battery) {
        $des = [double]$bt.DesignCapacity; $full = [double]$bt.FullChargeCapacity
        if ($des -gt 0) {
            $pct = [math]::Round($full / $des * 100)
            $st = if ($pct -ge 80) { 'OK' } elseif ($pct -ge 60) { 'CEK' } else { 'BURUK' }
            Tulis 'Kesehatan baterai' ("{0}% ({1:N0} dari {2:N0} mWh), siklus {3}" -f $pct, $full, $des, $bt.CycleCount) $st
        }
    }
} else { Tulis 'Kesehatan baterai' 'tidak ada baterai terdeteksi' 'BURUK' }
$ac = (Get-CimInstance Win32_Battery | Select-Object -First 1)
if ($ac) {
    $sts = @{1='pakai baterai';2='charger tercolok';3='penuh';6='sedang mengisi';7='mengisi (tinggi)';8='mengisi (rendah)';9='mengisi (kritis)'}[[int]$ac.BatteryStatus]
    Tulis 'Status daya' ("{0}, sisa {1}%" -f $sts, $ac.EstimatedChargeRemaining) 'INFO'
}

# --- SSD / Disk ---
foreach ($d in Get-PhysicalDisk) {
    $r = $d | Get-StorageReliabilityCounter
    $info = "{0}, {1} GB, {2}" -f $d.FriendlyName, [math]::Round($d.Size / 1GB), $d.HealthStatus
    if ($r) {
        if ($null -ne $r.Wear) { $info += ", aus $($r.Wear)%" }
        if ($r.Temperature)   { $info += ", suhu $($r.Temperature)C" }
        if ($r.PowerOnHours)  { $info += ", nyala $($r.PowerOnHours) jam" }
        if ($r.ReadErrorsUncorrected) { $info += ", error baca $($r.ReadErrorsUncorrected)" }
    }
    $st = if ($d.HealthStatus -ne 'Healthy' -or $r.ReadErrorsUncorrected -gt 0) { 'BURUK' } elseif ($r.Wear -ge 50) { 'CEK' } else { 'OK' }
    Tulis 'Penyimpanan' $info $st
}

# --- Riwayat error hardware (180 hari) ---
$sejak = (Get-Date).AddDays(-180)
function Hitung($filter) { @(Get-WinEvent -FilterHashtable ($filter + @{ StartTime = $sejak })).Count }
$matiMendadak = Hitung @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41 }
$gpuErr = (Hitung @{ LogName = 'System'; ProviderName = 'nvlddmkm' }) + (Hitung @{ LogName = 'System'; ProviderName = 'Display'; Id = 4101 })
$whea = Hitung @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WHEA-Logger' }
$diskErr = Hitung @{ LogName = 'System'; Id = 7, 51, 153, 129 }
$bsod = Hitung @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001 }
Tulis 'Mati mendadak'        "$matiMendadak kali (180 hari)" $(if ($matiMendadak -ge 5) { 'BURUK' } elseif ($matiMendadak -ge 1) { 'CEK' } else { 'OK' })
Tulis 'Layar biru (BSOD)'    "$bsod kali"                     $(if ($bsod -ge 3) { 'BURUK' } elseif ($bsod -ge 1) { 'CEK' } else { 'OK' })
Tulis 'Error GPU/driver'     "$gpuErr kali"                   $(if ($gpuErr -ge 5) { 'BURUK' } elseif ($gpuErr -ge 1) { 'CEK' } else { 'OK' })
Tulis 'Error hardware WHEA'  "$whea kali"                     $(if ($whea -ge 3) { 'BURUK' } elseif ($whea -ge 1) { 'CEK' } else { 'OK' })
Tulis 'Error disk'           "$diskErr kali"                  $(if ($diskErr -ge 3) { 'BURUK' } elseif ($diskErr -ge 1) { 'CEK' } else { 'OK' })
if ($pasang -and $hari -lt 14) {
    Tulis 'Catatan' 'Windows baru dipasang ulang (<14 hari): riwayat error lama ikut terhapus, tes manual lebih teliti' 'CEK'
}

# --- Kesimpulan ---
Write-Host ""
if ($skor.merah -gt 0)      { Write-Host "KESIMPULAN: ADA MASALAH SERIUS ($($skor.merah) merah). Jangan buru-buru beli." -ForegroundColor Red }
elseif ($skor.kuning -gt 0) { Write-Host "KESIMPULAN: Ada $($skor.kuning) hal perlu dicek / bahan nego." -ForegroundColor Yellow }
else                        { Write-Host "KESIMPULAN: Tidak ada masalah terdeteksi. Lanjut tes manual (layar, GPU 10 menit, keyboard, port)." -ForegroundColor Green }

$kode = "=== HASIL CEK LAPTOP $(Get-Date -Format 'dd MMM yyyy HH:mm') ===`n" + ($hasil -join "`n")
try { Set-Clipboard -Value $kode; Write-Host "`nHasil sudah TERSALIN. Tempel (Ctrl+V) ke chat untuk dianalisis." -ForegroundColor Cyan } catch { }
Write-Host "Atau foto layar ini." -ForegroundColor Cyan
Write-Host ""
Write-Host "TES MANUAL selanjutnya:" -ForegroundColor White
Write-Host " 1. Browser: webglsamples.org/aquarium/aquarium.html (5.000+ ikan) 10 menit - tidak boleh ada garis/kotak aneh, tidak mati" -ForegroundColor Gray
Write-Host " 2. Task Manager > Performance > GPU 1: suhu saat beban < 85C" -ForegroundColor Gray
Write-Host " 3. deadpixeltest.org (titik mati) - keyboard-test.space (semua tombol)" -ForegroundColor Gray
Write-Host " 4. Colok/cabut charger, semua port USB, kamera, speaker, Wi-Fi, engsel" -ForegroundColor Gray
