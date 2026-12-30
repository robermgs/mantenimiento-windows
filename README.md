<p align="center">
  <img src="banner.png" alt="Mantenimiento de Windows: un robot con una llave inglesa junto a la ventana del programa" width="100%">
</p>

# Mantenimiento de Windows

Revisa el disco, repara Windows y libera espacio desde una sola ventana, sin escribir comandos.

Es un único archivo `.bat`. No instala nada y solo usa herramientas que ya vienen con Windows: `chkdsk`, `DISM` y `sfc`.

![Windows 10 y 11](https://img.shields.io/badge/Windows-10%20y%2011-005FB8?style=for-the-badge)
![Un solo archivo .bat](https://img.shields.io/badge/un%20solo%20archivo-.bat-00A6D6?style=for-the-badge)
[![Licencia MIT](https://img.shields.io/badge/licencia-MIT-107C10?style=for-the-badge)](LICENSE)

**[⬇️ Ir a la descarga](script_mantenimiento_robermgs_gui.bat)** · [Cómo se usa](#cómo-se-usa) · [Antes de usarlo](#antes-de-usarlo) · [Problemas habituales](#problemas-habituales)

## Qué hace

Los pasos se ejecutan en este orden, y puedes desmarcar los que no quieras:

| Paso | Para qué sirve | Comando |
|---|---|---|
| 1. Revisar el disco | Busca errores sin reiniciar el equipo | `chkdsk C: /scan` |
| 2. Reparar Windows | Arregla los componentes dañados | `DISM /Online /Cleanup-Image /RestoreHealth` |
| 3. Comprobar los archivos del sistema | Cambia los archivos dañados por copias en buen estado | `sfc /scannow` |
| 4. Liberar espacio | Borra componentes antiguos | `DISM /Online /Cleanup-Image /StartComponentCleanup` |

> [!NOTE]
> **El orden importa.** SFC saca las copias buenas del almacén de componentes, así que primero hay que reparar ese almacén con DISM. Si el paso 2 falla, el 4 se omite.

## Cómo se usa

1. Abre [`script_mantenimiento_robermgs_gui.bat`](script_mantenimiento_robermgs_gui.bat) y pulsa **Download raw file**, arriba a la derecha.
2. Ábrelo con doble clic y acepta el permiso de administrador.
3. Pulsa **Empezar**.

> [!TIP]
> Puede tardar bastante y a ratos parecer parado. Es normal, y puedes seguir usando el equipo.

Al terminar, cada paso queda en verde, ámbar o rojo. Si algo necesita atención, **Ver detalles** te lleva a la salida de ese paso. Todo se guarda en `mantenimiento.log`, junto al script.

## Requisitos

- Windows 11 o Windows 10.
- Permisos de administrador.
- Conexión a Internet para el paso 2, porque DISM suele descargar los archivos de Windows Update.

## Antes de usarlo

> [!WARNING]
> **Liberar espacio no se puede deshacer.** Después no podrás desinstalar algunas actualizaciones. Si quieres conservar esa opción, desmarca el paso 4.

- **No repara el disco.** Si el paso 1 encuentra errores, te indica el comando para corregirlos.
- **No cierres la ventana a mitad de un paso.** Usa **Parar tras este paso** para que termine bien.
- **Tu antivirus puede avisar.** El `.bat` abre PowerShell y pide permisos de administrador. El código está completo en el archivo: revísalo antes de ejecutarlo.

## Problemas habituales

| Error | Qué significa | Qué hacer |
|---|---|---|
| `0x800f0806` | Windows tiene operaciones pendientes | Reinicia (no apagues) y repite el paso |
| `0x800f081f` | DISM no encuentra los archivos para reparar | Comprueba la conexión. En equipos con WSUS puede hacer falta una ISO de la misma versión y el parámetro `/Source` |

## ¿Cada cuánto conviene usarlo?

Cuando haya síntomas: cuelgues, errores al actualizar o archivos dañados. No hace falta ejecutarlo cada semana.

## Aviso

Se ofrece tal cual, sin garantía. Haz copia de seguridad de lo importante antes de reparar un equipo que ya da problemas.
