# EXP-BI-05 | Alteración de fórmulas de transformación del ETL

**Solución:** BI · **Responsable:** integrante 4 · **Componente evaluado:** transformación y conciliación monetaria en SQL Server.

## 1. Objetivo

Demostrar la importancia de la validación de conciliación monetaria 50008 ante errores de cálculo producidos durante la carga al Data Mart, incluso cuando la cantidad de transacciones, líneas y unidades permanece correcta.

**Pregunta experimental:** ¿Qué sucede con los indicadores comerciales si se altera una fórmula de transformación y se desactiva el control que compara los importes del origen y destino?

## 2. Diseño experimental

Se generan 100 ventas sintéticas válidas con dos unidades por venta. Ambas variantes experimentales incrementan en S/ 1,00 el precio unitario utilizado para calcular el subtotal y la utilidad de las ventas nuevas, sin modificar sus precios en el OLTP. La tabla auxiliar `dbVentasLibreria.dbo.exp_i4_lote` identifica el lote. La única diferencia entre ambas variantes es la presencia o ausencia de la validación 50008.

- **Variable independiente:** configuración del ETL (original, fórmula incorrecta con control monetario y fórmula incorrecta sin control monetario).
- **Variables dependientes:** estado de ejecución, código de error, transacciones, líneas, unidades, importes almacenados, diferencias monetarias y cantidad de ventas con importes incorrectos.
- **Controles:** mismo dataset, mismo error de cálculo en las dos variantes, mismas condiciones de ejecución y conservación de los demás controles del ETL, incluido el manejo transaccional.

| Indicador | Dataset original | Lote adicional válido | Total de referencia |
|---|---:|---:|---:|
| Transacciones completadas | 79 | 100 | 179 |
| Líneas de detalle | 163 | 100 | 263 |
| Unidades | 484 | 200 | 684 |
| Ventas (S/) | 9 031,77 | 2 840,00 | 11 871,77 |
| Costo (S/) | 5 334,34 | 1 760,00 | 7 094,34 |
| Utilidad (S/) | 3 697,43 | 1 080,00 | 4 777,43 |

## 3. Requisitos y archivos

- SQL Server y SQL Server Management Studio (SSMS).
- Bases `dbVentasLibreria` y `DM_Ventas_Libreria` con el dataset original y el procedimiento `dbo.sp_carga_etl` instalado.
- Copia local independiente y respaldada de ambas bases. Suspender las cargas concurrentes y la tarea programada. No utilizar una base de producción.

Si las bases no existen, ejecutar los scripts originales del proyecto en este orden: `bi/sql/OLTP/1_creacionOLTP.sql`, `bi/sql/OLTP/2_dataset.original.sql`, `bi/sql/1_crearDataMart.sql` y `bi/sql/2_cargaETL.sql`. Adaptar las rutas físicas si corresponde. No recrear las bases si ya están preparadas.

| Archivo | Descripción |
|---|---|
| [00_EXP05_generar_lote_100_ventas.sql](00_EXP05_generar_lote_100_ventas.sql) | Genera las 100 ventas sintéticas válidas e identifica el lote. |
| [01_EXP05_crear_etl_experimentales.sql](01_EXP05_crear_etl_experimentales.sql) | Crea las dos variantes del ETL con fórmulas incorrectas, una con y otra sin la validación 50008. No reemplaza el procedimiento original. |
| [02_EXP05_comparar_formulas.sql](02_EXP05_comparar_formulas.sql) | Ejecuta los cuatro escenarios, compara los importes realmente almacenados, registra los resultados y recupera los valores correctos. |
| [03_EXP05_limpiar_lote.sql](03_EXP05_limpiar_lote.sql) | Elimina únicamente las ventas del lote experimental y recupera el dataset inicial mediante el ETL original. |

## 4. Procedimiento de ejecución

