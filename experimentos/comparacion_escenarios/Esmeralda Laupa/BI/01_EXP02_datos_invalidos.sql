-- EXP03. SOLO EN COPIA LOCAL DE PRUEBA.
-- Ejecutar despues de 00_generar_lote_100_ventas.sql (sin cargar el lote al DM).
-- No modifica el procedimiento original; solo las nuevas ventas identificadas.
USE dbVentasLibreria;
GO
SET NOCOUNT ON;
SET IMPLICIT_TRANSACTIONS OFF;
SET XACT_ABORT ON;
IF @@TRANCOUNT<>0 THROW 51100, 'Usar una sesion sin transacciones abiertas.', 1;
IF OBJECT_ID('dbo.exp_i2_lote','U') IS NULL THROW 51101, 'Ejecutar el generador 00 primero.', 1;
IF (SELECT COUNT(*) FROM dbo.exp_i2_lote)<>100
   OR (SELECT COUNT(*) FROM dbo.venta WHERE estado='COMPLETADO')<>179
   OR (SELECT COUNT(*) FROM dbo.exp_i2_lote l JOIN dbo.ventaDetalle d ON d.fkVenta=l.idVenta AND d.fkProducto=l.fkProducto AND d.cantidad=l.cantidad AND d.precioVenta=l.precioVenta AND d.costoUnitario=l.costoUnitario)<>100
   OR (SELECT COUNT(*) FROM dbo.exp_i2_lote l JOIN dbo.ventaDetalle d ON d.fkVenta=l.idVenta)<>100
   OR (SELECT COUNT(*) FROM DM_Ventas_Libreria.dbo.fac_ventas)<>163
    THROW 51102, 'Se requiere un lote recien generado y el Data Mart inicial (163 lineas). Limpiar y regenerar.', 1;

-- Cinco casos de error: tres tasas del mismo error y dos tipos adicionales.
-- En cada caso se restaura el lote antes del siguiente, SIN actualizar el DM.
DECLARE @casos TABLE (orden INT PRIMARY KEY, escenario VARCHAR(70), tipo VARCHAR(15), n_error INT);
INSERT @casos VALUES
 (1,'B. 1% de ventas con precio cero','PRECIO',1),
 (2,'C. 5% de ventas con precio cero','PRECIO',5),
 (3,'D. 10% de ventas con precio cero','PRECIO',10),
 (4,'E. Una venta con cantidad NULL','NULO',1),
 (5,'F. Una venta con costo negativo','COSTO',1),
 (6,'G. Lote completo corregido','VALIDO',0);
DECLARE @res TABLE (
    orden INT, escenario VARCHAR(70), invalidas_lote INT, validas_lote INT,
    completadas_OLTP INT, lineas_OLTP INT, codigo_error INT NULL,
    estado_log VARCHAR(10) NULL, id_log INT NULL, duracion_ms INT NULL,
    transacciones_DM INT, nuevas_ventas_DM INT, lineas_DM INT,
    ventas_DM DECIMAL(14,2), costo_DM DECIMAL(14,2), utilidad_DM DECIMAL(14,2),
    cumple_esperado VARCHAR(3), mensaje NVARCHAR(500) NULL
);
DECLARE @orden INT=1,@escenario VARCHAR(70),@tipo VARCHAR(15),@n INT,
        @inv INT,@err INT,@logAntes INT,@log INT,@estado VARCHAR(10),@ms INT,
        @msg NVARCHAR(500),@trxDM INT,@nuevasDM INT,@linDM INT,
        @ventas DECIMAL(14,2),@costo DECIMAL(14,2),@utilidad DECIMAL(14,2);
SELECT 'A. Referencia inicial' AS escenario, COUNT(*) AS lineas_DM,
       COUNT(DISTINCT pk_venta) AS transacciones_DM, SUM(subTotal) AS ventas_DM,
       SUM(costo) AS costo_DM, SUM(utilidad) AS utilidad_DM
FROM DM_Ventas_Libreria.dbo.fac_ventas;

