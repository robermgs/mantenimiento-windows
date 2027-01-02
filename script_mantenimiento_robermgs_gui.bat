<# :
@echo off
setlocal
set "SCRIPT_BAT=%~f0"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -Command "& ([scriptblock]::Create([IO.File]::ReadAllText($env:SCRIPT_BAT)))"
exit /b
#>
$ErrorActionPreference = 'Stop'

# --- Administrador: si no lo es, se relanza pidiendo permisos ---
$yo = New-Object Security.Principal.WindowsPrincipal ([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $yo.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    try { Start-Process -FilePath $env:SCRIPT_BAT -Verb RunAs } catch { }
    return
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
trap {
    [void][Windows.MessageBox]::Show("No se ha podido abrir o continuar el programa.`n`n$($_.Exception.Message)", 'Mantenimiento de Windows', 'OK', 'Error')
    break
}

# --- Pasos, en el orden en que se ejecutan ---
$sys = "$env:SystemRoot\System32"

# Estos dos bloques se pasan a otro PowerShell entre comillas dobles: dentro, solo comillas simples
$guionRed = @'
$ErrorActionPreference = 'SilentlyContinue'; $ProgressPreference = 'SilentlyContinue'
function Eco($ip) { try { (New-Object Net.NetworkInformation.Ping).Send($ip, 2000).Status -eq 'Success' } catch { $false } }
function Tcp($ip) { $c = New-Object Net.Sockets.TcpClient; try { $t = $c.ConnectAsync($ip, 443); $t.Wait(3000) -and $c.Connected } catch { $false } finally { $c.Close() } }
function Web { try { [string](Invoke-WebRequest 'http://www.msftconnecttest.com/connecttest.txt' -UseBasicParsing -TimeoutSec 10).Content } catch { '' } }
function Di($que, $ok) { if ($ok) { $que + ': bien' } else { $que + ': FALLA' } }

$ad = @(Get-NetAdapter | Where-Object { $_.Status -eq 'Up' })
if (-not $ad.Count) { 'Adaptador de red: ninguno conectado'; exit 10 }
'Adaptadores conectados: ' + (($ad | ForEach-Object { $_.Name }) -join ', ')

$con = @(Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -or $_.IPv6DefaultGateway })
if (-not $con.Count) { 'IP del router: FALLA, ningun adaptador tiene puerta de enlace'; exit 11 }
$gw = @($con | ForEach-Object { $_.IPv4DefaultGateway } | ForEach-Object { $_.NextHop } | Where-Object { $_ -and $_ -ne '0.0.0.0' })
'IP: ' + (($con | ForEach-Object { $_.IPv4Address } | ForEach-Object { $_.IPAddress }) -join ', ')

$router = $false
foreach ($g in $gw) { if (Eco $g) { $router = $true } }
if ($gw.Count) { Di ('Router (' + ($gw -join ', ') + ')') $router }
$inet = (Tcp '1.1.1.1') -or (Tcp '8.8.8.8')
Di 'Salida directa a Internet' $inet
$dns = [bool](Resolve-DnsName 'www.microsoft.com' -Type A -DnsOnly)
Di 'DNS' $dns
$web = (Web) -match 'Microsoft Connect Test'
Di 'Abrir una web' $web

$k = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
$proxy = $false
if ($k.ProxyEnable -eq 1) { $proxy = $true; 'Proxy configurado: ' + $k.ProxyServer }
if ($k.AutoConfigURL) { $proxy = $true; 'Proxy automatico: ' + $k.AutoConfigURL }
if (-not $proxy) { 'Proxy: ninguno' }

if ($web) { if ($proxy) { exit 15 } else { exit 0 } }
if ($inet) { if ($dns) { exit 16 } else { exit 14 } }
if ($router) { exit 13 }
exit 12
'@
$guionDns = @'
$ErrorActionPreference = 'Stop'
try {
    $con = @(Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -and $_.IPv4DefaultGateway.NextHop -ne '0.0.0.0' })
    if (-not $con.Count) { 'No hay ningun adaptador con conexion'; exit 1 }
    foreach ($c in $con) {
        $i = $c.InterfaceIndex
        $c.InterfaceAlias + ', DNS anteriores: ' + ((Get-DnsClientServerAddress -InterfaceIndex $i | ForEach-Object { $_.ServerAddresses }) -join ', ')
        Set-DnsClientServerAddress -InterfaceIndex $i -ResetServerAddresses
        $v4 = @(#V4#); $v6 = @(#V6#)
        if ($v4.Count) {
            Set-DnsClientServerAddress -InterfaceIndex $i -ServerAddresses $v4
            try { Set-DnsClientServerAddress -InterfaceIndex $i -ServerAddresses ($v4 + $v6) } catch { 'IPv6 sin cambiar' }
        }
        $c.InterfaceAlias + ', DNS nuevos: ' + ((Get-DnsClientServerAddress -InterfaceIndex $i | ForEach-Object { $_.ServerAddresses }) -join ', ')
    }
    Clear-DnsClientCache
    exit 0
} catch { 'Error: ' + $_.Exception.Message; exit 1 }
'@
# Comun a buscar y actualizar programas. Las listas viajan en JSON con base64
$guionComun = @'
$ErrorActionPreference = 'SilentlyContinue'; $ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { }
function Di($t) { [Console]::WriteLine([string]$t) }
function Empaquetar($o) { [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $o -Compress -Depth 5))) }
$w = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
$v = ''; try { $v = & $w --version } catch { }
if (-not $v) { Di 'No se encuentra winget'; exit 20 }

$sesion = (Get-Process -Id $PID).SessionId
# Nunca cerrar este programa ni la consola que lo contiene
$mios = @($PID); $x = $PID
for ($i = 0; $i -lt 10; $i++) {
    $x = (Get-CimInstance Win32_Process -Filter ('ProcessId=' + $x)).ParentProcessId
    if (-not $x -or $mios -contains $x) { break }
    $mios += $x
}
$instalados = @(Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' | Where-Object { $_.DisplayName })
# Carpetas compartidas: si un programa dice estar aqui, no se usa para buscar procesos
$vetadas = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:CommonProgramFiles, ${env:CommonProgramFiles(x86)}, $env:ProgramData, $env:LOCALAPPDATA, $env:APPDATA, $env:USERPROFILE, (Join-Path $env:SystemDrive 'Users'), (Join-Path $env:LOCALAPPDATA 'Programs'), (Join-Path $env:LOCALAPPDATA 'Microsoft'), (Join-Path $env:ProgramFiles 'Microsoft'), (Join-Path $env:ProgramFiles 'WindowsApps')) | Where-Object { $_ }
function Carpetas($nombre) {
    $corto = $nombre.TrimEnd([char]0x2026); $cortado = $corto -ne $nombre
    $patron = '^' + [regex]::Escape($corto) + '\s+[\d(v]'
    $res = @()
    foreach ($k in $instalados) {
        $d = $k.DisplayName.Trim()
        if (-not ($d -eq $corto -or $d -match $patron -or ($cortado -and $d.StartsWith($corto)))) { continue }
        $cand = @(([string]$k.InstallLocation).Trim().Trim([char]34))
        if (-not $cand[0]) {
            # Sin carpeta registrada: la del icono y la del desinstalador
            $cand = @()
            $icono = (([string]$k.DisplayIcon) -replace ',\s*-?\d+\s*$', '').Trim().Trim([char]34)
            if ($icono -match '\.exe$') { $cand += Split-Path $icono }
            if (([string]$k.UninstallString) -match '^\x22?([A-Za-z]:\\[^\x22]+?\.exe)') { $cand += Split-Path $Matches[1] }
        }
        foreach ($c in $cand) {
            $c = ([string]$c).TrimEnd([char]92)
            if ($c -notmatch '^[A-Za-z]:\\.+' -or $vetadas -contains $c) { continue }
            if (($c + [char]92).StartsWith($env:SystemRoot + [char]92, 'OrdinalIgnoreCase') -or $c -match '\\(Package Cache|Common Files|InstallShield Installation Information)(\\|$)') { continue }
            $res += $c
        }
    }
    @($res | Select-Object -Unique)
}
function Abiertos($carpetas) {
    if (-not @($carpetas).Count) { return }
    foreach ($q in Get-Process) {
        if ($q.SessionId -ne $sesion -or $mios -contains $q.Id -or -not $q.Path) { continue }
        foreach ($c in $carpetas) { if ($q.Path.StartsWith($c + [char]92, 'OrdinalIgnoreCase')) { $q; break } }
    }
}
function Usan($carpetas) {
    # Procesos que tienen cargado algun archivo de estas carpetas
    foreach ($q in Get-Process) {
        if ($mios -contains $q.Id) { continue }
        foreach ($m in $q.Modules) {
            $hay = $false
            foreach ($c in $carpetas) { if (([string]$m.FileName).StartsWith($c + [char]92, 'OrdinalIgnoreCase')) { $hay = $true; break } }
            if ($hay) { $q; break }
        }
    }
}
# En estos programas se cierra tambien todo lo que use sus archivos. OBS: camara virtual y captura de juegos
$aFondo = @{ 'OBSProject.OBSStudio' = @((Join-Path $env:ProgramData 'obs-studio-hook')) }
function PorCerrar($carpetas, $id) {
    $lista = @(Abiertos $carpetas)
    if ($aFondo.ContainsKey([string]$id)) {
        # De cada programa que los usa, todos sus procesos. Nunca los de Windows ni los servicios
        $rutas = @(Usan (@($carpetas) + $aFondo[$id]) | ForEach-Object { $_.Path } | Where-Object { $_ -and -not $_.StartsWith($env:SystemRoot + [char]92, 'OrdinalIgnoreCase') } | Select-Object -Unique)
        $ya = @($lista | ForEach-Object { $_.Id })
        $lista += @(Get-Process | Where-Object { $_.Path -and $rutas -contains $_.Path -and $_.SessionId -eq $sesion -and $mios -notcontains $_.Id -and $ya -notcontains $_.Id })
    }
    $lista
}
'@
$guionBuscar = $guionComun + @'

