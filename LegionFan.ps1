# =====================================================================
#  LegionFan.ps1 - Control de ventiladores para notebooks Lenovo Legion
#  Interfaz de consola (PwshSpectreConsole) + icono en la bandeja.
#
#  Proyecto NO oficial: no esta afiliado ni respaldado por Lenovo.
#  "Lenovo" y "Legion" son marcas de sus respectivos duenos.
#  Usalo bajo tu propia responsabilidad (modifica el control termico).
#
#  Uso:  pwsh -ExecutionPolicy Bypass -File LegionFan.ps1
#        (agregar -Tray para que arranque oculto en la bandeja)
# =====================================================================
param(
    [switch]$Child,   # true cuando es la 2da instancia (ya elevada); uso interno
    [switch]$Tray     # arrancar directamente oculto en la bandeja (para el inicio de Windows)
)

# ---------------------------------------------------------------------
# 0. Requisito: PowerShell 7 (Spectre no funciona en el 5.1 de Windows)
# ---------------------------------------------------------------------
if ($PSVersionTable.PSVersion.Major -lt 7) {
    Write-Host "Necesitas PowerShell 7:  winget install Microsoft.PowerShell" -ForegroundColor Red
    Read-Host "Enter para salir"; return
}

# ---------------------------------------------------------------------
# 1. Primera instancia: instala el modulo si falta y se relanza como
#    ADMINISTRADOR dentro de conhost (la consola clasica).
#    Se usa conhost porque Windows Terminal no permite ocultar la ventana
#    (que es lo que hacemos al mandarla a la bandeja).
# ---------------------------------------------------------------------
if (-not $Child) {
    if (-not (Get-Module -ListAvailable PwshSpectreConsole)) {
        Write-Host "Instalando PwshSpectreConsole (solo la primera vez)..." -ForegroundColor Yellow
        Install-Module PwshSpectreConsole -Scope CurrentUser -Force -AllowClobber
    }
    $pwsh = (Get-Process -Id $PID).Path
    $arg  = "`"$pwsh`" -NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Child"
    if ($Tray) { $arg += ' -Tray' }
    Start-Process conhost.exe -ArgumentList $arg -Verb RunAs

    # Cerramos ESTA ventana: si el script se lanzo con -File (acceso directo,
    # doble clic, etc.) 'exit' termina el proceso y la ventana desaparece.
    # Si lo pegaste a mano en una consola abierta, 'return' no la cierra.
    if ([Environment]::CommandLine -match '(?i)\s-File\s') { exit } else { return }
}

# ---------------------------------------------------------------------
# 2. Carga de librerias y funciones de Windows (API nativa)
# ---------------------------------------------------------------------
Import-Module PwshSpectreConsole
Add-Type -AssemblyName System.Windows.Forms, System.Drawing

# Funciones de user32/kernel32 para ocultar/mostrar la ventana de consola
Add-Type -Namespace W -Name U -MemberDefinition @'
[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
[DllImport("user32.dll")]   public static extern bool ShowWindow(IntPtr h, int c);
[DllImport("user32.dll")]   public static extern bool IsIconic(IntPtr h);
[DllImport("user32.dll")]   public static extern bool SetForegroundWindow(IntPtr h);
'@

# ---------------------------------------------------------------------
# 3. Configuracion
# ---------------------------------------------------------------------
$MAXRPM = 4400          # RPM maximas reales medidas en este modelo
$GAP    = 10            # diferencia entre encender y apagar (70 -> 60)

# Interfaz WMI de Lenovo que controla los ventiladores
$gz = Get-CimInstance -Namespace root\WMI -ClassName LENOVO_GAMEZONE_DATA
if (-not $gz) {
    Write-Host "No se encontro LENOVO_GAMEZONE_DATA (este equipo no es compatible)" -ForegroundColor Red
    Read-Host "Enter para salir"; return
}

# Getter: llama a un metodo sin argumentos y devuelve .Data (0 si falla)
function Get-Gz($m)  { try { (Invoke-CimMethod -InputObject $gz -MethodName $m).Data } catch { 0 } }
# Setter: 1 = ventiladores a tope, 0 = control normal del equipo
function Set-Fan($v) { try { Invoke-CimMethod -InputObject $gz -MethodName SetFanCooling -Arguments @{ Data = [uint32]$v } | Out-Null } catch {} }

# Respaldo de seguridad: si cierran la ventana con la X, igual se restaura
Register-EngineEvent -SourceIdentifier PowerShell.Exiting -Action {
    try {
        $g = Get-CimInstance -Namespace root\WMI -ClassName LENOVO_GAMEZONE_DATA
        Invoke-CimMethod -InputObject $g -MethodName SetFanCooling -Arguments @{ Data = [uint32]0 } | Out-Null
    } catch {}
} | Out-Null

# ---------------------------------------------------------------------
# 4. Estado compartido entre el programa principal y la bandeja
#    (hashtable sincronizada = segura para usar desde dos hilos)
#    Cmd: ordenes que manda la bandeja | Temp/Rpm/FanMax/Tip: lo que muestra
# ---------------------------------------------------------------------
$S = [hashtable]::Synchronized(@{ Cmd = ''; Temp = 0; Rpm = 0; FanMax = $false; Quit = $false; Tip = '' })

# ---------------------------------------------------------------------
# 5. Icono de bandeja. Corre en OTRO hilo (STA) porque Windows Forms
#    necesita su propio bucle de mensajes y no puede compartir el del script.
# ---------------------------------------------------------------------
$rs = [runspacefactory]::CreateRunspace()
$rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
$rs.SessionStateProxy.SetVariable('S', $S)           # le pasamos el estado compartido
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript({
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    # DestroyIcon libera el handle GDI (si no, se pierde memoria cada vez que cambia el icono)
    Add-Type -Namespace N -Name W -MemberDefinition '[DllImport("user32.dll")] public static extern bool DestroyIcon(IntPtr h);'
    [System.Windows.Forms.Application]::EnableVisualStyles()

    # Colores estilo Legion: rojo y negro
    $red   = [Drawing.Color]::FromArgb(226, 35, 26)
    $black = [Drawing.Color]::FromArgb(18, 18, 18)

    # Dibuja un icono de 32x32 con el texto (la temperatura).
    # Fondo negro con borde rojo normalmente; fondo rojo si esta "a tope".
    function New-Icon($txt, $max) {
        $bmp = New-Object Drawing.Bitmap 32, 32
        $g = [Drawing.Graphics]::FromImage($bmp)
        $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'
        $g.Clear($(if ($max) { $red } else { $black }))
        $pen = New-Object Drawing.Pen $red, 3
        if (-not $max) { $g.DrawRectangle($pen, 1, 1, 29, 29) }
        $f  = New-Object Drawing.Font 'Segoe UI', 15, ([Drawing.FontStyle]::Bold), ([Drawing.GraphicsUnit]::Pixel)
        $sf = New-Object Drawing.StringFormat; $sf.Alignment = 'Center'; $sf.LineAlignment = 'Center'
        $g.DrawString($txt, $f, [Drawing.Brushes]::White, (New-Object Drawing.RectangleF 0, 1, 32, 32), $sf)
        $h = $bmp.GetHicon(); $ico = [Drawing.Icon]::FromHandle($h).Clone()
        [N.W]::DestroyIcon($h) | Out-Null; $g.Dispose(); $bmp.Dispose()
        $ico
    }

    # El icono en si
    $ni = New-Object Windows.Forms.NotifyIcon
    $ni.Icon = New-Icon '--' $false; $ni.Visible = $true; $ni.Text = 'Legion Fan Control'

    # Menu de clic derecho: cada item guarda su orden en .Tag y al hacer clic
    # la deja en $S.Cmd para que el programa principal la ejecute.
    $menu = New-Object Windows.Forms.ContextMenuStrip
    $menu.BackColor = $black; $menu.ForeColor = [Drawing.Color]::White
    foreach ($it in @(@('Mostrar', 'show'), @('Auto', 'auto'), @('Ventiladores a tope', 'max'), @('Ventiladores normal', 'normal'), @('Salir', 'quit'))) {
        $mi = $menu.Items.Add($it[0]); $mi.Tag = $it[1]
        $mi.Add_Click({ param($s, $e) $S.Cmd = $s.Tag })
    }
    $ni.ContextMenuStrip = $menu
    $ni.Add_DoubleClick({ $S.Cmd = 'show' })      # doble clic = abrir ventana

    # Cada segundo: actualiza el icono (solo si cambio algo) y el tooltip
    $timer = New-Object Windows.Forms.Timer; $timer.Interval = 1000
    $last = ''
    $timer.Add_Tick({
        if ($S.Quit) {                             # el programa principal pidio cerrar
            $timer.Stop(); $ni.Visible = $false; $ni.Dispose()
            [Windows.Forms.Application]::ExitThread(); return
        }
        $key = "$($S.Temp)|$($S.FanMax)"
        if ($key -ne $last) {
            $last = $key
            $old = $ni.Icon; $ni.Icon = New-Icon "$($S.Temp)" $S.FanMax
            if ($old) { $old.Dispose() }
        }
        $t = $S.Tip; if ($t.Length -gt 62) { $t = $t.Substring(0, 62) }   # limite de Windows: 63 caracteres
        $ni.Text = $t
    })
    $timer.Start()
    [Windows.Forms.Application]::Run()             # bucle de mensajes (bloquea este hilo)
})
$trayHandle = $ps.BeginInvoke()

# ---------------------------------------------------------------------
# 6. Utilidades de interfaz
# ---------------------------------------------------------------------
# Color segun temperatura: verde < 60, amarillo 60-74, rojo >= 75
function Get-Col($t) { if ($t -ge 75) { 'red' } elseif ($t -ge 60) { 'yellow' } else { 'green' } }

# Barra de progreso con caracteres (llena = color, vacia = gris)
function Get-Bar($pct, $col, $w = 24) {
    $pct = [Math]::Max(0, [Math]::Min(100, $pct)); $n = [int]($w * $pct / 100)
    "[$col]" + ('█' * $n) + "[/][grey]" + ('░' * ($w - $n)) + "[/]"
}

# Datos de la GPU NVIDIA via nvidia-smi: temp, carga, consumo, reloj, VRAM
function Get-Gpu {
    try {
        $o = (& nvidia-smi --query-gpu=temperature.gpu,utilization.gpu,power.draw,clocks.sm,memory.used,memory.total --format=csv,noheader,nounits 2>$null) -split ',' | ForEach-Object { $_.Trim() }
        @{ T = [int]$o[0]; U = [int]$o[1]; P = $o[2]; C = $o[3]; MU = $o[4]; MT = $o[5] }
    } catch { @{ T = 0; U = 0; P = '?'; C = '?'; MU = '?'; MT = '?' } }
}

# ---------------------------------------------------------------------
# 7. Estado del programa
# ---------------------------------------------------------------------
$mode = 'Auto'                  # 'Auto' o 'Manual'
$fanMax = $false                # lo llevamos nosotros: GetFanCoolingStatus no es confiable
$onT  = 70                      # el modo auto enciende al llegar a esta temperatura
$offT = $onT - $GAP             # ...y apaga al bajar de esta (60)
$lastSwitch = (Get-Date).AddSeconds(-60)   # ultimo cambio (evita prender/apagar sin parar)
$hwnd = [W.U]::GetConsoleWindow()
$lastSensors = [datetime]::MinValue
$dirty = $true                  # true = hay que redibujar la pantalla
$msg = ''; $msgUntil = [datetime]::MinValue   # mensaje temporal en la barra inferior
$lastW = 0; $lastH = 0          # para detectar cambios de tamano de ventana

# Cambia el estado de los ventiladores y deja un mensaje en pantalla
function Apply-Fan($v, $why) {
    Set-Fan $v; $script:fanMax = [bool]$v; $script:lastSwitch = Get-Date
    $script:msg = $why; $script:msgUntil = (Get-Date).AddSeconds(4); $script:dirty = $true
}

# ---------------------------------------------------------------------
# 8. Programa principal. Todo dentro de try/finally: pase lo que pase,
#    al salir se restauran los ventiladores a la normalidad.
# ---------------------------------------------------------------------
try {
    Set-Fan 0                                   # arrancamos en modo normal
    [Console]::CursorVisible = $false
    $Host.UI.RawUI.WindowTitle = 'Legion Fan Control'
    # Fija un tamano comodo (buffer = ventana, asi no hay barra de scroll)
    try { & mode.com con: cols=90 lines=22 | Out-Null } catch {}
    Clear-Host
    # Con -Tray la ventana arranca oculta: solo se ve el icono en la bandeja
    if ($Tray) { [W.U]::ShowWindow($hwnd, 0) | Out-Null }

    while (-not $S.Quit) {

        # ---- A) Leer sensores una vez por segundo ----
        if (((Get-Date) - $lastSensors).TotalMilliseconds -ge 1000) {
            $lastSensors = Get-Date
            $cpuT = [int](Get-Gz 'GetIRTemp')           # temperatura CPU
            $f1   = [int](Get-Gz 'GetFan1Speed')        # RPM ventilador 1
            $f2   = [int](Get-Gz 'GetFan2Speed')        # RPM ventilador 2
            $gpu  = Get-Gpu
            $cpuL = [int](Get-CimInstance Win32_Processor | Measure-Object LoadPercentage -Average).Average
            $os   = Get-CimInstance Win32_OperatingSystem
            $ramT = $os.TotalVisibleMemorySize / 1MB
            $ramU = ($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / 1MB
            $hot  = [Math]::Max($cpuT, $gpu.T)          # el automatico mira la mas caliente

            # ---- B) Modo automatico con histeresis ----
            #  Sube a $onT (70)  -> ventiladores a tope.
            #  Baja de $offT (60) -> vuelven a normal.
            #  Entre 60 y 70 no cambia nada (asi no oscila).
            #  Ademas espera 10 s entre cambios.
            if ($mode -eq 'Auto' -and ((Get-Date) - $lastSwitch).TotalSeconds -ge 10) {
                if (-not $fanMax -and $hot -ge $onT)    { Apply-Fan 1 "Auto: $hot° >= $onT° -> a tope" }
                elseif ($fanMax -and $hot -lt $offT)    { Apply-Fan 0 "Auto: $hot° < $offT° -> normal" }
            }

            # Publicamos los datos para la bandeja
            $S.Temp = $hot; $S.Rpm = [Math]::Max($f1, $f2); $S.FanMax = $fanMax
            $S.Tip = "Legion  CPU $cpuT°  GPU $($gpu.T)°  $([Math]::Max($f1,$f2)) rpm"
            $dirty = $true
        }

        # ---- C) Ordenes: primero las de la bandeja, luego el teclado ----
        $cmd = $S.Cmd; if ($cmd) { $S.Cmd = '' }
        if ([Console]::KeyAvailable) {
            $k = [Console]::ReadKey($true).Key
            $cmd = switch ($k) {
                'A'        { 'auto' }
                'M'        { 'max' }
                'N'        { 'normal' }
                'Spacebar' { if ($fanMax) { 'normal' } else { 'max' } }   # alterna
                'H'        { 'hide' }
                'Q'        { 'quit' }
                { $_ -in 'UpArrow',   'Add',      'OemPlus'  } { 'up' }   # flecha arriba o +
                { $_ -in 'DownArrow', 'Subtract', 'OemMinus' } { 'down' } # flecha abajo o -
                default    { '' }
            }
        }
        switch ($cmd) {
            'auto'   { $mode = 'Auto'; $msg = 'Modo automatico'; $msgUntil = (Get-Date).AddSeconds(4); $dirty = $true }
            'max'    { $mode = 'Manual'; Apply-Fan 1 'Manual: a tope' }
            'normal' { $mode = 'Manual'; Apply-Fan 0 'Manual: normal' }
            'up'     { $onT = [Math]::Min(95, $onT + 5); $offT = $onT - $GAP; $dirty = $true }
            'down'   { $onT = [Math]::Max(55, $onT - 5); $offT = $onT - $GAP; $dirty = $true }
            'hide'   { [W.U]::ShowWindow($hwnd, 0) | Out-Null }                                   # 0 = ocultar
            'show'   { [W.U]::ShowWindow($hwnd, 9) | Out-Null; [W.U]::SetForegroundWindow($hwnd) | Out-Null }  # 9 = restaurar
            'quit'   { $S.Quit = $true }
        }
        # Si el usuario minimiza, en vez de ir a la barra de tareas se oculta (queda en la bandeja)
        if ([W.U]::IsIconic($hwnd)) { [W.U]::ShowWindow($hwnd, 0) | Out-Null }

        # ---- D) Detectar cambio de tamano de ventana ----
        # Al redimensionar, Windows reacomoda el texto viejo y se mezcla con el
        # nuevo. Solucion: borrar TODA la pantalla (y el scrollback) y redibujar.
        $w = [Console]::WindowWidth; $h = [Console]::WindowHeight
        if ($w -ne $lastW -or $h -ne $lastH) {
            $lastW = $w; $lastH = $h
            [Console]::Write("`e[2J`e[3J`e[H")
            $dirty = $true
        }

        # ---- E) Dibujar la pantalla (solo si hubo cambios) ----
        if ($dirty -and $cpuT) {
            $dirty = $false
            [Console]::Write("`e[H")      # cursor arriba a la izquierda (sin borrar = sin parpadeo)

            $cc = Get-Col $cpuT; $gc = Get-Col $gpu.T
            $estado  = if ($fanMax) { '[red bold]● A TOPE[/]' } else { '[green]● Normal[/]' }
            $modoTxt = if ($mode -eq 'Auto') { "[red]Auto[/] (a tope desde $onT°, normal bajo $offT°)" } else { '[yellow]Manual[/]' }
            # Color de la barra de RPM segun que tan cerca del maximo esta
            $rpmC = { param($r) $p = [int](100 * $r / $MAXRPM); Get-Col ($p * 0.9) }

            "[red bold]LEGION FAN CONTROL[/]  [grey]no oficial[/]" | Write-SpectreHost

            # Panel 1: temperaturas
            @(
                "CPU  $(Get-Bar $cpuT $cc)  [$cc]$cpuT °C[/]",
                "GPU  $(Get-Bar $gpu.T $gc)  [$gc]$($gpu.T) °C[/]"
            ) -join "`n" | Format-SpectrePanel -Header ' Temperaturas ' -Border Rounded -Color Red -Expand | Out-SpectreHost

            # Panel 2: ventiladores
            @(
                "Ventilador 1  $(Get-Bar ([int](100*$f1/$MAXRPM)) (& $rpmC $f1))  $f1 rpm",
                "Ventilador 2  $(Get-Bar ([int](100*$f2/$MAXRPM)) (& $rpmC $f2))  $f2 rpm",
                "Estado: $estado     Modo: $modoTxt"
            ) -join "`n" | Format-SpectrePanel -Header ' Ventiladores ' -Border Rounded -Color Red -Expand | Out-SpectreHost

            # Panel 3: carga y recursos del sistema
            @(
                "CPU carga  $(Get-Bar $cpuL 'red')  $cpuL %",
                "RAM        $(Get-Bar ([int](100*$ramU/$ramT)) 'red')  $([math]::Round($ramU,1)) / $([math]::Round($ramT,1)) GB",
                "GPU carga  $(Get-Bar $gpu.U 'red')  $($gpu.U) %",
                "GPU        $($gpu.P) W · $($gpu.C) MHz · VRAM $($gpu.MU)/$($gpu.MT) MB"
            ) -join "`n" | Format-SpectrePanel -Header ' Sistema ' -Border Rounded -Color Grey -Expand | Out-SpectreHost

            # Barra de ayuda + mensaje temporal
            $m = if ((Get-Date) -lt $msgUntil) { "[white on red] $msg [/]" } else { '' }
            "[grey]A[/] Auto  [grey]M[/] A tope  [grey]N[/] Normal  [grey]Espacio[/] Alterna  [grey]+/-[/] Umbral  [grey]H[/] Bandeja  [grey]Q[/] Salir  $m" | Write-SpectreHost
            [Console]::Write("`e[J")      # borra lo que haya quedado debajo
        }
        Start-Sleep -Milliseconds 50      # evita usar 100% de CPU esperando teclas
    }
}
finally {
    # ---- SIEMPRE se ejecuta al salir (Q, menu, error, Ctrl+C) ----
    Set-Fan 0                              # devolver el control normal al equipo
    $S.Quit = $true                        # avisar a la bandeja que se cierre
    try { $null = $ps.EndInvoke($trayHandle); $ps.Dispose(); $rs.Dispose() } catch {}
    [Console]::CursorVisible = $true
}