WHILE @orden<=6
BEGIN
    SELECT @escenario=escenario,@tipo=tipo,@n=n_error FROM @casos WHERE orden=@orden;
    -- La modificacion del escenario se confirma ANTES de llamar al ETL.
    -- Nunca ejecutar el ETL dentro de una transaccion externa.
    BEGIN TRY
        BEGIN TRANSACTION;
        IF @tipo='PRECIO'
            -- El CHECK original acepta 0; el ETL exige precio > 0.
            UPDATE d SET precioVenta=0 FROM dbo.ventaDetalle d JOIN dbo.exp_i2_lote l ON l.idVenta=d.fkVenta WHERE l.n<=@n;
        IF @tipo='NULO'
        BEGIN
            -- Solo para probar la defensa del ETL: permitir temporalmente NULL.
            ALTER TABLE dbo.ventaDetalle DROP CONSTRAINT CK_ventaDetalle_cantidad;
            ALTER TABLE dbo.ventaDetalle ALTER COLUMN cantidad INT NULL;
            ALTER TABLE dbo.ventaDetalle WITH CHECK ADD CONSTRAINT CK_ventaDetalle_cantidad CHECK (cantidad>0);
            UPDATE d SET cantidad=NULL FROM dbo.ventaDetalle d JOIN dbo.exp_i2_lote l ON l.idVenta=d.fkVenta WHERE l.n<=@n;
        END;
        IF @tipo='COSTO'
        BEGIN
            ALTER TABLE dbo.ventaDetalle NOCHECK CONSTRAINT CK_ventaDetalle_costo;
            UPDATE d SET costoUnitario=-10 FROM dbo.ventaDetalle d JOIN dbo.exp_i2_lote l ON l.idVenta=d.fkVenta WHERE l.n<=@n;
        END;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;

    SELECT @inv=COUNT(*) FROM dbo.ventaDetalle d JOIN dbo.exp_i2_lote l ON l.idVenta=d.fkVenta
    WHERE d.cantidad IS NULL OR d.cantidad<=0 OR d.precioVenta IS NULL OR d.precioVenta<=0 OR d.costoUnitario IS NULL OR d.costoUnitario<0;
    SELECT @escenario AS escenario,l.n AS orden_lote,d.fkVenta,d.fkProducto,d.cantidad,d.precioVenta,d.costoUnitario
    FROM dbo.ventaDetalle d JOIN dbo.exp_i2_lote l ON l.idVenta=d.fkVenta
    WHERE l.n<=CASE WHEN @n=0 THEN 5 ELSE @n END ORDER BY l.n;

    SELECT @logAntes=ISNULL(MAX(id_log),0) FROM DM_Ventas_Libreria.dbo.etl_log;
    SET @err=NULL; SET @log=NULL; SET @estado=NULL; SET @msg=NULL; SET @ms=NULL;
    BEGIN TRY
        EXEC DM_Ventas_Libreria.dbo.sp_carga_etl;
    END TRY
    BEGIN CATCH
        SET @err=ERROR_NUMBER(); SET @msg=ERROR_MESSAGE();
    END CATCH;
    SELECT TOP (1) @log=id_log,@estado=estado,@ms=duracion_ms,@msg=COALESCE(@msg,mensaje)
    FROM DM_Ventas_Libreria.dbo.etl_log WHERE id_log>@logAntes ORDER BY id_log DESC;
    SELECT @trxDM=COUNT(DISTINCT pk_venta),@linDM=COUNT(*),@ventas=SUM(subTotal),@costo=SUM(costo),@utilidad=SUM(utilidad)
    FROM DM_Ventas_Libreria.dbo.fac_ventas;
    SELECT @nuevasDM=COUNT(DISTINCT f.pk_venta) FROM DM_Ventas_Libreria.dbo.fac_ventas f JOIN dbo.exp_i2_lote l ON f.pk_venta=l.idVenta;
    INSERT @res
    SELECT @orden,@escenario,@inv,100-@inv,
           (SELECT COUNT(*) FROM dbo.venta WHERE estado='COMPLETADO'),
           (SELECT COUNT(*) FROM dbo.venta v JOIN dbo.ventaDetalle d ON d.fkVenta=v.idVenta WHERE v.estado='COMPLETADO'),
           @err,@estado,@log,@ms,@trxDM,@nuevasDM,@linDM,@ventas,@costo,@utilidad,
           CASE WHEN @n>0 AND @inv=@n AND @err=50002 AND @estado='ERROR' AND @trxDM=79 AND @linDM=163 AND @nuevasDM=0 AND @ventas=9031.77 AND @costo=5334.34 AND @utilidad=3697.43 THEN 'SI'
                WHEN @n=0 AND @inv=0 AND @err IS NULL AND @estado='EXITOSO' AND @trxDM=179 AND @linDM=263 AND @nuevasDM=100
                     AND @ventas=9031.77+(SELECT SUM(cantidad*precioVenta) FROM dbo.exp_i2_lote)
                     AND @costo=5334.34+(SELECT SUM(cantidad*costoUnitario) FROM dbo.exp_i2_lote)
                     AND @utilidad=3697.43+(SELECT SUM(cantidad*(precioVenta-costoUnitario)) FROM dbo.exp_i2_lote) THEN 'SI'
                ELSE 'NO' END,@msg;
    SELECT * FROM @res WHERE orden=@orden;
    SELECT @escenario AS escenario,* FROM DM_Ventas_Libreria.dbo.etl_log WHERE id_log=@log;

    -- Restaurar los valores validos y las restricciones tras cada escenario.
    BEGIN TRY
        BEGIN TRANSACTION;
        UPDATE d SET cantidad=l.cantidad,precioVenta=l.precioVenta,costoUnitario=l.costoUnitario
        FROM dbo.ventaDetalle d JOIN dbo.exp_i2_lote l ON l.idVenta=d.fkVenta AND l.fkProducto=d.fkProducto;
        IF @tipo='NULO'
        BEGIN
            ALTER TABLE dbo.ventaDetalle DROP CONSTRAINT CK_ventaDetalle_cantidad;
            ALTER TABLE dbo.ventaDetalle ALTER COLUMN cantidad INT NOT NULL;
            ALTER TABLE dbo.ventaDetalle WITH CHECK ADD CONSTRAINT CK_ventaDetalle_cantidad CHECK (cantidad>0);
        END;
        IF @tipo='COSTO'
            ALTER TABLE dbo.ventaDetalle WITH CHECK CHECK CONSTRAINT CK_ventaDetalle_costo;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
    -- Si el resultado es inesperado, conservar evidencia y no contaminar otros casos.
    IF EXISTS (SELECT 1 FROM @res WHERE orden=@orden AND cumple_esperado='NO')
    BEGIN
        SELECT * FROM @res ORDER BY orden;
        THROW 51103, 'Resultado distinto al esperado. Revisar evidencia; limpiar y regenerar antes de repetir.', 1;
    END;
    SET @orden+=1;
END;
SELECT 'RESUMEN EXP03' AS informe,* FROM @res ORDER BY orden;
SELECT name,is_disabled,is_not_trusted FROM sys.check_constraints WHERE parent_object_id=OBJECT_ID('dbo.ventaDetalle');
SELECT name,is_nullable FROM sys.columns WHERE object_id=OBJECT_ID('dbo.ventaDetalle') AND name='cantidad';
-- El lote queda valido y cargado. Guardar resultados; ejecutar 04 para limpiar.
