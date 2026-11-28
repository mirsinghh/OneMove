<#
.SYNOPSIS
  Fake OneMove CAREGIVER device for testing the patient side on the emulator (no phone needed).

.DESCRIPTION
  Forwards this PC's 127.0.0.1:<Port> to the emulator's CareLink server (hdc fport) and connects.
  Get the code on the emulator: Caregiver -> CAREGIVER LINK -> Pairing code.
  Then send alerts from the emulator (tap a tile or use the simulation panel).

  Keys:  w "I'm on my way" for the latest alert   q quit
#>
param(
  [Parameter(Mandatory = $true)][string]$Code,
  [int]$Port = 47800,
  # Optional fake Huawei Push token: the patient device saves it and lists '1 caregiver phone registered'.
  [string]$PushToken = '',
  [string]$Device = '127.0.0.1:5555',
  [string]$Hdc = 'C:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe'
)

function Now { [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() }
function Json($h) { ($h | ConvertTo-Json -Compress) }

& $Hdc -t $Device fport tcp:$Port tcp:$Port | Out-Null
$client = New-Object System.Net.Sockets.TcpClient
try { $client.Connect('127.0.0.1', $Port) } catch { Write-Host "Cannot connect: is OneMove open on the emulator in patient mode?" -ForegroundColor Red; exit 1 }
$stream = $client.GetStream()
$writer = New-Object System.IO.StreamWriter($stream); $writer.AutoFlush = $true
$hello = [ordered]@{ type = 'hello'; v = 1; ts = (Now); role = 'caregiver'; code = $Code }
if ($PushToken) { $hello.pushToken = $PushToken }
$writer.Write((Json $hello) + "`n")

Write-Host ""
Write-Host "Fake caregiver connected to the emulator. Keys: w = I'm on my way | q = quit" -ForegroundColor Cyan
$buf = New-Object byte[] 65536; $inbox = ''; $latest = ''

try {
  while ($true) {
    if ($stream.DataAvailable) {
      $n = $stream.Read($buf, 0, $buf.Length)
      if ($n -le 0) { Write-Host 'Patient device closed the connection' -ForegroundColor Red; break }
      $inbox += [Text.Encoding]::UTF8.GetString($buf, 0, $n)
      while ($inbox.Contains("`n")) {
        $line = $inbox.Substring(0, $inbox.IndexOf("`n")).Trim(); $inbox = $inbox.Substring($inbox.IndexOf("`n") + 1)
        if ($line.Length -eq 0) { continue }
        $m = $line | ConvertFrom-Json
        $t = (Get-Date).ToString('HH:mm:ss')
        switch ($m.type) {
          'hello' { Write-Host "$t paired with $($m.profile)" -ForegroundColor Green }
          'reject' { Write-Host "$t wrong pairing code" -ForegroundColor Red }
          'status' {
            $face = if ($m.tracking) { 'face OK' } else { 'FACE LOST' }
            $alert = if ($m.activeAlertId) { " | ACTIVE ALERT $($m.activeAlertId)" } else { '' }
            $batt = if ($m.battery -ge 0) { " | battery $($m.battery)%$(if ($m.plugged) { ' charging' })" } else { '' }
            Write-Host "$t status: $($m.profile) | $face$alert$batt" -ForegroundColor DarkGray
          }
          'alert' { $latest = $m.alertId; Write-Host "$t ALERT from $($m.profile): $($m.text) (urgent=$($m.urgent))  -> press w" -ForegroundColor Yellow }
          'alert_update' { Write-Host "$t alert $($m.alertId): $($m.status)" -ForegroundColor Cyan }
        }
      }
    }
    if ([Console]::KeyAvailable) {
      $k = [Console]::ReadKey($true).KeyChar
      if ($k -eq 'q') { break }
      if ($k -eq 'w') {
        if ($latest -eq '') { Write-Host '  (no alert yet)'; continue }
        $writer.Write((Json ([ordered]@{ type = 'ack'; v = 1; ts = (Now); alertId = $latest; status = 'coming' })) + "`n")
        Write-Host "  sent: I'm on my way" -ForegroundColor Green
      }
    }
    Start-Sleep -Milliseconds 50
  }
} finally {
  $client.Close()
  & $Hdc -t $Device fport rm tcp:$Port tcp:$Port 2>$null | Out-Null
  Write-Host 'Stopped.'
}
