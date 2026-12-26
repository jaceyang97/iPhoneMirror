#requires -Version 7.2
using namespace System.Net.Http
using namespace System.Security.Cryptography
using namespace System.Text
using namespace System.IO

$ErrorActionPreference = 'Stop'
$usage = @'
Mirract USB
Usage: pwsh -NoProfile -File mirract.ps1 COMMAND [OPTIONS]

  doctor                         Check the local API
  devices                        List USB devices and IDs
  status     [--device ID]       Check mirroring and wired control
  screenshot [--device ID] --out FILE.png
                                 Save the original PNG and return its path and geometry version
  tap   X Y         --device ID --geometry VERSION
  swipe X1 Y1 X2 Y2 --device ID --geometry VERSION [--duration SECONDS]

Use the ID and geometryVersion from screenshot. Coordinates are integer PNG
pixels from the top left. Swipe takes 0.4 seconds by default (range 0.05 to 10).
Take another screenshot after a gesture to check what changed.

Results go to stdout as JSON. Errors go to stderr as JSON.
Exit codes: 0 success, 1 failure, 2 invalid usage.
'@

function Stop-Mirract([string]$code, [string]$message, [int]$exitCode = 1) {
    $failure = [InvalidOperationException]::new($message)
    $failure.Data['MirractCode'] = $code
    $failure.Data['MirractExitCode'] = $exitCode
    throw $failure
}

function Read-MirractOptions([string[]]$words) {
    $command = $words[0]
    $allowed = switch -CaseSensitive ($command) {
        'doctor' {}
        'devices' {}
        'status' { '--device' }
        'screenshot' { '--device'; '--out' }
        'tap' { '--device'; '--geometry' }
        'swipe' { '--device'; '--geometry'; '--duration' }
        default { Stop-Mirract USAGE 'Unknown command. Run --help for the command list.' 2 }
    }
    $options = @{command=$command; points=@()}
    for ($i=1; $i -lt $words.Count; $i++) {
        $word = $words[$i]
        if ($word -cmatch '^[0-9]{1,8}$') {
            $options.points += [int]$word
            continue
        }
        if ($word -cnotin $allowed) { Stop-Mirract USAGE "Invalid argument for $command. Run --help for its syntax." 2 }
        if ($options.ContainsKey($word)) { Stop-Mirract USAGE "Pass $word once." 2 }
        if ($i+1 -ge $words.Count -or $words[$i+1] -match '^(--|\s*$)') {
            Stop-Mirract USAGE "Give $word a value." 2
        }
        $options[$word] = $words[++$i]
    }
    $required = @{tap=2; swipe=4}[$command] -as [int]
    if ($options.points.Count -ne $required) { Stop-Mirract USAGE "Expected $required coordinates for $command. Run --help for its syntax." 2 }
    if ($required -and (!$options['--device'] -or !$options['--geometry'])) {
        Stop-Mirract USAGE 'Supply --device and --geometry from the screenshot.' 2
    }
    if ($command -eq 'swipe') {
        $points = $options.points
        if ($points[0] -eq $points[2] -and $points[1] -eq $points[3]) {
            Stop-Mirract USAGE 'Choose different start and end points for swipe.' 2
        }
        $seconds = $options['--duration'] ?? '0.4'
        if ($seconds -notmatch '^[0-9]*\.?[0-9]+$' -or [double]$seconds -lt 0.05 -or [double]$seconds -gt 10) {
            Stop-Mirract USAGE 'Use --duration 0.05 to 10 seconds.' 2
        }
        $options.duration = [double]$seconds
    }
    if ($command -eq 'screenshot') {
        if ($options['--out'] -notmatch '\.png$') { Stop-Mirract USAGE 'Supply --out FILE.png.' 2 }
        try { $options.path = [Path]::GetFullPath($options['--out'], $PWD.Path) }
        catch { Stop-Mirract OUTPUT 'Give --out a valid local PNG path.' 2 }
        if ($options.path -notmatch '^[a-z]:\\' -or ![Directory]::Exists([Path]::GetDirectoryName($options.path)) -or [File]::Exists($options.path)) {
            Stop-Mirract OUTPUT 'Choose a new PNG path in an existing local directory.' 2
        }
    }
    return $options
}

function New-MirractClient([string]$local) {
    $settings = Join-Path $local 'MirractLocal/settings.json'
    if (![File]::Exists($settings)) { $settings = Join-Path $local 'iPhoneMirror/settings.json' }
    $port = 17890
    if ([File]::Exists($settings)) {
        try {
            $config = [File]::ReadAllText($settings) | ConvertFrom-Json -AsHashtable
            $port = [int]($config.AutomationApi.Port ?? 17890)
        } catch { Stop-Mirract SETTINGS 'Check the Automation API port in Mirract settings.' }
    }
    if ($port -lt 1024 -or $port -gt 65535) { Stop-Mirract SETTINGS 'Invalid local API port.' }
    $handler = [HttpClientHandler]::new()
    $handler.AllowAutoRedirect = $false
    $handler.UseProxy = $false
    $handler.UseCookies = $false
    $api = [HttpClient]::new($handler)
    $api.BaseAddress = "http://127.0.0.1:$port/api/v1/"
    $api.Timeout = [TimeSpan]::FromSeconds(15)
    return $api
}