1. Ejecutar `00_EXP05_generar_lote_100_ventas.sql` completo en SSMS (F5). Verificar la generación de las 100 ventas y los conteos: 179 transacciones completadas en el OLTP y 79 en el Data Mart. No ejecutar manualmente el ETL después del generador.
2. Ejecutar `01_EXP05_crear_etl_experimentales.sql`. Se crean los procedimientos `dbo.sp_carga_etl_exp05_con_control` y `dbo.sp_carga_etl_exp05_sin_control`. Conservar el original `dbo.sp_carga_etl`.
3. Ejecutar el archivo completo `02_EXP05_comparar_formulas.sql`. Este realiza automáticamente cuatro escenarios: A) ETL original de referencia, B) fórmula incorrecta con control 50008, C) fórmula incorrecta sin control 50008 y D) recuperación con el ETL original.
4. Revisar la tabla `RESUMEN EXP05`, la comparación individual de cinco ventas y `Logs de EXP05`. Comprobar que `cumple_esperado` sea `SI` en los cuatro escenarios.
5. Guardar las capturas y exportar los resultados a CSV. Ejecutar `03_EXP05_limpiar_lote.sql` para recuperar las 79 transacciones, 163 líneas y los importes históricos originales.

### Fragmentos de código relevantes

**Fórmulas originales** de subtotal, costo y utilidad en la inserción de `fac_ventas`:

```sql
D.cantidad * D.precioVenta,
D.cantidad * D.costoUnitario,
D.cantidad * (D.precioVenta - D.costoUnitario)
```

**Fórmulas experimentales** (ambas variantes):

```sql
D.cantidad * (D.precioVenta + CASE WHEN L.idVenta IS NOT NULL THEN 1 ELSE 0 END),
D.cantidad * D.costoUnitario,
D.cantidad * (D.precioVenta + CASE WHEN L.idVenta IS NOT NULL THEN 1 ELSE 0 END - D.costoUnitario)
```

El alias `L` corresponde a la tabla auxiliar del lote, incorporada mediante `LEFT JOIN`. Así, el error afecta únicamente las 100 ventas nuevas. El costo se mantiene sin cambios.

El procedimiento con control conserva el `THROW 50008` que se activa si las diferencias entre ventas, costos o utilidades del origen y el destino superan la tolerancia de 0,01. El procedimiento sin control omite ese bloque, manteniendo los demás controles y las mismas fórmulas experimentales.

## 5. Resultados obtenidos

Ejecución documentada el **01/12/2026**, según las tablas `RESUMEN EXP05` y `Logs de EXP05` de SSMS.

| Indicador | A. Original | B. Con control | C. Sin control | D. Recuperación |
|---|---:|---:|---:|---:|
| ID de log | 27 | 28 | 29 | 30 |
| Estado | EXITOSO | ERROR | EXITOSO | EXITOSO |
| Código de error | — | 50008 | — | — |
| Transacciones DM | 179 | 179 | 179 | 179 |
| Líneas DM | 263 | 263 | 263 | 263 |
| Unidades DM | 684 | 684 | 684 | 684 |
| Ventas DM (S/) | 11 871,77 | 11 871,77 | 12 071,77 | 11 871,77 |
| Costo DM (S/) | 7 094,34 | 7 094,34 | 7 094,34 | 7 094,34 |
| Utilidad DM (S/) | 4 777,43 | 4 777,43 | 4 977,43 | 4 777,43 |
| Diferencia en ventas (S/) | 0,00 | 0,00 | 200,00 | 0,00 |
| Diferencia en utilidad (S/) | 0,00 | 0,00 | 200,00 | 0,00 |
| Nuevas ventas cargadas | 100 | 100 | 100 | 100 |
| Nuevas ventas con importe incorrecto | 0 | 0 | 100 | 0 |
| Cumple resultado esperado | SI | SI | SI | SI |

**Interpretación de la bitácora:** en B, el log 28 registra los importes incorrectos de la carga intentada, antes de la reversión. La tabla resumen verifica que esos importes no quedaron almacenados. En C, el log 29 declara `EXITOSO` y cero líneas rechazadas, aunque las ventas y la utilidad de destino difieren en S/ 200,00 respecto del origen.

### Comparación individual de las ventas (escenario C)

