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
)

# chkdsk y DISM escriben en la pagina de codigos OEM; SFC, en UTF-16
try { $oem = [Text.Encoding]::GetEncoding([int](Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Nls\CodePage').OEMCP) }
catch { $oem = [Text.Encoding]::GetEncoding(850) }

$S = @{ Activo = $false; Parar = $false; Cola = $null; Paso = $null; Proc = $null; Tarea = $null
        Dec = $null; Resto = ''; Salida = ''; DismMal = $false; Reiniciar = $false; Avisos = 0
        Total = 0; Hechos = 0; Inicio = $null; Consejos = @()
        Buf = (New-Object byte[] 8192); Log = $null }

# --- Registro: junto al script o, si no se puede escribir ahi, en TEMP ---
$S.Log = Join-Path ([IO.Path]::GetDirectoryName($env:SCRIPT_BAT)) 'mantenimiento.log'
try { [IO.File]::AppendAllText($S.Log, '') } catch { $S.Log = Join-Path $env:TEMP 'mantenimiento.log' }

# --- Ventana ---
$verde = '#107C10'; $rojo = '#C42B1C'; $ambar = '#9D5D00'; $gris = '#606060'; $azul = '#005FB8'

$tarjetas = ''; $num = 0
foreach ($p in $pasos) {
    $num++
    $tarjetas += @"
<Border x:Name="Tarjeta_$($p.Id)" Tag="$($p.Id)" Background="White" BorderBrush="#E1E1E1" BorderThickness="1" CornerRadius="8" Padding="14,11" Margin="0,0,0,8" Cursor="Hand">
  <Grid>
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/>
    </Grid.ColumnDefinitions>
    <Border x:Name="Circulo_$($p.Id)" Width="40" Height="40" CornerRadius="20" Background="#E5F0FA" VerticalAlignment="Center">
      <TextBlock x:Name="Icono_$($p.Id)" FontFamily="Segoe MDL2 Assets" FontSize="18" Foreground="$azul" HorizontalAlignment="Center" VerticalAlignment="Center"/>
    </Border>
    <StackPanel Grid.Column="1" Margin="14,0,12,0" VerticalAlignment="Center">
      <TextBlock Text="$num. $($p.Nombre)" FontSize="15" FontWeight="SemiBold" Foreground="#1B1B1B" TextWrapping="Wrap"/>
      <TextBlock Text="$($p.Info)" FontSize="12.5" Foreground="$gris" TextWrapping="Wrap" Margin="0,2,0,0"/>
      <TextBlock x:Name="Estado_$($p.Id)" FontSize="12.5" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,3,0,0" Visibility="Collapsed"/>
      <Button x:Name="Ver_$($p.Id)" Tag="$($p.Id)" Style="{StaticResource BotonPrincipal}" Content="Ver detalles" FontSize="13" Padding="14,6" Margin="0,8,0,2" HorizontalAlignment="Left" Visibility="Collapsed"/>
    </StackPanel>
    <CheckBox x:Name="Check_$($p.Id)" Grid.Column="2" IsChecked="True" VerticalAlignment="Center" AutomationProperties.Name="$($p.Nombre)">
      <CheckBox.LayoutTransform><ScaleTransform ScaleX="1.35" ScaleY="1.35"/></CheckBox.LayoutTransform>
    </CheckBox>
  </Grid>
</Border>
"@
}

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Mantenimiento de Windows" Width="600" Height="660" MinWidth="520" MinHeight="560"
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
      <StackPanel>$tarjetas</StackPanel>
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
    $p.Check   = $form.FindName("Check_$($p.Id)");   $p.Estado = $form.FindName("Estado_$($p.Id)")
    $p.Circulo = $form.FindName("Circulo_$($p.Id)"); $p.Dibujo = $form.FindName("Icono_$($p.Id)")
    $p.Tarjeta = $form.FindName("Tarjeta_$($p.Id)"); $p.Ver = $form.FindName("Ver_$($p.Id)"); $p.Pos = 0
    $p.Dibujo.Text = [string][char]$p.Icono
}
$subtitulo.Text = 'Lo recomendado es dejar todo marcado: se hace en este orden. Puede tardar bastante, pero puedes seguir usando el equipo.'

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
        $m = [regex]::Matches($linea, '(\d{1,3})(?:[.,]\d+)?\s?%')
        if ($m.Count) {
            $v = [Math]::Min(100, [int]$m[$m.Count - 1].Groups[1].Value)
            Avance $v
            Estado $S.Paso "En marcha: $v %" $azul
        }
    }
    for ($i = 0; $i -lt $partes.Count - 1; $i++) { Volcar $partes[$i] }
}
function Volcar([string]$linea) {
    if ($linea.Trim() -and $linea -notmatch '\d\s?%') {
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
            Estado $p 'No se ha hecho porque ha fallado la reparación de Windows' $gris $salto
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
        Escribir "> $([IO.Path]::GetFileName($p.Exe)) $($p.Args)"
        try {
            $i = New-Object Diagnostics.ProcessStartInfo($p.Exe, $p.Args)
            $i.UseShellExecute = $false; $i.CreateNoWindow = $true; $i.RedirectStandardOutput = $true
            $S.Proc = [Diagnostics.Process]::Start($i)
            $S.Tarea = $S.Proc.StandardOutput.BaseStream.ReadAsync($S.Buf, 0, $S.Buf.Length)
            $timer.Start()
            return
        } catch {
            Escribir "No se ha podido ejecutar: $($_.Exception.Message)"
            Problema $p 'No se ha podido ejecutar' $rojo $mal 'Mira los detalles para ver por qué no ha arrancado algún paso.'
            if ($p.Id -eq 'dism') { $S.DismMal = $true }
            $p.Tarjeta.BorderBrush = '#E1E1E1'
            $S.Hechos++
        }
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
    elseif ($rc -eq 0) { Estado $p 'Todo bien' $verde $bien }
    elseif ($rc -eq 3010) { Estado $p 'Hecho. Falta reiniciar' $verde $bien; $S.Reiniciar = $true }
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
    $bIniciar.Visibility = 'Visible'; $bIniciar.Content = 'Repetir'; $bParar.Visibility = 'Collapsed'
    foreach ($p in $pasos) { $p.Check.IsEnabled = $true }
    $frases = @($S.Consejos | Select-Object -Unique)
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
                $S.Dec = if ($utf16) { [Text.Encoding]::Unicode.GetDecoder() } else { $oem.GetDecoder() }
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
foreach ($p in $pasos) {
    $p.Tarjeta.Add_MouseLeftButtonUp({
        param($o, $e)
        if (-not $S.Activo) { $c = $form.FindName("Check_$($o.Tag)"); $c.IsChecked = -not $c.IsChecked }
    })
}

$bIniciar.Add_Click({
    $elegidos = @($pasos | Where-Object { $_.Check.IsChecked })
    if ($elegidos.Count -eq 0) {
        [void][Windows.MessageBox]::Show('Marca al menos una tarea para empezar.', $form.Title, 'OK', 'Information'); return
    }
    $S.Cola = New-Object Collections.Queue
    foreach ($p in $pasos) { Estado $p '' $gris; $p.Check.IsEnabled = $false }
    foreach ($p in $elegidos) { $S.Cola.Enqueue($p); Estado $p 'En espera' $gris }
    $S.Activo = $true; $S.Parar = $false; $S.DismMal = $false; $S.Reiniciar = $false; $S.Avisos = 0
    $S.Total = $elegidos.Count; $S.Hechos = 0; $S.Inicio = [DateTime]::Now; $S.Consejos = @()
    $barra.Visibility = 'Visible'
    $bIniciar.Visibility = 'Collapsed'
    $bParar.Visibility = 'Visible'; $bParar.IsEnabled = $true; $bParar.Content = 'Parar tras este paso'
    Resaltar $false
    $texto.Clear()
    Escribir "==== $(Get-Date -Format 'dd/MM/yyyy HH:mm:ss') - $env:COMPUTERNAME ===="
    Siguiente
})
$bParar.Add_Click({ $S.Parar = $true; $bParar.IsEnabled = $false; $bParar.Content = 'Terminando este paso...' })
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