function Set-MirractCredential([HttpClient]$api, [string]$local) {
    $key = $env:IPHONEMIRROR_API_KEY
    if (!$key) {
        try {
            $blob = [File]::ReadAllBytes((Join-Path $local 'iPhoneMirror/automation-key.bin'))
            $purpose = [Encoding]::UTF8.GetBytes('iPhoneMirror.Automation.v1')
            $key = [Encoding]::UTF8.GetString([ProtectedData]::Unprotect($blob,$purpose,[DataProtectionScope]::CurrentUser))
        } catch { Stop-Mirract KEY_UNAVAILABLE 'The API key could not be read. Check Automation API in Mirract under this Windows account.' }
    }
    if ($key -notmatch '^[A-Fa-f0-9]{64}\z') { Stop-Mirract INVALID_KEY 'Check IPHONEMIRROR_API_KEY or the Mirract credential.' }
    $api.DefaultRequestHeaders.Add('X-API-Key',$key)
}

function Invoke-MirractRequest($route, $method='GET', $body=$null, $session=$null) {
    $request = [HttpRequestMessage]::new([HttpMethod]::new($method), [uri]::new($client.BaseAddress,$route))
    $response = $null
    try {
        if ($session) { $request.Headers.Add('X-Control-Session',$session) }
        if ($body) { $request.Content = [StringContent]::new(($body | ConvertTo-Json -Compress),[Encoding]::UTF8,'application/json') }
        try { $response = $client.Send($request) }
        catch { Stop-Mirract UNREACHABLE "Could not reach the local API on port $($client.BaseAddress.Port). Check that Mirract is running and Automation API is enabled." }
        if ($route -eq 'openapi.json') {
            if (!$response.IsSuccessStatusCode -or $response.Content.Headers.ContentType.MediaType -ne 'application/json') {
                Stop-Mirract PROTOCOL 'The local port did not serve Mirract OpenAPI JSON. Check the port in Automation API.'
            }
            return
        }
        if (!$response.IsSuccessStatusCode) {
            $http = [int]$response.StatusCode
            $hint = switch ($http) {
                401 { 'Mirract rejected the API key. Check the key in Automation API.' }
                403 { 'The API key lacks permission for this command. Check its scopes in Mirract.' }
                409 { 'Mirract reported a conflict. Run status to check the USB session.' }
                429 { 'Mirract rate-limited this request. Wait before making another request.' }
                default { "Mirract returned HTTP $http. Run status to check the USB session." }
            }
            Stop-Mirract "HTTP_$http" $hint
        }
        if ($route.EndsWith('/screenshot')) {
            $png = $response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
            if ($response.Content.Headers.ContentType.MediaType -ne 'image/png' -or $png.Length -lt 33 -or
                [Convert]::ToHexString($png,0,16) -ne '89504E470D0A1A0A0000000D49484452' -or
                !$response.Headers.Contains('X-Screenshot-Geometry-Version')) {
                Stop-Mirract BAD_FRAME 'Expected a native PNG with a geometry version.'
            }
            $version = @($response.Headers.GetValues('X-Screenshot-Geometry-Version'))[0]
            if (!$version) { Stop-Mirract BAD_FRAME 'Missing geometry version.' }
            return @{png=$png; geometryVersion=$version
                width=[Net.IPAddress]::NetworkToHostOrder([BitConverter]::ToInt32($png,16))
                height=[Net.IPAddress]::NetworkToHostOrder([BitConverter]::ToInt32($png,20))}
        }
        if ([int]$response.StatusCode -ne 204) {
            return ($response.Content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json -AsHashtable)
        }
    } finally {
        $request.Dispose()
        if ($response) { $response.Dispose() }
    }
}

