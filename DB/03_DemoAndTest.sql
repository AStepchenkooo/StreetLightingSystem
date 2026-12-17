
/* Запускайте в тестовій БД після 02_SeedData.sql. Типово транзакція відкочується. */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET ARITHABORT ON;
SET NUMERIC_ROUNDABORT OFF;
SET XACT_ABORT ON;
GO
DECLARE @KeepDemo bit=0,@SessionId int,@A int,@B int,@StreetId int,@Light int,@BadSensor int,@LostSensor int,
        @MissingLight bigint,@Hardware bigint,@Invalid bigint,@MissingSensor bigint,@Repeat bigint,
        @ReportA bigint,@ReportB bigint,@RepeatReport bigint,@Resolved bit,
        @SensorJson nvarchar(max),@TelemetryJson nvarchar(max),@step int,@k int,@time datetime2(0),@date date;
DECLARE @Boundary datetime2(0)=(SELECT CompletedThrough FROM dbo.vw_VirtualClock);
DECLARE @StartA datetime2(0)=DATEADD(minute,1438,DATEADD(day,1,CONVERT(datetime2(0),CONVERT(date,COALESCE(@Boundary,SYSDATETIME())))));
DECLARE @StartB datetime2(0)=DATEADD(minute,1439,DATEADD(day,1,CONVERT(datetime2(0),CONVERT(date,DATEADD(minute,2,@StartA)))));
SELECT @StreetId=StreetId FROM dbo.Streets WHERE Name=N'Політехнічна';
SELECT @Light=StreetlightId FROM dbo.Streetlights WHERE InventoryNumber=N'SL-001';
SELECT @BadSensor=SensorId FROM dbo.Sensors WHERE SerialNumber=N'SL-002-LUX';
SELECT @LostSensor=SensorId FROM dbo.Sensors WHERE SerialNumber=N'SL-003-PIR';
IF @StreetId IS NULL OR @Light IS NULL OR @BadSensor IS NULL OR @LostSensor IS NULL
    THROW 50401,N'Спочатку виконайте 02_SeedData.sql.',1;
