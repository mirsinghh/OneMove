<#
.SYNOPSIS
  Fake OneMove PATIENT device for testing the caregiver monitor on the emulator (no phone needed).

.DESCRIPTION
  Runs a CareLink server on this PC and forwards the emulator's 127.0.0.1:<Port> to it (hdc rport).
  On the emulator: Caregiver -> "Use this device as a caregiver monitor" ->
  IP 127.0.0.1:<Port>, code <Code> -> Connect.

  Keys:  1-9 send alert   f toggle face detected   a attended   c cancel   q quit
#>
param(
  [int]$Port = 47801,
  [string]$Code = '1234',
  [string]$Name = 'Leo',
  [string]$Device = '127.0.0.1:5555',
  [string]$Hdc = 'C:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe'
)

$messages = @(
  @{ id = 'hurt'; text = 'I am hurt'; icon = 'bandage'; tone = 'urgent'; urgent = $true },
  @{ id = 'pain'; text = 'I am in pain'; icon = 'bolt'; tone = 'urgent'; urgent = $true },
  @{ id = 'come'; text = 'Please come'; icon = 'bell'; tone = 'urgent'; urgent = $true },
  @{ id = 'toilet'; text = 'I need the toilet'; icon = 'wc'; tone = 'need'; urgent = $false },
  @{ id = 'thirsty'; text = 'I am thirsty'; icon = 'drink'; tone = 'need'; urgent = $false },
  @{ id = 'hungry'; text = 'I am hungry'; icon = 'food'; tone = 'need'; urgent = $false },
  @{ id = 'posture'; text = 'Change my position'; icon = 'bed'; tone = 'comfort'; urgent = $false },
  @{ id = 'temperature'; text = 'I am cold or hot'; icon = 'thermo'; tone = 'comfort'; urgent = $false },
  @{ id = 'ok'; text = 'I am fine'; icon = 'check_circle'; tone = 'ok'; urgent = $false }
)

function Now { [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() }
function Json($h) { ($h | ConvertTo-Json -Compress) }

& $Hdc -t $Device rport tcp:$Port tcp:$Port | Out-Null
$listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $Port)
$listener.Start()

Write-Host ""
Write-Host "Fake patient '$Name' listening (emulator 127.0.0.1:$Port -> this PC)." -ForegroundColor Cyan
Write-Host "On the emulator: Caregiver > Use this device as a caregiver monitor"
Write-Host "  IP: 127.0.0.1:$Port    code: $Code" -ForegroundColor Yellow
Write-Host "Keys: 1-9 alert | f face on/off | a attended | c cancel | q quit"
for ($i = 0; $i -lt $messages.Count; $i++) { Write-Host ("  {0} = {1}" -f ($i + 1), $messages[$i].text) }
Write-Host ""

$tracking = $true
$lastActivity = Now
$activeAlert = ''
$client = $null; $stream = $null; $writer = $null; $authorized = $false; $inbox = ''
$buf = New-Object byte[] 65536
$nextBeat = Get-Date

function Send($h) {
  if ($script:writer -eq $null -or -not $script:authorized) { Write-Host '  (no caregiver connected)' -ForegroundColor DarkGray; return }
  try { $script:writer.Write((Json $h) + "`n") } catch { Write-Host '  caregiver disconnected' -ForegroundColor Red; $script:client = $null; $script:writer = $null; $script:authorized = $false }
}
function Status { Send ([ordered]@{ type = 'status'; v = 1; ts = (Now); profile = $Name; tracking = $script:tracking; simulated = $false; lastActivityTs = $script:lastActivity; activeAlertId = $script:activeAlert }) }

try {
  while ($true) {
    if ($client -eq $null -and $listener.Pending()) {
      $client = $listener.AcceptTcpClient(); $stream = $client.GetStream()
      $writer = New-Object System.IO.StreamWriter($stream); $writer.AutoFlush = $true
      $authorized = $false; $inbox = ''
      Write-Host 'Caregiver device connecting...' -ForegroundColor DarkGray
    }
    if ($client -ne $null -and $stream.DataAvailable) {
      $n = $stream.Read($buf, 0, $buf.Length)
      if ($n -le 0) { $client = $null; $writer = $null; $authorized = $false; Write-Host 'Caregiver disconnected' -ForegroundColor Red; continue }
      $inbox += [Text.Encoding]::UTF8.GetString($buf, 0, $n)
      while ($inbox.Contains("`n")) {
        $line = $inbox.Substring(0, $inbox.IndexOf("`n")).Trim(); $inbox = $inbox.Substring($inbox.IndexOf("`n") + 1)
        if ($line.Length -eq 0) { continue }
        $m = $line | ConvertFrom-Json
        if ($m.type -eq 'hello') {
          if ($m.code -ne $Code) {
            $writer.Write((Json ([ordered]@{ type = 'reject'; v = 1; ts = (Now) })) + "`n")
            Write-Host "Wrong pairing code '$($m.code)': rejected" -ForegroundColor Red
            $client.Close(); $client = $null; $writer = $null; break
          }
          $authorized = $true
          Send ([ordered]@{ type = 'hello'; v = 1; ts = (Now); role = 'patient'; profile = $Name })
          Status
          Write-Host 'Caregiver paired.' -ForegroundColor Green
        } elseif ($m.type -eq 'ack') {
          Write-Host "Caregiver says: ON THE WAY (alert $($m.alertId))" -ForegroundColor Green
          Send ([ordered]@{ type = 'alert_update'; v = 1; ts = (Now); alertId = $m.alertId; status = $m.status })
        }
      }
    }
    if ((Get-Date) -ge $nextBeat) { if ($authorized) { Status }; $nextBeat = (Get-Date).AddSeconds(5) }

    if ([Console]::KeyAvailable) {
      $k = [Console]::ReadKey($true).KeyChar
      if ($k -eq 'q') { break }
      elseif ($k -ge '1' -and $k -le '9') {
        $msg = $messages[[int]::Parse($k) - 1]
        $activeAlert = "$(Now)"; $lastActivity = Now
        Send ([ordered]@{ type = 'alert'; v = 1; ts = (Now); alertId = $activeAlert; messageId = $msg.id; text = $msg.text; icon = $msg.icon; tone = $msg.tone; urgent = $msg.urgent; profile = $Name; status = 'sent' })
        Status
        Write-Host "Sent alert: $($msg.text)" -ForegroundColor Yellow
      }
      elseif ($k -eq 'f') { $tracking = -not $tracking; Status; Write-Host ("Face detected: {0}" -f $tracking) }
      elseif ($k -eq 'a' -or $k -eq 'c') {
        if ($activeAlert -eq '') { Write-Host '  (no active alert)'; continue }
        $st = if ($k -eq 'a') { 'attended' } else { 'cancelled' }
        Send ([ordered]@{ type = 'alert_update'; v = 1; ts = (Now); alertId = $activeAlert; status = $st })
        $activeAlert = ''; Status
        Write-Host "Alert $st"
      }
    }
    Start-Sleep -Milliseconds 50
  }
} finally {
  if ($client -ne $null) { $client.Close() }
  $listener.Stop()
  & $Hdc -t $Device fport rm tcp:$Port tcp:$Port 2>$null | Out-Null
  Write-Host 'Stopped.'
}
