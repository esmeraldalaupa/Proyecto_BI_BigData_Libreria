# EXP-BI-02 | Evaluación del ETL ante datos nulos e inválidos

**Solución:** BI · **Responsable:** integrante 2 · **Componente evaluado:** ETL en SQL Server.

## 1. Objetivo

Evaluar la capacidad del procedimiento almacenado `dbo.sp_carga_etl` para detectar datos inválidos en un lote de nuevas ventas, evitar que se incorporen al Data Mart y recuperar la carga una vez corregidas las inconsistencias.

**Pregunta experimental:** ¿Cómo responde el ETL cuando se introducen diferentes tipos y proporciones de datos inválidos en un lote de 100 ventas nuevas?

## 2. Diseño experimental

Se conserva el procedimiento ETL original. Se generan 100 ventas sintéticas completadas, cada una con una línea de detalle y dos unidades. La tabla auxiliar `dbVentasLibreria.dbo.exp_i2_lote` identifica las ventas nuevas y conserva los valores válidos para restaurarlas. Las ventas históricas no se alteran.

- **Variable independiente:** tipo y cantidad de registros inválidos del nuevo lote (precio cero, cantidad nula y costo negativo).
- **Variables dependientes:** estado de ejecución, código de error, transacciones y líneas cargadas, importes almacenados y duración del ETL.
- **Controles:** mismo lote sintético, mismo procedimiento ETL, misma configuración de SQL Server y restauración de los datos entre escenarios. Todos los casos inválidos parten de la última carga válida de 79 transacciones y 163 líneas.

| Indicador | Dataset original | Lote adicional válido | Total tras cargar el lote corregido |
|---|---:|---:|---:|
| Transacciones completadas | 79 | 100 | 179 |
| Líneas de detalle | 163 | 100 | 263 |
| Unidades | 484 | 200 | 684 |
| Ventas (S/) | 9 031,77 | 2 840,00 | 11 871,77 |
| Costo (S/) | 5 334,34 | 1 760,00 | 7 094,34 |
| Utilidad (S/) | 3 697,43 | 1 080,00 | 4 777,43 |

## 3. Requisitos y archivos

- SQL Server y SQL Server Management Studio (SSMS).
- Bases `dbVentasLibreria` y `DM_Ventas_Libreria` con el dataset original y el ETL instalado.
- Copia local independiente y respaldada de ambas bases. No ejecutar sobre datos de producción ni mientras esté activa otra carga ETL o la tarea programada.

Si las bases no existen, ejecutar los scripts originales del proyecto, en este orden: `bi/sql/OLTP/1_creacionOLTP.sql`, `bi/sql/OLTP/2_dataset.original.sql`, `bi/sql/1_crearDataMart.sql` y `bi/sql/2_cargaETL.sql`. Adaptar las rutas físicas de los archivos de base de datos si corresponde. No recrear las bases si ya están preparadas.

| Archivo | Descripción |
|---|---|
| [00_generar_lote_100_ventas.sql](00_generar_lote_100_ventas.sql) | Ejecuta la carga inicial y genera 100 nuevas ventas válidas sin cargarlas al Data Mart. |
| [01_EXP02_datos_invalidos.sql](01_EXP02_datos_invalidos.sql) | Introduce errores de forma controlada, ejecuta el ETL, verifica los resultados reales y restaura los valores y restricciones. |
| [04_limpiar_lote.sql](04_limpiar_lote.sql) | Elimina exclusivamente el lote experimental, restablece las restricciones y ejecuta el ETL original para recuperar el dataset inicial. |

## 4. Procedimiento de ejecución

1. Abrir `00_generar_lote_100_ventas.sql` en SSMS y ejecutar el archivo completo (F5). Verificar que existan 179 ventas completadas en el OLTP y 79 transacciones en el Data Mart. Guardar la evidencia del lote generado.
2. **No ejecutar el ETL manualmente después del generador.** Si se carga el lote antes de tiempo, ejecutar el script de limpieza y regenerarlo.
3. Ejecutar el archivo completo `01_EXP02_datos_invalidos.sql`. El script aplica sucesivamente precios cero al 1 %, 5 % y 10 % del lote, una cantidad nula y un costo negativo. Restaura los valores válidos antes de cada nuevo caso. Para introducir NULL y costos negativos se flexibilizan temporalmente las restricciones correspondientes del OLTP y después se restablecen.
4. Revisar los resultados de cada escenario, el código 50002, las filas de `dbo.etl_log`, la tabla `RESUMEN EXP02` y el estado final de las restricciones. El último escenario ejecuta el ETL con las 100 ventas corregidas.
5. Guardar capturas y exportar la tabla resumen a CSV antes de ejecutar `04_limpiar_lote.sql`. Verificar que el Data Mart retorne a 79 transacciones, 163 líneas y S/ 9 031,77 en ventas.

### Fragmento de código relevante

El ETL original verifica los campos que intervienen en las mediciones comerciales:

```sql
WHEN D.cantidad IS NULL OR D.cantidad <= 0
  OR D.precioVenta IS NULL OR D.precioVenta <= 0
  OR D.costoUnitario IS NULL OR D.costoUnitario < 0
THEN 1 ELSE 0 END
```

Cuando identifica inconsistencias, interrumpe la carga mediante `THROW 50002`. No se elimina ni modifica este control durante el experimento.

## 5. Resultados y comparación