BEGIN TRY
    BEGIN TRAN;
    EXEC dbo.usp_CreateSimulationSession N'Демо A: виявлення аварій',@StartA,60,@A OUTPUT,@StreetId;
    SET @k=0;
    WHILE @k<5
    BEGIN
        SET @SessionId=CASE WHEN @k<2 THEN @A ELSE @B END;
        SET @step=CASE WHEN @k<2 THEN @k ELSE @k-2 END;
        SET @time=CASE WHEN @k<2 THEN DATEADD(second,@step*60,@StartA) ELSE DATEADD(second,@step*30,@StartB) END;
        SELECT @SensorJson=(
            SELECT d.SensorId AS sensorId, CAST(CASE WHEN @k=1 AND d.SensorId=@BadSensor THEN -10
                        WHEN t.Code=N'ILLUMINANCE' THEN 12.5 ELSE 1 END AS decimal(10,2)) AS value,
                   CAST(CASE WHEN @k=1 AND d.SensorId=@BadSensor THEN 0 ELSE 1 END AS bit) AS isValid
            FROM dbo.Sensors d JOIN dbo.SensorTypes t ON t.SensorTypeId=d.SensorTypeId
            JOIN dbo.SimulationStreetlights p ON p.StreetlightId=d.StreetlightId AND p.SessionId=@SessionId
            WHERE NOT (@k=1 AND d.SensorId=@LostSensor) FOR JSON PATH);
        SELECT @TelemetryJson=(
            SELECT p.StreetlightId AS streetlightId,CAST(1 AS bit) AS isLightingRequired,30 AS targetBrightness,
                   CASE WHEN p.StreetlightId=@Light AND @k IN (1,4) THEN NULL
                        WHEN p.StreetlightId=@Light AND @k IN (0,2) THEN 0 ELSE 30 END AS actualBrightness,
                   CASE WHEN @k=1 AND EXISTS(SELECT 1 FROM dbo.Sensors d WHERE d.SensorId=@BadSensor AND d.StreetlightId=p.StreetlightId) THEN 1
                        WHEN @k=1 AND EXISTS(SELECT 1 FROM dbo.Sensors d WHERE d.SensorId=@LostSensor AND d.StreetlightId=p.StreetlightId) THEN 2 ELSE 0 END AS controlMode
            FROM dbo.SimulationStreetlights p WHERE p.SessionId=@SessionId FOR JSON PATH,INCLUDE_NULL_VALUES);
        EXEC dbo.usp_RecordSimulationStep @SessionId,@step,@SensorJson,@TelemetryJson;
        IF @k=0
            EXEC dbo.usp_RegisterIncident @A,N'HARDWARE_FAILURE',@time,N'Команда 30%, відгук 0%.',@Hardware OUTPUT,@Light;
        IF @k=1
        BEGIN
            EXEC dbo.usp_RegisterIncident @A,N'CONNECTION_LOST',@time,N'Немає зворотного зв’язку.',@MissingLight OUTPUT,@Light;
            EXEC dbo.usp_RegisterIncident @A,N'INVALID_READING',@time,N'Датчик передав -10 лк.',@Invalid OUTPUT,@SensorId=@BadSensor;
            EXEC dbo.usp_RegisterIncident @A,N'CONNECTION_LOST',@time,N'Немає показника руху.',@MissingSensor OUTPUT,@SensorId=@LostSensor;
            IF NOT EXISTS (SELECT 1 FROM dbo.vw_IncidentDetails WHERE IncidentId=@Invalid AND DetectedSensorValue=-10
                           AND DetectedSensorValueValid=0 AND DetectedControlMode=1)
                THROW 50402,N'Картка не містить виміру точного кроку виявлення.',1;
            SET @date=CONVERT(date,@time);
            EXEC dbo.usp_GenerateDailyReport @A,@date,@ReportA OUTPUT;
            EXEC dbo.usp_GenerateDailyReport @A,@date,@RepeatReport OUTPUT;
            IF @RepeatReport<>@ReportA THROW 50403,N'Повторний виклик створив зайвий звіт.',1;
            EXEC dbo.usp_RequestIncidentRepair @Invalid,N'Відновити датчик на наступному кроці.',@Resolved OUTPUT;
            IF @Resolved<>0 THROW 50404,N'Усунення в активному сеансі має чекати виміру.',1;
            EXEC dbo.usp_CloseSimulationSession @A;
            EXEC dbo.usp_RequestIncidentRepair @MissingSensor,N'Ручне усунення між сеансами.',@Resolved OUTPUT;
            IF @Resolved<>1 OR NOT EXISTS(SELECT 1 FROM dbo.Incidents WHERE IncidentId=@MissingSensor
                AND ResolvedSessionId IS NULL AND ResolvedAt=DATEADD(minute,2,@StartA) AND ResolvedAtUtc IS NOT NULL)
                THROW 50405,N'Ручне усунення на межі зафіксовано неправильно.',1;
            EXEC dbo.usp_CreateSimulationSession N'Демо B: продовження після пропуску',@StartB,30,@B OUTPUT,@StreetId;
            EXEC dbo.usp_RequestIncidentRepair @MissingLight,NULL,@Resolved OUTPUT;
        END;
        IF @k=2
        BEGIN
            EXEC dbo.usp_RegisterIncident @B,N'HARDWARE_FAILURE',@time,N'Повторне виявлення в сеансі B.',@Repeat OUTPUT,@Light;
            IF @Repeat<>@Hardware THROW 50406,N'Повторне виявлення змінило ID.',1;
            EXEC dbo.usp_ResolveIncident @MissingLight,@B,@time;
            EXEC dbo.usp_ResolveIncident @Invalid,@B,@time;
            IF NOT EXISTS(SELECT 1 FROM dbo.Incidents WHERE IncidentId=@Hardware AND ResolvedAt IS NULL)
                THROW 50407,N'Усунення втрати зв’язку закрило апаратну несправність.',1;
            EXEC dbo.usp_RequestIncidentRepair @Hardware,NULL,@Resolved OUTPUT;
        END;
        IF @k=3
        BEGIN
            EXEC dbo.usp_ResolveIncident @Hardware,@B,@time;
            SET @date=CONVERT(date,@time);
            EXEC dbo.usp_GenerateDailyReport @B,@date,@ReportB OUTPUT;
        END;
        IF @k=4
        BEGIN
            EXEC dbo.usp_RegisterIncident @B,N'CONNECTION_LOST',@time,N'Зв’язок втрачено повторно.',@Repeat OUTPUT,@Light;
            IF @Repeat=@MissingLight THROW 50408,N'Після усунення повторна аварія повинна мати новий ID.',1;
        END;
        SET @k+=1;
    END;

    IF NOT EXISTS(SELECT 1 FROM dbo.DailyReports WHERE ReportId=@ReportA AND ExpectedTelemetryCount=8
        AND ReceivedTelemetryCount=7 AND IncidentCount=4 AND ResolvedIncidentCount=0 AND UnresolvedIncidentCount=4
        AND FaultyStreetlightCount=1 AND FaultySensorCount=2 AND FallbackDurationSeconds=120
        AND ExpectedSensorReadingCount=16 AND ReceivedSensorReadingCount=15 AND ValidSensorReadingCount=14)
        THROW 50409,N'Показники звіту A або семантика межі доби неправильні.',1;
    IF NOT EXISTS(SELECT 1 FROM dbo.DailyReports WHERE ReportId=@ReportB AND ExpectedTelemetryCount=8
        AND IncidentCount=0 AND ResolvedIncidentCount=3 AND UnresolvedIncidentCount=0)
        THROW 50410,N'Звіт B не врахував усунення з попереднього сеансу.',1;
    IF NOT EXISTS(SELECT 1 FROM dbo.vw_TelemetryDetails WHERE SessionId=@A AND StreetlightId=@Light AND StepNumber=0
        AND ActualBrightness=0 AND EnergyKWh=0 AND ComparableEnergyKWh IS NULL AND BaselineEnergyKWh IS NULL)
        THROW 50411,N'Несправність дала фіктивну економію або втрачено відомий нуль.',1;
    IF NOT EXISTS(SELECT 1 FROM dbo.vw_TelemetryDetails WHERE SessionId=@A AND StreetlightId=@Light AND StepNumber=1
        AND ActualBrightness IS NULL AND EnergyKWh IS NULL)
        THROW 50412,N'Відсутню відповідь помилково враховано як відому енергію.',1;

    DECLARE @Stats table(StreetId int,StreetName nvarchar(100),ExpectedSeconds bigint,ReceivedSeconds bigint,
        AverageBrightness decimal(10,4),KnownEnergy decimal(28,12),ComparableEnergy decimal(28,12),
        BaselineEnergy decimal(28,12),SavingsPercent decimal(28,4),Coverage decimal(5,2),NormalCoverage decimal(5,2),Fallback bigint);
    DECLARE @From date=CONVERT(date,@StartA),@To date=DATEADD(day,2,CONVERT(date,@StartB));
    INSERT @Stats EXEC dbo.usp_GetEnergyStatistics NULL,@From,@To,@StreetId;
    IF NOT EXISTS(SELECT 1 FROM @Stats WHERE ExpectedSeconds=840 AND ReceivedSeconds=750 AND Coverage=89.29 AND Fallback=120)
        THROW 50413,N'Зведення не зважене за кроками або зараховує пропуски.',1;

    EXEC dbo.usp_CloseSimulationSession @B;
    IF @KeepDemo=1 COMMIT ELSE ROLLBACK;
    SELECT N'PASS: безперервність, виміри, усунення, межа доби та тривалості' AS Result,@KeepDemo AS DataSaved;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK;
    THROW;
END CATCH;
GO
