USE master;
GO
IF DB_ID(N'StreetLightingDB') IS NULL
    EXEC(N'CREATE DATABASE [StreetLightingDB]');
GO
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
    IF EXISTS (SELECT 1 FROM sys.tables WHERE schema_id=SCHEMA_ID(N'dbo') AND name IN
       (N'Streets',N'StreetlightModels',N'LightingProfiles',N'Streetlights',N'SensorTypes',N'Sensors',
        N'SimulationSessions',N'SimulationStreetlights',N'SensorReadings',N'Telemetry',N'IncidentTypes',N'Incidents',N'DailyReports',N'Users',N'Roles'))
        THROW 50001, N'Таблиці вже існують. Скрипт призначений для нової БД; дані не видаляються.', 1;

    CREATE TABLE dbo.Roles (
        RoleId int IDENTITY(1,1) NOT NULL CONSTRAINT PK_Roles PRIMARY KEY,
        Code varchar(16) NOT NULL CONSTRAINT UQ_Roles_Code UNIQUE,
        Name nvarchar(50) NOT NULL,
        CONSTRAINT CK_Roles_Code CHECK (Code COLLATE Latin1_General_100_BIN2 IN ('Operator','Viewer') AND DATALENGTH(Code)=LEN(Code)),
        CONSTRAINT CK_Roles_Name CHECK (LEN(LTRIM(RTRIM(Name)))>0)
    );

    CREATE TABLE dbo.Users (
        UserId int IDENTITY(1,1) NOT NULL CONSTRAINT PK_Users PRIMARY KEY,
        Username nvarchar(64) NOT NULL CONSTRAINT UQ_Users_Username UNIQUE,
        PasswordHash nvarchar(512) NOT NULL,
        RoleId int NOT NULL CONSTRAINT FK_Users_Roles REFERENCES dbo.Roles(RoleId),
        IsActive bit NOT NULL CONSTRAINT DF_Users_IsActive DEFAULT(1),
        CONSTRAINT CK_Users_Username CHECK (LEN(Username)>0 AND DATALENGTH(Username)=DATALENGTH(LTRIM(RTRIM(Username)))),
        CONSTRAINT CK_Users_PasswordHash CHECK (LEN(LTRIM(RTRIM(PasswordHash)))>0)
    );
    CREATE INDEX IX_Users_RoleId ON dbo.Users(RoleId);

    CREATE TABLE dbo.Streets (
        StreetId int IDENTITY(1,1) NOT NULL CONSTRAINT PK_Streets PRIMARY KEY,
        Name nvarchar(100) NOT NULL CONSTRAINT UQ_Streets_Name UNIQUE,
        CONSTRAINT CK_Streets_Name CHECK (LEN(LTRIM(RTRIM(Name)))>0)
    );
    CREATE TABLE dbo.StreetlightModels (
        ModelId int IDENTITY(1,1) NOT NULL CONSTRAINT PK_StreetlightModels PRIMARY KEY,
        Manufacturer nvarchar(100) NOT NULL,
        ModelName nvarchar(100) NOT NULL,
        RatedPower decimal(8,2) NOT NULL,
        LuminousFlux int NOT NULL,
        LifetimeHours int NOT NULL,
        CONSTRAINT UQ_StreetlightModels_Name UNIQUE (Manufacturer,ModelName),
        CONSTRAINT CK_StreetlightModels_Values CHECK (RatedPower>0 AND LuminousFlux>0 AND LifetimeHours>0),
        CONSTRAINT CK_StreetlightModels_Name CHECK (LEN(LTRIM(RTRIM(Manufacturer)))>0 AND LEN(LTRIM(RTRIM(ModelName)))>0)
    );
    CREATE TABLE dbo.LightingProfiles (
        ProfileId int IDENTITY(1,1) NOT NULL CONSTRAINT PK_LightingProfiles PRIMARY KEY,
        Name nvarchar(100) NOT NULL CONSTRAINT UQ_LightingProfiles_Name UNIQUE,
        LuxThreshold decimal(10,2) NOT NULL,
        IdleBrightness tinyint NOT NULL,
        ActiveBrightness tinyint NOT NULL,
        MotionTimeout int NOT NULL,
        CONSTRAINT CK_LightingProfiles_Values CHECK (LuxThreshold>=0 AND IdleBrightness BETWEEN 0 AND 100
            AND ActiveBrightness BETWEEN IdleBrightness AND 100 AND MotionTimeout>=0),
        CONSTRAINT CK_LightingProfiles_Name CHECK (LEN(LTRIM(RTRIM(Name)))>0)
    );
    CREATE TABLE dbo.Streetlights (
        StreetlightId int IDENTITY(1,1) NOT NULL CONSTRAINT PK_Streetlights PRIMARY KEY,
        StreetId int NOT NULL CONSTRAINT FK_Streetlights_Streets REFERENCES dbo.Streets(StreetId),
        ModelId int NOT NULL CONSTRAINT FK_Streetlights_Models REFERENCES dbo.StreetlightModels(ModelId),
        ProfileId int NOT NULL CONSTRAINT FK_Streetlights_Profiles REFERENCES dbo.LightingProfiles(ProfileId),
        InventoryNumber nvarchar(30) NOT NULL CONSTRAINT UQ_Streetlights_Inventory UNIQUE,
        InstallationDate date NOT NULL,
        IsEnabled bit NOT NULL CONSTRAINT DF_Streetlights_IsEnabled DEFAULT (1),
        CONSTRAINT CK_Streetlights_Inventory CHECK (LEN(LTRIM(RTRIM(InventoryNumber)))>0)
    );
    CREATE TABLE dbo.SensorTypes (
        SensorTypeId int IDENTITY(1,1) NOT NULL CONSTRAINT PK_SensorTypes PRIMARY KEY,
        Code nvarchar(30) NOT NULL CONSTRAINT UQ_SensorTypes_Code UNIQUE,
        Name nvarchar(100) NOT NULL CONSTRAINT UQ_SensorTypes_Name UNIQUE,
        Unit nvarchar(20) NOT NULL,
        CONSTRAINT CK_SensorTypes_Text CHECK (LEN(LTRIM(RTRIM(Code)))>0 AND LEN(LTRIM(RTRIM(Name)))>0 AND LEN(LTRIM(RTRIM(Unit)))>0)
    );
    CREATE TABLE dbo.Sensors (
        SensorId int IDENTITY(1,1) NOT NULL CONSTRAINT PK_Sensors PRIMARY KEY,
        StreetlightId int NOT NULL CONSTRAINT FK_Sensors_Streetlights REFERENCES dbo.Streetlights(StreetlightId),
        SensorTypeId int NOT NULL CONSTRAINT FK_Sensors_Types REFERENCES dbo.SensorTypes(SensorTypeId),
        SerialNumber nvarchar(30) NOT NULL CONSTRAINT UQ_Sensors_Serial UNIQUE,
        CONSTRAINT UQ_Sensors_StreetlightType UNIQUE (StreetlightId,SensorTypeId),
        CONSTRAINT CK_Sensors_Serial CHECK (LEN(LTRIM(RTRIM(SerialNumber)))>0)
    );
    CREATE TABLE dbo.SimulationSessions (
        SessionId int IDENTITY(1,1) NOT NULL CONSTRAINT PK_SimulationSessions PRIMARY KEY,
        Name nvarchar(100) NOT NULL,
        StartedAtUtc datetime2(3) NOT NULL CONSTRAINT DF_Sessions_Started DEFAULT SYSUTCDATETIME(),
        EndedAtUtc datetime2(3) NULL,
        VirtualStartedAt datetime2(0) NOT NULL,
        StepSeconds int NOT NULL,
        CONSTRAINT CK_Sessions_Name CHECK (LEN(LTRIM(RTRIM(Name)))>0),
        CONSTRAINT CK_Sessions_RealTime CHECK (EndedAtUtc IS NULL OR EndedAtUtc>=StartedAtUtc),
        CONSTRAINT CK_Sessions_Step CHECK (StepSeconds BETWEEN 1 AND 86400 AND 86400 % NULLIF(StepSeconds,0)=0
            AND DATEDIFF(second,CONVERT(date,VirtualStartedAt),VirtualStartedAt) % NULLIF(StepSeconds,0)=0)
    );
    CREATE TABLE dbo.SimulationStreetlights (
        SessionId int NOT NULL CONSTRAINT FK_SimulationStreetlights_Sessions REFERENCES dbo.SimulationSessions(SessionId),
        StreetlightId int NOT NULL CONSTRAINT FK_SimulationStreetlights_Streetlights REFERENCES dbo.Streetlights(StreetlightId),
        ProfileId int NOT NULL CONSTRAINT FK_SimulationStreetlights_Profiles REFERENCES dbo.LightingProfiles(ProfileId),
        CONSTRAINT PK_SimulationStreetlights PRIMARY KEY (SessionId,StreetlightId)
    );
    CREATE TABLE dbo.SensorReadings (
        SessionId int NOT NULL CONSTRAINT FK_SensorReadings_Sessions REFERENCES dbo.SimulationSessions(SessionId),
        SensorId int NOT NULL CONSTRAINT FK_SensorReadings_Sensors REFERENCES dbo.Sensors(SensorId),
        StepNumber int NOT NULL,
        Value decimal(10,2) NOT NULL,
        IsValid bit NOT NULL,
        CONSTRAINT PK_SensorReadings PRIMARY KEY (SessionId,SensorId,StepNumber),
        CONSTRAINT CK_SensorReadings_Step CHECK (StepNumber>=0)
    );
    CREATE TABLE dbo.Telemetry (
        SessionId int NOT NULL,
        StreetlightId int NOT NULL,
        StepNumber int NOT NULL,
        IsLightingRequired bit NOT NULL,
        TargetBrightness tinyint NOT NULL,
        ActualBrightness tinyint NULL,
        CONSTRAINT PK_Telemetry PRIMARY KEY (SessionId,StreetlightId,StepNumber),
        CONSTRAINT FK_Telemetry_Participants FOREIGN KEY (SessionId,StreetlightId)
            REFERENCES dbo.SimulationStreetlights(SessionId,StreetlightId),
        CONSTRAINT CK_Telemetry_Step CHECK (StepNumber>=0),
        CONSTRAINT CK_Telemetry_Brightness CHECK (TargetBrightness BETWEEN 0 AND 100
            AND (ActualBrightness IS NULL OR ActualBrightness BETWEEN 0 AND 100)
            AND (IsLightingRequired=1 OR TargetBrightness=0))
    );
    CREATE TABLE dbo.IncidentTypes (
        IncidentTypeId int IDENTITY(1,1) NOT NULL CONSTRAINT PK_IncidentTypes PRIMARY KEY,
        Code nvarchar(30) NOT NULL CONSTRAINT UQ_IncidentTypes_Code UNIQUE,
        Name nvarchar(100) NOT NULL CONSTRAINT UQ_IncidentTypes_Name UNIQUE,
        Description nvarchar(500) NOT NULL,
        CONSTRAINT CK_IncidentTypes_Text CHECK (LEN(LTRIM(RTRIM(Code)))>0 AND LEN(LTRIM(RTRIM(Name)))>0)
    );
    CREATE TABLE dbo.Incidents (
        IncidentId bigint IDENTITY(1,1) NOT NULL CONSTRAINT PK_Incidents PRIMARY KEY,
        SessionId int NOT NULL CONSTRAINT FK_Incidents_Sessions REFERENCES dbo.SimulationSessions(SessionId),
        StreetlightId int NULL,
        SensorId int NULL CONSTRAINT FK_Incidents_Sensors REFERENCES dbo.Sensors(SensorId),
        IncidentTypeId int NOT NULL CONSTRAINT FK_Incidents_Types REFERENCES dbo.IncidentTypes(IncidentTypeId),
        DetectedAt datetime2(0) NOT NULL,
        ResolvedAt datetime2(0) NULL,
        Description nvarchar(500) NOT NULL,
        CONSTRAINT FK_Incidents_Participants FOREIGN KEY (SessionId,StreetlightId)
            REFERENCES dbo.SimulationStreetlights(SessionId,StreetlightId),
        CONSTRAINT CK_Incidents_OneDevice CHECK ((StreetlightId IS NOT NULL AND SensorId IS NULL)
            OR (StreetlightId IS NULL AND SensorId IS NOT NULL)),
        CONSTRAINT CK_Incidents_Time CHECK (ResolvedAt IS NULL OR ResolvedAt>=DetectedAt)
    );
    CREATE TABLE dbo.DailyReports (
        ReportId bigint IDENTITY(1,1) NOT NULL CONSTRAINT PK_DailyReports PRIMARY KEY,
        SessionId int NOT NULL CONSTRAINT FK_DailyReports_Sessions REFERENCES dbo.SimulationSessions(SessionId),
        ReportDate date NOT NULL,
        GeneratedAtUtc datetime2(3) NOT NULL CONSTRAINT DF_DailyReports_Generated DEFAULT SYSUTCDATETIME(),
        TotalEnergyKWh decimal(14,4) NOT NULL,
        BaselineEnergyKWh decimal(14,4) NOT NULL,
        AverageBrightness decimal(5,2) NULL,
        IncidentCount int NOT NULL,
        ReportingStreetlightCount int NOT NULL,
        ExpectedTelemetryCount bigint NOT NULL,
        ReceivedTelemetryCount bigint NOT NULL,
        CONSTRAINT UQ_DailyReports_SessionDate UNIQUE (SessionId,ReportDate),
        CONSTRAINT CK_DailyReports_Values CHECK (TotalEnergyKWh>=0 AND BaselineEnergyKWh>=0
            AND IncidentCount>=0 AND ReportingStreetlightCount>=0
            AND ExpectedTelemetryCount>0 AND ReceivedTelemetryCount BETWEEN 0 AND ExpectedTelemetryCount
            AND ReportingStreetlightCount<=ReceivedTelemetryCount
            AND ((ReceivedTelemetryCount=0 AND AverageBrightness IS NULL AND TotalEnergyKWh=0 AND BaselineEnergyKWh=0)
              OR (ReceivedTelemetryCount>0 AND AverageBrightness IS NOT NULL AND AverageBrightness BETWEEN 0 AND 100)))
    );

    CREATE INDEX IX_Streetlights_StreetId ON dbo.Streetlights(StreetId);
    CREATE INDEX IX_Streetlights_ModelId ON dbo.Streetlights(ModelId);
    CREATE INDEX IX_Streetlights_ProfileId ON dbo.Streetlights(ProfileId);
    CREATE INDEX IX_Sensors_SensorTypeId ON dbo.Sensors(SensorTypeId);
    CREATE INDEX IX_SimulationStreetlights_Streetlight ON dbo.SimulationStreetlights(StreetlightId,SessionId);
    CREATE INDEX IX_SimulationStreetlights_Profile ON dbo.SimulationStreetlights(ProfileId);
    CREATE INDEX IX_SensorReadings_SessionStep ON dbo.SensorReadings(SessionId,StepNumber) INCLUDE (Value,IsValid);
    CREATE INDEX IX_Telemetry_SessionStep ON dbo.Telemetry(SessionId,StepNumber) INCLUDE (IsLightingRequired,TargetBrightness,ActualBrightness);
    CREATE INDEX IX_Incidents_SessionDetected ON dbo.Incidents(SessionId,DetectedAt);
    CREATE UNIQUE INDEX UX_Incidents_OpenStreetlight ON dbo.Incidents(SessionId,StreetlightId,IncidentTypeId)
        WHERE ResolvedAt IS NULL AND StreetlightId IS NOT NULL;
    CREATE UNIQUE INDEX UX_Incidents_OpenSensor ON dbo.Incidents(SessionId,SensorId,IncidentTypeId)
        WHERE ResolvedAt IS NULL AND SensorId IS NOT NULL;

