/* 10. Створення довідника ролей і таблиці облікових записів. */
SET XACT_ABORT ON;
BEGIN TRY
    BEGIN TRAN;
    IF COL_LENGTH(N'dbo.DailyReports',N'PreciseSavingsPercent') IS NULL
        THROW 51000,N'Потрібна схема версії 08.',1;
    EXEC dbo.usp_LockSimulation;
    IF EXISTS (SELECT 1 FROM dbo.SimulationSessions WHERE EndedAtUtc IS NULL)
        THROW 51001,N'Перед оновленням завершіть активний сеанс.',1;
    IF OBJECT_ID(N'dbo.Roles',N'U') IS NOT NULL OR OBJECT_ID(N'dbo.Users',N'U') IS NOT NULL
        THROW 51002,N'Таблиці автентифікації вже існують. Повторне застосування не потрібне.',1;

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
    INSERT dbo.Roles(Code,Name) VALUES ('Operator',N'Оператор'),('Viewer',N'Спостерігач');
    COMMIT;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK;
    THROW;
END CATCH;
GO
