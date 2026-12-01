-- Limpieza EXP08. SOLO COPIA DE PRUEBA.
-- Ejecutar al terminar cada demostracion o si debe repetirse.
-- Elimina exclusivamente las ventas identificadas en exp_i4_lote.
USE dbVentasLibreria;
GO
SET NOCOUNT ON;
SET IMPLICIT_TRANSACTIONS OFF;
SET XACT_ABORT ON;
IF @@TRANCOUNT<>0 THROW 51300,'Usar una sesion sin transacciones abiertas.',1;
IF OBJECT_ID('dbo.exp_i4_lote','U') IS NULL
    THROW 51301,'No existe la tabla que identifica el lote. No se eliminara ninguna venta.',1;
IF (SELECT COUNT(*) FROM dbo.exp_i4_lote)<>100
    THROW 51302,'El identificador del lote no contiene 100 ventas. Revisar antes de limpiar.',1;
BEGIN TRY
    BEGIN TRANSACTION;
    DELETE d FROM dbo.ventaDetalle d JOIN dbo.exp_i4_lote l ON d.fkVenta=l.idVenta;
    DELETE v FROM dbo.venta v JOIN dbo.exp_i4_lote l ON v.idVenta=l.idVenta;
    DROP TABLE dbo.exp_i4_lote;
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
EXEC DM_Ventas_Libreria.dbo.sp_carga_etl;
SELECT 'Limpieza: OLTP' AS etapa,COUNT(*) AS ventas_totales,
       SUM(CASE WHEN estado='COMPLETADO' THEN 1 ELSE 0 END) AS completadas FROM dbo.venta;
SELECT 'Limpieza: Data Mart' AS etapa,COUNT(*) AS lineas,COUNT(DISTINCT pk_venta) AS transacciones,
       SUM(subTotal) AS ventas,SUM(costo) AS costo,SUM(utilidad) AS utilidad
FROM DM_Ventas_Libreria.dbo.fac_ventas;
SELECT TOP (1) * FROM DM_Ventas_Libreria.dbo.etl_log ORDER BY id_log DESC;
-- Se conservan los logs, y los contadores IDENTITY pueden haber avanzado.
-- Los procedimientos experimentales se conservan para repetir EXP08; no reemplazan al original.
