USE StreetLightingDB;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET ARITHABORT ON;
SET NUMERIC_ROUNDABORT OFF;
SET XACT_ABORT ON;
GO
BEGIN TRY
    BEGIN TRAN;
    IF EXISTS (SELECT 1 FROM dbo.Streets) OR EXISTS (SELECT 1 FROM dbo.StreetlightModels)
        OR EXISTS (SELECT 1 FROM dbo.LightingProfiles) OR EXISTS (SELECT 1 FROM dbo.SensorTypes)
        OR EXISTS (SELECT 1 FROM dbo.IncidentTypes) OR EXISTS (SELECT 1 FROM dbo.Streetlights)
        OR EXISTS (SELECT 1 FROM dbo.Sensors) OR EXISTS (SELECT 1 FROM dbo.SimulationSessions)
        OR EXISTS (SELECT 1 FROM dbo.Roles) OR EXISTS (SELECT 1 FROM dbo.Users)
        THROW 50301,N'База вже містить початкові дані. Повторне наповнення не виконується.',1;

    INSERT dbo.Roles(Code,Name) VALUES ('Operator',N'Оператор'),('Viewer',N'Спостерігач');
    INSERT dbo.Streets(Name) VALUES (N'Політехнічна'),(N'Зоологічна'),(N'Борщагівська');
    INSERT dbo.StreetlightModels(Manufacturer,ModelName,RatedPower,LuminousFlux,LifetimeHours) VALUES
        (N'Demo Lighting',N'DL-60',60,7800,50000),
        (N'Demo Lighting',N'DL-100',100,13000,50000),
        (N'Demo Lighting',N'DL-150',150,19500,60000);
    INSERT dbo.LightingProfiles(Name,LuxThreshold,IdleBrightness,ActiveBrightness,MotionTimeout) VALUES
        (N'Стандартний',50,30,100,30),
        (N'Економний',30,15,80,15),
        (N'Інтенсивний',70,50,100,60);
    INSERT dbo.SensorTypes(Code,Name,Unit) VALUES
        (N'ILLUMINANCE',N'Датчик освітленості',N'lx'),(N'MOTION',N'Датчик руху',N'boolean');
    INSERT dbo.IncidentTypes(Code,Name,Description) VALUES
        (N'CONNECTION_LOST',N'Втрата зв’язку',N'Пристрій не передає дані протягом визначеного інтервалу.'),
        (N'INVALID_READING',N'Некоректний показник',N'Отримано недостовірне значення датчика.'),
        (N'SENSOR_STUCK',N'Зависання показників',N'Показники датчика не оновлюються за умов, що вимагають оновлення.'),
        (N'HARDWARE_FAILURE',N'Апаратна несправність',N'Імітована несправність пристрою.'),
        (N'STATE_MISMATCH',N'Невідповідність заданого стану',N'Фактична яскравість не відповідає заданій.');

    INSERT dbo.Streetlights(StreetId,ModelId,ProfileId,InventoryNumber,InstallationDate,IsEnabled)
    SELECT s.StreetId,m.ModelId,p.ProfileId,v.InventoryNumber,CONVERT(date,v.InstallationDate,112),1
    FROM (VALUES
       (N'Політехнічна',N'DL-100',N'Стандартний',N'SL-001','20240901'),
       (N'Політехнічна',N'DL-100',N'Стандартний',N'SL-002','20240901'),
       (N'Політехнічна',N'DL-100',N'Стандартний',N'SL-003','20240902'),
       (N'Політехнічна',N'DL-100',N'Стандартний',N'SL-004','20240902'),
       (N'Зоологічна',N'DL-60',N'Економний',N'SL-005','20240510'),
       (N'Зоологічна',N'DL-60',N'Економний',N'SL-006','20240510'),
       (N'Зоологічна',N'DL-60',N'Економний',N'SL-007','20240511'),
       (N'Зоологічна',N'DL-100',N'Стандартний',N'SL-008','20240511'),
       (N'Борщагівська',N'DL-150',N'Інтенсивний',N'SL-009','20250601'),
       (N'Борщагівська',N'DL-150',N'Інтенсивний',N'SL-010','20250601'),
       (N'Борщагівська',N'DL-150',N'Інтенсивний',N'SL-011','20250602'),
       (N'Борщагівська',N'DL-100',N'Стандартний',N'SL-012','20250602')
    ) v(StreetName,ModelName,ProfileName,InventoryNumber,InstallationDate)
    JOIN dbo.Streets s ON s.Name=v.StreetName
    JOIN dbo.StreetlightModels m ON m.Manufacturer=N'Demo Lighting' AND m.ModelName=v.ModelName
    JOIN dbo.LightingProfiles p ON p.Name=v.ProfileName;

    INSERT dbo.Sensors(StreetlightId,SensorTypeId,SerialNumber)
    SELECT l.StreetlightId,t.SensorTypeId,CONCAT(l.InventoryNumber,CASE t.Code WHEN N'ILLUMINANCE' THEN N'-LUX' ELSE N'-PIR' END)
    FROM dbo.Streetlights l CROSS JOIN dbo.SensorTypes t WHERE t.Code IN (N'ILLUMINANCE',N'MOTION');
    COMMIT;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK;
    THROW;
END CATCH;
GO
SELECT * FROM dbo.vw_StreetlightDetails ORDER BY InventoryNumber;
SELECT l.InventoryNumber,s.SerialNumber,t.Name AS SensorType,t.Unit
FROM dbo.Sensors s JOIN dbo.Streetlights l ON l.StreetlightId=s.StreetlightId
JOIN dbo.SensorTypes t ON t.SensorTypeId=s.SensorTypeId ORDER BY l.InventoryNumber,t.Code;
GO
