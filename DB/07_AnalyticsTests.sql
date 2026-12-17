
/* Run in a separate test database. Set @KeepDemo=1 only to inspect the fixtures in the UI. */
SET XACT_ABORT ON;
SET NOCOUNT ON;
DECLARE @KeepDemo bit=0,@street int=(SELECT TOP(1) StreetId FROM dbo.Streets ORDER BY StreetId);
DECLARE @start datetime2(0)=DATEADD(day,2,CONVERT(datetime2(0),CONVERT(date,
    COALESCE((SELECT CompletedThrough FROM dbo.vw_VirtualClock),SYSDATETIME())))),
    @a int,@b int,@light int,@json nvarchar(max),@readings nvarchar(max),@failure bigint,@lost bigint,@new bigint,@resolved bit;
IF @street IS NULL THROW 50770,N'Потрібні початкові дані.',1;
BEGIN TRY
    BEGIN TRAN;
    EXEC dbo.usp_CreateSimulationSession N'Аналітика 06 A',@start,60,@a OUTPUT,@street;
    SELECT @light=MIN(StreetlightId) FROM dbo.SimulationStreetlights WHERE SessionId=@a;
    SELECT @json=(SELECT StreetlightId streetlightId,CONVERT(bit,1) isLightingRequired,
        100 targetBrightness,CASE WHEN StreetlightId=@light THEN 0 ELSE 100 END actualBrightness,0 controlMode
        FROM dbo.SimulationStreetlights WHERE SessionId=@a FOR JSON PATH);
    EXEC dbo.usp_RecordSimulationStep @a,0,N'[]',@json;
    EXEC dbo.usp_RegisterIncident @a,N'HARDWARE_FAILURE',@start,N'Тест',@failure OUTPUT,@light;
    DECLARE @a1 datetime2(0)=DATEADD(second,60,@start);
    SELECT @json=(SELECT StreetlightId streetlightId,CONVERT(bit,1) isLightingRequired,
        100 targetBrightness,CASE WHEN StreetlightId=@light THEN NULL ELSE 100 END actualBrightness,1 controlMode
        FROM dbo.SimulationStreetlights WHERE SessionId=@a FOR JSON PATH,INCLUDE_NULL_VALUES);
    EXEC dbo.usp_RecordSimulationStep @a,1,N'[]',@json;
    EXEC dbo.usp_RegisterIncident @a,N'CONNECTION_LOST',@a1,N'Тест',@lost OUTPUT,@light;
    EXEC dbo.usp_CloseSimulationSession @a;
    EXEC dbo.usp_RequestIncidentRepair @lost,NULL,@resolved OUTPUT;

    DECLARE @b0 datetime2(0)=DATEADD(second,180,@start),@b1 datetime2(0)=DATEADD(second,210,@start);
    EXEC dbo.usp_CreateSimulationSession N'Аналітика 06 B',@b0,30,@b OUTPUT,@street;
    EXEC dbo.usp_RequestIncidentRepair @failure,NULL,@resolved OUTPUT;
    SELECT @json=(SELECT StreetlightId streetlightId,CONVERT(bit,1) isLightingRequired,100 targetBrightness,100 actualBrightness,
        2 controlMode FROM dbo.SimulationStreetlights WHERE SessionId=@b FOR JSON PATH);
    SELECT @readings=(SELECT s.SensorId sensorId,CONVERT(decimal(10,2),1) value,CONVERT(bit,1) isValid
        FROM dbo.SimulationStreetlights p JOIN dbo.Sensors s ON s.StreetlightId=p.StreetlightId
        WHERE p.SessionId=@b FOR JSON PATH);
    EXEC dbo.usp_RecordSimulationStep @b,0,@readings,@json;
    EXEC dbo.usp_ResolveIncident @failure,@b,@b0;
    SELECT @json=(SELECT StreetlightId streetlightId,CONVERT(bit,1) isLightingRequired,100 targetBrightness,
        CASE WHEN StreetlightId=@light THEN 0 ELSE 100 END actualBrightness,0 controlMode
        FROM dbo.SimulationStreetlights WHERE SessionId=@b FOR JSON PATH);
    EXEC dbo.usp_RecordSimulationStep @b,1,@readings,@json;
    EXEC dbo.usp_RegisterIncident @b,N'HARDWARE_FAILURE',@b1,N'Тест',@new OUTPUT,@light;
    EXEC dbo.usp_CloseSimulationSession @b;

    DECLARE @from datetime2(0)=DATEADD(second,30,@start),@until datetime2(0)=DATEADD(second,300,@start);
    DECLARE @heat table(LightId int,Inventory nvarchar(100),Street nvarchar(100),[Start] datetime2,[End] datetime2,
        Brightness decimal(9,3),Energy decimal(24,9),Received int,Normal int,Fallback int,Fault int,UnknownMode int,Missing int);
    INSERT @heat EXEC dbo.usp_GetLightingHeatmap @from,@until,5,@street;
    IF NOT EXISTS(SELECT 1 FROM @heat WHERE LightId=@light AND Brightness=33.333 AND Received=90
        AND Fault=120 AND Fallback=30 AND Missing=120 AND Energy>0)
        THROW 50771,N'Теплова карта неправильно врахувала обрізання кроку, пропуск або зважування.',1;

    DECLARE @rel table(DeviceId int,Device nvarchar(100),Kind nvarchar(20),Street nvarchar(100),Model nvarchar(100),
        Observed bigint,NewCount int,ResolvedCount int,OpenCount int,Healthy bigint,HealthyPct decimal(6,2),
        Available bigint,AvailablePct decimal(6,2),Mttr decimal(21,2),Mtbf decimal(21,2),Fallback bigint);
    INSERT @rel EXEC dbo.usp_GetEquipmentReliability @start,@until,@street;
    IF NOT EXISTS (SELECT 1 FROM @rel WHERE Kind='LIGHT' AND DeviceId=@light AND Observed=180 AND Healthy=30
        AND Available=120 AND NewCount=3 AND ResolvedCount=2 AND OpenCount=1 AND Mttr=120 AND Mtbf=30 AND Fallback=90)
        THROW 50772,N'Рейтинг неправильно об’єднав накладені аварії або порахував MTTR/MTBF.',1;
    IF NOT EXISTS (SELECT 1 FROM @rel WHERE Kind='LUX' AND Observed=180 AND Healthy=180 AND Available=60 AND Fallback IS NULL)
        THROW 50773,N'Доступність датчика змішано зі справністю або станом світильника.',1;
    DELETE FROM @rel;
    INSERT @rel EXEC dbo.usp_GetEquipmentReliability @from,@until,@street,NULL,'LIGHT';
    IF NOT EXISTS (SELECT 1 FROM @rel WHERE DeviceId=@light AND Observed=150 AND Healthy=30 AND NewCount=2 AND Mtbf IS NULL)
        THROW 50774,N'Аварію до початку періоду або недостатні дані MTBF оброблено неправильно.',1;
    SET @from=DATEADD(day,1,@from); SET @until=DATEADD(day,1,@until);
    DELETE FROM @heat;
    INSERT @heat EXEC dbo.usp_GetLightingHeatmap @from,@until,5,@street;
    IF NOT EXISTS(SELECT 1 FROM @heat WHERE LightId=@light AND Brightness IS NULL AND Energy IS NULL AND Received=0 AND Missing=270)
        THROW 50775,N'Відсутні дані підмінено нулем.',1;
    DELETE FROM @rel;
    INSERT @rel EXEC dbo.usp_GetEquipmentReliability @from,@until,@street,NULL,'LIGHT';
    IF NOT EXISTS (SELECT 1 FROM @rel WHERE DeviceId=@light AND Observed=0 AND HealthyPct IS NULL AND AvailablePct IS NULL AND OpenCount=1)
        THROW 50776,N'Період без спостережень невірно позначено як справний.',1;
    DELETE FROM @heat;
    SET @until=DATEADD(second,30,@start);
    INSERT @heat EXEC dbo.usp_GetLightingHeatmap @start,@until,5,@street;
    IF NOT EXISTS(SELECT 1 FROM @heat WHERE LightId=@light AND Brightness=0 AND Energy=0 AND Received=30 AND Fault=30)
        THROW 50777,N'Виміряний нуль помилково позначено як відсутній.',1;

    DECLARE @legacy int;
    SELECT TOP(1) @legacy=SessionId,@from=VirtualTimestamp,@until=DATEADD(second,StepSeconds,VirtualTimestamp)
    FROM dbo.vw_TelemetryDetails WHERE IsLegacy=1 AND ActualBrightness IS NOT NULL ORDER BY VirtualTimestamp,SessionId;
    IF @legacy IS NOT NULL
    BEGIN
        DELETE FROM @heat;
        INSERT @heat EXEC dbo.usp_GetLightingHeatmap @from,@until,5;
        IF EXISTS(SELECT 1 FROM @heat WHERE Received>0) THROW 50778,N'Безперервна карта змішала попередні сеанси.',1;
        DELETE FROM @heat;
        INSERT @heat EXEC dbo.usp_GetLightingHeatmap @from,@until,5,@SessionId=@legacy;
        IF NOT EXISTS(SELECT 1 FROM @heat WHERE Received>0) THROW 50779,N'Попередній сеанс недоступний для окремого перегляду.',1;
    END;
    IF @KeepDemo=1 COMMIT ELSE ROLLBACK;
    SELECT N'PASS 06' Result,@start FixtureStart,@a FirstSession,@b SecondSession,@KeepDemo Kept;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK;
    THROW;
END CATCH;
GO
