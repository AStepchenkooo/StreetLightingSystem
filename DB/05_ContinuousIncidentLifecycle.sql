/* 05 — безперервний облік. Запускайте в контексті цільової БД після зупинки застосунку.
   Початкові значення IsLegacy класифікують усі існуючі записи без зміни їхніх фактів. */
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
    DECLARE @MigrationLock int;
    EXEC @MigrationLock=sys.sp_getapplock @Resource=N'StreetLighting.Lifecycle',@LockMode='Exclusive',
         @LockOwner='Transaction',@LockTimeout=10000;
    IF @MigrationLock<0 THROW 50220,N'Не вдалося отримати блокування для міграції.',1;
    IF OBJECT_ID(N'dbo.Incidents',N'U') IS NULL OR OBJECT_ID(N'dbo.SimulationSessions',N'U') IS NULL
       OR OBJECT_ID(N'dbo.DailyReports',N'U') IS NULL OR OBJECT_ID(N'dbo.Telemetry',N'U') IS NULL
        THROW 50600,N'Виберіть БД StreetLightingSystem із початковою схемою.',1;
    IF COL_LENGTH(N'dbo.Incidents',N'IsLegacy') IS NOT NULL OR COL_LENGTH(N'dbo.SimulationSessions',N'IsLegacy') IS NOT NULL
       OR COL_LENGTH(N'dbo.Telemetry',N'ControlMode') IS NOT NULL OR COL_LENGTH(N'dbo.DailyReports',N'ComparableEnergyKWh') IS NOT NULL
        THROW 50601,N'Схема безперервного обліку вже існує або має частину нових атрибутів.',1;
    IF EXISTS (SELECT 1 FROM dbo.SimulationSessions WITH (TABLOCKX,HOLDLOCK) WHERE EndedAtUtc IS NULL)
        THROW 50602,N'Перед міграцією завершіть активний сеанс.',1;
