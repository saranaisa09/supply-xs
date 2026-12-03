# CEK KONDISI LAPTOP BEKAS (versi 2) - dibuat untuk COD.
# Jalankan di PowerShell (sebaiknya "Run as administrator"):
#     irm https://saranaisa09.github.io/supply-xs/cek/laptop.ps1 | iex
# Hanya MEMBACA & MENGUJI. Tidak mengubah setelan, tidak menghapus file pemilik.
# Tes beban: CPU + GPU (WebGL di jendela Edge terpisah) sambil memantau suhu, daya, clock, throttling, error driver.

$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$laporan = New-Object System.Collections.Generic.List[string]
$nego = New-Object System.Collections.Generic.List[string]
$skor = @{ merah = 0; kuning = 0 }

function Bagian($judul) {
    Write-Host ""
    Write-Host ("== " + $judul + " ==") -ForegroundColor Cyan
    $laporan.Add("")
    $laporan.Add("== " + $judul + " ==")
}
function Tulis($label, $nilai, $status) {
    $warna = @{ OK = 'Green'; CEK = 'Yellow'; BURUK = 'Red'; INFO = 'Gray' }[$status]
    Write-Host ("[{0,-5}] " -f $status) -ForegroundColor $warna -NoNewline
    Write-Host ("{0,-24}: {1}" -f $label, $nilai)
    $laporan.Add(("{0} | {1} | {2}" -f $status, $label, $nilai))
    if ($status -eq 'BURUK') { $skor.merah++ } elseif ($status -eq 'CEK') { $skor.kuning++ }
}
function Nego($teks) { $nego.Add($teks) }
function Angka($s) { $t = ("" + $s) -replace '[^\d\.]', ''; if ($t) { [double]$t } else { $null } }
function Smi($query) {
    if (-not $script:smi) { return $null }
    $o = & $script:smi "--query-gpu=$query" --format=csv,noheader,nounits 2>$null | Select-Object -First 1
    if ($o) { return ($o -split ',\s*') } else { return $null }
}
function Hitung($filter, $hari) {
    @(Get-WinEvent -FilterHashtable ($filter + @{ StartTime = (Get-Date).AddDays(-$hari) })).Count
}