/* Схема безперервного обліку для чистої БД. */
EXEC(N'ALTER TABLE dbo.SimulationSessions ADD IsLegacy bit NOT NULL CONSTRAINT DF_Sessions_IsLegacy DEFAULT(0);');
EXEC(N'ALTER TABLE dbo.Incidents ADD IsLegacy bit NOT NULL CONSTRAINT DF_Incidents_IsLegacy DEFAULT(0),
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

EXEC(N'/* Міжтабличні обмеження та захист історичних даних. */
CREATE OR ALTER TRIGGER dbo.trg_StreetlightModels_ProtectHistory ON dbo.StreetlightModels AFTER UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.ModelId=i.ModelId
        JOIN dbo.Streetlights l ON l.ModelId=i.ModelId
        JOIN dbo.SimulationStreetlights p ON p.StreetlightId=l.StreetlightId
        WHERE i.RatedPower<>d.RatedPower OR i.LuminousFlux<>d.LuminousFlux OR i.LifetimeHours<>d.LifetimeHours
            OR i.Manufacturer<>d.Manufacturer OR i.ModelName<>d.ModelName)
        THROW 50101,N''Модель вже використана в симуляції: її характеристики не змінюються.'',1;
END;');

EXEC(N'CREATE OR ALTER TRIGGER dbo.trg_LightingProfiles_ProtectHistory ON dbo.LightingProfiles AFTER UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.ProfileId=i.ProfileId
        JOIN dbo.SimulationStreetlights p ON p.ProfileId=i.ProfileId
        WHERE i.Name<>d.Name OR i.LuxThreshold<>d.LuxThreshold OR i.IdleBrightness<>d.IdleBrightness
           OR i.ActiveBrightness<>d.ActiveBrightness OR i.MotionTimeout<>d.MotionTimeout)
        THROW 50102,N''Використаний профіль не змінюється; створіть новий профіль.'',1;
END;');

EXEC(N'CREATE OR ALTER TRIGGER dbo.trg_Streetlights_ProtectHistory ON dbo.Streetlights AFTER UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.StreetlightId=i.StreetlightId
        JOIN dbo.SimulationStreetlights p ON p.StreetlightId=i.StreetlightId
        WHERE i.StreetId<>d.StreetId OR i.ModelId<>d.ModelId OR i.InventoryNumber<>d.InventoryNumber
           OR i.InstallationDate<>d.InstallationDate)
        THROW 50103,N''Світильник вже має історію. Можна змінювати лише профіль за замовчуванням та IsEnabled.'',1;
END;');

EXEC(N'CREATE OR ALTER TRIGGER dbo.trg_Sensors_ProtectHistory ON dbo.Sensors AFTER INSERT,UPDATE,DELETE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM (SELECT StreetlightId FROM inserted UNION SELECT StreetlightId FROM deleted) x
        JOIN dbo.SimulationStreetlights p ON p.StreetlightId=x.StreetlightId)
        THROW 50104,N''Склад датчиків світильника, що брав участь у симуляції, не змінюється.'',1;
END;');

EXEC(N'CREATE OR ALTER TRIGGER dbo.trg_SensorTypes_ProtectCode ON dbo.SensorTypes AFTER UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.SensorTypeId=i.SensorTypeId
        JOIN dbo.Sensors s ON s.SensorTypeId=i.SensorTypeId WHERE i.Code<>d.Code OR i.Unit<>d.Unit)
        THROW 50105,N''Код та одиницю вимірювання використовуваного типу датчика не можна змінювати.'',1;
END;');

EXEC(N'CREATE OR ALTER TRIGGER dbo.trg_IncidentTypes_ProtectCode ON dbo.IncidentTypes AFTER UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IncidentTypeId=i.IncidentTypeId
        JOIN dbo.Incidents a ON a.IncidentTypeId=i.IncidentTypeId WHERE i.Code<>d.Code)
        THROW 50106,N''Код використовуваного типу аварії не можна змінювати.'',1;
END;');

EXEC(N'CREATE OR ALTER TRIGGER dbo.trg_Participants_Validate ON dbo.SimulationStreetlights AFTER INSERT,UPDATE,DELETE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted)
        THROW 50108,N''Склад створеного сеансу та його профілі незмінні.'',1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.SimulationSessions s ON s.SessionId=i.SessionId
        JOIN dbo.Streetlights l ON l.StreetlightId=i.StreetlightId
        WHERE s.EndedAtUtc IS NOT NULL OR l.IsEnabled=0
          OR EXISTS (SELECT 1 FROM dbo.Telemetry t WHERE t.SessionId=i.SessionId)
          OR EXISTS (SELECT 1 FROM dbo.SensorReadings r WHERE r.SessionId=i.SessionId)
          OR EXISTS (SELECT 1 FROM dbo.Incidents a WHERE a.SessionId=i.SessionId)
          OR (SELECT COUNT(*) FROM dbo.Sensors d JOIN dbo.SensorTypes k ON k.SensorTypeId=d.SensorTypeId
                 WHERE d.StreetlightId=i.StreetlightId AND k.Code IN (N''ILLUMINANCE'',N''MOTION''))<>2
          OR (SELECT COUNT(*) FROM dbo.Sensors d WHERE d.StreetlightId=i.StreetlightId)<>2)
        THROW 50109,N''Учасник повинен бути активним, мати два потрібні датчики; склад фіксується до початку симуляції.'',1;
END;');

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

EXEC(N'CREATE OR ALTER TRIGGER dbo.trg_DailyReports_ProtectHistory ON dbo.DailyReports AFTER UPDATE,DELETE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted)
        THROW 50119,N''Автоматично сформовані звіти є незмінними.'',1;
END;');

EXEC(N'/* Представлення. Віртуальний час — умовний локальний час без переходу DST. */
CREATE OR ALTER VIEW dbo.vw_StreetlightDetails AS
SELECT l.StreetlightId,l.InventoryNumber,l.StreetId,s.Name AS StreetName,l.ModelId,m.Manufacturer,m.ModelName,
       m.RatedPower,m.LuminousFlux,m.LifetimeHours,l.ProfileId,p.Name AS ProfileName,p.LuxThreshold,p.IdleBrightness,
       p.ActiveBrightness,p.MotionTimeout,l.InstallationDate,l.IsEnabled
FROM dbo.Streetlights l JOIN dbo.Streets s ON s.StreetId=l.StreetId
JOIN dbo.StreetlightModels m ON m.ModelId=l.ModelId JOIN dbo.LightingProfiles p ON p.ProfileId=l.ProfileId;');

EXEC(N'CREATE OR ALTER VIEW dbo.vw_SensorHistory AS
SELECT r.SessionId,r.SensorId,d.StreetlightId,l.InventoryNumber,d.SerialNumber,k.Code AS SensorTypeCode,k.Name AS SensorTypeName,
       k.Unit,r.StepNumber,DATEADD(second,CONVERT(int,CONVERT(bigint,r.StepNumber)*s.StepSeconds),s.VirtualStartedAt) AS VirtualTimestamp,
       r.Value,r.IsValid
FROM dbo.SensorReadings r JOIN dbo.SimulationSessions s ON s.SessionId=r.SessionId
JOIN dbo.Sensors d ON d.SensorId=r.SensorId JOIN dbo.SensorTypes k ON k.SensorTypeId=d.SensorTypeId
JOIN dbo.Streetlights l ON l.StreetlightId=d.StreetlightId;');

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

ALTER TABLE dbo.DailyReports ADD PreciseSavingsPercent decimal(28,4) NULL;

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
    -- Тимчасова таблиця належить виклику процедури запису. Вставка показників є частиною тієї самої інструкції.
    IF OBJECT_ID(N''tempdb..#SimulationStepReadings'') IS NOT NULL
    BEGIN
        INSERT dbo.SensorReadings(SessionId,SensorId,StepNumber,Value,IsValid)
        SELECT i.SessionId,r.SensorId,i.StepNumber,r.Value,r.IsValid
        FROM (SELECT DISTINCT SessionId,StepNumber FROM inserted) i
        CROSS JOIN #SimulationStepReadings r;
    END;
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

EXEC(N'CREATE OR ALTER PROCEDURE dbo.usp_GetLightingHeatmap
    @From datetime2(0), @Until datetime2(0), @BucketMinutes int, @StreetId int=NULL, @SessionId int=NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @From IS NULL OR @Until IS NULL OR @From>=@Until OR @BucketMinutes IS NULL
       OR @BucketMinutes NOT IN(5,15,30,60,120,240,720,1440)
       OR DATEDIFF_BIG(second,@From,@Until)>96*CONVERT(bigint,@BucketMinutes)*60
        THROW 50710,N''Оберіть до 96 інтервалів теплової карти.'',1;

    ;WITH Buckets AS (
        SELECT @From AS BucketStart
        UNION ALL SELECT DATEADD(minute,@BucketMinutes,BucketStart)
        FROM Buckets WHERE DATEADD(minute,@BucketMinutes,BucketStart)<@Until
    ), Cells AS (
        SELECT BucketStart,CASE WHEN DATEADD(minute,@BucketMinutes,BucketStart)<@Until
                         THEN DATEADD(minute,@BucketMinutes,BucketStart) ELSE @Until END AS BucketEnd
        FROM Buckets
    ), Samples AS (
        SELECT t.StreetlightId,t.VirtualTimestamp AS SampleStart,DATEADD(second,t.StepSeconds,t.VirtualTimestamp) AS SampleEnd,
               t.ActualBrightness,t.PowerWatts,
               CASE WHEN t.HasLightFault=1 OR t.ActualBrightness<>t.TargetBrightness THEN 3
                    WHEN t.ActualBrightness IS NULL THEN 0 WHEN t.ControlMode>0 THEN 2
                    WHEN t.ControlMode=0 THEN 1 ELSE 4 END AS WorkState
        FROM dbo.vw_TelemetryDetails t
        WHERE ((@SessionId IS NULL AND t.IsLegacy=0) OR t.SessionId=@SessionId)
          AND (@StreetId IS NULL OR t.StreetId=@StreetId)
          AND t.VirtualTimestamp<@Until AND DATEADD(second,t.StepSeconds,t.VirtualTimestamp)>@From
    )
    SELECT l.StreetlightId,l.InventoryNumber,l.StreetName,c.BucketStart,c.BucketEnd,
           CONVERT(decimal(9,3),SUM(CONVERT(bigint,s.ActualBrightness)*x.Seconds)/NULLIF(1.0*SUM(CASE WHEN s.ActualBrightness IS NOT NULL THEN x.Seconds ELSE 0 END),0)) AS Brightness,
           CONVERT(decimal(24,9),SUM(s.PowerWatts*x.Seconds/3600000.0)) AS Energy,
           SUM(CASE WHEN s.ActualBrightness IS NOT NULL THEN x.Seconds ELSE 0 END) AS ReceivedSeconds,
           SUM(CASE WHEN s.WorkState=1 THEN x.Seconds ELSE 0 END) AS NormalSeconds,
           SUM(CASE WHEN s.WorkState=2 THEN x.Seconds ELSE 0 END) AS FallbackSeconds,
           SUM(CASE WHEN s.WorkState=3 THEN x.Seconds ELSE 0 END) AS FaultSeconds,
           SUM(CASE WHEN s.WorkState=4 THEN x.Seconds ELSE 0 END) AS UnknownModeSeconds,
           DATEDIFF(second,c.BucketStart,c.BucketEnd)-SUM(CASE WHEN s.WorkState IN(1,2,3,4) THEN x.Seconds ELSE 0 END) AS NoObservationSeconds
    FROM dbo.vw_StreetlightDetails l CROSS JOIN Cells c
    LEFT JOIN Samples s ON s.StreetlightId=l.StreetlightId AND s.SampleStart<c.BucketEnd AND s.SampleEnd>c.BucketStart
    CROSS APPLY (VALUES(DATEDIFF(second,
        CASE WHEN s.SampleStart>c.BucketStart THEN s.SampleStart ELSE c.BucketStart END,
        CASE WHEN s.SampleEnd<c.BucketEnd THEN s.SampleEnd ELSE c.BucketEnd END))) x(Seconds)
    WHERE (@StreetId IS NULL OR l.StreetId=@StreetId) AND
      (@SessionId IS NULL OR EXISTS (SELECT 1 FROM dbo.SimulationStreetlights p WHERE p.SessionId=@SessionId AND p.StreetlightId=l.StreetlightId))
    GROUP BY l.StreetlightId,l.InventoryNumber,l.StreetName,c.BucketStart,c.BucketEnd
    ORDER BY l.StreetName,l.InventoryNumber,c.BucketStart OPTION(MAXRECURSION 96);
END;');

EXEC(N'CREATE OR ALTER PROCEDURE dbo.usp_GetEquipmentReliability
    @From datetime2(0), @Until datetime2(0), @StreetId int=NULL, @ModelId int=NULL, @Kind varchar(6)=NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @From IS NULL OR @Until IS NULL OR @From>=@Until OR DATEDIFF_BIG(second,@From,@Until)>366*86400
       OR (@Kind IS NOT NULL AND @Kind NOT IN(''LIGHT'',''SENSOR'',''LUX'',''MOTION''))
        THROW 50711,N''Оберіть коректний період до 366 днів та тип обладнання.'',1;

    SELECT CONVERT(bit,0) IsSensor,l.StreetlightId DeviceId,l.StreetlightId,l.InventoryNumber DeviceName,
           CONVERT(nvarchar(20),N''LIGHT'') Kind,l.StreetName,l.ModelName
    INTO #Devices FROM dbo.vw_StreetlightDetails l
    WHERE (@StreetId IS NULL OR l.StreetId=@StreetId) AND (@ModelId IS NULL OR l.ModelId=@ModelId) AND (@Kind IS NULL OR @Kind=''LIGHT'')
    UNION ALL
    SELECT CONVERT(bit,1),d.SensorId,l.StreetlightId,d.SerialNumber,
           CASE k.Code WHEN ''ILLUMINANCE'' THEN ''LUX'' ELSE k.Code END,l.StreetName,l.ModelName
    FROM dbo.vw_StreetlightDetails l JOIN dbo.Sensors d ON d.StreetlightId=l.StreetlightId
    JOIN dbo.SensorTypes k ON k.SensorTypeId=d.SensorTypeId
    WHERE (@StreetId IS NULL OR l.StreetId=@StreetId) AND (@ModelId IS NULL OR l.ModelId=@ModelId)
      AND (@Kind IS NULL OR @Kind=''SENSOR'' OR (@Kind=''LUX'' AND k.Code=''ILLUMINANCE'') OR @Kind=k.Code);
    CREATE UNIQUE CLUSTERED INDEX IX_Devices ON #Devices(IsSensor,DeviceId);

    SELECT d.IsSensor,d.DeviceId,
           CASE WHEN t.VirtualTimestamp<@From THEN @From ELSE t.VirtualTimestamp END AS ObsStart,
           CASE WHEN e.StepEnd>@Until THEN @Until ELSE e.StepEnd END AS ObsEnd,
           CASE WHEN (d.IsSensor=0 AND t.ActualBrightness IS NOT NULL) OR (d.IsSensor=1 AND r.IsValid=1) THEN 1 ELSE 0 END AS Available,
           CASE WHEN d.IsSensor=0 AND t.ControlMode>0 THEN 1 ELSE 0 END AS Fallback
    INTO #Steps
    FROM #Devices d JOIN dbo.vw_TelemetryDetails t ON t.StreetlightId=d.StreetlightId AND t.IsLegacy=0
    LEFT JOIN dbo.SensorReadings r ON d.IsSensor=1 AND r.SensorId=d.DeviceId AND r.SessionId=t.SessionId AND r.StepNumber=t.StepNumber
    CROSS APPLY (VALUES(DATEADD(second,t.StepSeconds,t.VirtualTimestamp))) e(StepEnd)
    WHERE t.VirtualTimestamp<@Until AND e.StepEnd>@From;
    CREATE CLUSTERED INDEX IX_Steps ON #Steps(IsSensor,DeviceId,ObsStart);

    SELECT d.IsSensor,d.DeviceId,i.IncidentId,i.DetectedAt,i.ResolvedAt
    INTO #Events
    FROM #Devices d JOIN dbo.Incidents i ON i.IsLegacy=0 AND
      ((d.IsSensor=0 AND i.StreetlightId=d.DeviceId) OR (d.IsSensor=1 AND i.SensorId=d.DeviceId))
    WHERE i.DetectedAt<@Until AND (i.ResolvedAt IS NULL OR i.ResolvedAt>=@From);
    CREATE CLUSTERED INDEX IX_Events ON #Events(IsSensor,DeviceId,DetectedAt,IncidentId);

    ;WITH Running AS (
        SELECT *,MAX(COALESCE(ResolvedAt,@Until)) OVER(PARTITION BY IsSensor,DeviceId ORDER BY DetectedAt,IncidentId
                   ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) AS PriorEnd
        FROM #Events WHERE ResolvedAt IS NULL OR ResolvedAt>DetectedAt
    ), Islands AS (
        SELECT *,SUM(CASE WHEN PriorEnd>=DetectedAt THEN 0 ELSE 1 END)
            OVER(PARTITION BY IsSensor,DeviceId ORDER BY DetectedAt,IncidentId ROWS UNBOUNDED PRECEDING) AS Island
        FROM Running
    )
    SELECT IsSensor,DeviceId,MIN(DetectedAt) AS Began,MAX(COALESCE(ResolvedAt,@Until)) AS Ended
    INTO #Episodes FROM Islands GROUP BY IsSensor,DeviceId,Island;
    CREATE CLUSTERED INDEX IX_Episodes ON #Episodes(IsSensor,DeviceId,Began);

    ;WITH Observed AS (
        SELECT IsSensor,DeviceId,SUM(DATEDIFF_BIG(second,ObsStart,ObsEnd)) AS Seconds,
               SUM(CASE WHEN Available=1 THEN DATEDIFF_BIG(second,ObsStart,ObsEnd) ELSE 0 END) AS AvailableSeconds,
               SUM(CASE WHEN Fallback=1 THEN DATEDIFF_BIG(second,ObsStart,ObsEnd) ELSE 0 END) AS FallbackSeconds
        FROM #Steps GROUP BY IsSensor,DeviceId
    ), FaultTime AS (
        SELECT s.IsSensor,s.DeviceId,SUM(DATEDIFF_BIG(second,
            CASE WHEN s.ObsStart>e.Began THEN s.ObsStart ELSE e.Began END,
            CASE WHEN s.ObsEnd<e.Ended THEN s.ObsEnd ELSE e.Ended END)) AS Seconds
        FROM #Steps s JOIN #Episodes e ON e.IsSensor=s.IsSensor AND e.DeviceId=s.DeviceId AND e.Began<s.ObsEnd AND e.Ended>s.ObsStart
        GROUP BY s.IsSensor,s.DeviceId
    ), Events AS (
        SELECT IsSensor,DeviceId,COUNT(CASE WHEN DetectedAt>=@From THEN 1 END) AS NewCount,
               COUNT(CASE WHEN ResolvedAt>=@From AND ResolvedAt<@Until THEN 1 END) AS ResolvedCount,
               COUNT(CASE WHEN ResolvedAt IS NULL OR ResolvedAt>=@Until THEN 1 END) AS OpenCount,
               AVG(CASE WHEN ResolvedAt>=@From AND ResolvedAt<@Until THEN CONVERT(decimal(21,2),DATEDIFF_BIG(second,DetectedAt,ResolvedAt)) END) AS Mttr
        FROM #Events GROUP BY IsSensor,DeviceId
    ), Gaps AS (
        SELECT IsSensor,DeviceId,Ended,LEAD(Began) OVER(PARTITION BY IsSensor,DeviceId ORDER BY Began) AS NextFailure
        FROM #Episodes WHERE Began>=@From AND Began<@Until
    ), GapsObserved AS (
        SELECT g.IsSensor,g.DeviceId,g.Ended,g.NextFailure,SUM(DATEDIFF_BIG(second,
            CASE WHEN s.ObsStart>g.Ended THEN s.ObsStart ELSE g.Ended END,
            CASE WHEN s.ObsEnd<g.NextFailure THEN s.ObsEnd ELSE g.NextFailure END)) AS Seconds
        FROM Gaps g JOIN #Steps s ON s.IsSensor=g.IsSensor AND s.DeviceId=g.DeviceId AND s.ObsStart<g.NextFailure AND s.ObsEnd>g.Ended
        WHERE g.NextFailure>g.Ended GROUP BY g.IsSensor,g.DeviceId,g.Ended,g.NextFailure
    ), Mtbf AS (
        SELECT IsSensor,DeviceId,AVG(CONVERT(decimal(21,2),Seconds)) AS Seconds FROM GapsObserved GROUP BY IsSensor,DeviceId
    )
    SELECT d.DeviceId,d.DeviceName,d.Kind,d.StreetName,d.ModelName,COALESCE(o.Seconds,0) ObservedSeconds,
           COALESCE(e.NewCount,0) NewCount,COALESCE(e.ResolvedCount,0) ResolvedCount,COALESCE(e.OpenCount,0) OpenCount,
           COALESCE(o.Seconds,0)-COALESCE(f.Seconds,0) HealthySeconds,
           CONVERT(decimal(6,2),100.0*(o.Seconds-COALESCE(f.Seconds,0))/NULLIF(o.Seconds,0)) HealthyPercent,
           COALESCE(o.AvailableSeconds,0) AvailableSeconds,
           CONVERT(decimal(6,2),100.0*o.AvailableSeconds/NULLIF(o.Seconds,0)) AvailablePercent,
           CONVERT(decimal(21,2),e.Mttr) MttrSeconds,CONVERT(decimal(21,2),b.Seconds) MtbfSeconds,
           CASE WHEN d.IsSensor=0 THEN COALESCE(o.FallbackSeconds,0) END FallbackSeconds
    FROM #Devices d LEFT JOIN Observed o ON o.IsSensor=d.IsSensor AND o.DeviceId=d.DeviceId
    LEFT JOIN FaultTime f ON f.IsSensor=d.IsSensor AND f.DeviceId=d.DeviceId
    LEFT JOIN Events e ON e.IsSensor=d.IsSensor AND e.DeviceId=d.DeviceId
    LEFT JOIN Mtbf b ON b.IsSensor=d.IsSensor AND b.DeviceId=d.DeviceId
    ORDER BY HealthyPercent DESC,ObservedSeconds DESC,d.DeviceName;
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