EXEC(N'ALTER TABLE dbo.SimulationSessions ADD IsLegacy bit NOT NULL CONSTRAINT DF_Sessions_IsLegacy DEFAULT(1);');
EXEC(N'ALTER TABLE dbo.Incidents ADD IsLegacy bit NOT NULL CONSTRAINT DF_Incidents_IsLegacy DEFAULT(1),
    ResolvedSessionId int NULL CONSTRAINT FK_Incidents_ResolvedSession REFERENCES dbo.SimulationSessions(SessionId),
    ResolvedAtUtc datetime2(3) NULL, RepairRequestedAtUtc datetime2(3) NULL, ResolutionComment nvarchar(500) NULL;');
EXEC(N'ALTER TABLE dbo.Incidents ADD CONSTRAINT CK_Incidents_Resolution CHECK (
    (IsLegacy=1 AND ResolvedAtUtc IS NULL AND ResolvedSessionId IS NULL AND RepairRequestedAtUtc IS NULL AND ResolutionComment IS NULL)
    OR (IsLegacy=0 AND (
        (ResolvedAt IS NULL AND ResolvedAtUtc IS NULL AND ResolvedSessionId IS NULL
         AND (RepairRequestedAtUtc IS NOT NULL OR ResolutionComment IS NULL))
        OR (ResolvedAt IS NOT NULL AND ResolvedAtUtc IS NOT NULL
            AND (ResolvedSessionId IS NULL OR RepairRequestedAtUtc IS NOT NULL)
            AND (RepairRequestedAtUtc IS NULL OR ResolvedAtUtc>=RepairRequestedAtUtc))
    )));');
EXEC(N'ALTER TABLE dbo.Telemetry ADD ControlMode tinyint NULL
    CONSTRAINT CK_Telemetry_ControlMode CHECK (ControlMode IS NULL OR ControlMode BETWEEN 0 AND 3);');
EXEC(N'ALTER TABLE dbo.DailyReports ADD ComparableEnergyKWh decimal(14,4) NULL, ResolvedIncidentCount int NULL,
    UnresolvedIncidentCount int NULL, FaultyStreetlightCount int NULL, FaultySensorCount int NULL,
    NormalTelemetryCount bigint NULL, FallbackDurationSeconds bigint NULL, ExpectedSensorReadingCount bigint NULL,
    ReceivedSensorReadingCount bigint NULL, ValidSensorReadingCount bigint NULL;');
EXEC(N'ALTER TABLE dbo.DailyReports ADD CONSTRAINT CK_DailyReports_Lifecycle CHECK (
    (ComparableEnergyKWh IS NULL AND ResolvedIncidentCount IS NULL AND UnresolvedIncidentCount IS NULL
     AND FaultyStreetlightCount IS NULL AND FaultySensorCount IS NULL AND NormalTelemetryCount IS NULL
     AND FallbackDurationSeconds IS NULL AND ExpectedSensorReadingCount IS NULL
     AND ReceivedSensorReadingCount IS NULL AND ValidSensorReadingCount IS NULL)
    OR (ComparableEnergyKWh IS NOT NULL AND ResolvedIncidentCount IS NOT NULL AND UnresolvedIncidentCount IS NOT NULL
        AND FaultyStreetlightCount IS NOT NULL AND FaultySensorCount IS NOT NULL AND NormalTelemetryCount IS NOT NULL
        AND FallbackDurationSeconds IS NOT NULL AND ExpectedSensorReadingCount IS NOT NULL
        AND ReceivedSensorReadingCount IS NOT NULL AND ValidSensorReadingCount IS NOT NULL
        AND ComparableEnergyKWh BETWEEN 0 AND TotalEnergyKWh AND ResolvedIncidentCount>=0 AND UnresolvedIncidentCount>=0
        AND FaultyStreetlightCount>=0 AND FaultySensorCount>=0
        AND CONVERT(bigint,FaultyStreetlightCount)+FaultySensorCount<=UnresolvedIncidentCount
        AND NormalTelemetryCount BETWEEN 0 AND ReceivedTelemetryCount AND FallbackDurationSeconds>=0
        AND ReceivedSensorReadingCount BETWEEN 0 AND ExpectedSensorReadingCount
        AND ValidSensorReadingCount BETWEEN 0 AND ReceivedSensorReadingCount));');
EXEC(N'DROP INDEX UX_Incidents_OpenStreetlight ON dbo.Incidents;');
EXEC(N'DROP INDEX UX_Incidents_OpenSensor ON dbo.Incidents;');
EXEC(N'CREATE UNIQUE INDEX UX_Incidents_OpenStreetlight ON dbo.Incidents(StreetlightId,IncidentTypeId)
    INCLUDE(ResolvedAt) WHERE IsLegacy=0 AND ResolvedAt IS NULL AND StreetlightId IS NOT NULL;');
EXEC(N'CREATE UNIQUE INDEX UX_Incidents_OpenSensor ON dbo.Incidents(SensorId,IncidentTypeId)
    INCLUDE(ResolvedAt) WHERE IsLegacy=0 AND ResolvedAt IS NULL AND SensorId IS NOT NULL;');
EXEC(N'CREATE UNIQUE INDEX UX_Sessions_OnlyOneOpen ON dbo.SimulationSessions(EndedAtUtc) WHERE EndedAtUtc IS NULL;');
EXEC(N'CREATE INDEX IX_Incidents_LightTimeline ON dbo.Incidents(StreetlightId,DetectedAt) INCLUDE(ResolvedAt,IncidentTypeId)
    WHERE IsLegacy=0 AND StreetlightId IS NOT NULL;');
EXEC(N'CREATE INDEX IX_Incidents_SensorTimeline ON dbo.Incidents(SensorId,DetectedAt) INCLUDE(ResolvedAt,ResolvedSessionId)
    WHERE IsLegacy=0 AND SensorId IS NOT NULL;');
EXEC(N'CREATE INDEX IX_Telemetry_SessionStep ON dbo.Telemetry(SessionId,StepNumber)
    INCLUDE(IsLightingRequired,TargetBrightness,ActualBrightness,ControlMode) WITH (DROP_EXISTING=ON);');
EXEC(N'ALTER TABLE dbo.SimulationSessions DROP CONSTRAINT DF_Sessions_IsLegacy;');
EXEC(N'ALTER TABLE dbo.SimulationSessions ADD CONSTRAINT DF_Sessions_IsLegacy DEFAULT(0) FOR IsLegacy;');
EXEC(N'ALTER TABLE dbo.Incidents DROP CONSTRAINT DF_Incidents_IsLegacy;');
EXEC(N'ALTER TABLE dbo.Incidents ADD CONSTRAINT DF_Incidents_IsLegacy DEFAULT(0) FOR IsLegacy;');

EXEC(N'CREATE OR ALTER VIEW dbo.vw_VirtualClock AS
SELECT (
    SELECT TOP(1) DATEADD(second,CONVERT(int,(CONVERT(bigint,t.StepNumber)+1)*s.StepSeconds),s.VirtualStartedAt)
    FROM dbo.SimulationSessions s
    CROSS APPLY (SELECT TOP(1) StepNumber FROM dbo.Telemetry WHERE SessionId=s.SessionId ORDER BY StepNumber DESC) t
    ORDER BY DATEADD(second,CONVERT(int,(CONVERT(bigint,t.StepNumber)+1)*s.StepSeconds),s.VirtualStartedAt) DESC
) AS CompletedThrough;');

EXEC(N'CREATE OR ALTER PROCEDURE dbo.usp_LockSimulation
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Result int;
    EXEC @Result=sys.sp_getapplock @Resource=N''StreetLighting.Lifecycle'',@LockMode=''Exclusive'',
         @LockOwner=''Transaction'',@LockTimeout=10000;
    IF @Result<0 THROW 50220,N''Інша операція симуляції ще виконується. Повторіть запит.'',1;
END;');

EXEC(N'CREATE OR ALTER VIEW dbo.vw_TelemetryDetails AS
SELECT t.SessionId,t.StreetlightId,l.InventoryNumber,l.StreetId,st.Name AS StreetName,l.ModelId,m.ModelName,
       p.ProfileId,f.Name AS ProfileName,t.StepNumber,
       DATEADD(second,CONVERT(int,CONVERT(bigint,t.StepNumber)*s.StepSeconds),s.VirtualStartedAt) AS VirtualTimestamp,
       s.StepSeconds,s.IsLegacy,t.ControlMode,t.IsLightingRequired,t.TargetBrightness,t.ActualBrightness,m.RatedPower,
       CAST(m.RatedPower*t.ActualBrightness/100.0 AS decimal(16,4)) AS PowerWatts,
       powercalc.EnergyKWh,
       CAST(CASE WHEN comparable.IsComparable=1 THEN powercalc.EnergyKWh END AS decimal(24,12)) AS ComparableEnergyKWh,
       CAST(CASE WHEN comparable.IsComparable=1 THEN CASE WHEN t.IsLightingRequired=1 THEN m.RatedPower*s.StepSeconds/3600000.0 ELSE 0 END END AS decimal(24,12)) AS BaselineEnergyKWh,
       fault.HasLightFault
FROM dbo.Telemetry t JOIN dbo.SimulationStreetlights p ON p.SessionId=t.SessionId AND p.StreetlightId=t.StreetlightId
JOIN dbo.SimulationSessions s ON s.SessionId=t.SessionId JOIN dbo.Streetlights l ON l.StreetlightId=t.StreetlightId
JOIN dbo.Streets st ON st.StreetId=l.StreetId JOIN dbo.StreetlightModels m ON m.ModelId=l.ModelId
JOIN dbo.LightingProfiles f ON f.ProfileId=p.ProfileId
CROSS APPLY (SELECT DATEADD(second,CONVERT(int,CONVERT(bigint,t.StepNumber)*s.StepSeconds),s.VirtualStartedAt)) ts(StepTime)
CROSS APPLY (SELECT CAST(m.RatedPower*t.ActualBrightness/100.0*s.StepSeconds/3600000.0 AS decimal(24,12))) powercalc(EnergyKWh)
CROSS APPLY (SELECT CAST(CASE WHEN s.IsLegacy=0 AND EXISTS (
    SELECT 1 FROM dbo.Incidents a WHERE a.IsLegacy=0 AND a.StreetlightId=t.StreetlightId
      AND a.DetectedAt<=ts.StepTime AND (a.ResolvedAt IS NULL OR a.ResolvedAt>ts.StepTime)
) THEN 1 ELSE 0 END AS bit)) fault(HasLightFault)
CROSS APPLY (SELECT CASE WHEN t.ActualBrightness=t.TargetBrightness AND fault.HasLightFault=0 THEN 1 ELSE 0 END) comparable(IsComparable);');

EXEC(N'CREATE OR ALTER VIEW dbo.vw_StreetlightCurrentState AS
SELECT p.SessionId,p.StreetlightId,l.InventoryNumber,l.StreetId,st.Name AS StreetName,p.ProfileId,f.Name AS ProfileName,
       t.StepNumber,DATEADD(second,CONVERT(int,CONVERT(bigint,t.StepNumber)*s.StepSeconds),s.VirtualStartedAt) AS VirtualTimestamp,
       s.IsLegacy,t.ControlMode,t.IsLightingRequired,t.TargetBrightness,t.ActualBrightness,
       CAST(m.RatedPower*t.ActualBrightness/100.0 AS decimal(16,4)) AS PowerWatts,
       CASE WHEN t.StepNumber IS NULL THEN N''NO_DATA'' WHEN t.ActualBrightness IS NULL THEN N''NO_FEEDBACK''
            WHEN t.TargetBrightness<>t.ActualBrightness THEN N''MISMATCH'' WHEN t.ActualBrightness=0 THEN N''OFF'' ELSE N''ON'' END AS StateCode
FROM dbo.SimulationStreetlights p JOIN dbo.SimulationSessions s ON s.SessionId=p.SessionId
JOIN dbo.Streetlights l ON l.StreetlightId=p.StreetlightId JOIN dbo.Streets st ON st.StreetId=l.StreetId
JOIN dbo.StreetlightModels m ON m.ModelId=l.ModelId JOIN dbo.LightingProfiles f ON f.ProfileId=p.ProfileId
OUTER APPLY (SELECT TOP (1) t.StepNumber,t.ControlMode,t.IsLightingRequired,t.TargetBrightness,t.ActualBrightness
             FROM dbo.Telemetry t WHERE t.SessionId=p.SessionId AND t.StreetlightId=p.StreetlightId ORDER BY t.StepNumber DESC) t;');

EXEC(N'CREATE OR ALTER VIEW dbo.vw_IncidentDetails AS
SELECT a.IncidentId,a.SessionId,a.StreetlightId,a.SensorId,COALESCE(a.StreetlightId,d.StreetlightId) AS RelatedStreetlightId,
       l.InventoryNumber,l.StreetId,st.Name AS StreetName,d.SerialNumber,k.Name AS SensorTypeName,
       CASE WHEN a.SensorId IS NULL THEN N''STREETLIGHT'' ELSE N''SENSOR'' END AS DeviceType,
       a.IncidentTypeId,s.Name AS OriginSessionName,a.IsLegacy,a.ResolvedSessionId,a.ResolvedAtUtc,a.RepairRequestedAtUtc,a.ResolutionComment,
       f.Code AS IncidentCode,f.Name AS IncidentTypeName,a.DetectedAt,a.ResolvedAt,a.Description,
       CAST(CASE WHEN a.ResolvedAt IS NULL THEN 0 ELSE 1 END AS bit) AS IsResolved,
       DATEDIFF_BIG(second,a.DetectedAt,a.ResolvedAt) AS DurationSeconds,
       t.TargetBrightness AS DetectedTargetBrightness,t.ActualBrightness AS DetectedActualBrightness,
       r.Value AS DetectedSensorValue,r.IsValid AS DetectedSensorValueValid,
       CONVERT(bit,CASE WHEN t.StepNumber IS NULL THEN 0 ELSE 1 END) AS HasDetectionStep,
       t.ControlMode AS DetectedControlMode
FROM dbo.Incidents a JOIN dbo.IncidentTypes f ON f.IncidentTypeId=a.IncidentTypeId
LEFT JOIN dbo.Sensors d ON d.SensorId=a.SensorId LEFT JOIN dbo.SensorTypes k ON k.SensorTypeId=d.SensorTypeId
JOIN dbo.Streetlights l ON l.StreetlightId=COALESCE(a.StreetlightId,d.StreetlightId)
JOIN dbo.Streets st ON st.StreetId=l.StreetId
JOIN dbo.SimulationSessions s ON s.SessionId=a.SessionId
LEFT JOIN dbo.Telemetry t ON t.SessionId=a.SessionId AND t.StreetlightId=l.StreetlightId
    AND DATEDIFF_BIG(second,s.VirtualStartedAt,a.DetectedAt)=CONVERT(bigint,t.StepNumber)*s.StepSeconds
LEFT JOIN dbo.SensorReadings r ON r.SessionId=a.SessionId AND r.SensorId=a.SensorId AND r.StepNumber=t.StepNumber;');

EXEC(N'CREATE OR ALTER VIEW dbo.vw_DailyEnergyConsumption AS
SELECT SessionId,CONVERT(date,VirtualTimestamp) AS ReportDate,StreetlightId,StreetId,ModelId,ProfileId,IsLegacy,
       COUNT_BIG(*) AS ExpectedTelemetryCount,COUNT_BIG(ActualBrightness) AS ReceivedTelemetryCount,
       AVG(CAST(ActualBrightness AS decimal(10,4))) AS AverageBrightness,
       COALESCE(SUM(EnergyKWh),0) AS TotalEnergyKWh,COALESCE(SUM(BaselineEnergyKWh),0) AS BaselineEnergyKWh,
       COALESCE(SUM(ComparableEnergyKWh),0) AS ComparableEnergyKWh,
       SUM(CONVERT(bigint,StepSeconds)) AS ExpectedTelemetrySeconds,
       SUM(CONVERT(bigint,CASE WHEN ActualBrightness IS NOT NULL THEN StepSeconds ELSE 0 END)) AS ReceivedTelemetrySeconds,
       SUM(CONVERT(bigint,CASE WHEN ControlMode=0 AND ActualBrightness=TargetBrightness AND HasLightFault=0 THEN StepSeconds
                              WHEN ControlMode IS NOT NULL THEN 0 END)) AS NormalTelemetrySeconds,
       SUM(CONVERT(bigint,CASE WHEN ControlMode>0 THEN StepSeconds WHEN ControlMode=0 THEN 0 END)) AS FallbackDurationSeconds
FROM dbo.vw_TelemetryDetails
GROUP BY SessionId,CONVERT(date,VirtualTimestamp),StreetlightId,StreetId,ModelId,ProfileId,IsLegacy;');

EXEC(N'CREATE OR ALTER VIEW dbo.vw_DailyReportDetails AS
SELECT r.ReportId,r.SessionId,s.Name AS SessionName,s.IsLegacy,r.ReportDate,r.GeneratedAtUtc,r.TotalEnergyKWh,r.BaselineEnergyKWh,
       r.ComparableEnergyKWh,r.AverageBrightness,r.IncidentCount,r.ResolvedIncidentCount,r.UnresolvedIncidentCount,
       r.FaultyStreetlightCount,r.FaultySensorCount,r.ReportingStreetlightCount,r.ExpectedTelemetryCount,r.ReceivedTelemetryCount,
       r.ExpectedSensorReadingCount,r.ReceivedSensorReadingCount,r.ValidSensorReadingCount,
       r.BaselineEnergyKWh-r.ComparableEnergyKWh AS SavedEnergyKWh,
       CASE WHEN s.IsLegacy=0 THEN CAST(100.0*(r.BaselineEnergyKWh-r.ComparableEnergyKWh)/NULLIF(r.BaselineEnergyKWh,0) AS decimal(28,4)) END AS SavingsPercent,
       CAST(100.0*r.ReceivedTelemetryCount/NULLIF(r.ExpectedTelemetryCount,0) AS decimal(5,2)) AS TelemetryCoveragePercent,
       CONVERT(decimal(5,2),100.0*r.NormalTelemetryCount/NULLIF(r.ExpectedTelemetryCount,0)) AS NormalCoveragePercent,
       r.FallbackDurationSeconds,(r.ExpectedTelemetryCount-r.ReceivedTelemetryCount)*s.StepSeconds AS UnavailableDurationSeconds,
       (r.ExpectedSensorReadingCount-r.ReceivedSensorReadingCount)*s.StepSeconds AS UnavailableSensorDurationSeconds,
       CASE WHEN CONVERT(date,s.VirtualStartedAt)=r.ReportDate THEN s.VirtualStartedAt ELSE CONVERT(datetime2(0),r.ReportDate) END AS PeriodStart,
       DATEADD(day,1,CONVERT(datetime2(0),r.ReportDate)) AS PeriodEndExclusive,
       CAST(CASE WHEN CONVERT(date,s.VirtualStartedAt)=r.ReportDate AND CONVERT(time(0),s.VirtualStartedAt)<>CONVERT(time(0),''00:00:00'')
                 THEN 1 ELSE 0 END AS bit) AS IsPartialDay
FROM dbo.DailyReports r JOIN dbo.SimulationSessions s ON s.SessionId=r.SessionId;');

EXEC(N'CREATE OR ALTER TRIGGER dbo.trg_Sessions_ProtectTime ON dbo.SimulationSessions AFTER INSERT,UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.SessionId=i.SessionId
        WHERE i.IsLegacy<>d.IsLegacy OR i.StartedAtUtc<>d.StartedAtUtc OR i.VirtualStartedAt<>d.VirtualStartedAt OR i.StepSeconds<>d.StepSeconds
          OR (d.EndedAtUtc IS NOT NULL AND (i.EndedAtUtc IS NULL OR i.EndedAtUtc<>d.EndedAtUtc)))
        THROW 50107,N''Параметри часу сеансу незмінні; закритий сеанс не відкривається повторно.'',1;
    IF EXISTS (SELECT 1 FROM inserted i LEFT JOIN deleted d ON d.SessionId=i.SessionId
        CROSS JOIN dbo.vw_VirtualClock c WHERE d.SessionId IS NULL AND
        (i.IsLegacy=1 OR i.EndedAtUtc IS NOT NULL OR i.VirtualStartedAt<c.CompletedThrough))
        THROW 50224,N''Недопустима віртуальна межа нового сеансу.'',1;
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
        WHERE s.IsLegacy=1 OR s.EndedAtUtc IS NOT NULL OR t.StepNumber IS NULL
          OR i.ResolvedAt<>DATEADD(second,CONVERT(int,CONVERT(bigint,t.StepNumber)*s.StepSeconds),s.VirtualStartedAt)
          OR EXISTS (SELECT 1 FROM dbo.DailyReports a WHERE a.SessionId=s.SessionId AND a.ReportDate=CONVERT(date,i.ResolvedAt))
          OR CASE
            WHEN i.SensorId IS NOT NULL AND k.Code=N''CONNECTION_LOST'' AND r.SensorId IS NOT NULL THEN 1
            WHEN i.SensorId IS NOT NULL AND k.Code=N''INVALID_READING'' AND r.IsValid=1 THEN 1
            WHEN i.StreetlightId IS NOT NULL AND k.Code=N''CONNECTION_LOST'' AND t.ActualBrightness IS NOT NULL THEN 1
            WHEN k.Code=N''HARDWARE_FAILURE'' AND t.TargetBrightness>0 AND t.ActualBrightness>0 THEN 1
            WHEN k.Code=N''STATE_MISMATCH'' AND t.TargetBrightness>0 AND t.ActualBrightness=t.TargetBrightness THEN 1
            ELSE 0 END=0)
        THROW 50121,N''Усунення не підтверджене виміром цього пристрою на поточному кроці.'',1;
END;');

EXEC(N'CREATE OR ALTER PROCEDURE dbo.usp_CreateSimulationSession
    @Name nvarchar(100), @VirtualStartedAt datetime2(0), @StepSeconds int,
    @SessionId int OUTPUT, @StreetId int=NULL, @OverrideProfileId int=NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRAN;
        EXEC dbo.usp_LockSimulation;
        IF EXISTS (SELECT 1 FROM dbo.SimulationSessions WHERE EndedAtUtc IS NULL)
            THROW 50222,N''Спочатку завершіть активний сеанс.'',1;
        IF @StepSeconds IS NULL OR @StepSeconds NOT BETWEEN 1 AND 3600 OR 86400%NULLIF(@StepSeconds,0)<>0
            THROW 50223,N''Крок має ділити добу та становити від 1 до 3600 секунд.'',1;
        DECLARE @Boundary datetime2(0),@Offset int,@Day datetime2(0);
        SELECT @Boundary=CompletedThrough FROM dbo.vw_VirtualClock;
        IF @VirtualStartedAt IS NULL
        BEGIN
            SET @VirtualStartedAt=COALESCE(@Boundary,DATEADD(minute,1438,CONVERT(datetime2(0),CONVERT(date,SYSDATETIME()))));
            SET @Day=CONVERT(datetime2(0),CONVERT(date,@VirtualStartedAt));
            SET @Offset=DATEDIFF(second,@Day,@VirtualStartedAt);
            SET @VirtualStartedAt=DATEADD(second,((@Offset+@StepSeconds-1)/@StepSeconds)*@StepSeconds,@Day);
        END;
        IF @VirtualStartedAt<@Boundary
            THROW 50224,N''Початок сеансу раніше за останню завершену віртуальну межу.'',1;
        IF @StreetId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Streets WHERE StreetId=@StreetId)
            THROW 50201,N''Вулицю не знайдено.'',1;
        IF @OverrideProfileId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.LightingProfiles WHERE ProfileId=@OverrideProfileId)
            THROW 50202,N''Профіль не знайдено.'',1;
        INSERT dbo.SimulationSessions(Name,VirtualStartedAt,StepSeconds) VALUES(@Name,@VirtualStartedAt,@StepSeconds);
        SET @SessionId=CONVERT(int,SCOPE_IDENTITY());
        INSERT dbo.SimulationStreetlights(SessionId,StreetlightId,ProfileId)
        SELECT @SessionId,StreetlightId,COALESCE(@OverrideProfileId,ProfileId) FROM dbo.Streetlights
        WHERE IsEnabled=1 AND (@StreetId IS NULL OR StreetId=@StreetId);
        IF @@ROWCOUNT=0 THROW 50203,N''Немає активних світильників для симуляції.'',1;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        THROW;
    END CATCH;
END;');

EXEC(N'CREATE OR ALTER PROCEDURE dbo.usp_CloseSimulationSession @SessionId int=NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRAN;
        EXEC dbo.usp_LockSimulation;
        UPDATE dbo.SimulationSessions SET EndedAtUtc=SYSUTCDATETIME()
        WHERE EndedAtUtc IS NULL AND (@SessionId IS NULL OR SessionId=@SessionId);
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        THROW;
    END CATCH;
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
        DECLARE @R table(SensorId int NOT NULL PRIMARY KEY,Value decimal(10,2) NOT NULL,IsValid bit NOT NULL);
        DECLARE @T table(StreetlightId int NOT NULL PRIMARY KEY,IsLightingRequired bit NOT NULL,TargetBrightness tinyint NOT NULL,ActualBrightness tinyint NULL,ControlMode tinyint NOT NULL);
        INSERT @R SELECT SensorId,Value,IsValid FROM OPENJSON(@SensorReadingsJson)
            WITH (SensorId int ''strict $.sensorId'',Value decimal(10,2) ''strict $.value'',IsValid bit ''strict $.isValid'');
        INSERT @T SELECT StreetlightId,IsLightingRequired,TargetBrightness,ActualBrightness,ControlMode FROM OPENJSON(@TelemetryJson)
            WITH (StreetlightId int ''strict $.streetlightId'',IsLightingRequired bit ''strict $.isLightingRequired'',
                  TargetBrightness tinyint ''strict $.targetBrightness'',ActualBrightness tinyint ''strict $.actualBrightness'',ControlMode tinyint ''strict $.controlMode'');
        IF NOT EXISTS (SELECT 1 FROM @T) OR (SELECT COUNT_BIG(*) FROM @T)<>(SELECT COUNT_BIG(*) FROM dbo.SimulationStreetlights WHERE SessionId=@SessionId)
            THROW 50207,N''Потрібен один рядок телеметрії для кожного учасника.'',1;
        INSERT dbo.SensorReadings(SessionId,SensorId,StepNumber,Value,IsValid)
        SELECT @SessionId,SensorId,@StepNumber,Value,IsValid FROM @R;
        INSERT dbo.Telemetry(SessionId,StreetlightId,StepNumber,IsLightingRequired,TargetBrightness,ActualBrightness,ControlMode)
        SELECT @SessionId,StreetlightId,@StepNumber,IsLightingRequired,TargetBrightness,ActualBrightness,ControlMode FROM @T;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        THROW;
    END CATCH;
END;');

EXEC(N'CREATE OR ALTER PROCEDURE dbo.usp_RegisterIncident
    @SessionId int,@IncidentCode nvarchar(30),@DetectedAt datetime2(0),@Description nvarchar(500),
    @IncidentId bigint OUTPUT,@StreetlightId int=NULL,@SensorId int=NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRAN;
        EXEC dbo.usp_LockSimulation;
        DECLARE @SessionLock int,@TypeId int;
        SELECT @SessionLock=SessionId FROM dbo.SimulationSessions WITH (UPDLOCK,HOLDLOCK) WHERE SessionId=@SessionId AND EndedAtUtc IS NULL AND IsLegacy=0;
        IF @SessionLock IS NULL THROW 50208,N''Активний сеанс не знайдено.'',1;
        SELECT @TypeId=IncidentTypeId FROM dbo.IncidentTypes WHERE Code=@IncidentCode;
        IF @TypeId IS NULL THROW 50209,N''Тип аварії не знайдено.'',1;
        IF (@StreetlightId IS NULL AND @SensorId IS NULL) OR (@StreetlightId IS NOT NULL AND @SensorId IS NOT NULL)
            THROW 50210,N''Потрібно вказати рівно один пристрій.'',1;
        IF NOT EXISTS (
            SELECT 1 FROM dbo.SimulationStreetlights p
            WHERE p.SessionId=@SessionId AND p.StreetlightId=COALESCE(@StreetlightId,
                (SELECT StreetlightId FROM dbo.Sensors WHERE SensorId=@SensorId)))
            THROW 50117,N''Пристрій не бере участі в сеансі.'',1;
        SET @IncidentId=NULL;
        SELECT @IncidentId=IncidentId FROM dbo.Incidents WHERE IsLegacy=0 AND IncidentTypeId=@TypeId AND ResolvedAt IS NULL
          AND ((@StreetlightId IS NOT NULL AND StreetlightId=@StreetlightId) OR (@SensorId IS NOT NULL AND SensorId=@SensorId));
        IF @IncidentId IS NULL
        BEGIN
            INSERT dbo.Incidents(SessionId,StreetlightId,SensorId,IncidentTypeId,DetectedAt,Description)
            VALUES(@SessionId,@StreetlightId,@SensorId,@TypeId,@DetectedAt,@Description);
            SET @IncidentId=CONVERT(bigint,SCOPE_IDENTITY());
        END;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        THROW;
    END CATCH;
END;');

EXEC(N'CREATE OR ALTER PROCEDURE dbo.usp_RequestIncidentRepair
    @IncidentId bigint,@Comment nvarchar(500)=NULL,@Resolved bit OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRAN;
        EXEC dbo.usp_LockSimulation;
        DECLARE @Now datetime2(3)=SYSUTCDATETIME(),@Boundary datetime2(0);
        SET @Resolved=0;
        IF NOT EXISTS (SELECT 1 FROM dbo.Incidents WHERE IncidentId=@IncidentId AND IsLegacy=0 AND ResolvedAt IS NULL)
            THROW 50211,N''Активну аварію не знайдено.'',1;
        IF EXISTS (SELECT 1 FROM dbo.SimulationSessions WHERE EndedAtUtc IS NULL)
            UPDATE dbo.Incidents SET RepairRequestedAtUtc=@Now,ResolutionComment=@Comment
            WHERE IncidentId=@IncidentId AND RepairRequestedAtUtc IS NULL;
        ELSE
        BEGIN
            SELECT @Boundary=CompletedThrough FROM dbo.vw_VirtualClock;
            UPDATE dbo.Incidents SET ResolvedAt=@Boundary,ResolvedAtUtc=@Now,
                RepairRequestedAtUtc=COALESCE(RepairRequestedAtUtc,@Now),
                ResolutionComment=COALESCE(@Comment,ResolutionComment)
            WHERE IncidentId=@IncidentId;
            SET @Resolved=1;
        END;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        THROW;
    END CATCH;
END;');

EXEC(N'CREATE OR ALTER PROCEDURE dbo.usp_ResolveIncident
    @IncidentId bigint,@ResolvedSessionId int,@ResolvedAt datetime2(0)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRAN;
        EXEC dbo.usp_LockSimulation;
        IF @ResolvedSessionId IS NULL OR @ResolvedAt IS NULL
            THROW 50212,N''Для підтвердження потрібні сеанс і час виміру.'',1;
        UPDATE dbo.Incidents SET ResolvedSessionId=@ResolvedSessionId,ResolvedAt=@ResolvedAt,ResolvedAtUtc=SYSUTCDATETIME()
        WHERE IncidentId=@IncidentId AND IsLegacy=0 AND ResolvedAt IS NULL AND RepairRequestedAtUtc IS NOT NULL;
        IF @@ROWCOUNT<>1 THROW 50211,N''Активного запиту на усунення не знайдено.'',1;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        THROW;
    END CATCH;
END;');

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
            INSERT dbo.DailyReports(SessionId,ReportDate,TotalEnergyKWh,BaselineEnergyKWh,AverageBrightness,IncidentCount,
                   ReportingStreetlightCount,ExpectedTelemetryCount,ReceivedTelemetryCount,ComparableEnergyKWh,
                   ResolvedIncidentCount,UnresolvedIncidentCount,FaultyStreetlightCount,FaultySensorCount,
                   NormalTelemetryCount,FallbackDurationSeconds,ExpectedSensorReadingCount,ReceivedSensorReadingCount,ValidSensorReadingCount)
            SELECT @SessionId,@ReportDate,COALESCE(SUM(EnergyKWh),0),COALESCE(SUM(BaselineEnergyKWh),0),
                   AVG(CAST(ActualBrightness AS decimal(10,4))),@New,
                   COUNT(DISTINCT CASE WHEN ActualBrightness IS NOT NULL THEN StreetlightId END),@Expected,COUNT_BIG(ActualBrightness),
                   COALESCE(SUM(ComparableEnergyKWh),0),@Resolved,@Open,@FaultyLights,@FaultySensors,
                   COUNT_BIG(CASE WHEN ControlMode=0 AND ActualBrightness=TargetBrightness AND HasLightFault=0 THEN 1 END),
                   SUM(CONVERT(bigint,CASE WHEN ControlMode>0 THEN StepSeconds ELSE 0 END)),
                   @SensorExpected,@SensorReceived,@SensorValid
            FROM dbo.vw_TelemetryDetails WHERE SessionId=@SessionId AND StepNumber>=@FirstStep AND StepNumber<@EndStep;
            SET @ReportId=CONVERT(bigint,SCOPE_IDENTITY());
        END;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        THROW;
    END CATCH;
END;');

EXEC(N'CREATE OR ALTER PROCEDURE dbo.usp_GetEnergyStatistics
    @SessionId int,@FromDate date,@ToDateExclusive date,@StreetId int=NULL,@StreetlightId int=NULL,@ProfileId int=NULL,@ModelId int=NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @FromDate IS NULL OR @ToDateExclusive IS NULL OR @ToDateExclusive<=@FromDate
        THROW 50216,N''Некоректний діапазон дат.'',1;
    ;WITH a AS (
        SELECT StreetId,StreetName,
               SUM(CONVERT(bigint,StepSeconds)) AS ExpectedTelemetrySeconds,
               SUM(CONVERT(bigint,CASE WHEN ActualBrightness IS NOT NULL THEN StepSeconds ELSE 0 END)) AS ReceivedTelemetrySeconds,
               SUM(CONVERT(bigint,CASE WHEN ControlMode=0 AND ActualBrightness=TargetBrightness AND HasLightFault=0 THEN StepSeconds
                                       WHEN ControlMode IS NOT NULL THEN 0 END)) AS NormalTelemetrySeconds,
               SUM(CONVERT(bigint,CASE WHEN ControlMode>0 THEN StepSeconds WHEN ControlMode=0 THEN 0 END)) AS FallbackDurationSeconds,
               SUM(CONVERT(decimal(24,4),ActualBrightness)*StepSeconds) AS BrightnessSeconds,
               SUM(EnergyKWh) AS TotalEnergyKWh,SUM(ComparableEnergyKWh) AS ComparableEnergyKWh,
               SUM(BaselineEnergyKWh) AS BaselineEnergyKWh
        FROM dbo.vw_TelemetryDetails WHERE ((@SessionId IS NULL AND IsLegacy=0) OR SessionId=@SessionId)
          AND VirtualTimestamp>=@FromDate AND VirtualTimestamp<@ToDateExclusive
          AND (@StreetId IS NULL OR StreetId=@StreetId) AND (@StreetlightId IS NULL OR StreetlightId=@StreetlightId)
          AND (@ProfileId IS NULL OR ProfileId=@ProfileId) AND (@ModelId IS NULL OR ModelId=@ModelId)
        GROUP BY StreetId,StreetName
    ) SELECT StreetId,StreetName,ExpectedTelemetrySeconds,ReceivedTelemetrySeconds,
        CONVERT(decimal(10,4),BrightnessSeconds/NULLIF(ReceivedTelemetrySeconds,0)) AS AverageBrightness,
        TotalEnergyKWh,ComparableEnergyKWh,BaselineEnergyKWh,
        CAST(100.0*(BaselineEnergyKWh-ComparableEnergyKWh)/NULLIF(BaselineEnergyKWh,0) AS decimal(28,4)) AS SavingsPercent,
        CAST(100.0*ReceivedTelemetrySeconds/NULLIF(ExpectedTelemetrySeconds,0) AS decimal(5,2)) AS TelemetryCoveragePercent,
        CAST(100.0*NormalTelemetrySeconds/NULLIF(ExpectedTelemetrySeconds,0) AS decimal(5,2)) AS NormalCoveragePercent,
        FallbackDurationSeconds
    FROM a ORDER BY StreetName;
END;');

    COMMIT;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK;
    THROW;
END CATCH;
GO
SELECT DB_NAME() AS DatabaseName,CompletedThrough FROM dbo.vw_VirtualClock;
GO