Clear-Host
Write-Host "=============================================" -ForegroundColor Cyan
Write-Host " CEK KONDISI LAPTOP BEKAS - versi 2" -ForegroundColor Cyan
Write-Host " Hanya membaca & menguji. Tidak mengubah apa pun." -ForegroundColor Gray
Write-Host "=============================================" -ForegroundColor Cyan
if (-not $admin) {
    Write-Host "Catatan: TIDAK berjalan sebagai Administrator. Tes SSD (kecepatan, SMART) dilewati." -ForegroundColor Yellow
    Write-Host "Untuk hasil lengkap: klik kanan Start > Terminal (Admin) / Windows PowerShell (Admin), lalu jalankan lagi." -ForegroundColor Yellow
}
$script:smi = @("$env:SystemRoot\System32\nvidia-smi.exe", "$env:ProgramFiles\NVIDIA Corporation\NVSMI\nvidia-smi.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1

# ---------------- 1. IDENTITAS ----------------
Bagian "1. IDENTITAS & WINDOWS"
$cs = Get-CimInstance Win32_ComputerSystem
$bios = Get-CimInstance Win32_BIOS
$bb = Get-CimInstance Win32_BaseBoard
$os = Get-CimInstance Win32_OperatingSystem
Tulis 'Merek / Model' ("{0} {1}" -f $cs.Manufacturer, $cs.Model) 'INFO'
if ($cs.SystemSKUNumber) { Tulis 'Kode SKU' $cs.SystemSKUNumber 'INFO' }
Tulis 'Nomor seri' ("{0}  <- cocokkan dengan stiker bawah laptop / dus" -f $bios.SerialNumber) 'INFO'
if ($bios.SerialNumber -match '^(To be filled|Default|0+|System Serial|None)?$') { Tulis 'Nomor seri' 'kosong / bawaan pabrik - motherboard mungkin pernah diganti' 'CEK' }
Tulis 'BIOS' ("{0} ({1:dd MMM yyyy})" -f $bios.SMBIOSBIOSVersion, $bios.ReleaseDate) 'INFO'
Tulis 'Windows' ("{0} build {1}" -f $os.Caption, $os.BuildNumber) 'INFO'
$hariPasang = $null
if ($os.InstallDate) {
    $hariPasang = [int]((Get-Date) - $os.InstallDate).TotalDays
    $st = if ($hariPasang -lt 14) { 'CEK' } else { 'INFO' }
    Tulis 'Windows dipasang' ("{0:dd MMM yyyy} ({1} hari lalu){2}" -f $os.InstallDate, $hariPasang, $(if ($hariPasang -lt 14) { ' - baru di-reset: riwayat error lama ikut hilang' } else { '' })) $st
}
$lic = Get-CimInstance SoftwareLicensingProduct -Filter "Name like 'Windows%' and PartialProductKey is not null" | Select-Object -First 1
if ($lic) {
    if ([int]$lic.LicenseStatus -ne 1) { Tulis 'Aktivasi Windows' 'TIDAK aktif' 'CEK'; Nego 'Windows belum aktif (lisensi Windows asli ±Rp 1-2 jt)' }
    elseif ("$($lic.Description)" -match 'VOLUME_KMSCLIENT') { Tulis 'Aktivasi Windows' 'Aktif lewat KMS (biasanya aktivator bajakan)' 'CEK' }
    else { Tulis 'Aktivasi Windows' ("Aktif asli ({0})" -f ("$($lic.Description)" -replace '^[^,]*,\s*', '')) 'OK' }
}
$sb = $null; if ($admin) { $sb = Confirm-SecureBootUEFI }
if ($null -ne $sb) { Tulis 'Secure Boot' $(if ($sb) { 'aktif' } else { 'mati' }) 'INFO' }
$rel = Get-CimInstance Win32_ReliabilityStabilityMetrics | Sort-Object TimeGenerated -Descending | Select-Object -First 1
if ($rel) {
    $idx = [math]::Round($rel.SystemStabilityIndex, 1)
    $st = if ($idx -lt 5) { 'BURUK' } elseif ($idx -lt 8) { 'CEK' } else { 'OK' }
    Tulis 'Indeks stabilitas' ("{0} / 10 (penilaian Windows)" -f $idx) $st
}

# ---------------- 2. CPU & RAM ----------------
Bagian "2. PROSESOR & RAM"
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
Tulis 'Prosesor' ("{0} ({1} inti / {2} utas, maks {3} MHz)" -f $cpu.Name.Trim(), $cpu.NumberOfCores, $cpu.NumberOfLogicalProcessors, $cpu.MaxClockSpeed) 'INFO'
$mods = @(Get-CimInstance Win32_PhysicalMemory)
$totGB = [math]::Round((($mods | Measure-Object Capacity -Sum).Sum) / 1GB)
$slot = (Get-CimInstance Win32_PhysicalMemoryArray | Measure-Object MemoryDevices -Sum).Sum
foreach ($m in $mods) {
    Tulis 'Keping RAM' ("{0} GB {1} MHz (jalan {2} MHz) {3} {4} di {5}" -f [math]::Round($m.Capacity / 1GB), $m.Speed, $m.ConfiguredClockSpeed, ("$($m.Manufacturer)").Trim(), ("$($m.PartNumber)").Trim(), $m.DeviceLocator) 'INFO'
}
$kosong = if ($slot) { [math]::Max(0, $slot - $mods.Count) } else { '?' }
$stRam = if ($totGB -lt 16) { 'CEK' } else { 'OK' }
Tulis 'Total RAM' ("{0} GB, {1} keping, slot kosong: {2}" -f $totGB, $mods.Count, $kosong) $stRam
if ($totGB -lt 16) { Nego "RAM $totGB GB (tambah ke 16 GB ±Rp 400-700 rb)" }
if ($mods.Count -eq 1 -and $totGB -ge 8) { Tulis 'Mode RAM' '1 keping = single channel (GPU/CPU sedikit lebih lambat)' 'CEK' }

# ---------------- 3. GPU ----------------
Bagian "3. KARTU GRAFIS"
foreach ($g in Get-CimInstance Win32_VideoController) {
    $ok = ($g.Status -eq 'OK' -and ($g.ConfigManagerErrorCode -eq 0 -or $null -eq $g.ConfigManagerErrorCode))
    Tulis 'GPU' ("{0} (driver {1})" -f $g.Name, $g.DriverVersion) $(if ($ok) { 'OK' } else { 'BURUK' })
    if ($g.CurrentRefreshRate -and $g.CurrentHorizontalResolution) { Tulis 'Layar saat ini' ("{0}x{1} {2} Hz" -f $g.CurrentHorizontalResolution, $g.CurrentVerticalResolution, $g.CurrentRefreshRate) 'INFO' }
}
$gMaxDaya = $null
if ($script:smi) {
    $q = Smi 'name,memory.total,power.default_limit,power.max_limit,clocks.max.graphics,pcie.link.gen.max,pcie.link.width.max,vbios_version,temperature.gpu'
    if ($q) {
        $gMaxDaya = Angka $q[3]; if (-not $gMaxDaya) { $gMaxDaya = Angka $q[2] }
        Tulis 'NVIDIA' ("{0}, VRAM {1} MB, VBIOS {2}" -f $q[0], $q[1], $q[7]) 'OK'
        $dayaTxt = if ($gMaxDaya) { "{0} W" -f $gMaxDaya } else { 'tidak dilaporkan' }
        $stDaya = if ($gMaxDaya -and $gMaxDaya -lt 70) { 'CEK' } else { 'INFO' }
        Tulis 'Daya maks GPU (TGP)' ($dayaTxt + $(if ($gMaxDaya -and $gMaxDaya -lt 70) { ' - versi daya rendah, lebih lambat dari laptop gaming biasa' } else { '' })) $stDaya
        Tulis 'Clock maks / PCIe' ("{0} MHz / Gen{1} x{2}" -f $q[4], $q[5], $q[6]) 'INFO'
        $t0 = Angka $q[8]
        Tulis 'Suhu GPU diam' ("{0} C" -f $t0) $(if ($t0 -ge 70) { 'CEK' } else { 'OK' })
    } else { Tulis 'NVIDIA' 'nvidia-smi ada tapi tidak merespons - driver/GPU bermasalah' 'BURUK' }
} elseif ((Get-CimInstance Win32_VideoController).Name -match 'NVIDIA|RTX|GTX') {
    Tulis 'NVIDIA' 'driver NVIDIA belum lengkap (nvidia-smi tidak ada)' 'CEK'
} else { Tulis 'NVIDIA' 'tidak ada kartu NVIDIA terdeteksi - cocokkan dengan iklan!' 'CEK' }

# ---------------- 4. LAYAR ----------------
Bagian "4. PANEL LAYAR"
$mid = Get-CimInstance -Namespace root\wmi WmiMonitorID | Select-Object -First 1
$mbp = Get-CimInstance -Namespace root\wmi WmiMonitorBasicDisplayParams | Select-Object -First 1
if ($mid) {
    $dek = { param($a) (($a | Where-Object { $_ -ne 0 } | ForEach-Object { [char]$_ }) -join '') }
    $inci = if ($mbp.MaxHorizontalImageSize) { [math]::Round([math]::Sqrt([math]::Pow($mbp.MaxHorizontalImageSize, 2) + [math]::Pow($mbp.MaxVerticalImageSize, 2)) / 2.54, 1) } else { '?' }
    Tulis 'Panel' ("pabrik {0}, kode {1} {2}, ±{3} inci" -f (& $dek $mid.ManufacturerName), (& $dek $mid.ProductCodeID), (& $dek $mid.UserFriendlyName), $inci) 'INFO'
}

# ---------------- 5. BATERAI & CHARGER ----------------
Bagian "5. BATERAI & CHARGER"
$xml = Join-Path $env:TEMP ("bat_" + [guid]::NewGuid().ToString('N') + ".xml")
powercfg /batteryreport /xml /output $xml | Out-Null
if (Test-Path $xml) {
    [xml]$b = Get-Content $xml -Raw
    Remove-Item $xml -Force
    foreach ($bt in $b.BatteryReport.Batteries.Battery) {
        $des = [double]$bt.DesignCapacity; $full = [double]$bt.FullChargeCapacity
        if ($des -gt 0) {
            $pct = [math]::Round($full / $des * 100)
            $st = if ($pct -ge 80) { 'OK' } elseif ($pct -ge 60) { 'CEK' } else { 'BURUK' }
            Tulis 'Kesehatan baterai' ("{0}% ({1:N0} dari {2:N0} mWh), siklus {3}" -f $pct, $full, $des, $bt.CycleCount) $st
            if ($pct -lt 75) { Nego "Baterai $pct% (ganti baterai ±Rp 500 rb - 1,2 jt)" }
            Tulis 'Merek sel baterai' ("{0} {1}" -f $bt.Manufacturer, $bt.Id) 'INFO'
        }
    }
    $hist = @($b.BatteryReport.History.HistoryEntry)
    if ($hist.Count -ge 2) {
        $awal = $hist[0]; $akhir = $hist[-1]
        Tulis 'Riwayat kapasitas' ("{0:N0} mWh ({1}) -> {2:N0} mWh ({3})" -f [double]$awal.FullChargeCapacity, ("$($awal.StartDate)" -split 'T')[0], [double]$akhir.FullChargeCapacity, ("$($akhir.StartDate)" -split 'T')[0]) 'INFO'
    }
} else { Tulis 'Baterai' 'tidak terdeteksi / dilepas' 'BURUK'; Nego 'Baterai tidak terdeteksi' }
$bs = Get-CimInstance -Namespace root\wmi BatteryStatus | Select-Object -First 1
if ($bs) {
    if ($bs.PowerOnline) {
        $w = [math]::Round($bs.ChargeRate / 1000, 1)
        if ($bs.Charging -or $w -gt 0) { Tulis 'Charger' ("tercolok, sedang mengisi {0} W" -f $w) 'OK' }
        else { Tulis 'Charger' 'tercolok tapi tidak mengisi (baterai penuh? cek lagi saat <95%)' 'CEK' }
    } else { Tulis 'Charger' 'TIDAK tercolok - colok charger sebelum tes beban' 'CEK' }
}

# ---------------- 6. PENYIMPANAN ----------------
Bagian "6. SSD / PENYIMPANAN"
foreach ($d in Get-PhysicalDisk) {
    $r = $d | Get-StorageReliabilityCounter
    $info = "{0}, {1} GB, {2}, {3}" -f $d.FriendlyName, [math]::Round($d.Size / 1GB), $d.BusType, $d.HealthStatus
    if ($r) {
        if ($null -ne $r.Wear) { $info += ", aus $($r.Wear)%" }
        if ($r.Temperature) { $info += ", suhu $($r.Temperature)C" }
        if ($r.PowerOnHours) { $info += ", nyala $($r.PowerOnHours) jam" }
        if ($r.ReadErrorsUncorrected) { $info += ", ERROR BACA $($r.ReadErrorsUncorrected)" }
    }
    $st = if ($d.HealthStatus -ne 'Healthy' -or $r.ReadErrorsUncorrected -gt 0) { 'BURUK' } elseif ($r.Wear -ge 50) { 'CEK' } else { 'OK' }
    Tulis 'Disk' $info $st
    if ($st -eq 'BURUK') { Nego 'SSD bermasalah (ganti SSD ±Rp 600 rb - 1,2 jt)' }
}
$smart = Get-CimInstance -Namespace root\wmi MSStorageDriver_FailurePredictStatus
foreach ($s in $smart) { if ($s.PredictFailure) { Tulis 'SMART' 'disk MEMPREDIKSI KERUSAKAN' 'BURUK' } }
$c = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"
if ($c) { Tulis 'Drive C:' ("kosong {0} GB dari {1} GB" -f [math]::Round($c.FreeSpace / 1GB), [math]::Round($c.Size / 1GB)) 'INFO' }
if ($admin) {
    Write-Host "  ...tes kecepatan baca/tulis SSD (±1 menit)" -ForegroundColor Gray
    $rd = (winsat disk -seq -read -drive c) -join "`n"
    $wr = (winsat disk -seq -write -drive c) -join "`n"
    $vr = if ($rd -match 'Sequential[^\n]*Read\s+([\d\.]+)\s*MB/s') { [double]$matches[1] } else { $null }
    $vw = if ($wr -match 'Sequential[^\n]*Write\s+([\d\.]+)\s*MB/s') { [double]$matches[1] } else { $null }
    if ($vr) {
        $st = if ($vr -lt 400) { 'BURUK' } elseif ($vr -lt 1200) { 'CEK' } else { 'OK' }
        Tulis 'Kecepatan SSD' ("baca {0:N0} MB/s, tulis {1:N0} MB/s (NVMe sehat biasanya >1.500)" -f $vr, $vw) $st
    }
}

# ---------------- 7. PERANGKAT ----------------
Bagian "7. PERANGKAT (Wi-Fi, kamera, audio, dll.)"
$wifi = Get-NetAdapter -Physical | Where-Object { $_.InterfaceDescription -match 'Wi-?Fi|Wireless|802\.11|WLAN' } | Select-Object -First 1
Tulis 'Wi-Fi' $(if ($wifi) { "$($wifi.InterfaceDescription) ($($wifi.Status))" } else { 'TIDAK ditemukan' }) $(if ($wifi) { 'OK' } else { 'BURUK' })
$bt = Get-PnpDevice -Class Bluetooth -PresentOnly | Where-Object { $_.FriendlyName -notmatch 'Enumerator|RFCOMM|LE Generic' } | Select-Object -First 1
Tulis 'Bluetooth' $(if ($bt) { "$($bt.FriendlyName) ($($bt.Status))" } else { 'tidak ditemukan' }) $(if ($bt) { 'OK' } else { 'CEK' })
$cam = Get-PnpDevice -PresentOnly | Where-Object { $_.Class -in @('Camera', 'Image') } | Select-Object -First 1
Tulis 'Kamera' $(if ($cam) { "$($cam.FriendlyName) ($($cam.Status))" } else { 'tidak ditemukan' }) $(if ($cam -and $cam.Status -eq 'OK') { 'OK' } else { 'CEK' })
$aud = Get-CimInstance Win32_SoundDevice | Select-Object -First 1
Tulis 'Audio' $(if ($aud) { "$($aud.Name) ($($aud.Status))" } else { 'tidak ditemukan' }) $(if ($aud) { 'OK' } else { 'CEK' })
$masalah = @(Get-CimInstance Win32_PnPEntity | Where-Object { $_.ConfigManagerErrorCode -and $_.ConfigManagerErrorCode -ne 0 -and $_.ConfigManagerErrorCode -ne 22 })
if ($masalah.Count) { foreach ($m in $masalah | Select-Object -First 6) { Tulis 'Perangkat error' ("{0} (kode {1})" -f $m.Name, $m.ConfigManagerErrorCode) 'CEK' } }
else { Tulis 'Perangkat error' 'tidak ada' 'OK' }

# ---------------- 8. RIWAYAT ----------------
Bagian "8. RIWAYAT MASALAH (180 hari terakhir)"
$H = 180
$e41 = Hitung @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41 } $H
$e6008 = Hitung @{ LogName = 'System'; Id = 6008 } $H
$eBsod = Hitung @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001 } $H
$eGpu = (Hitung @{ LogName = 'System'; ProviderName = 'nvlddmkm' } $H) + (Hitung @{ LogName = 'System'; ProviderName = 'Display'; Id = 4101 } $H)
$eWhea = Hitung @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WHEA-Logger' } $H
$eDisk = Hitung @{ LogName = 'System'; Id = 7, 51, 153, 129 } $H
$eThr = Hitung @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Processor-Power'; Id = 37 } $H
Tulis 'Mati mendadak' ("{0} kali (+{1} shutdown tak wajar)" -f $e41, $e6008) $(if ($e41 -ge 5) { 'BURUK' } elseif ($e41 -ge 1) { 'CEK' } else { 'OK' })
Tulis 'Layar biru (BSOD)' "$eBsod kali" $(if ($eBsod -ge 3) { 'BURUK' } elseif ($eBsod -ge 1) { 'CEK' } else { 'OK' })
Tulis 'Driver GPU crash' "$eGpu kali" $(if ($eGpu -ge 5) { 'BURUK' } elseif ($eGpu -ge 1) { 'CEK' } else { 'OK' })
Tulis 'Error hardware (WHEA)' "$eWhea kali" $(if ($eWhea -ge 3) { 'BURUK' } elseif ($eWhea -ge 1) { 'CEK' } else { 'OK' })
Tulis 'Error disk' "$eDisk kali" $(if ($eDisk -ge 3) { 'BURUK' } elseif ($eDisk -ge 1) { 'CEK' } else { 'OK' })
Tulis 'CPU dibatasi panas' "$eThr kali (firmware menurunkan kecepatan)" $(if ($eThr -ge 20) { 'CEK' } else { 'OK' })
if ($e41 -ge 1 -or $eGpu -ge 1) { Nego 'Ada riwayat mati mendadak / driver GPU crash - tanyakan penyebabnya' }