| Orden en el lote | Cantidad | Venta OLTP (S/) | Venta DM (S/) | Diferencia (S/) | Utilidad OLTP (S/) | Utilidad DM (S/) |
|---:|---:|---:|---:|---:|---:|---:|
| 1 | 2 | 15,00 | 17,00 | 2,00 | 6,00 | 8,00 |
| 2 | 2 | 34,00 | 36,00 | 2,00 | 10,00 | 12,00 |
| 3 | 2 | 60,00 | 62,00 | 2,00 | 24,00 | 26,00 |
| 4 | 2 | 12,00 | 14,00 | 2,00 | 5,00 | 7,00 |
| 5 | 2 | 21,00 | 23,00 | 2,00 | 9,00 | 11,00 |

Los cinco ejemplos corresponden a los primeros registros del lote y confirman el efecto de S/ 2,00 por venta. En total, las 200 unidades provocan una sobreestimación de S/ 200,00, equivalente al 1,68 % de las ventas y al 4,19 % de la utilidad de referencia. El costo no se altera.

## 6. Evidencias

Guardar las capturas y exportaciones en `evidencias/`. Los nombres de archivo son sugeridos; deben corresponder a los archivos que se incorporen al repositorio.

| Evidencia sugerida | Contenido |
|---|---|
| `01_lote_generado.png` | Lote de 100 ventas sintéticas válidas. |
| `02_formulas_transformacion.png` | Comparación de fórmulas originales y experimentales. |
| `03_control_50008.png` | Validación presente en una variante y eliminada en la otra. |
| `04_error_con_control.png` | Error 50008 y conservación de importes correctos en B. |
| `05_comparacion_individual.png` | Cinco ventas con diferencias de S/ 2,00 en C. |
| `06_resumen_exp05.png` o `.csv` | Resultados de los cuatro escenarios. |
| `07_etl_log.png` | Registros de las ejecuciones 27 a 30. |
| `08_recuperacion.png` | Recuperación del importe correcto en D y, si se incluye otra captura, limpieza del lote. |

Consulta de la bitácora para la ejecución documentada:

```sql
USE DM_Ventas_Libreria;
SELECT *
FROM dbo.etl_log
WHERE id_log BETWEEN 27 AND 30
ORDER BY id_log;
```

Los IDs varían en otras ejecuciones: utilizar los que devuelva el script. Registrar fecha, responsable, versión del código y configuración de SQL Server (`SELECT @@VERSION;`).

## 7. Análisis y conclusión

El experimento confirma que la coincidencia en la cantidad de transacciones, líneas de detalle y unidades no garantiza la exactitud de los importes del ETL. La variante con conciliación monetaria detectó el error 50008 y revirtió la carga mediante `ROLLBACK`, conservando los valores correctos. Sin ese control, la misma fórmula incorrecta generó una carga declarada exitosa con 100 ventas afectadas y una sobreestimación de S/ 200,00 en ventas y utilidad. La ejecución posterior del ETL original recuperó los importes correctos.

Los resultados justifican el control de conciliación monetaria como mecanismo de protección de la exactitud de los indicadores comerciales. Se trata de una prueba controlada sobre datos sintéticos, no de una evaluación de rendimiento ni de una medición de impacto comercial real.

## 8. Repetición y limpieza

Ejecutar `03_EXP05_limpiar_lote.sql` antes de repetir el experimento o iniciar otra prueba. El script conserva el historial de `etl_log` y los procedimientos experimentales; los contadores `IDENTITY` pueden avanzar. Si un escenario muestra `NO`, documentar el resultado, verificar la recuperación y no continuar hasta restablecer el estado inicial. Si se interrumpe el proceso, utilizar el ETL original o restaurar los respaldos según el estado de las bases. No publicar ni consumir desde el dashboard los datos temporalmente incorrectos. No se requieren Python, Power BI ni el Programador de tareas para la demostración.

> **Nota de numeración:** Las evidencias de la ejecución del 01/12/2026 pueden mostrar el identificador anterior del experimento. Los resultados, identificadores de bitácora y códigos de error son los mismos; únicamente se ha actualizado la numeración documental y del código experimental. Las nuevas ejecuciones mostrarán la numeración actual.
