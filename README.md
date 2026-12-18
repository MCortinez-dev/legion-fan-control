# Legion Fan Control

Un programa pequeño y **de código abierto** para volver a controlar la velocidad de los ventiladores de una notebook **Lenovo Legion**: ponerlos a tope cuando los necesitás, dejarlos en normal cuando no, o dejar que lo decida solo según la temperatura.

> **Proyecto no oficial.** No está afiliado, respaldado ni patrocinado por Lenovo. "Lenovo" y "Legion" son marcas de sus respectivos dueños y se nombran solo para indicar compatibilidad.

<!-- ================== CAPTURAS ================== -->
<!-- 1) Guardá tus capturas dentro de la carpeta "docs" con estos nombres, o cambiá las rutas. -->

![Ventana principal](docs/captura-1.png)

![Icono en la bandeja del sistema](docs/captura-2.png)

<!-- ============================================== -->

## ¿Por qué existe este proyecto?

En mi Lenovo Legion (i7-7700HQ + GTX 1060) había un atajo de teclado, **Ctrl + Shift + 0**, que ponía los ventiladores a la máxima velocidad. Era muy útil al jugar o con cargas pesadas: un empujón extra de refrigeración cuando la temperatura se disparaba. Un día **dejó de funcionar**, y con él se fue la única forma sencilla de forzar los ventiladores desde Windows.

No encontré una explicación oficial de Lenovo. Lo que sí aparece en foros y reseñas es que, en algunos modelos Legion, una actualización de BIOS o de software quitó el control manual de los ventiladores. Lo interesante es que **el hardware sigue pudiendo hacerlo**: el equipo todavía expone la interfaz que activa el modo "ventiladores a tope". Solo faltaba algo que la usara, y de eso se trata este proyecto.