# ---------------- 9. TES BEBAN ----------------
Bagian "9. TES BEBAN CPU + GPU"
Write-Host "Tes ini memanaskan laptop seperti saat render/game, sambil memantau suhu & daya." -ForegroundColor Gray
Write-Host "Pastikan CHARGER TERCOLOK. Jendela Edge 'aquarium' akan terbuka - JANGAN ditutup." -ForegroundColor Gray
$jawab = Read-Host "Berapa menit? (Enter = 8, ketik 0 untuk lewati)"
$menit = if ("$jawab".Trim() -match '^\d+$') { [int]$jawab } else { 8 }
if ($menit -gt 0) {
    $gpuErrAwal = (Hitung @{ LogName = 'System'; ProviderName = 'nvlddmkm' } 1) + (Hitung @{ LogName = 'System'; ProviderName = 'Display'; Id = 4101 } 1)
    $profil = Join-Path $env:TEMP ("cekgpu_" + [guid]::NewGuid().ToString('N'))
    $edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($edge) {
        Start-Process $edge -ArgumentList @("--user-data-dir=`"$profil`"", '--new-window', '--force_high_performance_gpu', '--no-first-run', '--start-maximized', 'https://webglsamples.org/aquarium/aquarium.html?numFish=30000')
    } else { Write-Host "Edge tidak ditemukan - GPU diuji lewat beban CPU saja." -ForegroundColor Yellow }
    $detik = $menit * 60
    $kode = '$e=(Get-Date).AddSeconds(' + ($detik + 20) + ');$x=1.0;while((Get-Date) -lt $e){for($i=0;$i -lt 200000;$i++){$x=[math]::Sqrt($x+$i)*1.0000001}}'
    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($kode))
    $nPekerja = [math]::Max(1, $cpu.NumberOfLogicalProcessors - 1)
    $pekerja = @(1..$nPekerja | ForEach-Object { Start-Process powershell -WindowStyle Hidden -PassThru -ArgumentList '-NoProfile', '-EncodedCommand', $enc })
    Start-Sleep 8
    $sampel = New-Object System.Collections.Generic.List[object]
    $mulai = Get-Date
    while (((Get-Date) - $mulai).TotalSeconds -lt $detik) {
        $g = Smi 'temperature.gpu,utilization.gpu,power.draw,clocks.gr,clocks_throttle_reasons.active'
        $pi = Get-CimInstance Win32_PerfFormattedData_Counters_ProcessorInformation -Filter "Name='_Total'"
        $tz = Get-CimInstance Win32_PerfFormattedData_Counters_ThermalZoneInformation | ForEach-Object { if ($_.HighPrecisionTemperature) { $_.HighPrecisionTemperature / 10 - 273.15 } elseif ($_.Temperature) { $_.Temperature - 273.15 } } | Measure-Object -Maximum
        $s = [pscustomobject]@{
            gt = if ($g) { Angka $g[0] } else { $null }; gu = if ($g) { Angka $g[1] } else { $null }
            gp = if ($g) { Angka $g[2] } else { $null }; gc = if ($g) { Angka $g[3] } else { $null }
            gr = if ($g -and ("" + $g[4]) -match '0x([0-9A-Fa-f]+)') { [Convert]::ToInt64($matches[1], 16) } else { 0 }
            cu = [double]$pi.PercentProcessorTime; cp = [double]$pi.PercentProcessorPerformance
            ct = if ($tz.Count) { [math]::Round($tz.Maximum) } else { $null }
        }
        $sampel.Add($s)
        $sisa = [int]($detik - ((Get-Date) - $mulai).TotalSeconds)
        Write-Host ("`r  sisa {0,4} dtk | GPU {1,3}C {2,3}% {3,5}W {4,5}MHz | CPU {5,3}% kecepatan {6,3}% suhu-zona {7}C   " -f $sisa, $s.gt, $s.gu, $s.gp, $s.gc, [int]$s.cu, [int]$s.cp, $s.ct) -NoNewline
        Start-Sleep 3
    }
    Write-Host ""
    $pekerja | ForEach-Object { Stop-Process -Id $_.Id -Force }
    Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" | Where-Object { $_.CommandLine -like "*$profil*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
    Start-Sleep 2; Remove-Item $profil -Recurse -Force

    $ag = { param($p) ($sampel | Where-Object { $null -ne $_.$p } | Measure-Object -Property $p -Average -Maximum -Minimum) }
    $GT = & $ag 'gt'; $GU = & $ag 'gu'; $GP = & $ag 'gp'; $GC = & $ag 'gc'; $CP = & $ag 'cp'; $CU = & $ag 'cu'; $CT = & $ag 'ct'
    if ($GT.Count) {
        $st = if ($GT.Maximum -ge 90) { 'BURUK' } elseif ($GT.Maximum -ge 85) { 'CEK' } else { 'OK' }
        Tulis 'Suhu GPU saat beban' ("maks {0} C, rata-rata {1:N0} C" -f $GT.Maximum, $GT.Average) $st
        if ($GT.Maximum -ge 87) { Nego "GPU panas ($($GT.Maximum) C): perlu ganti thermal paste / bersihkan kipas (±Rp 150-300 rb)" }
        $st = if ($GU.Average -lt 60) { 'CEK' } else { 'OK' }
        Tulis 'Pemakaian GPU' ("rata-rata {0:N0}% {1}" -f $GU.Average, $(if ($GU.Average -lt 60) { '- GPU kurang terbebani (Edge mungkin pakai Intel/AMD grafis); ulangi tes atau tes manual game' } else { '' })) $st
        $persen = if ($gMaxDaya -and $GP.Maximum) { [math]::Round($GP.Maximum / $gMaxDaya * 100) } else { $null }
        Tulis 'Daya GPU saat beban' ("maks {0:N0} W, rata-rata {1:N0} W{2}" -f $GP.Maximum, $GP.Average, $(if ($persen) { " ($persen% dari batas $gMaxDaya W)" } else { '' })) 'INFO'
        Tulis 'Clock GPU' ("maks {0:N0} MHz, terendah {1:N0} MHz" -f $GC.Maximum, $GC.Minimum) 'INFO'
        $thr = @($sampel | Where-Object { ($_.gr -band 0xE8) -ne 0 }).Count
        $pctThr = [math]::Round($thr / [math]::Max(1, $sampel.Count) * 100)
        $st = if ($pctThr -ge 50) { 'CEK' } else { 'OK' }
        Tulis 'GPU dibatasi panas/daya' ("{0}% waktu tes" -f $pctThr) $st
    }
    $st = if ($CP.Average -lt 55) { 'BURUK' } elseif ($CP.Average -lt 80) { 'CEK' } else { 'OK' }
    Tulis 'Kecepatan CPU saat beban' ("rata-rata {0:N0}% dari kecepatan dasar, terendah {1:N0}% (pemakaian {2:N0}%)" -f $CP.Average, $CP.Minimum, $CU.Average) $st
    if ($CP.Average -lt 70) { Nego 'CPU turun kecepatan saat panas (throttling): bersihkan kipas & ganti thermal paste' }
    if ($CT.Count -and $CT.Maximum) { Tulis 'Suhu zona termal' ("maks {0} C (sensor ACPI, perkiraan)" -f $CT.Maximum) $(if ($CT.Maximum -ge 98) { 'CEK' } else { 'INFO' }) }
    $gpuErrAkhir = (Hitung @{ LogName = 'System'; ProviderName = 'nvlddmkm' } 1) + (Hitung @{ LogName = 'System'; ProviderName = 'Display'; Id = 4101 } 1)
    if ($gpuErrAkhir -gt $gpuErrAwal) { Tulis 'Driver GPU saat tes' ("CRASH {0} kali selama tes!" -f ($gpuErrAkhir - $gpuErrAwal)) 'BURUK'; Nego 'Driver GPU crash saat tes beban = tanda GPU/VRAM bermasalah' }
    else { Tulis 'Driver GPU saat tes' 'stabil, tidak ada crash' 'OK' }
    Write-Host "PENTING: selama tes tadi, apakah gambar aquarium ada GARIS/KOTAK/KEDIP aneh? Kalau ya = GPU bermasalah." -ForegroundColor Yellow
}

# ---------------- 10. TES INTERAKTIF ----------------
Bagian "10. TES LAYAR, KEYBOARD, KAMERA, SPEAKER (opsional)"
if ((Read-Host "Tes layar (titik mati/belang)? y/n") -match '^[yY]') {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $warnaTes = @('Red', 'Lime', 'Blue', 'White', 'Black', 'Gray')
    $f = New-Object Windows.Forms.Form
    $f.FormBorderStyle = 'None'; $f.WindowState = 'Maximized'; $f.TopMost = $true; $f.KeyPreview = $true
    $script:iw = 0; $f.BackColor = [Drawing.Color]::FromName($warnaTes[0])
    $maju = { $script:iw++; if ($script:iw -ge $warnaTes.Count) { $f.Close() } else { $f.BackColor = [Drawing.Color]::FromName($warnaTes[$script:iw]) } }
    $f.Add_MouseClick($maju); $f.Add_KeyDown({ if ($_.KeyCode -eq 'Escape') { $f.Close() } else { & $maju } })
    Write-Host "  Layar akan berganti warna penuh. Cari titik hitam/terang, garis, belang. Klik/tekan tombol untuk lanjut." -ForegroundColor Gray
    [void]$f.ShowDialog()
    $hasil = Read-Host "  Ada titik mati / garis / belang? y/n"
    if ($hasil -match '^[yY]') { Tulis 'Layar' 'ADA cacat (titik/garis/belang)' 'BURUK'; Nego 'Layar cacat (ganti panel ±Rp 1,5-3 jt)' } else { Tulis 'Layar' 'tidak ada titik mati / garis' 'OK' }
}
if ((Read-Host "Tes keyboard? y/n") -match '^[yY]') {
    Write-Host "  Tekan SEMUA tombol satu per satu. Tekan ESC tiga kali untuk selesai." -ForegroundColor Gray
    $kena = @{}; $esc = 0
    while ($esc -lt 3) {
        $k = [Console]::ReadKey($true)
        if ($k.Key -eq 'Escape') { $esc++ } else { $esc = 0 }
        $kena["$($k.Key)"] = 1
        Write-Host ("`r  tombol terakhir: {0,-18} total tombol berbeda: {1}   " -f $k.Key, $kena.Count) -NoNewline
    }
    Write-Host ""
    $hasil = Read-Host "  Ada tombol yang TIDAK merespons? y/n"
    if ($hasil -match '^[yY]') { Tulis 'Keyboard' 'ada tombol mati' 'BURUK'; Nego 'Keyboard rusak sebagian (ganti ±Rp 300-700 rb)' } else { Tulis 'Keyboard' ("normal ({0} tombol dicoba)" -f $kena.Count) 'OK' }
}
if ((Read-Host "Tes speaker & kamera? y/n") -match '^[yY]') {
    $wav = @("$env:WINDIR\Media\Alarm01.wav", "$env:WINDIR\Media\Windows Notify System Generic.wav", "$env:WINDIR\Media\tada.wav") | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($wav) { (New-Object Media.SoundPlayer $wav).PlaySync() }
    $hasil = Read-Host "  Suara speaker jernih (tidak pecah/kresek)? y/n"
    Tulis 'Speaker' $(if ($hasil -match '^[yY]') { 'jernih' } else { 'bermasalah' }) $(if ($hasil -match '^[yY]') { 'OK' } else { 'CEK' })
    Start-Process 'microsoft.windows.camera:'
    $hasil = Read-Host "  Kamera menyala & gambar jelas? (tutup aplikasi Kamera dulu) y/n"
    Tulis 'Kamera (tes)' $(if ($hasil -match '^[yY]') { 'berfungsi' } else { 'bermasalah' }) $(if ($hasil -match '^[yY]') { 'OK' } else { 'CEK' })
}

# ---------------- 11. AKUN & LISENSI WINDOWS ----------------
# Menjawab: Windows bisa dipindah ke akun pembeli tanpa install ulang, atau sebaiknya install ulang?
Bagian "11. AKUN, LISENSI & KEAMANAN WINDOWS (bisa dipindah ke akunmu?)"
$perluUlang = New-Object System.Collections.Generic.List[string]
$desk = "$($lic.Description)"
$kunciBios = "$((Get-CimInstance SoftwareLicensingService).OA3xOriginalProductKey)"
if ($kunciBios) { Tulis 'Kunci Windows di BIOS' 'ADA (lisensi pabrik, aktif lagi otomatis setelah install ulang)' 'OK' }
else { Tulis 'Kunci Windows di BIOS' 'tidak ada (laptop dijual tanpa Windows / FreeDOS)' 'INFO' }
if ($lic) {
    if ($desk -match 'VOLUME_KMSCLIENT') { Tulis 'Jenis lisensi' 'KMS = aktivator bajakan, hilang setelah install ulang' 'CEK'; $perluUlang.Add('lisensi KMS bajakan') }
    elseif ($desk -match 'RETAIL') { Tulis 'Jenis lisensi' 'Retail (kunci/lisensi digital asli) - minta kunci 25 karakternya ke penjual bila ada' 'OK' }
    elseif ($desk -match 'OEM') { Tulis 'Jenis lisensi' 'OEM (lisensi pabrik/digital, menempel di laptop)' 'OK' }
    else { Tulis 'Jenis lisensi' ($desk -replace '^[^,]*,\s*', '') 'INFO' }
}
try {
    $akun = @(Get-LocalUser | Where-Object { $_.Enabled })
    foreach ($u in $akun) {
        $jenis = if ("$($u.PrincipalSource)" -eq 'MicrosoftAccount') { 'akun Microsoft (email)' } else { 'akun lokal' }
        Tulis 'Akun Windows aktif' ("{0} - {1}" -f $u.Name, $jenis) 'INFO'
    }
    Tulis 'Jumlah akun aktif' ("{0}  <- akun penjual dihapus setelah kamu membuat akunmu sendiri" -f $akun.Count) 'INFO'
} catch { Tulis 'Akun Windows' 'tidak bisa dibaca' 'INFO' }
$blv = $null; if ($admin) { try { $blv = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction Stop } catch { } }
if ($blv) {
    if ("$($blv.ProtectionStatus)" -eq 'On' -or "$($blv.VolumeStatus)" -match 'Encrypt') {
        Tulis 'Enkripsi disk (BitLocker)' 'MENYALA - kunci pemulihan mungkin di akun penjual: matikan lalu nyalakan lagi dengan akunmu' 'CEK'
    } else { Tulis 'Enkripsi disk (BitLocker)' 'mati' 'OK' }
} elseif (-not $admin) { Tulis 'Enkripsi disk (BitLocker)' 'butuh Admin untuk dicek' 'INFO' }
$polaRemote = 'AnyDesk|TeamViewer|RustDesk|Chrome Remote|Splashtop|UltraViewer|Parsec|AweSun|ToDesk|Supremo'
$polaAktivator = 'KMS|Activator|Ratiborus|HEU KMS|MAS_AIO|Microsoft Toolkit'
$apl = @(Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName } | ForEach-Object { $_.DisplayName })
$remote = @($apl | Where-Object { $_ -match $polaRemote } | Select-Object -Unique)
$aktivator = @($apl | Where-Object { $_ -match $polaAktivator } | Select-Object -Unique)
$tugasKms = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -match 'KMS|AutoPico|Activat' } | ForEach-Object { $_.TaskName })
if ($remote.Count) { Tulis 'Aplikasi kendali jarak jauh' ($remote -join ', ') 'CEK'; $perluUlang.Add('ada aplikasi kendali jarak jauh') }
else { Tulis 'Aplikasi kendali jarak jauh' 'tidak ada' 'OK' }
if ($aktivator.Count -or $tugasKms.Count) { Tulis 'Aktivator bajakan' ((@($aktivator) + @($tugasKms)) -join ', ') 'CEK'; $perluUlang.Add('ada aktivator bajakan') }
else { Tulis 'Aktivator bajakan' 'tidak ada' 'OK' }
if ($perluUlang.Count) {
    Tulis 'Saran' ("SEBAIKNYA INSTALL ULANG ({0}) - lihat Langkah 2 di halaman cek" -f ($perluUlang -join '; ')) 'CEK'
} else {
    Tulis 'Saran' 'Windows bisa dipakai tanpa install ulang: buat akunmu sendiri, hapus akun penjual, scan Defender' 'OK'
}

