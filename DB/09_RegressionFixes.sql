
/* Запускати в окремій засіяній БД зі схемою 08. Контрольні дані відкочуються. */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET ARITHABORT ON;
SET NUMERIC_ROUNDABORT OFF;
SET XACT_ABORT ON;
SET NOCOUNT ON;
IF DB_NAME()=N'StreetLightingDB' THROW 50900,N'Виберіть тестову БД.',1;

DECLARE @street int=(SELECT MIN(StreetId) FROM dbo.Streetlights WHERE IsEnabled=1),
        @light int,@sensor int,@session int,@incident bigint,@report bigint,@resolved bit,
        @time datetime2(0),@day date,@offset int=0,@kind int=1,@error int,@telemetry nvarchar(max);
SELECT @light=MIN(StreetlightId) FROM dbo.Streetlights WHERE StreetId=@street AND IsEnabled=1;
SELECT @sensor=s.SensorId FROM dbo.Sensors s JOIN dbo.SensorTypes k ON k.SensorTypeId=s.SensorTypeId
WHERE s.StreetlightId=@light AND k.Code=N'ILLUMINANCE';
IF @sensor IS NULL THROW 50901,N'Потрібні початкові дані.',1;

SET @day=DATEADD(day,2,CONVERT(date,COALESCE((SELECT CompletedThrough FROM dbo.vw_VirtualClock),SYSDATETIME())));
SET @time=CONVERT(datetime2(0),@day);
WHILE @kind<=3
BEGIN
    BEGIN TRY
        BEGIN TRAN;
        EXEC dbo.usp_CreateSimulationSession N'08 контроль пакета',@time,60,@session OUTPUT,@street;
        IF @kind=2
        BEGIN
            SELECT @telemetry=(SELECT StreetlightId streetlightId,CAST(0 AS bit) isLightingRequired,0 targetBrightness,
                0 actualBrightness,0 controlMode FROM dbo.SimulationStreetlights WHERE SessionId=@session FOR JSON PATH);
            EXEC dbo.usp_RecordSimulationStep @session,0,N'[]',@telemetry;
        END;
        IF @kind<3
            INSERT dbo.SensorReadings(SessionId,SensorId,StepNumber,Value,IsValid) VALUES(@session,@sensor,0,42,1);
        ELSE
        BEGIN
            SELECT @telemetry=(SELECT StreetlightId streetlightId,CAST(0 AS bit) isLightingRequired,0 targetBrightness,
                0 actualBrightness,0 controlMode FROM dbo.SimulationStreetlights WHERE SessionId=@session FOR JSON PATH);
            DECLARE @invalid nvarchar(max)=(SELECT @sensor sensorId,-1 value,CAST(1 AS bit) isValid FOR JSON PATH);
            EXEC dbo.usp_RecordSimulationStep @session,0,@invalid,@telemetry;
        END;
        THROW 50902,N'Недопустимий запис показника пройшов.',1;
    END TRY
    BEGIN CATCH
        SET @error=ERROR_NUMBER();
        IF XACT_STATE()<>0 ROLLBACK;
        IF @error<>CASE WHEN @kind<3 THEN 50122 ELSE 50111 END THROW;
        IF EXISTS(SELECT 1 FROM dbo.Telemetry WHERE SessionId=@session)
           OR EXISTS(SELECT 1 FROM dbo.SensorReadings WHERE SessionId=@session)
            THROW 50903,N'Після відхилення залишилися часткові дані.',1;
        SELECT N'PASS D01' AS Result,@kind AS Scenario,@error AS ErrorNumber;
    END CATCH;
    SET @kind+=1;
END;

