-- Limpieza compartida. SOLO COPIA DE PRUEBA.
-- Ejecutar al terminar cada demostracion o si debe repetirse.
-- Elimina exclusivamente las ventas identificadas en este experimento.

USE dbVentasLibreria;
GO
SET NOCOUNT ON;
SET IMPLICIT_TRANSACTIONS OFF;
SET XACT_ABORT ON;
IF @@TRANCOUNT<>0 THROW 51300,'Usar una sesion sin transacciones abiertas.',1;
IF OBJECT_ID('dbo.exp_i2_lote','U') IS NULL
    THROW 51301,'No existe la tabla que identifica el lote. No se eliminara ninguna venta.',1;
IF (SELECT COUNT(*) FROM dbo.exp_i2_lote)<>100
    THROW 51302,'El identificador del lote no contiene 100 ventas. Revisar antes de limpiar.',1;
BEGIN TRY
    BEGIN TRANSACTION;
    DELETE d FROM dbo.ventaDetalle d JOIN dbo.exp_i2_lote l ON d.fkVenta=l.idVenta;
    DELETE v FROM dbo.venta v JOIN dbo.exp_i2_lote l ON v.idVenta=l.idVenta;
    -- Recuperar las restricciones originales aun si se interrumpio EXP03 tras introducir un error.
    IF EXISTS (SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID('dbo.ventaDetalle') AND name='cantidad' AND is_nullable=1)
    BEGIN
        IF OBJECT_ID('dbo.CK_ventaDetalle_cantidad','C') IS NOT NULL
            ALTER TABLE dbo.ventaDetalle DROP CONSTRAINT CK_ventaDetalle_cantidad;
        ALTER TABLE dbo.ventaDetalle ALTER COLUMN cantidad INT NOT NULL;
    END;
    IF OBJECT_ID('dbo.CK_ventaDetalle_cantidad','C') IS NULL
        ALTER TABLE dbo.ventaDetalle WITH CHECK ADD CONSTRAINT CK_ventaDetalle_cantidad CHECK (cantidad>0);
    ALTER TABLE dbo.ventaDetalle WITH CHECK CHECK CONSTRAINT CK_ventaDetalle_cantidad;
    ALTER TABLE dbo.ventaDetalle WITH CHECK CHECK CONSTRAINT CK_ventaDetalle_costo;
    ALTER TABLE dbo.ventaDetalle WITH CHECK CHECK CONSTRAINT CK_ventaDetalle_precio;
    DROP TABLE dbo.exp_i2_lote;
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
SELECT name,is_disabled,is_not_trusted FROM sys.check_constraints WHERE parent_object_id=OBJECT_ID('dbo.ventaDetalle');
SELECT name,is_nullable FROM sys.columns WHERE object_id=OBJECT_ID('dbo.ventaDetalle') AND name='cantidad';
-- Se conservan los logs, y los contadores IDENTITY pueden haber avanzado.
-- El procedimiento experimental se conserva para repetir EXP04; no reemplaza al original.