# ---------------- KESIMPULAN ----------------
Bagian "KESIMPULAN"
if ($skor.merah -gt 0) { $v = "ADA MASALAH SERIUS ($($skor.merah) merah, $($skor.kuning) kuning). Jangan dibeli kecuali harga turun jauh / masalah diperbaiki dulu."; $wv = 'Red' }
elseif ($skor.kuning -gt 0) { $v = "Layak, tapi ada $($skor.kuning) catatan kuning - pakai sebagai bahan nego."; $wv = 'Yellow' }
else { $v = "SEHAT. Tidak ada masalah terdeteksi."; $wv = 'Green' }
Write-Host $v -ForegroundColor $wv
$laporan.Add($v)
if ($nego.Count) {
    Write-Host "Bahan nego:" -ForegroundColor White
    $laporan.Add("Bahan nego:")
    foreach ($n in $nego) { Write-Host (" - " + $n) -ForegroundColor Gray; $laporan.Add(" - " + $n) }
}
Write-Host ""
Write-Host "Cek fisik sendiri: engsel, bodi retak/penyok, sekrup bawah (bekas bongkar), port USB/HDMI, colokan charger, touchpad, nomor seri di stiker." -ForegroundColor White
$teks = "=== HASIL CEK LAPTOP $(Get-Date -Format 'dd MMM yyyy HH:mm') ===" + "`n" + ($laporan -join "`n")
try { Set-Clipboard -Value $teks; Write-Host "Hasil lengkap TERSALIN ke clipboard. Atau foto layar ini (gulir ke atas untuk semua bagian)." -ForegroundColor Cyan } catch { }
try { $f = Join-Path ([Environment]::GetFolderPath('Desktop')) 'HASIL-CEK-LAPTOP.txt'; Set-Content -Path $f -Value $teks -Encoding UTF8; Write-Host "Hasil juga disimpan di Desktop: HASIL-CEK-LAPTOP.txt (kirim file ini lewat WA)." -ForegroundColor Cyan } catch { }
if ((Read-Host "Hapus jejak tes (riwayat perintah & clipboard) dari laptop ini? y/n") -match '^[yY]') {
    Remove-Item (Get-PSReadLineOption).HistorySavePath -ErrorAction SilentlyContinue
    try { Set-Clipboard -Value ' ' } catch { }
    Write-Host "Jejak dihapus." -ForegroundColor Gray
}
