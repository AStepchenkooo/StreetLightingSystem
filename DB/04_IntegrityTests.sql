/* Запускайте в тестовій БД. Усі сценарії відкотні. */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET ARITHABORT ON;
SET NUMERIC_ROUNDABORT OFF;
SET XACT_ABORT ON;
GO
DECLARE @Case int=1,@ExpectedError int,@SessionId int,@StreetId int,@SensorId int,@ProfileId int,
        @Readings nvarchar(max),@Telemetry nvarchar(max),@Title nvarchar(100),@IncidentId bigint,@Start datetime2(0),@Boundary datetime2(0),@Light int;
SELECT @Boundary=CompletedThrough FROM dbo.vw_VirtualClock;
SET @Start=DATEADD(day,1,CONVERT(datetime2(0),CONVERT(date,COALESCE(@Boundary,SYSDATETIME()))));
SELECT @Light=StreetlightId FROM dbo.Streetlights WHERE InventoryNumber=N'SL-001';
SELECT @StreetId=StreetId FROM dbo.Streets WHERE Name=N'Політехнічна';
IF @StreetId IS NULL THROW 50501,N'Спочатку виконайте 02_SeedData.sql.',1;
WHILE @Case<=9
BEGIN
    BEGIN TRY
        BEGIN TRAN;
        EXEC dbo.usp_CreateSimulationSession @Name=N'Тест обмежень',@VirtualStartedAt=@Start,
            @StepSeconds=60,@SessionId=@SessionId OUTPUT,@StreetId=@StreetId;
        SELECT @Telemetry=(SELECT StreetlightId AS streetlightId,CAST(1 AS bit) AS isLightingRequired,
            30 AS targetBrightness,30 AS actualBrightness,0 AS controlMode FROM dbo.SimulationStreetlights WHERE SessionId=@SessionId FOR JSON PATH);
        IF @Case=1
        BEGIN
            SET @Title=N'Показник стороннього датчика'; SET @ExpectedError=50111;
            SELECT @SensorId=SensorId FROM dbo.Sensors WHERE SerialNumber=N'SL-005-LUX';
            SELECT @Readings=(SELECT @SensorId AS sensorId,12 AS value,CAST(1 AS bit) AS isValid FOR JSON PATH);
            EXEC dbo.usp_RecordSimulationStep @SessionId,0,@Readings,@Telemetry;
        END;
        IF @Case=2
        BEGIN
            SET @Title=N'Від’ємна освітленість, позначена як коректна'; SET @ExpectedError=50111;
            SELECT @SensorId=SensorId FROM dbo.Sensors WHERE SerialNumber=N'SL-001-LUX';
            SELECT @Readings=(SELECT @SensorId AS sensorId,-5 AS value,CAST(1 AS bit) AS isValid FOR JSON PATH);
            EXEC dbo.usp_RecordSimulationStep @SessionId,0,@Readings,@Telemetry;
        END;
        IF @Case=3
        BEGIN
            SET @Title=N'Неповний пакет телеметрії'; SET @ExpectedError=50207;
            EXEC dbo.usp_RecordSimulationStep @SessionId,0,N'[]',N'[]';
        END;
        IF @Case=4
        BEGIN
            SET @Title=N'Зміна історичного профілю'; SET @ExpectedError=50102;
            SELECT TOP(1) @ProfileId=ProfileId FROM dbo.SimulationStreetlights WHERE SessionId=@SessionId ORDER BY StreetlightId;
            UPDATE dbo.LightingProfiles SET IdleBrightness=IdleBrightness-1 WHERE ProfileId=@ProfileId;
        END;
        IF @Case=5
        BEGIN
            SET @Title=N'Аварія без зазначення пристрою'; SET @ExpectedError=50210;
            EXEC dbo.usp_RegisterIncident @SessionId=@SessionId,@IncidentCode=N'CONNECTION_LOST',
                @DetectedAt=@Start,@Description=N'Тест',@IncidentId=@IncidentId OUTPUT;
        END;
        IF @Case=6
        BEGIN
            SET @Title=N'Другий одночасний сеанс'; SET @ExpectedError=50222;
            EXEC dbo.usp_CreateSimulationSession N'Помилковий запуск',@Start,60,@SessionId OUTPUT,@StreetId;
        END;
        IF @Case=7
        BEGIN
            SET @Title=N'Невідомий код режиму керування'; SET @ExpectedError=547;
            SET @Telemetry=REPLACE(@Telemetry,'"controlMode":0','"controlMode":4');
            EXEC dbo.usp_RecordSimulationStep @SessionId,0,N'[]',@Telemetry;
        END;
        IF @Case=8
        BEGIN
            SET @Title=N'Хибне підтвердження апаратного відновлення при команді 0%'; SET @ExpectedError=50121;
            -- Перший вимір повідомляє про дефект, другий не дозволяє його перевірити.
            DECLARE @Failure nvarchar(max)=(SELECT StreetlightId AS streetlightId,CAST(1 AS bit) AS isLightingRequired,
                30 AS targetBrightness,CASE WHEN StreetlightId=@Light THEN 0 ELSE 30 END AS actualBrightness,
                0 AS controlMode FROM dbo.SimulationStreetlights WHERE SessionId=@SessionId FOR JSON PATH);
            EXEC dbo.usp_RecordSimulationStep @SessionId,0,N'[]',@Failure;
            EXEC dbo.usp_RegisterIncident @SessionId,N'HARDWARE_FAILURE',@Start,N'Тест',@IncidentId OUTPUT,@Light;
            DECLARE @Resolved bit,@Next datetime2(0)=DATEADD(second,60,@Start);
            EXEC dbo.usp_RequestIncidentRepair @IncidentId,NULL,@Resolved OUTPUT;
            SET @Telemetry=REPLACE(REPLACE(@Telemetry,'"targetBrightness":30','"targetBrightness":0'),'"actualBrightness":30','"actualBrightness":0');
            EXEC dbo.usp_RecordSimulationStep @SessionId,1,N'[]',@Telemetry;
            EXEC dbo.usp_ResolveIncident @IncidentId,@SessionId,@Next;
        END;
        IF @Case=9
        BEGIN
            SET @Title=N'Повернення до вже записаного віртуального кроку'; SET @ExpectedError=50224;
            EXEC dbo.usp_RecordSimulationStep @SessionId,0,N'[]',@Telemetry;
            EXEC dbo.usp_CloseSimulationSession @SessionId;
            EXEC dbo.usp_CreateSimulationSession N'Раніший час',@Start,60,@SessionId OUTPUT,@StreetId;
        END;
        THROW 50502,N'Тест провалено: недопустима операція не була відхилена.',1;
    END TRY
    BEGIN CATCH
        DECLARE @ActualError int=ERROR_NUMBER();
        IF XACT_STATE()<>0 ROLLBACK;
        IF @ActualError<>@ExpectedError THROW;
        IF EXISTS (SELECT 1 FROM dbo.Telemetry WHERE SessionId=@SessionId)
           OR EXISTS (SELECT 1 FROM dbo.SensorReadings WHERE SessionId=@SessionId)
           OR EXISTS (SELECT 1 FROM dbo.Incidents WHERE SessionId=@SessionId)
           THROW 50505,N'Після помилки залишився частковий запис кроку.',1;
        SELECT @Title AS TestName,@ActualError AS ExpectedError,N'PASS — операцію відхилено' AS Result;
    END CATCH;
    SET @Case+=1;