$lineas = @(& $w upgrade --accept-source-agreements --disable-interactivity | ForEach-Object { [string]$_ })
$rc = $LASTEXITCODE
$n = -1
for ($i = 1; $i -lt $lineas.Count; $i++) { if ($lineas[$i] -match '^-{10,}\s*$') { $n = $i; break } }
if ($n -lt 0) {
    $lineas | Where-Object { $_ -match '[A-Za-z]{3}' } | ForEach-Object { Di $_ }
    if ($rc -eq 0 -or $rc -eq -1978335189 -or $rc -eq -1978335212) { Di ('@@APPS ' + (Empaquetar @())); exit 0 }
    exit 21
}
# Las columnas empiezan donde empieza cada titulo, este en el idioma que este
$col = @([regex]::Matches($lineas[$n - 1], '\S+') | ForEach-Object { $_.Index })
if ($col.Count -lt 4) { Di 'No se entiende la lista de winget'; exit 22 }
function Trozo($l, $i) {
    if ($l.Length -le $col[$i]) { return '' }
    $fin = if ($i + 1 -lt $col.Count) { [Math]::Min($l.Length, $col[$i + 1]) } else { $l.Length }
    $l.Substring($col[$i], $fin - $col[$i]).Trim()
}
$apps = @()
for ($i = $n + 1; $i -lt $lineas.Count; $i++) {
    $l = $lineas[$i]
    $id = Trozo $l 1; $nueva = Trozo $l 3
    # La primera linea que no es de la tabla la termina
    if (-not $id -or $id -match '\s' -or $nueva -notmatch '\d' -or $l[$col[1] - 1] -ne ' ') { break }
    $nombre = Trozo $l 0
    $procs = @(PorCerrar (Carpetas $nombre) $id | ForEach-Object { $_.ProcessName } | Select-Object -Unique)
    $apps += @{ id = $id; nombre = $nombre; actual = (Trozo $l 2); nueva = $nueva; procs = $procs }
    Di ($nombre + ': ' + (Trozo $l 2) + ' -> ' + $nueva + $(if ($procs.Count) { ' (abierto: ' + ($procs -join ', ') + ')' }))
}
if (-not $apps.Count) { Di 'No se entiende la lista de winget'; exit 22 }
Di ('@@APPS ' + (Empaquetar $apps))
exit 0
'@
$guionActualizar = $guionComun + @'

