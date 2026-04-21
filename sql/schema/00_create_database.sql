-- =============================================================================
-- 00_create_database.sql
-- Run this first, once, as sysadmin on your local SQL Server instance.
-- Then run 01_bronze.sql, 02_silver.sql, 03_gold.sql in order.
-- =============================================================================

USE master;
GO

IF NOT EXISTS (SELECT 1 FROM sys.databases WHERE name = 'StockholmTransit')
BEGIN
    CREATE DATABASE StockholmTransit;
    PRINT 'Database StockholmTransit created.';
END
ELSE
    PRINT 'Database StockholmTransit already exists.';
GO
