-- SOLO COPIA LOCAL RESPALDADA. Ejecutar 00 y 01 primero. Sin ETL concurrentes.
USE DM_Ventas_Libreria;
GO
SET NOCOUNT ON;
SET IMPLICIT_TRANSACTIONS OFF;
IF @@TRANCOUNT<>0 THROW 51801,'Cerrar las transacciones abiertas.',1;
IF OBJECT_ID('dbo.sp_carga_etl_exp08_con_control','P') IS NULL
   OR OBJECT_ID('dbo.sp_carga_etl_exp08_sin_control','P') IS NULL
    THROW 51802,'Ejecutar 01_EXP08_crear_etl_experimentales.sql.',1;
IF OBJECT_ID('dbVentasLibreria.dbo.exp_i4_lote','U') IS NULL
    THROW 51803,'Ejecutar 00_EXP08_generar_lote_100_ventas.sql.',1;
IF (SELECT COUNT(*) FROM dbVentasLibreria.dbo.exp_i4_lote)<>100
   OR (SELECT COUNT(*) FROM dbVentasLibreria.dbo.venta WHERE estado='COMPLETADO')<>179
   OR NOT EXISTS (SELECT 1 FROM dbVentasLibreria.dbo.venta v
       JOIN dbVentasLibreria.dbo.ventaDetalle d ON d.fkVenta=v.idVenta
       WHERE v.estado='COMPLETADO'
       HAVING COUNT(*)=263 AND SUM(d.cantidad)=684 AND SUM(d.cantidad*d.precioVenta)=11871.77
          AND SUM(d.cantidad*d.costoUnitario)=7094.34
          AND SUM(d.cantidad*(d.precioVenta-d.costoUnitario))=4777.43)
    THROW 51804,'El origen no corresponde al dataset previsto.',1;
IF EXISTS (SELECT 1 FROM dbVentasLibreria.dbo.exp_i4_lote l
    LEFT JOIN dbVentasLibreria.dbo.venta v ON v.idVenta=l.idVenta
    LEFT JOIN dbVentasLibreria.dbo.ventaDetalle d ON d.fkVenta=l.idVenta
    WHERE v.idVenta IS NULL OR v.estado<>'COMPLETADO' OR d.idVentaDetalle IS NULL
        OR d.fkProducto<>l.fkProducto OR d.cantidad IS NULL OR d.cantidad<>l.cantidad
        OR d.precioVenta<>l.precioVenta OR d.costoUnitario<>l.costoUnitario OR l.cantidad<>2)
   OR (SELECT COUNT(*) FROM dbVentasLibreria.dbo.ventaDetalle d
       JOIN dbVentasLibreria.dbo.exp_i4_lote l ON l.idVenta=d.fkVenta)<>100
    THROW 51805,'Los detalles del lote fueron alterados.',1;

SELECT 'Referencia OLTP' AS etapa,COUNT(*) AS lineas,COUNT(DISTINCT v.idVenta) AS transacciones,
       SUM(d.cantidad) AS unidades,SUM(d.cantidad*d.precioVenta) AS ventas,
       SUM(d.cantidad*d.costoUnitario) AS costo,SUM(d.cantidad*(d.precioVenta-d.costoUnitario)) AS utilidad
FROM dbVentasLibreria.dbo.venta v JOIN dbVentasLibreria.dbo.ventaDetalle d ON d.fkVenta=v.idVenta
WHERE v.estado='COMPLETADO';

DECLARE @r TABLE (orden INT,escenario VARCHAR(90),id_log INT,estado VARCHAR(10),codigo_error INT,
    lineas_DM INT,transacciones_DM INT,unidades_DM INT,ventas_DM DECIMAL(14,2),costo_DM DECIMAL(14,2),
    utilidad_DM DECIMAL(14,2),diferencia_ventas DECIMAL(14,2),diferencia_utilidad DECIMAL(14,2),
    nuevas_cargadas INT,nuevas_con_importe_incorrecto INT,cumple_esperado VARCHAR(2));
DECLARE @i INT=1,@err INT,@msg NVARCHAR(2048),@idlog INT,@logantes INT,@estado VARCHAR(10),
        @nombre VARCHAR(90),@esperado BIT,@lin INT,@trx INT,@uni INT,@nuevas INT,@incorrectas INT,@aumento1 INT,
        @ven DECIMAL(14,2),@cos DECIMAL(14,2),@uti DECIMAL(14,2),@igual BIT;
DROP TABLE IF EXISTS #exp08_ref;
SELECT TOP (0) id_venta+0 AS id_venta,id_cliente,id_producto,id_vendedor,id_metodoP,
    fecha,pk_venta,cantidad,subTotal,costo,utilidad INTO #exp08_ref FROM dbo.fac_ventas;