-- Окремо перевіряються початкова команда 0%, додатна команда та маскування апаратною відмовою.
SET @kind=1;
WHILE @kind<=5
BEGIN
    BEGIN TRY
        BEGIN TRAN;
        EXEC dbo.usp_CreateSimulationSession N'08 підтвердження усунення',@time,60,@session OUTPUT,@street;
        IF @kind=5
        BEGIN
            SELECT @telemetry=(SELECT StreetlightId streetlightId,CAST(1 AS bit) isLightingRequired,50 targetBrightness,
                CASE WHEN StreetlightId=@light THEN 0 ELSE 50 END actualBrightness,0 controlMode
                FROM dbo.SimulationStreetlights WHERE SessionId=@session FOR JSON PATH);
            EXEC dbo.usp_RecordSimulationStep @session,0,N'[]',@telemetry;
            DECLARE @hardware bigint;
            EXEC dbo.usp_RegisterIncident @session,N'HARDWARE_FAILURE',@time,N'Тест маскування',@hardware OUTPUT,@light;
        END;
        DECLARE @detectedStep int=CASE WHEN @kind=5 THEN 1 ELSE 0 END;
        DECLARE @detectedTime datetime2(0)=DATEADD(minute,@detectedStep,@time);
        DECLARE @origin int=CASE WHEN @kind IN(1,4,5) THEN 0 ELSE 50 END;
        SELECT @telemetry=(SELECT StreetlightId streetlightId,CAST(CASE WHEN @origin>0 THEN 1 ELSE 0 END AS bit) isLightingRequired,
            @origin targetBrightness,CASE WHEN StreetlightId=@light THEN 25 ELSE @origin END actualBrightness,0 controlMode
            FROM dbo.SimulationStreetlights WHERE SessionId=@session FOR JSON PATH);
        EXEC dbo.usp_RecordSimulationStep @session,@detectedStep,N'[]',@telemetry;
        EXEC dbo.usp_RegisterIncident @session,N'STATE_MISMATCH',@detectedTime,N'Тест підтвердження',@incident OUTPUT,@light;
        EXEC dbo.usp_RequestIncidentRepair @incident,NULL,@resolved OUTPUT;
        IF @resolved<>0 THROW 50904,N'Аварію усунено без показника.',1;
        DECLARE @target int=CASE WHEN @kind IN(3,4) THEN 50 ELSE 0 END;
        DECLARE @nextStep int=@detectedStep+1,@nextTime datetime2(0)=DATEADD(minute,@detectedStep+1,@time);
        SELECT @telemetry=(SELECT StreetlightId streetlightId,CAST(CASE WHEN @target>0 THEN 1 ELSE 0 END AS bit) isLightingRequired,
            @target targetBrightness,@target actualBrightness,0 controlMode
            FROM dbo.SimulationStreetlights WHERE SessionId=@session FOR JSON PATH);
        EXEC dbo.usp_RecordSimulationStep @session,@nextStep,N'[]',@telemetry;
        EXEC dbo.usp_ResolveIncident @incident,@session,@nextTime;
        IF @kind NOT IN(1,3) THROW 50905,N'Недостатній доказ помилково підтвердив усунення.',1;
        IF NOT EXISTS(SELECT 1 FROM dbo.Incidents WHERE IncidentId=@incident AND ResolvedSessionId=@session AND ResolvedAt=@nextTime)
            THROW 50906,N'Підтвердження не записано.',1;
        ROLLBACK;
        SELECT N'PASS D03' AS Result,@kind AS Scenario,N'Підтверджено' AS Outcome;
    END TRY
    BEGIN CATCH
        SET @error=ERROR_NUMBER();
        IF XACT_STATE()<>0 ROLLBACK;
        IF @kind IN(1,3) OR @error<>50121 THROW;
        SELECT N'PASS D03' AS Result,@kind AS Scenario,@error AS ErrorNumber;
    END CATCH;
    SET @kind+=1;
END;

-- Два кроки, 50% для всіх доступних відгуків, один відсутній відгук.
BEGIN TRY
    BEGIN TRAN;
    SET @time=DATEADD(minute,1438,CONVERT(datetime2(0),@day));
    EXEC dbo.usp_CreateSimulationSession N'08 точність добового звіту',@time,60,@session OUTPUT;
    WHILE @offset<2
    BEGIN
        SELECT @telemetry=(SELECT StreetlightId streetlightId,CAST(1 AS bit) isLightingRequired,50 targetBrightness,
            CASE WHEN StreetlightId=@light AND @offset=1 THEN NULL ELSE 50 END actualBrightness,0 controlMode
            FROM dbo.SimulationStreetlights WHERE SessionId=@session FOR JSON PATH,INCLUDE_NULL_VALUES);
        DECLARE @valid nvarchar(max)=(SELECT @sensor sensorId,42 value,CAST(1 AS bit) isValid FOR JSON PATH);
        EXEC dbo.usp_RecordSimulationStep @session,@offset,@valid,@telemetry;
        SET @offset+=1;
    END;
    EXEC dbo.usp_GenerateDailyReport @session,@day,@report OUTPUT;
    IF NOT EXISTS(SELECT 1 FROM dbo.SensorReadings WHERE SessionId=@session GROUP BY SessionId HAVING COUNT(*)=2)
        THROW 50907,N'Валідний пакет показників не записано.',1;
    IF NOT EXISTS(SELECT 1 FROM dbo.vw_DailyReportDetails WHERE ReportId=@report AND SavingsPercent=50
        AND ReceivedTelemetryCount=ExpectedTelemetryCount-1)
        THROW 50908,N'Добовий відсоток відрізняється від точного очікуваного значення.',1;
    SELECT N'PASS D06' Result,SavingsPercent,ComparableEnergyKWh,BaselineEnergyKWh,
        ExpectedTelemetryCount,ReceivedTelemetryCount FROM dbo.vw_DailyReportDetails WHERE ReportId=@report;
    ROLLBACK;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK;
    THROW;
END CATCH;
