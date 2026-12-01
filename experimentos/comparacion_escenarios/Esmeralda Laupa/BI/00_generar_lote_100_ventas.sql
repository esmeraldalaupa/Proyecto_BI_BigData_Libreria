-- SOLO EN COPIA LOCAL DE PRUEBA. Ejecutar el archivo completo en SSMS.
-- No ejecuta el ETL despues de insertar las ventas: conserva el DM inicial.
USE dbVentasLibreria;
GO
SET NOCOUNT ON;
SET IMPLICIT_TRANSACTIONS OFF;
SET XACT_ABORT ON;
IF @@TRANCOUNT <> 0
    THROW 51000, 'Usar una sesion sin transacciones abiertas.', 1;
IF OBJECT_ID('dbo.exp_i2_lote','U') IS NOT NULL
    THROW 51001, 'Ya existe un lote experimental. Ejecutar 04_limpiar_lote.sql primero.', 1;
IF (SELECT COUNT(*) FROM dbo.venta) <> 90
   OR (SELECT COUNT(*) FROM dbo.venta WHERE estado='COMPLETADO') <> 79
   OR (SELECT COUNT(*) FROM dbo.venta v JOIN dbo.ventaDetalle d ON d.fkVenta=v.idVenta WHERE v.estado='COMPLETADO') <> 163
    THROW 51002, 'El OLTP no coincide con los conteos originales. Restaurar una copia del dataset original.', 1;
IF EXISTS (SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID('dbo.ventaDetalle') AND name='cantidad' AND is_nullable=1)
   OR (SELECT COUNT(*) FROM sys.check_constraints WHERE parent_object_id=OBJECT_ID('dbo.ventaDetalle') AND name IN ('CK_ventaDetalle_cantidad','CK_ventaDetalle_costo','CK_ventaDetalle_precio') AND is_disabled=0 AND is_not_trusted=0) <> 3
    THROW 51003, 'Las restricciones originales de ventaDetalle deben estar restauradas.', 1;
IF (SELECT COUNT(*) FROM dbo.producto WHERE idProducto IN (1,7,12,15,16) AND precioVenta>0 AND costoCompra>=0) <> 5
   OR (SELECT COUNT(*) FROM dbo.cliente WHERE idCliente BETWEEN 1 AND 10) <> 10
   OR (SELECT COUNT(*) FROM dbo.usuario WHERE idUsuario IN (11,12) AND rol='VENDEDOR') <> 2
   OR (SELECT COUNT(*) FROM dbo.metodoPago WHERE idMetodoPago BETWEEN 1 AND 5) <> 5
    THROW 51004, 'Faltan los registros de catalogo del dataset original.', 1;

-- Referencia: carga exclusivamente las ventas originales antes de crear el lote.
EXEC DM_Ventas_Libreria.dbo.sp_carga_etl;
IF NOT EXISTS (SELECT 1 FROM DM_Ventas_Libreria.dbo.fac_ventas HAVING COUNT(*)=163 AND COUNT(DISTINCT pk_venta)=79 AND SUM(subTotal)=9031.77 AND SUM(costo)=5334.34 AND SUM(utilidad)=3697.43)
    THROW 51005, 'Los importes originales no coinciden con el informe. Restaurar el dataset original.', 1;
SELECT '00 - Data Mart inicial' AS etapa, COUNT(*) AS lineas,
       COUNT(DISTINCT pk_venta) AS transacciones, SUM(subTotal) AS ventas,
       SUM(costo) AS costo, SUM(utilidad) AS utilidad
FROM DM_Ventas_Libreria.dbo.fac_ventas;

BEGIN TRY
    BEGIN TRANSACTION;
    -- Tabla auxiliar de identificacion y valores validos: no modifica las ventas historicas.
    CREATE TABLE dbo.exp_i2_lote (
        n INT NOT NULL PRIMARY KEY,
        idVenta INT NOT NULL UNIQUE,
        fkProducto INT NOT NULL,
        cantidad INT NOT NULL,
        precioVenta DECIMAL(10,2) NOT NULL,
        costoUnitario DECIMAL(10,2) NOT NULL
    );
    DECLARE @i INT=1, @idVenta INT, @producto INT,
            @precio DECIMAL(10,2), @costo DECIMAL(10,2);
    WHILE @i<=100
    BEGIN
        -- Ciclo determinista de cinco productos. Una linea y dos unidades por venta.
        SET @producto=CASE (@i-1)%5 WHEN 0 THEN 1 WHEN 1 THEN 7 WHEN 2 THEN 12 WHEN 3 THEN 15 ELSE 16 END;
        SELECT @precio=precioVenta, @costo=costoCompra FROM dbo.producto WHERE idProducto=@producto;
        INSERT dbo.venta (fkCliente,fkUsuario,fkMetodoPago,fecha,estado)
        VALUES (1+(@i-1)%10, CASE WHEN @i%2=0 THEN 11 ELSE 12 END,
                1+(@i-1)%5, DATEADD(DAY,(@i-1)%10,CONVERT(DATETIME,'20260112',112)), 'COMPLETADO');
        SET @idVenta=CONVERT(INT,SCOPE_IDENTITY());
        INSERT dbo.ventaDetalle (fkVenta,fkProducto,cantidad,precioVenta,costoUnitario)
        VALUES (@idVenta,@producto,2,@precio,@costo);
        INSERT dbo.exp_i2_lote (n,idVenta,fkProducto,cantidad,precioVenta,costoUnitario)
        VALUES (@i,@idVenta,@producto,2,@precio,@costo);
        SET @i+=1;
    END;
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

-- Evidencia del lote nuevo. El Data Mart todavia no se ha actualizado.
SELECT '00 - Lote valido generado' AS etapa, COUNT(*) AS nuevas_ventas,
       SUM(cantidad) AS unidades, SUM(cantidad*precioVenta) AS ventas,
       SUM(cantidad*costoUnitario) AS costo, SUM(cantidad*(precioVenta-costoUnitario)) AS utilidad
FROM dbo.exp_i2_lote;
SELECT TOP (10) l.n AS orden_lote, v.idVenta, v.fecha, v.estado,
       d.idVentaDetalle,d.fkProducto,d.cantidad,d.precioVenta,d.costoUnitario
FROM dbo.exp_i2_lote l JOIN dbo.venta v ON v.idVenta=l.idVenta
JOIN dbo.ventaDetalle d ON d.fkVenta=v.idVenta ORDER BY l.n;
SELECT (SELECT COUNT(*) FROM dbo.venta) AS ventas_OLTP_todos_estados,
       (SELECT COUNT(*) FROM dbo.venta WHERE estado='COMPLETADO') AS completadas_OLTP,
       (SELECT COUNT(DISTINCT pk_venta) FROM DM_Ventas_Libreria.dbo.fac_ventas) AS transacciones_DM;