**¿En qué se diferencia de otras herramientas?** No pretende reemplazar a proyectos más completos como [Lenovo Legion Toolkit](https://github.com/BartoszCichecki/LenovoLegionToolkit) (curvas, modos de energía, iluminación y mucho más). Si tu notebook es más nueva, probá primero con ese. Este proyecto apunta a algo más acotado:

- **Pensado y probado en un modelo viejo** (Kaby Lake, 2017), que muchas herramientas modernas no tienen como prioridad.
- **Un solo archivo de texto, legible y comentado.** Sin ejecutables, sin drivers, sin instaladores y sin conexión a internet. Lo que lees es lo que se ejecuta.
- **Modo automático con histéresis** (a tope a los 70 °C, normal bajo 60 °C), así los ventiladores no se prenden y apagan todo el tiempo.
- **Se queda en la bandeja** junto al reloj, con la temperatura a la vista, y se puede **iniciar con Windows**.
- **Muestra los dos ventiladores** con sus RPM reales, más temperaturas y cargas de CPU y GPU.

*Palabras clave, por si venís buscando esto: Lenovo Legion fan control, Ctrl+Shift+0 not working, max fan speed Windows 10/11, ventiladores a tope Lenovo Legion, i7-7700HQ GTX 1060, `LENOVO_GAMEZONE_DATA`, `SetFanCooling`.*

## Qué hace

- Muestra en tiempo real la **temperatura de CPU y GPU**, las **RPM de los dos ventiladores**, la carga de CPU y GPU, la RAM, y el consumo, reloj y VRAM de la GPU.
- **Modo automático:** los ventiladores se ponen a tope cuando la temperatura llega a **70 °C** y vuelven a normal cuando baja de **60 °C**. Entre 60 y 70 no cambia nada, para que no estén prendiéndose y apagándose todo el tiempo.
- **Modo manual:** con una sola tecla los ponés a tope o en normal.
- **Se puede minimizar a la bandeja del sistema** (junto al reloj). Ahí queda un ícono rojo y negro con la temperatura más alta; se pone rojo cuando los ventiladores están a tope.
- Al salir, **siempre devuelve los ventiladores al control normal** del equipo.

## Tranquilidad y transparencia

Querés saber qué estás ejecutando, y es lo correcto. Por eso:

- **Todo el código está a la vista** en un único archivo, [`LegionFan.ps1`](LegionFan.ps1), con comentarios en cada bloque. No hay ejecutables, ni archivos compilados, ni nada escondido.
- **No se conecta a internet.** El programa en sí no hace ninguna conexión de red. Podés comprobarlo buscando en el archivo comandos como `Invoke-WebRequest`, `Invoke-RestMethod` o `Net.WebClient`: no aparecen.
- **No guarda ni envía datos tuyos, no toca el registro y no instala drivers.**
- **Solo hace una cosa sobre el hardware:** usa la interfaz WMI que el propio equipo ya trae de fábrica (`LENOVO_GAMEZONE_DATA`, en `root\WMI`) para leer sensores y para activar o desactivar el modo "ventiladores a tope" (`SetFanCooling`). Es la misma interfaz que usa el software de Lenovo.
- **Es reversible:** al salir (con `Q`, desde la bandeja o con la X) restaura el control normal. Si alguna vez un cierre brusco los dejara a tope, volvé a abrir el programa: **siempre arranca en modo normal**.
- Si algo no te convence, **leé el código antes de ejecutarlo**. Está hecho para poder leerse.

### ¿Por qué pide permisos de administrador?

Escribir en la interfaz WMI de control térmico requiere permisos de administrador; sin ellos Windows no deja cambiar el modo de los ventiladores. Al abrirlo, Windows te va a mostrar la ventana de confirmación (UAC). Es normal y es solo por eso.

## Qué necesita instalar y por qué

| Componente | Para qué sirve | De dónde viene |
|---|---|---|
| **PowerShell 7** | El programa está escrito en PowerShell, y la librería de interfaz que usa no funciona en el PowerShell 5.1 que trae Windows. | Microsoft, oficial. `winget install Microsoft.PowerShell` |
| **PwshSpectreConsole** | Un módulo que dibuja la interfaz: paneles, colores y barras. Es un envoltorio de la librería [Spectre.Console](https://spectreconsole.net/). Sin él, la pantalla sería texto plano. | Autor: Shaun Lawrie. Se instala desde la [PowerShell Gallery](https://www.powershellgallery.com/packages/PwshSpectreConsole) (repositorio público en [GitHub](https://github.com/ShaunLawrie/PwshSpectreConsole), con licencia de código abierto). |
| **Driver de NVIDIA** | Incluye `nvidia-smi`, que se usa para leer temperatura y datos de la GPU. | Ya lo tenés si usás tu placa NVIDIA con normalidad. No se instala nada aparte. |

Todo se instala **solo para tu usuario** (`-Scope CurrentUser`), sin tocar el sistema. Si el módulo PwshSpectreConsole no está, el programa lo instala la primera vez que lo abrís y te avisa en pantalla.

## Instalación

1. **Instalá PowerShell 7** (una sola vez). Abrí una terminal y ejecutá:
   ```powershell
   winget install Microsoft.PowerShell
   ```
2. **Descargá este proyecto:** botón verde **Code → Download ZIP** y descomprimilo en una carpeta fija, por ejemplo `C:\Tools\LegionFan`. (O con git: `git clone https://github.com/MCortinez-dev/legion-fan-control.git`).
3. **Ejecutalo.** Desde esa carpeta:
   ```powershell
   pwsh -ExecutionPolicy Bypass -File .\LegionFan.ps1
   ```
   Aceptá el aviso de administrador. La primera vez puede tardar un poco porque instala el módulo de interfaz.

> `-ExecutionPolicy Bypass` solo vale para esa ejecución: no cambia la configuración de seguridad de tu Windows.

## Cómo se usa

La ventana se maneja con **una sola tecla**:

| Tecla | Acción |
|---|---|
| `A` | Modo **Auto** (decide solo según la temperatura) |
| `M` | Ventiladores **a tope** (modo manual) |
| `N` | Ventiladores **normal** (modo manual) |
| `Espacio` | Alterna entre a tope y normal |
| `+` / `-` (o `↑` / `↓`) | Sube o baja el umbral del modo Auto de a 5 °C (el de apagado siempre queda 10 °C más abajo) |
| `H` | Manda la ventana a la **bandeja** |
| `Q` | **Salir** (restaura los ventiladores) |

### Bandeja del sistema (system tray)

- **Minimizá la ventana** (o apretá `H`) y desaparece de la barra de tareas: queda un ícono junto al reloj con la temperatura más alta. Si no lo ves, está en la flecha `^` de "mostrar íconos ocultos".
- **Doble clic** en el ícono: abre la ventana.
- **Clic derecho:** *Mostrar, Auto, Ventiladores a tope, Ventiladores normal, Salir*.
- Pasando el mouse por encima ves un resumen: temperatura de CPU, de GPU y RPM.

> Para cerrar el programa usá `Q` o **Salir** del menú de la bandeja. Si cerrás con la X también restaura los ventiladores, pero esta es la forma más segura.

## Que arranque con Windows

Se hace con una **tarea programada** que lo abre al iniciar sesión, ya con permisos de administrador (sin pedir confirmación cada vez) y directamente oculto en la bandeja.

Abrí **PowerShell como administrador**, cambiá la ruta del script por la tuya y ejecutá:

```powershell
$script    = "C:\Tools\LegionFan\LegionFan.ps1"     # <- cambiá esto por tu ruta
$pwsh      = (Get-Command pwsh).Source
$me        = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name   # usuario completo: EQUIPO\usuario
$action    = New-ScheduledTaskAction -Execute $pwsh -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$script`" -Tray"
$trigger   = New-ScheduledTaskTrigger -AtLogOn -User $me
$principal = New-ScheduledTaskPrincipal -UserId $me -LogonType Interactive -RunLevel Highest
$settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)
Register-ScheduledTask -TaskName "LegionFan" -Action $action -Trigger $trigger -Principal $principal -Settings $settings
```

La próxima vez que inicies sesión, vas a ver el ícono en la bandeja.

**Para quitarlo:**

```powershell
Unregister-ScheduledTask -TaskName "LegionFan" -Confirm:$false
```

También podés verlo, desactivarlo o borrarlo desde el **Programador de tareas** de Windows (buscá la tarea `LegionFan`).

## Equipo en el que fue probado

Probado en **una única notebook**:

- **Lenovo Legion** (placa LNVNB161216)
- **CPU:** Intel Core i7-7700HQ · **GPU:** NVIDIA GeForce GTX 1060 + Intel HD Graphics 630
- **RAM:** 12 GB DDR4
- **Sistema:** Windows 11 Home. Ojo: este equipo de fábrica soporta **hasta Windows 10**, y Windows 11 se instaló después. Funciona en ambos, ya que la interfaz que usa es la misma.

En ese equipo se verificó que las temperaturas coinciden con Speccy y que las RPM máximas reales son **4400**.

**Otros modelos:** puede funcionar en otras Legion que tengan la clase WMI `LENOVO_GAMEZONE_DATA`, pero **no está probado**. Si el programa no encuentra esa clase, te lo avisa y se cierra sin tocar nada. Las RPM máximas (4400) y los umbrales pueden diferir en tu modelo. Si lo probás en otro, ¡contame cómo te fue abriendo un *issue*!

## Aviso importante

Este programa cambia el comportamiento del control térmico de tu equipo. Los ventiladores a tope **no deberían dañar nada** (es una función que el propio fabricante incluye), pero se entrega **tal cual, sin garantía de ningún tipo** y su uso es **bajo tu responsabilidad**. Fue hecho por un aficionado, probado en un solo equipo y no reemplaza una buena limpieza y mantenimiento del sistema de refrigeración.

## Problemas frecuentes

- **"Necesitas PowerShell 7":** instalalo con `winget install Microsoft.PowerShell` y ejecutá con `pwsh`, no con `powershell`.
- **"No se encontró LENOVO_GAMEZONE_DATA":** tu equipo no expone esa interfaz, así que este programa no es compatible.
- **No veo el ícono en la bandeja:** fijate en la flecha `^` junto al reloj; podés arrastrarlo a la barra para dejarlo siempre visible.
- **La GPU muestra 0 °C o `?`:** `nvidia-smi` no responde; revisá el driver de NVIDIA.

## Licencia

[MIT](LICENSE). Podés usarlo, copiarlo y modificarlo libremente, manteniendo el aviso de copyright.