END;
GO

BEGIN TRY
    BEGIN TRAN;
    DECLARE @Before datetime2(0)=(SELECT CompletedThrough FROM dbo.vw_VirtualClock);
    DECLARE @Midnight datetime2(0)=DATEADD(day,2,CONVERT(datetime2(0),CONVERT(date,COALESCE(@Before,SYSDATETIME()))));
    DECLARE @Start datetime2(0)=DATEADD(minute,-1,@Midnight),@EmptyStart datetime2(0)=DATEADD(day,1,@Midnight),
            @SessionId int,@ReportId bigint,@StreetId int,@Telemetry nvarchar(max);
    SELECT @StreetId=StreetId FROM dbo.Streets WHERE Name=N'Політехнічна';
    EXEC dbo.usp_CreateSimulationSession N'Порожній сеанс',@EmptyStart,60,@SessionId OUTPUT,@StreetId;
    EXEC dbo.usp_CloseSimulationSession @SessionId;
    IF EXISTS (SELECT CompletedThrough FROM dbo.vw_VirtualClock EXCEPT SELECT @Before)
        THROW 50503,N'Порожній сеанс пересунув віртуальну межу.',1;
    EXEC dbo.usp_CreateSimulationSession N'Крок без зворотного зв’язку',@Start,60,@SessionId OUTPUT,@StreetId;
    SELECT @Telemetry=(SELECT StreetlightId AS streetlightId,CAST(1 AS bit) AS isLightingRequired,
        30 AS targetBrightness,CAST(NULL AS tinyint) AS actualBrightness,3 AS controlMode
        FROM dbo.SimulationStreetlights WHERE SessionId=@SessionId FOR JSON PATH,INCLUDE_NULL_VALUES);
    EXEC dbo.usp_RecordSimulationStep @SessionId,0,N'[]',@Telemetry;
    DECLARE @ReportDate date=CONVERT(date,@Start);
    EXEC dbo.usp_GenerateDailyReport @SessionId,@ReportDate,@ReportId OUTPUT;
    IF NOT EXISTS(SELECT 1 FROM dbo.vw_DailyReportDetails WHERE ReportId=@ReportId
        AND ReceivedTelemetryCount=0 AND TelemetryCoveragePercent=0 AND SavingsPercent IS NULL AND AverageBrightness IS NULL
        AND UnavailableDurationSeconds=ExpectedTelemetryCount*60 AND ValidSensorReadingCount=0)
        THROW 50504,N'Звіт без зворотного зв’язку підмінив невідомий показник.',1;
    ROLLBACK;
    SELECT N'PASS: порожній сеанс та нульовий знаменник економії' AS Result;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK;
    THROW;
END CATCH;
GO