$datos = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('#DATOS#')) | ConvertFrom-Json
function Cerrar($carpetas, $id) {
    # Con ventana se pide que cierre, para que pueda preguntar si guardar. Sin ventana se termina
    $limite = (Get-Date).AddSeconds(30)
    for ($t = 0; $t -lt 30; $t++) {
        $con = @(PorCerrar $carpetas $id | Where-Object { $_.MainWindowHandle -ne 0 })
        if (-not $con.Count) { break }
        foreach ($q in $con) { [void]$q.CloseMainWindow() }
        if ((Get-Date) -gt $limite) { break }
        Start-Sleep -Seconds 1
    }
    if ($con.Count) { return $false }
    PorCerrar $carpetas $id | Stop-Process -Force
    Start-Sleep -Milliseconds 700
    return (@(PorCerrar $carpetas $id).Count -eq 0)
}
$bien = 0; $mal = @(); $consejos = @(); $sin = 0; $reinicio = $false; $k = 0
$total = @($datos.apps).Count
foreach ($a in $datos.apps) {
    if (Test-Path -LiteralPath $datos.parar) { $sin = $total - $k; break }
    Di ('@@PCT ' + [int](100 * $k / $total))
    $k++
    Di ('@@AHORA ' + $a.nombre + ' (' + $k + ' de ' + $total + ')')
    Di ''
    Di ('* ' + $a.nombre)
    $carpetas = @(Carpetas $a.nombre)
    $antes = @(PorCerrar $carpetas $a.id | ForEach-Object { $_.ProcessName } | Select-Object -Unique)
    if ($antes.Count) {
        Di ('Cerrando: ' + ($antes -join ', '))
        if (-not (Cerrar $carpetas $a.id)) { Di 'No se ha cerrado. Se deja sin actualizar.'; $mal += ($a.nombre + ' (sigue abierto)'); $consejos += 'Cierra los programas que se indican o reinicia, y repite.'; continue }
    }
    # Un id cortado por winget se busca por su comienzo; si hay dudas, winget no instala nada
    $quien = @('--id', $a.id, '--exact')
    if ($a.id.EndsWith([string][char]0x2026)) { $quien = @('--id', $a.id.TrimEnd([char]0x2026)) }
    $dicho = ''
    & $w upgrade $quien --silent --accept-source-agreements --accept-package-agreements --disable-interactivity |
        ForEach-Object { $dicho += ' ' + $_; $_ } | Where-Object { $_ -match '[A-Za-z]{3}' -and $_ -notmatch '[\u2580-\u259F%]' } | ForEach-Object { Di $_ }
    $rc = $LASTEXITCODE; $h = '{0:X8}' -f $rc
    # A veces winget pide reiniciar y aun asi devuelve 0
    $pide = $dicho -match 'Restart your PC|Reinici\S* (el|tu|su) (equipo|PC)'
    if ($rc -eq 0 -and $pide) { $bien++; $reinicio = $true; Di 'Hecho, falta reiniciar'; continue }
    if ($rc -eq 0) { $bien++; Di 'Hecho'; continue }
    if ($h -eq '8A150109' -or $rc -eq 3010) { $bien++; $reinicio = $true; Di 'Hecho, falta reiniciar'; continue }
    $motivo = switch ($h) {
        '8A150056' { 'no admite actualizarse como administrador, hazlo desde el propio programa' }
        '8A150101' { 'sigue abierto' }
        '8A150103' { 'sigue abierto' }
        '8A150111' { 'lo usa otro programa' }
        '8A15002B' { 'winget dice que la versión nueva no es para este equipo' }
        '8A15008E' { 'hay que desinstalarlo e instalar la versión nueva a mano' }
        '8A150102' { 'hay otra instalación en marcha' }
        '8A150105' { 'no queda espacio en el disco' }
        '8A150107' { 'no hay Internet' }
        '8A15010A' { 'hay que reiniciar antes' }
        '8A15010C' { 'cancelada' }
        '8A15010F' { 'lo bloquea tu organización' }
        default { 'error 0x' + $h }
    }
    if ($h -in '8A150101', '8A150103', '8A150111') {
        $quienes = @(Usan $carpetas | ForEach-Object { $_.ProcessName } | Select-Object -Unique)
        if ($quienes.Count) { $motivo = 'lo usa ' + ($quienes -join ', ') }
        $consejos += 'Cierra los programas que se indican o reinicia, y repite.'
    }
    elseif ($h -eq '8A15008E') { $consejos += 'Los que cambian de instalador hay que desinstalarlos e instalarlos de nuevo. Haz antes copia de su configuración.' }
    elseif ($h -eq '8A15002B') { $consejos += 'Si la versión nueva no es para este equipo, no tienes que hacer nada.' }
    elseif ($h -eq '8A150056') { $consejos += 'Los que no admiten administrador se actualizan desde el propio programa.' }
    elseif ($dicho -match 'exit code: (\d+)') { $motivo = 'su instalador ha fallado con el código ' + $Matches[1]; $consejos += 'Si falla un instalador, reinicia y repite. Si sigue igual, mira su registro en los detalles.' }
    else { $consejos += 'Mira en los detalles por qué han fallado.' }
    Di ('No se ha actualizado: ' + $motivo); $mal += ($a.nombre + ' (' + $motivo + ')')
}
Di ('@@RES ' + (Empaquetar @{ bien = $bien; mal = $mal; consejos = @($consejos | Select-Object -Unique); sin = $sin; total = $total; reinicio = $reinicio }))
exit 0
'@
$ps = "$sys\WindowsPowerShell\v1.0\powershell.exe"
function ArgsPs([string]$guion) { '-NoProfile -ExecutionPolicy Bypass -Command "' + $guion + '"' }
$ie = 'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
$pasos = @(
    @{ Id = 'disco';    Icono = 0xEDA2; Nombre = 'Revisar el disco'
       Info = "Busca errores en $env:SystemDrive sin reiniciar el equipo."
       Exe = "$sys\chkdsk.exe"; Args = "$env:SystemDrive /scan" }
    @{ Id = 'dism';     Icono = 0xE90F; Nombre = 'Reparar Windows'
       Info = 'Arregla los componentes dañados. Suele ser lo que más tarda.'
       Exe = "$sys\Dism.exe";   Args = '/Online /Cleanup-Image /RestoreHealth' }
    @{ Id = 'sfc';      Icono = 0xE8A5; Nombre = 'Comprobar los archivos del sistema'
       Info = 'Cambia los archivos dañados por copias en buen estado.'
       Exe = "$sys\sfc.exe";    Args = '/scannow' }
    @{ Id = 'limpieza'; Icono = 0xE74D; Nombre = 'Liberar espacio'
       Info = 'Borra componentes antiguos. Algunas actualizaciones ya no se podrán desinstalar.'
       Exe = "$sys\Dism.exe";   Args = '/Online /Cleanup-Image /StartComponentCleanup' }
    # Programas: winget escribe en UTF-8. Con permisos de administrador no pide permiso en cada programa
    @{ Id = 'appsver';  Icono = 0xE721; Nombre = 'Ver qué se puede actualizar'; Opcional = $true; Grupo = 'apps'; Utf8 = $true; Boton = 'Buscar'
       Info = 'Busca versiones nuevas de tus programas. No instala nada.'
       SinExe = 'Falta winget. Instala o actualiza "Instalador de aplicación" desde Microsoft Store.'
       Exe = "$env:LOCALAPPDATA\Microsoft\WindowsApps\winget.exe"; Args = 'upgrade --accept-source-agreements --disable-interactivity' }
    @{ Id = 'apps';     Icono = 0xE896; Nombre = 'Actualizar los programas'; Opcional = $true; Grupo = 'apps'; Utf8 = $true; Boton = 'Actualizar'
       Info = 'Te enseña la lista, cierra solo los programas que vaya a actualizar e instala las versiones nuevas. Las descargas suelen venir de la web oficial de cada fabricante.'
       Exe = $ps; Args = '' }
    # Red: cada opcion tiene su boton y se ejecuta sola
    @{ Id = 'conexion'; Icono = 0xE774; Nombre = 'Comprobar la conexión'; Opcional = $true; Boton = 'Comprobar'
       Info = 'Busca en qué punto falla. No cambia nada en el equipo.'
       Exe = $ps; Args = (ArgsPs $guionRed) }
    @{ Id = 'dns';      Icono = 0xE72C; Nombre = 'Vaciar la caché de DNS'; Opcional = $true; Boton = 'Vaciar'
       Info = 'Útil si alguna web no carga o ha cambiado de servidor. No corta la conexión.'
       Falla = 'No se ha podido vaciar'; Consejo = 'Mira los detalles de la caché de DNS.'
       Exe = "$sys\ipconfig.exe"; Args = '/flushdns' }
    # Delicadas: dentro del desplegable y con confirmacion
    @{ Id = 'arp';      Icono = 0xE72C; Nombre = 'Vaciar la caché ARP'; Opcional = $true; Delicada = $true; Boton = 'Vaciar'
       Info = 'Olvida los equipos de la red local. Se vuelve a rellenar sola.'
       Aviso = 'Puede haber un corte de unos segundos.'
       Falla = 'No se ha podido vaciar'; Consejo = 'Mira los detalles de la caché ARP.'
       Exe = "$sys\netsh.exe"; Args = 'interface ip delete arpcache' }
    @{ Id = 'renovar';  Icono = 0xE895; Nombre = 'Renovar la IP'; Opcional = $true; Delicada = $true; Boton = 'Renovar'
       Info = 'Pide otra vez la dirección al router. Corta la conexión un momento.'
       Aviso = 'Se cortará la conexión y, si el router no responde, te quedarás sin red.'
       Falla = 'Puede que no se haya renovado del todo'; Consejo = 'Pulsa Comprobar la conexión. Si tienes red, no hace falta nada más.'
       Exe = "$sys\cmd.exe"; Args = '/d /s /c "ipconfig /release & ipconfig /renew"' }
    @{ Id = 'servidores'; Icono = 0xE713; Nombre = 'Cambiar los servidores DNS'; Opcional = $true; Delicada = $true; Boton = 'Cambiar'
       Info = 'Elige cuáles usar. Automático deja los que dé el router.'
       Aviso = 'Se sustituirán los DNS actuales. En una red de empresa pueden dejar de funcionar los nombres internos y la VPN. Los DNS anteriores se guardarán en el registro.'
       Falla = 'No se han podido cambiar'; Consejo = 'Mira en los detalles si se han cambiado los DNS. Con Automático vuelves a los del router.'
       Exe = $ps; Args = '' }
    @{ Id = 'proxy';    Icono = 0xE711; Nombre = 'Quitar el proxy'; Opcional = $true; Delicada = $true; Boton = 'Quitar'
       Info = 'Útil si un programa dejó puesto un proxy que ya no existe.'
       Aviso = 'En un equipo de empresa puedes quedarte sin Internet. Los datos del proxy actual se guardarán en el registro. Después, cierra y abre el navegador.'
       Falla = 'No se ha podido quitar del todo'; Consejo = 'Revísalo en Configuración, Red e Internet, Proxy.'
       Exe = "$sys\cmd.exe"
       Args = "/d /s /c `"netsh winhttp show proxy & reg query `"$ie`" /v ProxyServer 2>nul & reg query `"$ie`" /v AutoConfigURL 2>nul & reg delete `"$ie`" /v AutoConfigURL /f >nul 2>&1 & netsh winhttp reset proxy && reg add `"$ie`" /v ProxyEnable /t REG_DWORD /d 0 /f`"" }
    @{ Id = 'firewall'; Icono = 0xE72E; Nombre = 'Restablecer el firewall'; Opcional = $true; Delicada = $true; Boton = 'Restablecer'
       Info = 'Deja el firewall de Windows como venía de fábrica.'
       Aviso = 'Se borrarán todas las reglas que hayáis creado tú o tus programas. Antes se guardará una copia junto al registro. Si la copia falla, no se toca nada.'
       Falla = 'No se ha podido restablecer'; Consejo = 'Mira los detalles del firewall.'
       Exe = "$sys\cmd.exe"; Args = '' }
    # Antes de restablecer se guarda ipconfig /all en el registro, por si habia una IP fija
    @{ Id = 'red';      Icono = 0xE777; Nombre = 'Restablecer la red'; Opcional = $true; Delicada = $true; Reinicio = $true; Boton = 'Restablecer'
       Info = 'Borra la IP fija y puede afectar a la VPN. Hay que reiniciar.'
       Aviso = 'Se borrarán la IP y los DNS puestos a mano, y alguna VPN puede necesitar reinstalarse. La configuración actual se guardará en el registro.'
       Falla = 'Puede que no se haya restablecido todo'; Consejo = 'Si la conexión sigue fallando después de reiniciar, mira los detalles de la red.'
       Exe = "$sys\cmd.exe"; Args = '/d /s /c "ipconfig /all & netsh winsock reset && netsh int ip reset"' }
    @{ Id = 'adaptadores'; Icono = 0xE74D; Nombre = 'Reinstalar los adaptadores de red'; Opcional = $true; Delicada = $true; Reinicio = $true; Boton = 'Reinstalar'
       Info = 'Último recurso. Quita todos los adaptadores y Windows los instala de nuevo al reiniciar.'
       Aviso = 'Te quedarás sin red hasta que reinicies. Se perderán la IP fija y los adaptadores virtuales (VPN, Hyper-V, VirtualBox...), y puede que tengas que volver a poner la clave del wifi. La configuración actual se guardará en el registro.'
       Falla = 'Puede que no se haya completado'; Consejo = 'Reinicia y pulsa Comprobar la conexión.'
       Exe = "$sys\cmd.exe"; Args = '/d /s /c "ipconfig /all & netcfg -d"' }
)
$principales = @($pasos | Where-Object { -not $_.Opcional })

# chkdsk y DISM escriben en la pagina de codigos OEM; SFC, en UTF-16
try { $oem = [Text.Encoding]::GetEncoding([int](Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Nls\CodePage').OEMCP) }
catch { $oem = [Text.Encoding]::GetEncoding(850) }

$S = @{ Activo = $false; Parar = $false; Cola = $null; Paso = $null; Proc = $null; Tarea = $null
        Dec = $null; Resto = ''; Salida = ''; DismMal = $false; Reiniciar = $false; Avisos = 0
        Total = 0; Hechos = 0; Inicio = $null; Consejos = @(); Notas = @()
        Encontradas = $null; Elegidas = $null; Resultado = $null
        Ficha = (Join-Path $env:TEMP "mantenimiento_parar_$PID.txt")
        Buf = (New-Object byte[] 8192); Log = $null }

# --- Registro: junto al script o, si no se puede escribir ahi, en TEMP ---
$S.Log = Join-Path ([IO.Path]::GetDirectoryName($env:SCRIPT_BAT)) 'mantenimiento.log'
try { [IO.File]::AppendAllText($S.Log, '') } catch { $S.Log = Join-Path $env:TEMP 'mantenimiento.log' }

# --- Ventana ---
$verde = '#107C10'; $rojo = '#C42B1C'; $ambar = '#9D5D00'; $gris = '#606060'; $azul = '#005FB8'

$bloques = @{ normal = ''; apps = ''; red = ''; delicada = '' }; $num = 0
foreach ($p in $pasos) {
    if ($p.Opcional) {
        $rotulo = $p.Nombre; $cursor = 'Arrow'
        $lista = ''
        if ($p.Id -eq 'servidores') {
            $lista = '<ComboBox x:Name="Lista_servidores" SelectedIndex="0" FontSize="13" Margin="0,6,0,2" HorizontalAlignment="Left" MinWidth="210" AutomationProperties.Name="Servidores DNS"><ComboBoxItem Content="Automático (los del router)"/><ComboBoxItem Content="Cloudflare (1.1.1.1)"/><ComboBoxItem Content="Google (8.8.8.8)"/></ComboBox>'
        }
        $mando = "<Button x:Name=`"Hacer_$($p.Id)`" Tag=`"$($p.Id)`" Grid.Column=`"2`" Style=`"{StaticResource BotonBase}`" Content=`"$($p.Boton)`" FontSize=`"13`" Padding=`"12,6`" MinWidth=`"94`" VerticalAlignment=`"Center`"/>"
        $grupo = if ($p.Grupo) { $p.Grupo } elseif ($p.Delicada) { 'delicada' } else { 'red' }
    } else {
        $num++; $rotulo = "$num. $($p.Nombre)"; $cursor = 'Hand'; $lista = ''; $grupo = 'normal'
        $mando = "<CheckBox x:Name=`"Check_$($p.Id)`" Grid.Column=`"2`" IsChecked=`"True`" VerticalAlignment=`"Center`" AutomationProperties.Name=`"$($p.Nombre)`"><CheckBox.LayoutTransform><ScaleTransform ScaleX=`"1.35`" ScaleY=`"1.35`"/></CheckBox.LayoutTransform></CheckBox>"
    }
    $bloques[$grupo] += @"
<Border x:Name="Tarjeta_$($p.Id)" Tag="$($p.Id)" Background="White" BorderBrush="#E1E1E1" BorderThickness="1" CornerRadius="8" Padding="14,11" Margin="0,0,0,8" Cursor="$cursor">
  <Grid>
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/>
    </Grid.ColumnDefinitions>
    <Border x:Name="Circulo_$($p.Id)" Width="40" Height="40" CornerRadius="20" Background="#E5F0FA" VerticalAlignment="Center">
      <TextBlock x:Name="Icono_$($p.Id)" FontFamily="Segoe MDL2 Assets" FontSize="18" Foreground="$azul" HorizontalAlignment="Center" VerticalAlignment="Center"/>
    </Border>
    <StackPanel Grid.Column="1" Margin="14,0,12,0" VerticalAlignment="Center">
      <TextBlock Text="$rotulo" FontSize="15" FontWeight="SemiBold" Foreground="#1B1B1B" TextWrapping="Wrap"/>
      <TextBlock Text="$($p.Info)" FontSize="12.5" Foreground="$gris" TextWrapping="Wrap" Margin="0,2,0,0"/>
      $lista
      <TextBlock x:Name="Estado_$($p.Id)" FontSize="12.5" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,3,0,0" Visibility="Collapsed"/>
      <Button x:Name="Ver_$($p.Id)" Tag="$($p.Id)" Style="{StaticResource BotonPrincipal}" Content="Ver detalles" FontSize="13" Padding="14,6" Margin="0,8,0,2" HorizontalAlignment="Left" Visibility="Collapsed"/>
    </StackPanel>
    $mando
  </Grid>
</Border>
"@
}

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Mantenimiento de Windows" Width="600" Height="700" MinWidth="520" MinHeight="560"
        WindowStartupLocation="CenterScreen" Background="#F3F3F3" FontFamily="Segoe UI" UseLayoutRounding="True">
  <Window.Resources>
    <Style x:Key="BotonBase" TargetType="Button">
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Padding" Value="18,9"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Background" Value="White"/>
      <Setter Property="BorderBrush" Value="#C8C8C8"/>
      <Setter Property="Foreground" Value="#1B1B1B"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Fondo" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Fondo" Property="Opacity" Value="0.85"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="Fondo" Property="Opacity" Value="0.5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="BotonPrincipal" TargetType="Button" BasedOn="{StaticResource BotonBase}">
      <Setter Property="Background" Value="$azul"/>
      <Setter Property="BorderBrush" Value="$azul"/>
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
    </Style>
  </Window.Resources>
  <Grid Margin="22,18,22,18">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <StackPanel Margin="0,0,0,14">
      <TextBlock x:Name="Titulo" Text="Pon a punto tu equipo" FontSize="24" FontWeight="SemiBold" Foreground="#1B1B1B" TextWrapping="Wrap"/>
      <TextBlock x:Name="Subtitulo" FontSize="13.5" Foreground="$gris" TextWrapping="Wrap" Margin="0,4,0,0"/>
    </StackPanel>
    <ScrollViewer x:Name="VistaPasos" Grid.Row="1" VerticalScrollBarVisibility="Auto">
      <StackPanel Margin="0,0,6,0">
        $($bloques.normal)
        <TextBlock Text="Programas" FontSize="15" FontWeight="SemiBold" Foreground="#1B1B1B" Margin="2,12,0,8"/>
        $($bloques.apps)
        <TextBlock Text="Problemas de conexión" FontSize="15" FontWeight="SemiBold" Foreground="#1B1B1B" Margin="2,12,0,8"/>
        $($bloques.red)
        <Button x:Name="Delicadas" Style="{StaticResource BotonBase}" Content="Mostrar opciones delicadas" FontSize="13" Padding="14,7" Margin="0,2,0,10" HorizontalAlignment="Left"/>
        <StackPanel x:Name="PanelDelicadas" Visibility="Collapsed">
          <Border Background="#FFF4CE" BorderBrush="#E5C365" BorderThickness="1" CornerRadius="8" Padding="14,11" Margin="0,0,0,8">
            <StackPanel>
              <TextBlock Text="Cuidado: son opciones delicadas" FontSize="14" FontWeight="SemiBold" Foreground="#5C3B00"/>
              <TextBlock Text="Pueden dejarte sin conexión o borrar configuración. Úsalas solo si lo anterior no lo ha arreglado, y nunca si estás conectado en remoto. En un equipo de empresa, consulta antes con informática." FontSize="12.5" Foreground="#5C3B00" TextWrapping="Wrap" Margin="0,3,0,0"/>
            </StackPanel>
          </Border>
          $($bloques.delicada)
        </StackPanel>
      </StackPanel>
    </ScrollViewer>
    <TextBox x:Name="Texto" Grid.Row="1" Visibility="Collapsed" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"
             FontFamily="Consolas" FontSize="12.5" Background="White" BorderBrush="#E1E1E1" Padding="8"/>
    <ProgressBar x:Name="Barra" Grid.Row="2" Height="8" Margin="0,12,0,0" Minimum="0" Maximum="100" Foreground="$azul" Background="#E1E1E1" BorderThickness="0" Visibility="Hidden"/>
    <DockPanel Grid.Row="3" Margin="0,14,0,0" LastChildFill="False">
      <Button x:Name="Iniciar" DockPanel.Dock="Left" Style="{StaticResource BotonPrincipal}" Content="Empezar" MinWidth="130" IsDefault="True"/>
      <Button x:Name="Parar" DockPanel.Dock="Left" Style="{StaticResource BotonBase}" Content="Parar tras este paso" Visibility="Collapsed"/>
      <Button x:Name="AbrirLog" DockPanel.Dock="Right" Style="{StaticResource BotonBase}" Content="Abrir registro" Margin="8,0,0,0" Visibility="Collapsed"/>
      <Button x:Name="Detalles" DockPanel.Dock="Right" Style="{StaticResource BotonBase}" Content="Ver detalles"/>
    </DockPanel>
  </Grid>
</Window>
"@

$form = [Windows.Markup.XamlReader]::Parse($xaml)
$titulo = $form.FindName('Titulo');  $subtitulo = $form.FindName('Subtitulo')
$vista  = $form.FindName('VistaPasos'); $texto = $form.FindName('Texto'); $barra = $form.FindName('Barra')
$bIniciar = $form.FindName('Iniciar'); $bParar = $form.FindName('Parar')
$bDetalles = $form.FindName('Detalles'); $bLog = $form.FindName('AbrirLog')
foreach ($p in $pasos) {
    if ($p.Opcional) { $p.Hacer = $form.FindName("Hacer_$($p.Id)") } else { $p.Check = $form.FindName("Check_$($p.Id)") }
    $p.Estado = $form.FindName("Estado_$($p.Id)")
    $p.Circulo = $form.FindName("Circulo_$($p.Id)"); $p.Dibujo = $form.FindName("Icono_$($p.Id)")
    $p.Tarjeta = $form.FindName("Tarjeta_$($p.Id)"); $p.Ver = $form.FindName("Ver_$($p.Id)"); $p.Pos = 0
    $p.Dibujo.Text = [string][char]$p.Icono
}
$panelDelicadas = $form.FindName('PanelDelicadas'); $bDelicadas = $form.FindName('Delicadas')
$subtitulo.Text = 'Lo recomendado es dejar marcados los pasos del 1 al 4: se hacen en ese orden. Puede tardar bastante, pero puedes seguir usando el equipo.'

$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(100)

# --- Funciones ---
function Escribir([string]$t) {
    $texto.AppendText("$t`r`n"); $texto.ScrollToEnd()
    try { [IO.File]::AppendAllText($S.Log, "$t`r`n") } catch { }
}
function Estado($p, [string]$t, $color, [int]$icono = 0) {
    # Sin icono, la tarjeta conserva el suyo; con icono, el circulo pasa al color del resultado
    $p.Estado.Text = $t; $p.Estado.Foreground = $color
    $p.Ver.Visibility = 'Collapsed'
    $p.Estado.Visibility = if ($t) { 'Visible' } else { 'Collapsed' }
    if ($icono) {
        $p.Dibujo.Text = [string][char]$icono; $p.Dibujo.Foreground = 'White'; $p.Circulo.Background = $color
    } else {
        $p.Dibujo.Text = [string][char]$p.Icono; $p.Dibujo.Foreground = $azul; $p.Circulo.Background = '#E5F0FA'
    }
}
$bien = 0xE73E; $mal = 0xE711; $ojo = 0xE7BA; $salto = 0xE738   # tic, aspa, aviso, guion

function Avance([int]$v) { $barra.Value = [Math]::Min(100, 100 * ($S.Hechos + $v / 100) / $S.Total) }
function Tiempo {
    $t = [DateTime]::Now - $S.Inicio
    $subtitulo.Text = "Paso $($S.Hechos + 1) de $($S.Total). Lleva $([Math]::Floor($t.TotalMinutes)) min $($t.Seconds) s. Es normal que a ratos parezca parado."
}

function Procesar([string]$t) {
    # Las lineas con porcentaje mueven la barra; el resto va a los detalles y al registro
    $partes = ($S.Resto + $t) -split "[\r\n]+"
    $S.Resto = $partes[-1]
    foreach ($linea in $partes) {
        if ($linea.TrimStart([char]0xFEFF).StartsWith('@@')) { continue }
        if ($S.Paso.Utf8) { continue }   # sus porcentajes son de cada descarga, no del total
        $m = [regex]::Matches($linea, '(\d{1,3})(?:[.,]\d+)?\s?%(?!\d)')
        if ($m.Count) {
            $v = [Math]::Min(100, [int]$m[$m.Count - 1].Groups[1].Value)
            Avance $v
            Estado $S.Paso "En marcha: $v %" $azul
        }
    }
    for ($i = 0; $i -lt $partes.Count - 1; $i++) { Volcar $partes[$i] }
}
function Desempaquetar([string]$b64) { [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($b64)) | ConvertFrom-Json }
function Volcar([string]$linea) {
    $linea = $linea.TrimStart([char]0xFEFF)
    # Avisos internos de los guiones de programas: no van al registro
    if ($linea -match '^@@(\w+) (.*)$') {
        $que = $Matches[1]; $valor = $Matches[2].Trim()
        if     ($que -eq 'APPS')  { $S.Encontradas = @(Desempaquetar $valor | ForEach-Object { $_ }) }
        elseif ($que -eq 'RES')   { $S.Resultado = Desempaquetar $valor }
        elseif ($que -eq 'PCT')   { Avance ([int]$valor) }
        elseif ($que -eq 'AHORA') { Estado $S.Paso "Actualizando $valor" $azul }
        return
    }
    # Animaciones y barras de winget
    if ($S.Paso.Utf8 -and ($linea -match '^[\s\\|/\-]{1,12}$' -or $linea -match '[\u2580-\u259F]')) { return }
    if ($linea.Trim() -and $linea -notmatch '\d\s?%(?!\d)') {
        $S.Salida += " $linea"
        Escribir $linea.TrimEnd()
    }
}

function Siguiente {
    while ($true) {
        if ($S.Cola.Count -eq 0) { Terminar; return }
        $p = $S.Cola.Dequeue()
        if ($S.Parar) { Estado $p 'No se ha hecho' $gris $salto; continue }
        if ($p.Id -eq 'limpieza' -and $S.DismMal) {
            Estado $p 'No se ha hecho porque no ha terminado la reparación de Windows' $gris $salto
            Escribir "`r`n--- $($p.Nombre): omitido porque DISM ha fallado ---"
            $S.Hechos++
            continue
        }
        $S.Paso = $p; $S.Dec = $null; $S.Resto = ''; $S.Salida = ''
        $titulo.Text = "$($p.Nombre)..."
        Estado $p 'En marcha...' $azul
        $p.Tarjeta.BorderBrush = $azul
        $p.Tarjeta.BringIntoView()
        Avance 0; Tiempo
        $p.Pos = $texto.Text.Length
        Escribir "`r`n--- $($p.Nombre) ---"
        Preparar $p
        if ($p.Exe -ne $ps) { Escribir "> $([IO.Path]::GetFileName($p.Exe)) $($p.Args)" }
        try {
            $i = New-Object Diagnostics.ProcessStartInfo($p.Exe, $p.Args)
            $i.UseShellExecute = $false; $i.CreateNoWindow = $true; $i.RedirectStandardOutput = $true
            $S.Proc = [Diagnostics.Process]::Start($i)
            $S.Tarea = $S.Proc.StandardOutput.BaseStream.ReadAsync($S.Buf, 0, $S.Buf.Length)
            $timer.Start()
            return
        } catch {
            Escribir "No se ha podido ejecutar: $($_.Exception.Message)"
            Problema $p 'No se ha podido ejecutar' $rojo $mal $(if ($p.SinExe) { $p.SinExe } else { 'Mira los detalles para ver por qué no ha arrancado algún paso.' })
            if ($p.Id -eq 'dism') { $S.DismMal = $true }
            $p.Tarjeta.BorderBrush = '#E1E1E1'
            $S.Hechos++
        }
    }
}

function Preparar($p) {
    # Ordenes que dependen del momento o de lo elegido en la ventana
    if ($p.Id -eq 'firewall') {
        $copia = Join-Path ([IO.Path]::GetDirectoryName($S.Log)) "firewall_$(Get-Date -Format 'yyyyMMdd_HHmmss').wfw"
        $p.Args = "/d /s /c `"netsh advfirewall export `"$copia`" && netsh advfirewall reset`""
        Escribir "Copia de las reglas: $copia"
    }
    if ($p.Id -eq 'apps') {
        $S.Encontradas = $null; $S.Resultado = $null
        if ($S.Elegidas) {
            $json = ConvertTo-Json -InputObject @{ apps = @($S.Elegidas | ForEach-Object { @{ id = $_.id; nombre = $_.nombre } }); parar = $S.Ficha } -Compress -Depth 5
            $p.Args = ArgsPs ($guionActualizar.Replace('#DATOS#', [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($json))))
        } else {
            Estado $p 'Buscando versiones nuevas...' $azul
            $p.Args = ArgsPs $guionBuscar
        }
    }
    if ($p.Id -eq 'servidores') {
        $v4 = ''; $v6 = ''
        switch ([int]$form.FindName('Lista_servidores').SelectedIndex) {
            1 { $v4 = "'1.1.1.1','1.0.0.1'"; $v6 = "'2606:4700:4700::1111','2606:4700:4700::1001'" }
            2 { $v4 = "'8.8.8.8','8.8.4.4'"; $v6 = "'2001:4860:4860::8888','2001:4860:4860::8844'" }
        }
        $p.Args = ArgsPs ($guionDns.Replace('#V4#', $v4).Replace('#V6#', $v6))
    }
}

function Problema($p, [string]$t, $color, [int]$icono, [string]$consejo) {
    Estado $p $t $color $icono
    $p.Ver.Visibility = 'Visible'
    $S.Avisos++; $S.Consejos += $consejo
    Escribir $consejo
}

function Evaluar($p, [int]$rc) {
    $txt = $S.Salida -replace '\s+', ' '
    Escribir "Código de salida: $rc"
    if ($p.Id -eq 'sfc') {
        # El codigo de salida de SFC no es fiable: se mira su mensaje (espanol o ingles)
        if     ($txt -match 'no (ha )?(encontr|detect)\S* .{0,20}infracci|did not find any integrity') { Estado $p 'Todo bien' $verde $bien }
        elseif ($txt -match 'pendiente.{0,60}reinici|repair pending') {
            Problema $p 'Windows tiene una reparación pendiente' $ambar $ojo 'Reinicia el equipo y vuelve a comprobar los archivos del sistema.' }
        elseif ($txt -match 'no pudo|no puede|unable to fix|could not') {
            Problema $p 'Hay archivos que no se han podido reparar' $rojo $mal 'Reinicia el equipo y vuelve a comprobar los archivos del sistema.' }
        elseif ($txt -match 'repar. correctamente|successfully repaired') { Estado $p 'Había archivos dañados y se han reparado' $verde $bien }
        else {
            # Mensaje no reconocido: se ensena tal cual en la tarjeta
            $msj = $txt.Trim()
            if ($msj.Length -gt 220) { $msj = '...' + $msj.Substring($msj.Length - 220) }
            if (-not $msj) { $msj = "SFC no ha devuelto ningún mensaje (código $rc)" }
            Problema $p "Windows dice: $msj" $ambar $ojo 'Lee el mensaje de la comprobación de archivos.'
        }
    }
    elseif ($p.Id -eq 'conexion') {
        switch ($rc) {
            0  { Estado $p 'La conexión funciona bien' $verde $bien }
            10 { Problema $p 'No hay ningún adaptador conectado' $rojo $mal 'Conecta el cable o el wifi y comprueba que no está el modo avión.' }
            11 { Problema $p 'El router no te ha dado una IP' $rojo $mal 'Reinicia el router. Si sigue igual, prueba Renovar la IP en las opciones delicadas.' }
            12 { Problema $p 'No se llega ni al router' $rojo $mal 'Revisa el cable, el wifi y el router antes de tocar Windows.' }
            13 { Problema $p 'El router responde, pero no hay Internet' $rojo $mal 'Lo más probable es que el fallo sea del router o de tu operador. Reinicia el router.' }
            14 { Problema $p 'Hay Internet, pero falla el DNS' $ambar $ojo 'Prueba Vaciar la caché de DNS. Si sigue igual, cambia los servidores DNS en las opciones delicadas.' }
            15 { Estado $p 'Funciona, y hay un proxy configurado' $verde $bien; $S.Notas += 'Si el proxy no te suena, míralo en los detalles. En un equipo de empresa es normal.' }
            16 { Problema $p 'Hay Internet, pero las webs no abren' $ambar $ojo 'Puede ser un proxy, un antivirus o un wifi que pide iniciar sesión. Mira los detalles.' }
            default { Problema $p "No se ha podido comprobar (código $rc)" $ambar $ojo 'Mira los detalles de la conexión.' }
        }
    }
    elseif ($p.Id -eq 'apps') {
        if ($rc -eq 20) { Problema $p 'Falta winget' $ambar $ojo 'Instala o actualiza "Instalador de aplicación" desde Microsoft Store.' }
        elseif ($S.Elegidas) {
            $res = $S.Resultado
            if (-not $res) { Problema $p "Se ha cortado a medias (código $rc)" $rojo $mal 'Mira en los detalles por qué programa iba.'; return }
            if ($res.reinicio) { $S.Reiniciar = $true }
            $fallos = @($res.mal | Where-Object { $_ })
            if ($fallos.Count) {
                Problema $p "Actualizados $($res.bien) de $($res.total). Sin actualizar: $($fallos -join ', ')" $ambar $ojo (@($res.consejos) -join ' ')
                Escribir "Sin actualizar: $($fallos -join ', ')"
            }
            elseif ($res.sin) { Estado $p "Actualizados $($res.bien) de $($res.total). El resto no se ha tocado" $gris $salto }
            else { Estado $p "Programas actualizados: $($res.bien)" $verde $bien }
            $p.Ver.Visibility = 'Visible'
        }
        elseif ($rc -ne 0 -or $null -eq $S.Encontradas) { Problema $p "No se ha podido buscar (código $rc)" $ambar $ojo 'Comprueba que tienes Internet y mira los detalles.' }
        elseif (-not $S.Encontradas.Count) { Estado $p 'Todo está al día' $verde $bien }
        else { Estado $p "Actualizaciones disponibles: $($S.Encontradas.Count)" $azul; $S.Notas += 'Todavía no se ha actualizado nada.' }
    }
    elseif ($p.Grupo -eq 'apps') {
        if ($rc -in -1978335189, -1978335212) { Estado $p 'Todo está al día' $verde $bien }
        elseif ($p.Id -eq 'appsver' -and $rc -eq 0) {
            if ($txt -match '(\d+) (actualizaci\S+ disponible|upgrades? available)') {
                Estado $p "Actualizaciones disponibles: $($Matches[1])" $azul
                $S.Notas += 'Mira la lista en los detalles y, si estás de acuerdo, pulsa Actualizar.'
            } else { Estado $p 'Búsqueda terminada' $verde $bien; $S.Notas += 'Mira el resultado en los detalles.' }
            $p.Ver.Visibility = 'Visible'
        }
        elseif ($p.Id -eq 'appsver') { Problema $p "No se ha podido buscar (código $rc)" $ambar $ojo 'Comprueba que tienes Internet y mira los detalles.' }
    }
    elseif ($p.Opcional) {
        # netsh puede devolver error por una sola clave protegida aunque el resto se restablezca
        if ($p.Reinicio) { $S.Reiniciar = $true }
        if ($rc -ne 0) { Problema $p $p.Falla $ambar $ojo $p.Consejo }
        elseif ($p.Reinicio) { Estado $p 'Hecho. Falta reiniciar' $verde $bien }
        else { Estado $p 'Hecho' $verde $bien }
    }
    elseif ($rc -eq 0) { Estado $p 'Todo bien' $verde $bien }
    elseif ($rc -eq 3010) { Estado $p 'Hecho. Falta reiniciar' $verde $bien; $S.Reiniciar = $true }
    elseif ($rc -eq -2146498554) {
        # 0x800f0806: Windows tiene operaciones pendientes
        if ($p.Id -eq 'dism') { $S.DismMal = $true }
        Problema $p 'Falta reiniciar para poder hacerlo' $ambar $ojo 'Usa Reiniciar (no Apagar) y repite los pasos que han quedado pendientes.'
    }
    elseif ($p.Id -eq 'disco') {
        Problema $p "El disco necesita atención (código $rc)" $ambar $ojo "Mira los detalles. Si hay errores en el disco, ejecuta como administrador: chkdsk $env:SystemDrive /spotfix"
    }
    elseif ($p.Id -eq 'dism') {
        $S.DismMal = $true
        Problema $p "No se ha podido reparar (código $rc)" $rojo $mal 'Comprueba que tienes Internet y vuelve a intentar Reparar Windows.'
        Escribir "Detalle en $env:SystemRoot\Logs\DISM\dism.log"
    }
    else {
        Problema $p "No se ha podido limpiar (código $rc)" $rojo $mal 'Reinicia el equipo y vuelve a intentar Liberar espacio.'
        Escribir "Detalle en $env:SystemRoot\Logs\DISM\dism.log"
    }
}

function Bloquear([bool]$si) {
    foreach ($p in $pasos) { if ($p.Opcional) { $p.Hacer.IsEnabled = -not $si } else { $p.Check.IsEnabled = -not $si } }
}
function Resaltar([bool]$si) {
    # Con avisos, el boton azul de abajo pasa a ser Ver detalles
    $bDetalles.Style = $form.FindResource($(if ($si) { 'BotonPrincipal' } else { 'BotonBase' }))
    $bIniciar.Style  = $form.FindResource($(if ($si) { 'BotonBase' } else { 'BotonPrincipal' }))
}
function VerDetalles([bool]$ver, [int]$pos = -1) {
    $texto.Visibility = if ($ver) { 'Visible' } else { 'Collapsed' }
    $vista.Visibility = if ($ver) { 'Collapsed' } else { 'Visible' }
    $bLog.Visibility = if ($ver) { 'Visible' } else { 'Collapsed' }
    $bDetalles.Content = if ($ver) { 'Volver' } else { 'Ver detalles' }
    if ($ver -and $pos -ge 0) {
        # Ir directamente a la salida de ese paso
        $texto.UpdateLayout()
        $n = $texto.GetLineIndexFromCharacterIndex($pos)
        if ($n -ge 0) { $texto.ScrollToEnd(); $texto.ScrollToLine($n) }
    }
}

function Terminar {
    $S.Activo = $false; $S.Paso = $null
    $bIniciar.Visibility = 'Visible'; $bParar.Visibility = 'Collapsed'
    Bloquear $false
    $frases = @(@($S.Consejos) + @($S.Notas) | Select-Object -Unique)
    if ($S.Parar) { $titulo.Text = 'Detenido' }
    elseif ($S.Avisos) { $titulo.Text = 'Terminado, pero hay algo que revisar' }
    else { $titulo.Text = 'Todo listo' }
    if (-not $S.Parar) { $barra.Value = 100 }
    if ($S.Avisos) { Resaltar $true }
    if ($S.Reiniciar) { $frases += 'Reinicia el equipo para terminar.' }
    if ($frases.Count -eq 0) {
        $frases = if ($S.Parar) { @('Los pasos que faltaban no se han hecho.') } else { @('No hace falta que hagas nada más.') }
    }
    $subtitulo.Text = $frases -join ' '
    Escribir "`r`n$($titulo.Text). $($subtitulo.Text)"

    # Tras buscar, se ensena la lista y, si se acepta, se vuelve a lanzar el paso para actualizar
    $S.Elegidas = $null
    $lista = @($S.Encontradas | Where-Object { $_ }); $S.Encontradas = $null
    if ($lista.Count) {
        $elegidas = @(ElegirApps $lista)
        if ($elegidas.Count) {
            $S.Elegidas = $elegidas
            Remove-Item -LiteralPath $S.Ficha -Force -ErrorAction SilentlyContinue
            Empezar @($pasos | Where-Object { $_.Id -eq 'apps' })
        }
    }
}

function ElegirApps($lista) {
    $filas = ''; $i = 0
    foreach ($a in $lista) {
        $nom = [Security.SecurityElement]::Escape($a.nombre)
        $ver = [Security.SecurityElement]::Escape("$($a.actual) → $($a.nueva)")
        $abre = ''
        if (@($a.procs).Count) {
            $abre = "<TextBlock FontSize=`"12.5`" FontWeight=`"SemiBold`" Foreground=`"$ambar`" TextWrapping=`"Wrap`">Se cerrará: $([Security.SecurityElement]::Escape(@($a.procs) -join ', '))</TextBlock>"
        }
        $filas += "<CheckBox x:Name=`"App_$i`" IsChecked=`"True`" Margin=`"0,0,0,10`"><StackPanel Margin=`"6,0,0,0`"><TextBlock FontSize=`"13.5`" FontWeight=`"SemiBold`" TextWrapping=`"Wrap`">$nom</TextBlock><TextBlock FontSize=`"12.5`" Foreground=`"$gris`" TextWrapping=`"Wrap`">$ver</TextBlock>$abre</StackPanel></CheckBox>"
        $i++
    }
    $dlg = [Windows.Markup.XamlReader]::Parse(@"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Actualizar los programas" Width="500" Height="600" MinWidth="420" MinHeight="460" WindowStartupLocation="CenterOwner"
        ShowInTaskbar="False" Background="#F3F3F3" FontFamily="Segoe UI" UseLayoutRounding="True">
  <Grid Margin="20,16,20,16">
    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
    <Border Background="#FFF4CE" BorderBrush="#E5C365" BorderThickness="1" CornerRadius="8" Padding="14,11" Margin="0,0,0,12">
      <StackPanel>
        <TextBlock Text="Guarda todo tu trabajo antes de seguir" FontSize="16" FontWeight="SemiBold" Foreground="#5C3B00" TextWrapping="Wrap"/>
        <TextBlock Text="Cada programa marcado se cerrará justo antes de actualizarse. Con OBS se cierran también los que usen sus archivos. Si alguno pregunta si quieres guardar, tienes 30 segundos para responder; si no se cierra, se queda sin actualizar." FontSize="12.5" Foreground="#5C3B00" TextWrapping="Wrap" Margin="0,3,0,0"/>
      </StackPanel>
    </Border>
    <Border Grid.Row="1" Background="White" BorderBrush="#E1E1E1" BorderThickness="1" CornerRadius="8" Padding="14,12,6,4">
      <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel>$filas</StackPanel></ScrollViewer>
    </Border>
    <StackPanel Grid.Row="2" Margin="0,12,0,14">
      <TextBlock Text="Las descargas las hace winget, de Microsoft, normalmente desde la web oficial o el GitHub de cada fabricante. Antes de instalar, comprueba que el archivo es el esperado." FontSize="12.5" Foreground="$gris" TextWrapping="Wrap" Margin="0,0,0,6"/>
      <TextBlock Text="Al continuar aceptas las licencias de estos programas sin que se muestren." FontSize="12.5" Foreground="$gris" TextWrapping="Wrap" Margin="0,0,0,10"/>
      <CheckBox x:Name="Guardado" FontSize="14" FontWeight="SemiBold" IsChecked="False" Content="He guardado mi trabajo"/>
    </StackPanel>
    <DockPanel Grid.Row="3" LastChildFill="False">
      <Button x:Name="Continuar" DockPanel.Dock="Left" Content="Continuar" MinWidth="120" IsEnabled="False"/>
      <Button x:Name="Cancelar" DockPanel.Dock="Right" Content="Cancelar" MinWidth="100" IsCancel="True"/>
    </DockPanel>
  </Grid>
</Window>
"@)
    $dlg.Owner = $form
    $bSeguir = $dlg.FindName('Continuar'); $cGuardado = $dlg.FindName('Guardado')
    $bSeguir.Style = $form.FindResource('BotonPrincipal'); $dlg.FindName('Cancelar').Style = $form.FindResource('BotonBase')
    $S.Seguir = $false
    $cGuardado.Add_Click({ $bSeguir.IsEnabled = [bool]$cGuardado.IsChecked })
    $bSeguir.Add_Click({ $S.Seguir = $true; $dlg.Close() })
    [void]$dlg.ShowDialog()
    if (-not $S.Seguir) { return }
    for ($i = 0; $i -lt $lista.Count; $i++) { if ($dlg.FindName("App_$i").IsChecked) { $lista[$i] } }
}

# --- Eventos ---
$timer.Add_Tick({
    $timer.Stop()
    try {
        Tiempo
        while ($S.Tarea.IsCompleted) {
            $n = $S.Tarea.Result
            if ($n -eq 0) {
                $S.Proc.WaitForExit()
                $rc = $S.Proc.ExitCode; $S.Proc.Dispose(); $S.Proc = $null
                Volcar $S.Resto
                $S.Paso.Tarjeta.BorderBrush = '#E1E1E1'
                Evaluar $S.Paso $rc
                $S.Hechos++
                Siguiente
                return
            }
            if (-not $S.Dec) {
                $utf16 = [Array]::IndexOf($S.Buf, [byte]0, 0, $n) -ge 0
                $S.Dec = if ($S.Paso.Utf8) { [Text.Encoding]::UTF8.GetDecoder() } elseif ($utf16) { [Text.Encoding]::Unicode.GetDecoder() } else { $oem.GetDecoder() }
            }
            $car = New-Object char[] ($n + 2)
            $k = $S.Dec.GetChars($S.Buf, 0, $n, $car, 0)
            Procesar (New-Object string($car, 0, $k))
            $S.Tarea = $S.Proc.StandardOutput.BaseStream.ReadAsync($S.Buf, 0, $S.Buf.Length)
        }
        $timer.Start()
    } catch {
        Escribir "Error interno: $($_.Exception.Message)"
        if ($S.Paso) { Estado $S.Paso 'Error interno' $rojo $mal }
        $S.Parar = $true; $S.Consejos += 'Ha fallado el propio programa. Mira los detalles.'
        Terminar
    }
})

# Se puede pulsar en cualquier parte de la tarjeta para marcarla
foreach ($p in $principales) {
    $p.Tarjeta.Add_MouseLeftButtonUp({
        param($o, $e)
        if (-not $S.Activo) { $c = $form.FindName("Check_$($o.Tag)"); $c.IsChecked = -not $c.IsChecked }
    })
}

function Empezar($elegidos) {
    $S.Cola = New-Object Collections.Queue
    Bloquear $true
    foreach ($p in $elegidos) { $S.Cola.Enqueue($p); Estado $p 'En espera' $gris }
    $S.Activo = $true; $S.Parar = $false; $S.DismMal = $false; $S.Reiniciar = $false; $S.Avisos = 0
    $S.Total = @($elegidos).Count; $S.Hechos = 0; $S.Inicio = [DateTime]::Now; $S.Consejos = @(); $S.Notas = @()
    $barra.Visibility = 'Visible'
    $bIniciar.Visibility = 'Collapsed'
    $bParar.Visibility = if ($S.Total -gt 1 -or $S.Elegidas) { 'Visible' } else { 'Collapsed' }
    $bParar.IsEnabled = $true; $bParar.Content = if ($S.Elegidas) { 'Parar tras este programa' } else { 'Parar tras este paso' }
    Resaltar $false
    Escribir "`r`n==== $(Get-Date -Format 'dd/MM/yyyy HH:mm:ss') - $env:COMPUTERNAME ===="
    Siguiente
}

$bIniciar.Add_Click({
    $elegidos = @($principales | Where-Object { $_.Check.IsChecked })
    if ($elegidos.Count -eq 0) {
        [void][Windows.MessageBox]::Show('Marca al menos una tarea para empezar.', $form.Title, 'OK', 'Information'); return
    }
    foreach ($p in $principales) { Estado $p '' $gris }
    Empezar $elegidos
})
foreach ($p in ($pasos | Where-Object { $_.Opcional })) {
    $p.Hacer.Add_Click({
        param($o, $e)
        if ($S.Activo) { return }
        $q = $pasos | Where-Object { $_.Id -eq $o.Tag }
        if ($q.Aviso) {
            $cabeza = if ($q.Delicada) { "Opción delicada: $($q.Nombre)" } else { $q.Nombre }
            $remoto = if ($q.Delicada) { "`n`nNo sigas si estás conectado en remoto." } else { '' }
            $r = [Windows.MessageBox]::Show("$cabeza`n`n$($q.Aviso)$remoto`n`n¿Quieres continuar?", $form.Title, 'YesNo', 'Warning', 'No')
            if ("$r" -ne 'Yes') { return }
        }
        Empezar @($q)
    })
}
$bDelicadas.Add_Click({
    $ver = "$($panelDelicadas.Visibility)" -ne 'Visible'
    $panelDelicadas.Visibility = if ($ver) { 'Visible' } else { 'Collapsed' }
    $bDelicadas.Content = if ($ver) { 'Ocultar opciones delicadas' } else { 'Mostrar opciones delicadas' }
    if ($ver) { $panelDelicadas.UpdateLayout(); $bDelicadas.BringIntoView() }
})
$bParar.Add_Click({
    $S.Parar = $true; $bParar.IsEnabled = $false; $bParar.Content = 'Terminando...'
    # El guion que actualiza mira si existe este archivo antes de cada programa
    if ($S.Elegidas) { try { [IO.File]::WriteAllText($S.Ficha, '') } catch { } }
})
$bDetalles.Add_Click({ VerDetalles ("$($texto.Visibility)" -ne 'Visible') })
foreach ($p in $pasos) {
    $p.Ver.Add_Click({
        param($o, $e)
        $q = $pasos | Where-Object { $_.Id -eq $o.Tag }
        VerDetalles $true $q.Pos
    })
}
$bLog.Add_Click({ Start-Process notepad.exe -ArgumentList "`"$($S.Log)`"" })

$form.Add_Closing({
    param($o, $e)
    if ($S.Activo) {
        $r = [Windows.MessageBox]::Show("Todavía hay una tarea en marcha y puede quedar a medias.`n`n¿Quieres cerrar de todas formas?", $form.Title, 'YesNo', 'Warning', 'No')
        if ("$r" -ne 'Yes') { $e.Cancel = $true }
    }
})

[void]$form.ShowDialog()
