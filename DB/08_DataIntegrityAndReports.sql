/* 08. Цілісність пакета, підтвердження усунення і точність добового звіту. */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET ARITHABORT ON;
SET NUMERIC_ROUNDABORT OFF;
SET XACT_ABORT ON;
BEGIN TRY
    BEGIN TRAN;
    IF OBJECT_ID(N'dbo.usp_GetLightingHeatmap',N'P') IS NULL OR OBJECT_ID(N'dbo.usp_GetEquipmentReliability',N'P') IS NULL
        THROW 50800,N'Потрібна схема версії 06.',1;
    EXEC dbo.usp_LockSimulation;
    IF EXISTS(SELECT 1 FROM dbo.SimulationSessions WHERE EndedAtUtc IS NULL)
        THROW 50801,N'Перед оновленням завершіть активний сеанс.',1;
    IF NOT EXISTS (SELECT 1 FROM sys.configurations WHERE name=N'nested triggers' AND CONVERT(int,value_in_use)=1)
        THROW 50802,N'Для запису кроків потрібні вкладені тригери SQL Server.',1;
    IF EXISTS (
        SELECT 1 FROM dbo.SensorReadings r JOIN dbo.Sensors d ON d.SensorId=r.SensorId
        WHERE NOT EXISTS (SELECT 1 FROM dbo.Telemetry t
            WHERE t.SessionId=r.SessionId AND t.StreetlightId=d.StreetlightId AND t.StepNumber=r.StepNumber))
        THROW 50803,N'Знайдено показники без відповідної телеметрії. Узгодьте обробку історичних даних перед оновленням.',1;
    IF COL_LENGTH(N'dbo.DailyReports',N'PreciseSavingsPercent') IS NULL
        ALTER TABLE dbo.DailyReports ADD PreciseSavingsPercent decimal(28,4) NULL;

EXEC(N'CREATE OR ALTER TRIGGER dbo.trg_SensorReadings_Validate ON dbo.SensorReadings AFTER INSERT,UPDATE,DELETE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted)
        THROW 50110,N''Історія показників є незмінною.'',1;
    IF EXISTS (SELECT 1 FROM inserted)
       AND TRIGGER_NESTLEVEL(OBJECT_ID(N''dbo.trg_Telemetry_Validate''),''AFTER'',''DML'')=0
        THROW 50122,N''Записуйте показники разом із телеметрією через процедуру кроку.'',1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.Sensors d ON d.SensorId=i.SensorId
        JOIN dbo.SensorTypes k ON k.SensorTypeId=d.SensorTypeId
        JOIN dbo.SimulationSessions s ON s.SessionId=i.SessionId
        WHERE s.EndedAtUtc IS NOT NULL
           OR NOT EXISTS (SELECT 1 FROM dbo.SimulationStreetlights p WHERE p.SessionId=i.SessionId AND p.StreetlightId=d.StreetlightId)
           OR (CONVERT(bigint,i.StepNumber)+1)*s.StepSeconds>2147483647
           OR (CONVERT(bigint,i.StepNumber)+1)*s.StepSeconds>DATEDIFF_BIG(second,s.VirtualStartedAt,CONVERT(datetime2(0),''9999-12-31T23:59:59''))
           OR (i.IsValid=1 AND ((k.Code=N''ILLUMINANCE'' AND i.Value<0) OR (k.Code=N''MOTION'' AND i.Value NOT IN (0,1))))
           OR NOT EXISTS (SELECT 1 FROM dbo.Telemetry t WHERE t.SessionId=i.SessionId
                          AND t.StreetlightId=d.StreetlightId AND t.StepNumber=i.StepNumber))
        THROW 50111,N''Недопустимий показник: учасник, час, діапазон або крок вже завершений.'',1;
END;');