### Resultados registrados en la bitácora (01/12/2026)

La captura de `etl_log` obtenida durante la ejecución registra los siguientes escenarios:

| Escenario | Registros inválidos introducidos | ID de log | Estado observado | Duración (ms) |
|---|---:|---:|---|---:|
| B. Precio cero (1 %) | 1 | 16 | ERROR | 88 |
| C. Precio cero (5 %) | 5 | 17 | ERROR | 5 |
| D. Precio cero (10 %) | 10 | 18 | ERROR | 2 |
| E. Cantidad NULL | 1 | 19 | ERROR | 9 |
| F. Costo negativo | 1 | 20 | ERROR | 28 |
| G. Lote corregido | 0 | 21 | EXITOSO | 271 |

En los cinco casos inválidos, el log presenta 263 líneas y 179 transacciones de origen, con las columnas de destino en `NULL`. Esto indica que la ejecución se interrumpió antes de completar la carga; no significa que el Data Mart esté vacío. Tras la corrección se registraron 263 líneas, 179 transacciones y cero líneas rechazadas, con importes de origen y destino coincidentes: S/ 11 871,77 en ventas, S/ 7 094,34 en costo y S/ 4 777,43 en utilidad.

### Criterios de aceptación y verificación directa

| Escenario | Ventas válidas del lote | Nuevas cargadas esperadas | Transacciones DM esperadas | Líneas DM esperadas | Código esperado |
|---|---:|---:|---:|---:|---|
| B. Precio cero (1 %) | 99 | 0 | 79 | 163 | 50002 |
| C. Precio cero (5 %) | 95 | 0 | 79 | 163 | 50002 |
| D. Precio cero (10 %) | 90 | 0 | 79 | 163 | 50002 |
| E. Cantidad NULL | 99 | 0 | 79 | 163 | 50002 |
| F. Costo negativo | 99 | 0 | 79 | 163 | 50002 |
| G. Lote corregido | 100 | 100 | 179 | 263 | Sin error |

El script consulta directamente `fac_ventas` después de cada ejecución y verifica que `cumple_esperado` sea `SI`. La captura disponible de la bitácora confirma los cinco errores y la carga final; para acreditar los códigos de error y la conservación efectiva de las 79 transacciones durante cada rechazo, adjuntar también `RESUMEN EXP02`. Verificar al final `is_disabled = 0`, `is_not_trusted = 0` e `is_nullable = 0` para `cantidad`.

Las duraciones corresponden a una ejecución por escenario; no se utilizan para establecer conclusiones de rendimiento ni se presentan como promedios de repeticiones.

## 6. Evidencias

Guardar en la carpeta `evidencias/` las siguientes capturas o exportaciones. Los nombres son sugeridos y deben corresponder a los archivos reales que se incorporen al repositorio.

| Evidencia sugerida | Contenido |
|---|---|
| `01_lote_generado.png` | Lote de 100 ventas y conteos iniciales. |
| `02_datos_invalidos.png` | Registros con precio cero, cantidad NULL y costo negativo (pueden ser varias capturas). |
| `03_validacion_50002.png` | Fragmento del ETL original que detecta datos inválidos. |
| `04_etl_log.png` | Bitácora de las ejecuciones 16 a 21. |
| `05_resumen_exp02.png` o `.csv` | Comparación de todos los escenarios y verificación del Data Mart. |
| `06_restauracion.png` | Restricciones restablecidas y recuperación del estado original. |

Para consultar la bitácora de la ejecución documentada:

```sql
USE DM_Ventas_Libreria;
SELECT *
FROM dbo.etl_log
WHERE id_log BETWEEN 16 AND 21
ORDER BY id_log;
```

En una nueva ejecución, utilizar los identificadores de log que devuelva el script, pues pueden variar. Registrar también el responsable, la versión del código, la fecha y la configuración del entorno (`SELECT @@VERSION;`).

## 7. Análisis y conclusión

La bitácora evidencia que el ETL original detecta las inconsistencias introducidas y rechaza los cinco intentos de carga, incluso cuando solo una de las 100 ventas nuevas contiene un valor inválido. Tras corregir el lote, la carga se completa con los importes y conteos esperados. El comportamiento del procedimiento es de rechazo integral ante datos inválidos, no de corrección automática ni de carga parcial de las ventas válidas. La verificación directa del Data Mart en la tabla resumen permite acreditar que la última carga correcta se conserva durante los rechazos.

El experimento evalúa calidad de datos y recuperación del proceso ETL sobre datos sintéticos; no demuestra mejoras de rendimiento ni resultados comerciales de una librería real.

## 8. Repetición y limpieza

Ejecutar la limpieza antes de repetir la prueba o iniciar otro experimento. Los identificadores `IDENTITY` pueden avanzar y el historial de `etl_log` se conserva. Ante un error inesperado 51xxx, un resultado `NO` o una interrupción, detener la prueba, guardar la evidencia y recuperar el estado inicial mediante el script de limpieza si la tabla auxiliar es válida; de lo contrario, restaurar los respaldos. No se requieren Python, Power BI ni el Programador de tareas para esta demostración.

> **Nota de numeración:** Las evidencias de la ejecución del 01/12/2026 pueden mostrar el identificador anterior del experimento. Los resultados, identificadores de bitácora y códigos de error son los mismos; únicamente se ha actualizado la numeración documental y del código experimental. Las nuevas ejecuciones mostrarán la numeración actual.