function Invoke-MirractCommand($options) {
    $command = $options.command
    $list = Invoke-MirractRequest devices
    if ($list.devices -isnot [array]) { Stop-Mirract PROTOCOL 'Expected the Mirract v1 device list.' }
    $usb = @($list.devices | Where-Object connection -eq 'usb')
    if ($command -eq 'doctor') { return @{reachable=$true; port=$client.BaseAddress.Port; usbCount=$usb.Count} }
    if ($command -eq 'devices') {
        return @{devices=@(foreach ($d in $usb) {
            @{id=$d.id; name=$d.name; online=$d.online; connection=$d.connection; capturing=$d.capturing; controlAvailable=$d.controlAvailable}
        })}
    }
    $id = $options['--device']
    if (!$usb.Count) { Stop-Mirract NO_USB 'Check the USB connection and trust in Mirract.' }
    if (!$id -and $usb.Count -gt 1) { Stop-Mirract AMBIGUOUS 'Run devices and choose --device ID.' }
    if (!$id) { $id = $usb[0].id }
    if ($id -notmatch '^[a-zA-Z0-9_-]+\z' -or $id -cnotin $usb.id) { Stop-Mirract UNKNOWN_DEVICE 'Run devices and copy the exact USB ID.' }
    $root = "devices/$id"
    if ($command -eq 'screenshot') {
        $frame = Invoke-MirractRequest "$root/screenshot"
        $temporary = Join-Path ([Path]::GetDirectoryName($options.path)) ".mirract-$([guid]::NewGuid()).tmp"
        try {
            [File]::WriteAllBytes($temporary,$frame.png)
            [File]::Move($temporary,$options.path)
        } catch { Stop-Mirract OUTPUT 'Could not save the PNG. Use a writable directory and a new file name.' }
        finally { try { [File]::Delete($temporary) } catch [IOException], [UnauthorizedAccessException] {} }
        return @{id=$id; path=$options.path; width=$frame.width; height=$frame.height; geometryVersion=$frame.geometryVersion}
    }
    $state = Invoke-MirractRequest "$root/status"
    if ($state.connection -ne 'usb') { Stop-Mirract SOURCE_CHANGED 'USB source changed. Run devices.' }
    if ($command -eq 'status') {
        return @{id=$id; online=$state.online; connection=$state.connection; capturing=$state.capturing
            control=$state.control; capabilities=$state.capabilities; geometry=$state.geometry}
    }
    $version = $options['--geometry']
    if ($state.control.acquired) { Stop-Mirract UNAVAILABLE 'Another client has control. Run status after it releases.' }
    if (!$state.online -or !$state.capturing -or !$state.control.available -or $state.control.transport -ne 'WiredDirect') {
        Stop-Mirract UNAVAILABLE 'Start USB mirroring and wired control in Mirract, then run status.'
    }
    if (!$state.capabilities[$command]) { Stop-Mirract UNAVAILABLE "This USB session does not support $command." }
    if ($state.geometry.version -cne $version) { Stop-Mirract STALE 'Take a new screenshot and locate the target again.' }
    $points = $options.points
    for ($i=0; $i -lt $points.Count; $i+=2) {
        if ($points[$i] -ge $state.geometry.width -or $points[$i+1] -ge $state.geometry.height) {
            Stop-Mirract BOUNDS 'Choose coordinates inside the native PNG.' 2
        }
    }
    $payload = if ($command -eq 'tap') { @{x=$points[0]; y=$points[1]} }
        else { @{x1=$points[0]; y1=$points[1]; x2=$points[2]; y2=$points[3]; duration=$options.duration} }
    $payload.geometryVersion = $version
    $lease = Invoke-MirractRequest "$root/control/acquire" POST @{durationSeconds=15}
    if (!$lease.sessionToken) { Stop-Mirract PROTOCOL 'Missing lease. Wait 15 seconds and check status.' }
    try {
        if ($lease.geometry.version -cne $version) { Stop-Mirract STALE 'Capture changed. Locate the target again.' }
        $script:inputStatus = 'unconfirmed'
        $result = Invoke-MirractRequest "$root/input/$command" POST $payload $lease.sessionToken
        if ($result.status -ne 'dispatched') { Stop-Mirract UNKNOWN 'Unexpected input response.' }
        $script:inputStatus = 'dispatched'
    } finally {
        try { $null = Invoke-MirractRequest "$root/control/release" POST $null $lease.sessionToken }
        catch { Stop-Mirract RELEASE 'Release unconfirmed. Check status or wait 15 seconds.' }
    }
    return @{id=$id; action=$command; status='dispatched'; released=$true}
}

if (!$args.Count -or '--help' -in $args -or '-h' -in $args -or $args[0] -eq 'help') {
    [Console]::Out.WriteLine($usage)
    exit 0
}
$client = $null
$exitCode = 0
$inputStatus = $null
try {
    $options = Read-MirractOptions $args
    $local = [Environment]::GetFolderPath('LocalApplicationData')
    if ($local -like '*#!sandbox*') { $local = Join-Path $HOME 'AppData/Local' }
    $client = New-MirractClient $local
    if ($options.command -eq 'doctor') { Invoke-MirractRequest 'openapi.json' }
    Set-MirractCredential $client $local
    $result = Invoke-MirractCommand $options
    [Console]::Out.WriteLine(($result | ConvertTo-Json -Depth 8 -Compress))
} catch {
    $failure = $_.Exception
    $code = $failure.Data['MirractCode']
    $exitCode = $failure.Data['MirractExitCode'] ?? 1
    $problem = if ($code) { @{code=$code; message=$failure.Message} }
        else { @{code='UNEXPECTED'; message='The command failed. Run doctor to check the local API.'} }
    if ($inputStatus) {
        $problem.inputStatus = $inputStatus
        $problem.message += ' Take a new screenshot before sending another gesture.'
    }
    [Console]::Error.WriteLine((@{error=$problem} | ConvertTo-Json -Compress))
} finally {
    if ($client) { $client.Dispose() }
}
exit $exitCode