WHILE @i<=4
BEGIN
    SET @err=NULL; SET @msg=NULL; SET @idlog=NULL; SET @estado=NULL;
    SET @nombre=CASE @i WHEN 1 THEN 'A. ETL original (referencia)'
        WHEN 2 THEN 'B. Formula incorrecta CON control 50008'
        WHEN 3 THEN 'C. Formula incorrecta SIN control 50008'
        ELSE 'D. Recuperacion con ETL original' END;
    SET @logantes=ISNULL((SELECT MAX(id_log) FROM dbo.etl_log),0);
    BEGIN TRY
        IF @i=2 EXEC dbo.sp_carga_etl_exp08_con_control;
        ELSE IF @i=3 EXEC dbo.sp_carga_etl_exp08_sin_control;
        ELSE EXEC dbo.sp_carga_etl;
    END TRY
    BEGIN CATCH
        SET @err=ERROR_NUMBER(); SET @msg=ERROR_MESSAGE();
    END CATCH;
    SELECT TOP (1) @idlog=id_log,@estado=estado FROM dbo.etl_log WHERE id_log>@logantes ORDER BY id_log DESC;
    -- Verificar los importes realmente persistidos, no solo el log.
    SELECT @lin=COUNT(*),@trx=COUNT(DISTINCT pk_venta),@uni=COALESCE(SUM(cantidad),0),
           @ven=COALESCE(SUM(subTotal),0),@cos=COALESCE(SUM(costo),0),@uti=COALESCE(SUM(utilidad),0)
    FROM dbo.fac_ventas;
    SELECT @nuevas=COUNT(DISTINCT f.pk_venta),
           @incorrectas=COUNT(DISTINCT CASE WHEN f.pk_venta IS NOT NULL AND
             (f.subTotal<>l.cantidad*l.precioVenta OR f.costo<>l.cantidad*l.costoUnitario
             OR f.utilidad<>l.cantidad*(l.precioVenta-l.costoUnitario)
             OR f.subTotal IS NULL OR f.costo IS NULL OR f.utilidad IS NULL) THEN l.idVenta END),
           @aumento1=COUNT(DISTINCT CASE WHEN f.subTotal=l.cantidad*(l.precioVenta+1)
             AND f.costo=l.cantidad*l.costoUnitario
             AND f.utilidad=l.cantidad*(l.precioVenta+1-l.costoUnitario) THEN l.idVenta END)
    FROM dbVentasLibreria.dbo.exp_i4_lote l LEFT JOIN dbo.fac_ventas f ON f.pk_venta=l.idVenta;
    SET @igual=CASE WHEN NOT EXISTS(SELECT * FROM dbo.fac_ventas EXCEPT SELECT * FROM #exp08_ref)
          AND NOT EXISTS(SELECT * FROM #exp08_ref EXCEPT SELECT * FROM dbo.fac_ventas) THEN 1 ELSE 0 END;
    SET @esperado=0;
    IF @lin=263 AND @trx=179 AND @uni=684 AND @nuevas=100 AND @cos=7094.34
    BEGIN
        IF @i IN (1,4) AND @err IS NULL AND @estado='EXITOSO'
           AND @ven=11871.77 AND @uti=4777.43 AND @incorrectas=0 SET @esperado=1;
        IF @i=2 AND @err=50008 AND @estado='ERROR' AND @igual=1
           AND @ven=11871.77 AND @uti=4777.43 AND @incorrectas=0
           AND EXISTS(SELECT 1 FROM dbo.etl_log WHERE id_log=@idlog AND ventas_origen=11871.77
                      AND ventas_destino=12071.77 AND utilidad_destino=4977.43) SET @esperado=1;
        IF @i=3 AND @err IS NULL AND @estado='EXITOSO' AND @ven=12071.77 AND @uti=4977.43
           AND @incorrectas=100 AND @aumento1=100
           AND EXISTS(SELECT 1 FROM dbo.etl_log WHERE id_log=@idlog AND lineas_rechazadas=0
                      AND ventas_origen=11871.77 AND ventas_destino=12071.77) SET @esperado=1;
    END;
    INSERT INTO @r VALUES (@i,@nombre,@idlog,@estado,@err,@lin,@trx,@uni,@ven,@cos,@uti,
          @ven-11871.77,@uti-4777.43,@nuevas,@incorrectas,CASE WHEN @esperado=1 THEN 'SI' ELSE 'NO' END);
    SELECT * FROM @r WHERE orden=@i;
    SELECT @nombre AS etapa,@err AS codigo_error,@msg AS mensaje_error;
    SELECT * FROM dbo.etl_log WHERE id_log=@idlog;
    SELECT TOP (5) @nombre AS etapa,l.n AS orden_lote,l.idVenta,d.cantidad,d.precioVenta AS precio_unitario_OLTP,
           d.cantidad*d.precioVenta AS ventas_OLTP,f.subTotal AS ventas_DM,
           f.subTotal-d.cantidad*d.precioVenta AS diferencia_ventas,
           d.cantidad*(d.precioVenta-d.costoUnitario) AS utilidad_OLTP,f.utilidad AS utilidad_DM
    FROM dbVentasLibreria.dbo.exp_i4_lote l JOIN dbVentasLibreria.dbo.ventaDetalle d ON d.fkVenta=l.idVenta
    LEFT JOIN dbo.fac_ventas f ON f.pk_venta=l.idVenta ORDER BY l.n;
    IF @i=1
    BEGIN
        IF @esperado=0 THROW 51806,'Fallo en la referencia. No se ejecutaran las variantes.',1;
        INSERT INTO #exp08_ref SELECT * FROM dbo.fac_ventas;
    END;
    IF @i=2 AND @esperado=0 THROW 51807,'No se verifico el control 50008. Revisar antes de desactivarlo.',1;
    -- Si C no coincide, igualmente intentar recuperacion con el ETL original.
    SET @i+=1;
END;
SELECT 'RESUMEN EXP08' AS evidencia,* FROM @r ORDER BY orden;
SELECT 'Logs de EXP08' AS evidencia,l.* FROM dbo.etl_log l JOIN @r r ON l.id_log=r.id_log ORDER BY r.orden;
DROP TABLE #exp08_ref;
-- Guardar evidencias antes de 03. Si D muestra NO, revisar y recuperar primero.