EXEC(N'CREATE OR ALTER TRIGGER dbo.trg_Telemetry_Validate ON dbo.Telemetry AFTER INSERT,UPDATE,DELETE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted)
        THROW 50112,N''Історія телеметрії є незмінною.'',1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.SimulationSessions s ON s.SessionId=i.SessionId
        WHERE s.IsLegacy=1 OR i.ControlMode IS NULL OR s.EndedAtUtc IS NOT NULL OR (CONVERT(bigint,i.StepNumber)+1)*s.StepSeconds>2147483647
          OR (CONVERT(bigint,i.StepNumber)+1)*s.StepSeconds>DATEDIFF_BIG(second,s.VirtualStartedAt,CONVERT(datetime2(0),''9999-12-31T23:59:59'')))
        THROW 50113,N''Сеанс завершено або перевищено підтримувану тривалість симуляції.'',1;
    -- Кожен крок має містити рядок для кожного учасника, включно з NULL-відповідями.
    IF EXISTS (SELECT 1 FROM (SELECT DISTINCT SessionId,StepNumber FROM inserted) i
        WHERE (SELECT COUNT_BIG(*) FROM dbo.Telemetry t WHERE t.SessionId=i.SessionId AND t.StepNumber=i.StepNumber)
          <> (SELECT COUNT_BIG(*) FROM dbo.SimulationStreetlights p WHERE p.SessionId=i.SessionId))
        THROW 50114,N''Телеметрію всіх учасників кроку потрібно записувати одним пакетом.'',1;
    IF EXISTS (SELECT 1 FROM (SELECT DISTINCT SessionId,StepNumber FROM inserted) i
        WHERE i.StepNumber>0 AND NOT EXISTS (SELECT 1 FROM dbo.Telemetry t WHERE t.SessionId=i.SessionId AND t.StepNumber=i.StepNumber-1))
        THROW 50115,N''Кроки симуляції повинні бути послідовними, починаючи з нуля.'',1;
    -- Тимчасова таблиця належить виклику процедури запису. Вставка показників є частиною тієї самої інструкції.
    IF OBJECT_ID(N''tempdb..#SimulationStepReadings'') IS NOT NULL
    BEGIN
        INSERT dbo.SensorReadings(SessionId,SensorId,StepNumber,Value,IsValid)
        SELECT i.SessionId,r.SensorId,i.StepNumber,r.Value,r.IsValid
        FROM (SELECT DISTINCT SessionId,StepNumber FROM inserted) i
        CROSS JOIN #SimulationStepReadings r;
    END;
END;');

EXEC(N'CREATE OR ALTER PROCEDURE dbo.usp_RecordSimulationStep
    @SessionId int,@StepNumber int,@SensorReadingsJson nvarchar(max),@TelemetryJson nvarchar(max)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRAN;
        EXEC dbo.usp_LockSimulation;
        DECLARE @StepSeconds int,@VirtualStart datetime2(0),@ExpectedStep bigint;
        SELECT @StepSeconds=StepSeconds,@VirtualStart=VirtualStartedAt FROM dbo.SimulationSessions WITH (UPDLOCK,HOLDLOCK)
        WHERE SessionId=@SessionId AND EndedAtUtc IS NULL AND IsLegacy=0;
        IF @StepSeconds IS NULL THROW 50204,N''Активний сеанс не знайдено.'',1;
        SELECT @ExpectedStep=COALESCE(CONVERT(bigint,MAX(StepNumber))+1,0) FROM dbo.Telemetry WHERE SessionId=@SessionId;
        IF @StepNumber IS NULL OR @StepNumber<>@ExpectedStep OR @StepNumber<0
            OR (CONVERT(bigint,@StepNumber)+1)*@StepSeconds>2147483647
            OR (CONVERT(bigint,@StepNumber)+1)*@StepSeconds>DATEDIFF_BIG(second,@VirtualStart,CONVERT(datetime2(0),''9999-12-31T23:59:59''))
            THROW 50205,N''Непослідовний або неприпустимий номер кроку.'',1;
        IF COALESCE(ISJSON(@SensorReadingsJson),0)<>1 OR COALESCE(ISJSON(@TelemetryJson),0)<>1
            OR LEFT(LTRIM(@SensorReadingsJson),1)<>N''['' OR LEFT(LTRIM(@TelemetryJson),1)<>N''[''
            THROW 50206,N''Очікуються два JSON-масиви.'',1;
        CREATE TABLE #SimulationStepReadings(SensorId int NOT NULL PRIMARY KEY,Value decimal(10,2) NOT NULL,IsValid bit NOT NULL);
        DECLARE @T table(StreetlightId int NOT NULL PRIMARY KEY,IsLightingRequired bit NOT NULL,TargetBrightness tinyint NOT NULL,ActualBrightness tinyint NULL,ControlMode tinyint NOT NULL);
        INSERT #SimulationStepReadings SELECT SensorId,Value,IsValid FROM OPENJSON(@SensorReadingsJson)
            WITH (SensorId int ''strict $.sensorId'',Value decimal(10,2) ''strict $.value'',IsValid bit ''strict $.isValid'');
        INSERT @T SELECT StreetlightId,IsLightingRequired,TargetBrightness,ActualBrightness,ControlMode FROM OPENJSON(@TelemetryJson)
            WITH (StreetlightId int ''strict $.streetlightId'',IsLightingRequired bit ''strict $.isLightingRequired'',
                  TargetBrightness tinyint ''strict $.targetBrightness'',ActualBrightness tinyint ''strict $.actualBrightness'',ControlMode tinyint ''strict $.controlMode'');
        IF NOT EXISTS (SELECT 1 FROM @T) OR (SELECT COUNT_BIG(*) FROM @T)<>(SELECT COUNT_BIG(*) FROM dbo.SimulationStreetlights WHERE SessionId=@SessionId)
            THROW 50207,N''Потрібен один рядок телеметрії для кожного учасника.'',1;
        -- Для валідації показників тригер телеметрії викликає вкладений тригер показників.
        IF EXISTS (SELECT 1 FROM #SimulationStepReadings)
           AND NOT EXISTS (SELECT 1 FROM sys.configurations WHERE name=N''nested triggers'' AND CONVERT(int,value_in_use)=1)
            THROW 50226,N''Для запису кроків з показниками потрібні вкладені тригери SQL Server.'',1;
        INSERT dbo.Telemetry(SessionId,StreetlightId,StepNumber,IsLightingRequired,TargetBrightness,ActualBrightness,ControlMode)
        SELECT @SessionId,StreetlightId,@StepNumber,IsLightingRequired,TargetBrightness,ActualBrightness,ControlMode FROM @T;
        IF (SELECT COUNT_BIG(*) FROM dbo.SensorReadings WHERE SessionId=@SessionId AND StepNumber=@StepNumber)
            <> (SELECT COUNT_BIG(*) FROM #SimulationStepReadings)
            THROW 50227,N''Пакет показників кроку не записано повністю.'',1;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        THROW;
    END CATCH;
END;');

EXEC(N'CREATE OR ALTER TRIGGER dbo.trg_Incidents_Validate ON dbo.Incidents AFTER INSERT,UPDATE,DELETE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
        SELECT 1 FROM deleted d LEFT JOIN inserted i ON i.IncidentId=d.IncidentId
        WHERE i.IncidentId IS NULL OR d.IsLegacy=1 OR d.ResolvedAt IS NOT NULL
          OR EXISTS (SELECT i.SessionId,i.StreetlightId,i.SensorId,i.IncidentTypeId,i.DetectedAt,i.Description,i.IsLegacy
                     EXCEPT SELECT d.SessionId,d.StreetlightId,d.SensorId,d.IncidentTypeId,d.DetectedAt,d.Description,d.IsLegacy)
          OR (d.RepairRequestedAtUtc IS NOT NULL AND
              (i.RepairRequestedAtUtc IS NULL OR i.RepairRequestedAtUtc<>d.RepairRequestedAtUtc))
          OR (d.RepairRequestedAtUtc IS NOT NULL AND i.ResolvedAt IS NULL AND
              EXISTS (SELECT i.ResolutionComment EXCEPT SELECT d.ResolutionComment)))
        THROW 50116,N''Історія аварії та прийнятий запит на усунення незмінні.'',1;

    IF EXISTS (
        SELECT 1 FROM inserted i LEFT JOIN deleted old ON old.IncidentId=i.IncidentId
        JOIN dbo.SimulationSessions s ON s.SessionId=i.SessionId
        JOIN dbo.IncidentTypes k ON k.IncidentTypeId=i.IncidentTypeId
        LEFT JOIN dbo.Sensors d ON d.SensorId=i.SensorId
        LEFT JOIN dbo.Telemetry t ON t.SessionId=s.SessionId AND t.StreetlightId=COALESCE(i.StreetlightId,d.StreetlightId)
            AND t.StepNumber=(SELECT MAX(StepNumber) FROM dbo.Telemetry WHERE SessionId=s.SessionId)
        LEFT JOIN dbo.SensorReadings r ON r.SessionId=s.SessionId AND r.SensorId=i.SensorId AND r.StepNumber=t.StepNumber
        WHERE old.IncidentId IS NULL AND (
            i.IsLegacy=1 OR i.ResolvedAt IS NOT NULL OR i.RepairRequestedAtUtc IS NOT NULL
            OR s.IsLegacy=1 OR s.EndedAtUtc IS NOT NULL OR t.StepNumber IS NULL
            OR i.DetectedAt<>DATEADD(second,CONVERT(int,CONVERT(bigint,t.StepNumber)*s.StepSeconds),s.VirtualStartedAt)
            OR CASE
                WHEN i.SensorId IS NOT NULL AND k.Code=N''CONNECTION_LOST'' AND r.SensorId IS NULL THEN 1
                WHEN i.SensorId IS NOT NULL AND k.Code=N''INVALID_READING'' AND r.IsValid=0 THEN 1
                WHEN i.StreetlightId IS NOT NULL AND k.Code=N''CONNECTION_LOST'' AND t.ActualBrightness IS NULL THEN 1
                WHEN i.StreetlightId IS NOT NULL AND k.Code=N''HARDWARE_FAILURE'' AND t.TargetBrightness>0 AND t.ActualBrightness=0 THEN 1
                WHEN i.StreetlightId IS NOT NULL AND k.Code=N''STATE_MISMATCH'' AND t.TargetBrightness<>t.ActualBrightness
                    AND NOT(t.TargetBrightness>0 AND t.ActualBrightness=0) THEN 1
                ELSE 0 END=0))
        THROW 50117,N''Недопустимий пристрій, тип аварії або крок виявлення.'',1;
    IF EXISTS (SELECT 1 FROM inserted i LEFT JOIN deleted d ON d.IncidentId=i.IncidentId
        JOIN dbo.DailyReports r ON r.SessionId=i.SessionId AND r.ReportDate=CONVERT(date,i.DetectedAt)
        WHERE d.IncidentId IS NULL)
        THROW 50118,N''Добовий звіт за цю дату вже сформовано.'',1;

    IF EXISTS (
        SELECT 1 FROM inserted i JOIN deleted old ON old.IncidentId=i.IncidentId
        CROSS JOIN dbo.vw_VirtualClock clock
        WHERE i.ResolvedAt IS NOT NULL AND i.ResolvedSessionId IS NULL
          AND (clock.CompletedThrough IS NULL OR i.ResolvedAt<>clock.CompletedThrough
               OR EXISTS(SELECT 1 FROM dbo.SimulationSessions WHERE EndedAtUtc IS NULL)))
        THROW 50120,N''Ручне усунення поза сеансом фіксується на поточній віртуальній межі.'',1;
    IF EXISTS (
        SELECT 1 FROM inserted i JOIN deleted old ON old.IncidentId=i.IncidentId
        JOIN dbo.SimulationSessions s ON s.SessionId=i.ResolvedSessionId
        JOIN dbo.IncidentTypes k ON k.IncidentTypeId=i.IncidentTypeId
        LEFT JOIN dbo.Sensors d ON d.SensorId=i.SensorId
        LEFT JOIN dbo.Telemetry t ON t.SessionId=s.SessionId AND t.StreetlightId=COALESCE(i.StreetlightId,d.StreetlightId)
          AND t.StepNumber=(SELECT MAX(StepNumber) FROM dbo.Telemetry WHERE SessionId=s.SessionId)
        LEFT JOIN dbo.SensorReadings r ON r.SessionId=s.SessionId AND r.SensorId=i.SensorId AND r.StepNumber=t.StepNumber
        LEFT JOIN dbo.SimulationSessions origin ON origin.SessionId=i.SessionId
        LEFT JOIN dbo.Telemetry detected ON detected.SessionId=i.SessionId AND detected.StreetlightId=i.StreetlightId
          AND CONVERT(bigint,detected.StepNumber)*origin.StepSeconds=DATEDIFF_BIG(second,origin.VirtualStartedAt,i.DetectedAt)
          AND k.Code=N''STATE_MISMATCH''
        WHERE s.IsLegacy=1 OR s.EndedAtUtc IS NOT NULL OR t.StepNumber IS NULL
          OR i.ResolvedAt<>DATEADD(second,CONVERT(int,CONVERT(bigint,t.StepNumber)*s.StepSeconds),s.VirtualStartedAt)
          OR EXISTS (SELECT 1 FROM dbo.DailyReports a WHERE a.SessionId=s.SessionId AND a.ReportDate=CONVERT(date,i.ResolvedAt))
          OR CASE
            WHEN i.SensorId IS NOT NULL AND k.Code=N''CONNECTION_LOST'' AND r.SensorId IS NOT NULL THEN 1
            WHEN i.SensorId IS NOT NULL AND k.Code=N''INVALID_READING'' AND r.IsValid=1 THEN 1
            WHEN i.StreetlightId IS NOT NULL AND k.Code=N''CONNECTION_LOST'' AND t.ActualBrightness IS NOT NULL THEN 1
            WHEN k.Code=N''HARDWARE_FAILURE'' AND t.TargetBrightness>0 AND t.ActualBrightness>0 THEN 1
            WHEN k.Code=N''STATE_MISMATCH'' AND t.ActualBrightness=t.TargetBrightness
                 AND CASE WHEN detected.TargetBrightness=0 AND detected.ActualBrightness>0 THEN
                       CASE WHEN t.TargetBrightness=0 AND NOT EXISTS (
                           SELECT 1 FROM dbo.Incidents fault JOIN dbo.IncidentTypes kind ON kind.IncidentTypeId=fault.IncidentTypeId
                           WHERE fault.StreetlightId=i.StreetlightId AND fault.IsLegacy=0 AND fault.ResolvedAt IS NULL
                             AND kind.Code=N''HARDWARE_FAILURE'') THEN 1 ELSE 0 END
                       WHEN t.TargetBrightness>0 THEN 1 ELSE 0 END=1 THEN 1
            ELSE 0 END=0)
        THROW 50121,N''Усунення не підтверджене виміром цього пристрою на поточному кроці.'',1;
END;');

EXEC(N'CREATE OR ALTER VIEW dbo.vw_DailyReportDetails AS
SELECT r.ReportId,r.SessionId,s.Name AS SessionName,s.IsLegacy,r.ReportDate,r.GeneratedAtUtc,r.TotalEnergyKWh,r.BaselineEnergyKWh,
       r.ComparableEnergyKWh,r.AverageBrightness,r.IncidentCount,r.ResolvedIncidentCount,r.UnresolvedIncidentCount,
       r.FaultyStreetlightCount,r.FaultySensorCount,r.ReportingStreetlightCount,r.ExpectedTelemetryCount,r.ReceivedTelemetryCount,
       r.ExpectedSensorReadingCount,r.ReceivedSensorReadingCount,r.ValidSensorReadingCount,
       r.BaselineEnergyKWh-r.ComparableEnergyKWh AS SavedEnergyKWh,
       CASE WHEN s.IsLegacy=0 THEN COALESCE(r.PreciseSavingsPercent,
           CAST(100.0*(r.BaselineEnergyKWh-r.ComparableEnergyKWh)/NULLIF(r.BaselineEnergyKWh,0) AS decimal(28,4)))
           END AS SavingsPercent,
       CAST(100.0*r.ReceivedTelemetryCount/NULLIF(r.ExpectedTelemetryCount,0) AS decimal(5,2)) AS TelemetryCoveragePercent,
       CONVERT(decimal(5,2),100.0*r.NormalTelemetryCount/NULLIF(r.ExpectedTelemetryCount,0)) AS NormalCoveragePercent,
       r.FallbackDurationSeconds,(r.ExpectedTelemetryCount-r.ReceivedTelemetryCount)*s.StepSeconds AS UnavailableDurationSeconds,
       (r.ExpectedSensorReadingCount-r.ReceivedSensorReadingCount)*s.StepSeconds AS UnavailableSensorDurationSeconds,
       CASE WHEN CONVERT(date,s.VirtualStartedAt)=r.ReportDate THEN s.VirtualStartedAt ELSE CONVERT(datetime2(0),r.ReportDate) END AS PeriodStart,
       DATEADD(day,1,CONVERT(datetime2(0),r.ReportDate)) AS PeriodEndExclusive,
       CAST(CASE WHEN CONVERT(date,s.VirtualStartedAt)=r.ReportDate AND CONVERT(time(0),s.VirtualStartedAt)<>CONVERT(time(0),''00:00:00'')
                 THEN 1 ELSE 0 END AS bit) AS IsPartialDay
FROM dbo.DailyReports r JOIN dbo.SimulationSessions s ON s.SessionId=r.SessionId;');

EXEC(N'CREATE OR ALTER PROCEDURE dbo.usp_GenerateDailyReport
    @SessionId int,@ReportDate date,@ReportId bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRAN;
        EXEC dbo.usp_LockSimulation;
        DECLARE @Start datetime2(0),@Step int,@DayStart datetime2(0),@DayEnd datetime2(0),@PeriodStart datetime2(0),
                @FirstStep int,@EndStep int,@Expected bigint,@Recorded bigint;
        SELECT @Start=VirtualStartedAt,@Step=StepSeconds FROM dbo.SimulationSessions WITH (UPDLOCK,HOLDLOCK) WHERE SessionId=@SessionId;
        IF @Start IS NULL OR @ReportDate IS NULL OR @ReportDate<CONVERT(date,@Start) OR @ReportDate=''99991231''
            THROW 50213,N''Некоректна дата або сеанс для звіту.'',1;
        SET @ReportId=NULL;
        SELECT @ReportId=ReportId FROM dbo.DailyReports WHERE SessionId=@SessionId AND ReportDate=@ReportDate;
        IF @ReportId IS NULL
        BEGIN
            IF EXISTS (SELECT 1 FROM dbo.SimulationSessions WHERE SessionId=@SessionId AND IsLegacy=1)
                THROW 50225,N''Історичні звіти попередньої моделі не перераховуються.'',1;
            SET @DayStart=CONVERT(datetime2(0),@ReportDate);
            SET @DayEnd=DATEADD(day,1,@DayStart);
            SET @PeriodStart=CASE WHEN @Start>@DayStart THEN @Start ELSE @DayStart END;
            IF DATEDIFF_BIG(second,@Start,@DayEnd)>2147483647 THROW 50214,N''Дата поза підтримуваним інтервалом.'',1;
            SET @FirstStep=CONVERT(int,DATEDIFF_BIG(second,@Start,@PeriodStart)/@Step);
            SET @EndStep=CONVERT(int,DATEDIFF_BIG(second,@Start,@DayEnd)/@Step);
            SELECT @Expected=COUNT_BIG(*)*CONVERT(bigint,@EndStep-@FirstStep) FROM dbo.SimulationStreetlights WHERE SessionId=@SessionId;
            SELECT @Recorded=COUNT_BIG(*) FROM dbo.Telemetry WHERE SessionId=@SessionId AND StepNumber>=@FirstStep AND StepNumber<@EndStep;
            IF @Expected=0 OR @Recorded<>@Expected THROW 50215,N''Віртуальна доба ще не завершена або дані кроків неповні.'',1;
            DECLARE @New int,@Resolved int,@Open int,@FaultyLights int,@FaultySensors int,
                    @SensorExpected bigint,@SensorReceived bigint,@SensorValid bigint;
            SELECT @New=COUNT(CASE WHEN a.DetectedAt>=@PeriodStart AND a.DetectedAt<@DayEnd THEN 1 END),
                   @Resolved=COUNT(CASE WHEN a.ResolvedAt>=@PeriodStart AND a.ResolvedAt<@DayEnd THEN 1 END),
                   @Open=COUNT(CASE WHEN a.DetectedAt<@DayEnd AND (a.ResolvedAt IS NULL OR a.ResolvedAt>=@DayEnd) THEN 1 END),
                   @FaultyLights=COUNT(DISTINCT CASE WHEN a.DetectedAt<@DayEnd AND (a.ResolvedAt IS NULL OR a.ResolvedAt>=@DayEnd) THEN a.StreetlightId END),
                   @FaultySensors=COUNT(DISTINCT CASE WHEN a.DetectedAt<@DayEnd AND (a.ResolvedAt IS NULL OR a.ResolvedAt>=@DayEnd) THEN a.SensorId END)
            FROM dbo.Incidents a LEFT JOIN dbo.Sensors d ON d.SensorId=a.SensorId
            JOIN dbo.SimulationStreetlights p ON p.SessionId=@SessionId AND p.StreetlightId=COALESCE(a.StreetlightId,d.StreetlightId)
            WHERE a.IsLegacy=0;
            SELECT @SensorExpected=COUNT_BIG(*)*CONVERT(bigint,@EndStep-@FirstStep)
            FROM dbo.SimulationStreetlights p JOIN dbo.Sensors d ON d.StreetlightId=p.StreetlightId WHERE p.SessionId=@SessionId;
            SELECT @SensorReceived=COUNT_BIG(*),@SensorValid=COUNT_BIG(CASE WHEN IsValid=1 THEN 1 END)
            FROM dbo.SensorReadings WHERE SessionId=@SessionId AND StepNumber>=@FirstStep AND StepNumber<@EndStep;
            ;WITH Energy AS (
                SELECT COALESCE(SUM(EnergyKWh),0) AS KnownEnergy,
                       COALESCE(CONVERT(decimal(28,12),SUM(BaselineEnergyKWh)),0) AS Baseline,
                       COALESCE(CONVERT(decimal(28,12),SUM(ComparableEnergyKWh)),0) AS Comparable,
                       AVG(CAST(ActualBrightness AS decimal(10,4))) AS AverageBrightness,
                       COUNT(DISTINCT CASE WHEN ActualBrightness IS NOT NULL THEN StreetlightId END) AS ReportingLights,
                       COUNT_BIG(ActualBrightness) AS Received,
                       COUNT_BIG(CASE WHEN ControlMode=0 AND ActualBrightness=TargetBrightness AND HasLightFault=0 THEN 1 END) AS Normal,
                       SUM(CONVERT(bigint,CASE WHEN ControlMode>0 THEN StepSeconds ELSE 0 END)) AS FallbackSeconds
                FROM dbo.vw_TelemetryDetails WHERE SessionId=@SessionId AND StepNumber>=@FirstStep AND StepNumber<@EndStep
            )
            INSERT dbo.DailyReports(SessionId,ReportDate,TotalEnergyKWh,BaselineEnergyKWh,AverageBrightness,IncidentCount,
                   ReportingStreetlightCount,ExpectedTelemetryCount,ReceivedTelemetryCount,ComparableEnergyKWh,
                   ResolvedIncidentCount,UnresolvedIncidentCount,FaultyStreetlightCount,FaultySensorCount,
                   NormalTelemetryCount,FallbackDurationSeconds,ExpectedSensorReadingCount,ReceivedSensorReadingCount,ValidSensorReadingCount,
                   PreciseSavingsPercent)
            SELECT @SessionId,@ReportDate,KnownEnergy,Baseline,AverageBrightness,@New,ReportingLights,@Expected,Received,
                   Comparable,@Resolved,@Open,@FaultyLights,@FaultySensors,Normal,FallbackSeconds,
                   @SensorExpected,@SensorReceived,@SensorValid,
                   CONVERT(decimal(28,4),100.0*(1-Comparable/NULLIF(Baseline,0)))
            FROM Energy;
            SET @ReportId=CONVERT(bigint,SCOPE_IDENTITY());
        END;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        THROW;
    END CATCH;
END;');

    COMMIT;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK;
    THROW;
END CATCH;
GO
