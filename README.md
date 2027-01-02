<p align="center">
  <img src="banner.png" alt="Mantenimiento de Windows: un robot con una llave inglesa junto a la ventana del programa" width="100%">
</p>

# Mantenimiento de Windows

Revisa el disco, repara Windows, libera espacio, actualiza tus programas y arregla la conexión desde una sola ventana, sin escribir comandos.

Es un único archivo `.bat`. No instala nada y solo usa herramientas que ya vienen con Windows, como `chkdsk`, `DISM`, `sfc`, `ipconfig`, `netsh` y `winget`.

![Probado en Windows 11 24H2](https://img.shields.io/badge/probado%20en-Windows%2011%2024H2-005FB8?style=for-the-badge)
![Un solo archivo .bat](https://img.shields.io/badge/un%20solo%20archivo-.bat-00A6D6?style=for-the-badge)
[![Licencia MIT](https://img.shields.io/badge/licencia-MIT-107C10?style=for-the-badge)](LICENSE)

**[⬇️ Descargar la última versión](https://github.com/robermgs/mantenimiento-windows/releases/latest/download/script_mantenimiento_robermgs_gui.bat)** · [Cómo se usa](#cómo-se-usa) · [Mantenimiento](#mantenimiento) · [Programas](#programas) · [Problemas de conexión](#problemas-de-conexión) · [Opciones delicadas](#opciones-delicadas) · [Antes de usarlo](#antes-de-usarlo)

## ¿Qué te pasa?

| Síntoma | Empieza por |
|---|---|
| 🐌 Windows se cuelga o da errores raros | [Mantenimiento](#mantenimiento), con todo marcado |
| 🔄 Las actualizaciones fallan | [Mantenimiento](#mantenimiento), con todo marcado |
| 💾 Te falta espacio en el disco | **Liberar espacio**, el paso 4 |
| 📦 Tienes programas sin actualizar | **Ver qué se puede actualizar**, que no instala nada |
| 🌐 No tienes Internet | **Comprobar la conexión**, que no cambia nada |
| 🔍 Una web concreta no carga | **Vaciar la caché de DNS** |

¿No te pasa nada? Entonces no hace falta que lo ejecutes cada semana.

## Cómo se usa

1. Descarga [la última versión](https://github.com/robermgs/mantenimiento-windows/releases/latest/download/script_mantenimiento_robermgs_gui.bat). Si quieres revisar antes el código, está en [`script_mantenimiento_robermgs_gui.bat`](script_mantenimiento_robermgs_gui.bat).
2. Ábrelo con doble clic y acepta el permiso de administrador.
3. Pulsa **Empezar** para hacer el mantenimiento o usa los botones de programas y de conexión.

> [!TIP]
> El mantenimiento puede tardar bastante y a ratos parecer parado. Es normal, y puedes seguir usando el equipo.

Al terminar, cada paso queda en un color:

- 🟢 **Verde:** todo bien.
- 🟠 **Ámbar:** hay algo que revisar.
- 🔴 **Rojo:** el paso ha fallado.

Si algo necesita atención, **Ver detalles** te lleva a la salida de ese paso. Todo se guarda en `mantenimiento.log`, junto al script.

## Mantenimiento

Los pasos se ejecutan en este orden, y puedes desmarcar los que no quieras:

| Paso | Para qué sirve | Comando |
|---|---|---|
| 1. Revisar el disco | Busca errores sin reiniciar el equipo | `chkdsk C: /scan` |
| 2. Reparar Windows | Arregla los componentes dañados | `DISM /Online /Cleanup-Image /RestoreHealth` |
| 3. Comprobar los archivos del sistema | Cambia los archivos dañados por copias en buen estado | `sfc /scannow` |
| 4. Liberar espacio | Borra componentes antiguos | `DISM /Online /Cleanup-Image /StartComponentCleanup` |

> [!NOTE]
> **El orden importa.** SFC saca las copias buenas del almacén de componentes, así que primero hay que reparar ese almacén con DISM. Si el paso 2 falla, el 4 se omite.

## Programas

Usa `winget`, el gestor de paquetes de Microsoft.

> [!NOTE]
> **¿De dónde salen los instaladores?** Normalmente, de la web oficial o del GitHub de cada fabricante, no de este repositorio. `winget` comprueba que el archivo descargado es el esperado (hash SHA256) antes de instalarlo. Las fichas con los enlaces están en un [catálogo público](https://github.com/microsoft/winget-pkgs) en el que colabora la comunidad. Para ver el enlace exacto de un programa: `winget show --id ID.DelPrograma`.

- **Ver qué se puede actualizar.** Muestra la lista sin instalar nada.
- **Actualizar los programas.** Enseña la lista, avisa de lo que se va a cerrar y actualiza uno a uno. Puedes desmarcar los que no quieras tocar y parar entre un programa y otro.

> [!WARNING]
> **Guarda tu trabajo antes de continuar.** Cada programa se cierra justo antes de actualizarse. Si tiene ventanas abiertas, se le pide que se cierre y tienes 30 segundos para responder si pregunta por guardar. Si no se cierra, se queda sin actualizar. Lo que siga en segundo plano sin ventana se cierra a la fuerza.

- **Acepta las licencias** de los programas marcados sin mostrarlas.
- **No siempre sabe qué está abierto.** Busca los procesos por la carpeta de instalación. Si Windows no la tiene registrada, no avisará, pero el instalador puede cerrar el programa igualmente.
- **Algunos programas no se pueden actualizar como administrador.** Saldrán como fallo y tendrás que actualizarlos desde el propio programa.
- **Con OBS Studio cierra también los programas que usen sus archivos**, por ejemplo los que tengan cargada su cámara virtual. Salen en la lista antes de continuar.
- **Si un programa no se actualiza, te dice el motivo:** lo usa otro programa, cambia de instalador, la versión nueva no es para tu equipo...
- **No vuelve a abrir** lo que ha cerrado.

Para que no toque nunca un programa concreto, fíjalo antes:

```bat
winget pin add --id ID.DelPrograma --blocking
```

## Problemas de conexión

Cada opción tiene su propio botón y se ejecuta sola, aparte del mantenimiento.

- **Comprobar la conexión.** Te dice dónde está el fallo sin cambiar nada. Lo revisa por partes: adaptador → router → Internet → DNS → proxy.
- **Vaciar la caché de DNS.** Útil si una web no carga o ha cambiado de servidor.

## Opciones delicadas

> [!CAUTION]
> **Pueden dejarte sin conexión o borrar configuración.** Úsalas solo si lo anterior no lo ha arreglado, y nunca si estás conectado en remoto.

En el programa están ocultas en un desplegable y cada una pide confirmación. Aquí también están escondidas:

<details>
<summary><b>Ver las 7 opciones delicadas, de menor a mayor riesgo</b></summary>

<br>

| | Opción | Qué hace | Riesgo |
|:-:|---|---|---|
| 🟡 | Vaciar la caché ARP | `netsh interface ip delete arpcache` | Un corte de unos segundos |
| 🟡 | Renovar la IP | `ipconfig /release` y `/renew` | Corta la conexión un momento |
| 🟠 | Cambiar los servidores DNS | Automático, Cloudflare o Google | En una empresa pueden fallar los nombres internos y la VPN |
| 🟠 | Quitar el proxy | Quita el de Windows y el de WinHTTP | En una empresa puedes quedarte sin Internet |
| 🔴 | Restablecer el firewall | `netsh advfirewall reset` | Borra todas tus reglas. Antes guarda una copia `.wfw` |
| 🔴 | Restablecer la red | `netsh winsock reset` y `netsh int ip reset` | Borra la IP y los DNS puestos a mano. Hay que reiniciar |
| 🔴 | Reinstalar los adaptadores | `netcfg -d` | Sin red hasta reiniciar. Borra adaptadores de VPN y máquinas virtuales |

**Recuperar las reglas del firewall.** Abre una consola como administrador y ejecuta:

```bat
netsh advfirewall import "ruta\firewall_FECHA.wfw"
```

</details>

## Requisitos

- Windows 11 o Windows 10. Probado en Windows 11 24H2. En Windows 10 está sin probar.
- Permisos de administrador.
- Conexión a Internet para actualizar programas y para el paso 2, porque DISM suele descargar los archivos de Windows Update.
- `winget` para actualizar programas. Viene con Windows 11. Si falta, instala **Instalador de aplicación** desde Microsoft Store.

## Antes de usarlo

> [!WARNING]
> **Liberar espacio no se puede deshacer.** Después no podrás desinstalar algunas actualizaciones. Si quieres conservar esa opción, desmarca el paso 4.

- **No repara el disco.** Si el paso 1 encuentra errores, te indica el comando para corregirlos.
- **Revisa el registro antes de compartirlo.** Incluye el nombre del equipo y, si usas las opciones de red, también direcciones IP y MAC o los datos del proxy.
- **No cierres la ventana a mitad de un paso.** Usa **Parar tras este paso** para que termine bien.
- **Tu antivirus puede avisar.** El `.bat` abre PowerShell y pide permisos de administrador. El código está completo en el archivo: revísalo antes de ejecutarlo.

## Errores habituales

| Error | Qué significa | Qué hacer |
|---|---|---|
| `0x800f0806` | Windows tiene operaciones pendientes | Reinicia (no apagues) y repite el paso |
| `0x800f081f` | DISM no encuentra los archivos para reparar | Comprueba la conexión. En equipos con WSUS puede hacer falta una ISO de la misma versión y el parámetro `/Source` |

## Aviso

Se ofrece tal cual, sin garantía. Haz copia de seguridad de lo importante antes de reparar un equipo que ya da problemas.

Publicado con licencia [MIT](LICENSE).
