/* 11. Відкатні перевірки обмежень автентифікації. Запускати лише в тестовій БД. */
SET NOCOUNT ON;
SET XACT_ABORT ON;
IF DB_NAME()=N'StreetLightingDB'
    THROW 51100,N'Запускайте перевірки лише в тестовій БД.',1;
IF (SELECT COUNT(*) FROM sys.tables WHERE is_ms_shipped=0)<>15 OR
   (SELECT COUNT(*) FROM dbo.Roles)<>2 OR
   NOT EXISTS (SELECT 1 FROM dbo.Roles WHERE Code='Operator' AND Name=N'Оператор') OR
   NOT EXISTS (SELECT 1 FROM dbo.Roles WHERE Code='Viewer' AND Name=N'Спостерігач')
    THROW 51101,N'Очікуються 15 таблиць і дві початкові ролі.',1;
IF (SELECT COUNT(*) FROM sys.foreign_keys WHERE name=N'FK_Users_Roles' AND is_disabled=0 AND is_not_trusted=0 AND delete_referential_action=0)<>1 OR
   (SELECT COUNT(*) FROM sys.check_constraints
    WHERE parent_object_id IN (OBJECT_ID(N'dbo.Users'),OBJECT_ID(N'dbo.Roles'))
      AND is_disabled=0 AND is_not_trusted=0)<>4
    THROW 51102,N'Обмеження ролей і користувачів повинні бути активними та довіреними.',1;

DECLARE @role int=(SELECT RoleId FROM dbo.Roles WHERE Code='Viewer');
DECLARE @name nvarchar(64)=N'AuthTest_'+CONVERT(nvarchar(36),NEWID());
-- Випадкове непридатне для входу значення для перевірки обмежень, яке завжди відкочується.
DECLARE @hash nvarchar(512)=CONVERT(nvarchar(128),CRYPT_GEN_RANDOM(32),2);

BEGIN TRY
    BEGIN TRAN;
    INSERT dbo.Users(Username,PasswordHash,RoleId) VALUES (@name,@hash,@role);
    IF NOT EXISTS (SELECT 1 FROM dbo.Users WHERE Username=@name AND IsActive=1 AND RoleId=@role)
        THROW 51103,N'Очікується активний користувач з однією роллю.',1;
    UPDATE dbo.Users SET IsActive=0 WHERE Username=@name;
    IF NOT EXISTS (SELECT 1 FROM dbo.Users WHERE Username=@name AND IsActive=0)
        THROW 51104,N'Не збережено ознаку деактивації.',1;
    ROLLBACK;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK;
    THROW;
END CATCH;

DECLARE @cases table (Id int IDENTITY, ExpectedError int, Statement nvarchar(800));
INSERT @cases(ExpectedError,Statement) VALUES
    (547,N'INSERT dbo.Roles(Code,Name) VALUES (''Admin'',N''Інша роль'');'),
    (547,N'UPDATE dbo.Roles SET Code=''viewer'' WHERE RoleId=@role;'),
    (2627,N'INSERT dbo.Roles(Code,Name) VALUES (''Viewer'',N''Спостерігач'');'),
    (547,N'UPDATE dbo.Roles SET Name=N'' '' WHERE RoleId=@role;'),
    (2627,N'INSERT dbo.Users(Username,PasswordHash,RoleId) VALUES (LOWER(@name),@hash,@role);'),
    (547,N'INSERT dbo.Users(Username,PasswordHash,RoleId) VALUES (N'' '',@hash,@role);'),
    (547,N'INSERT dbo.Users(Username,PasswordHash,RoleId) VALUES (N'' ''+@name,@hash,@role);'),
    (547,N'UPDATE dbo.Users SET PasswordHash=N'' '' WHERE Username=@name;'),
    (547,N'UPDATE dbo.Users SET RoleId=-1 WHERE Username=@name;'),
    (515,N'UPDATE dbo.Users SET RoleId=NULL WHERE Username=@name;'),
    (547,N'DELETE dbo.Roles WHERE RoleId=@role;');

DECLARE @step int=1,@expected int,@statement nvarchar(800);
WHILE @step<=(SELECT COUNT(*) FROM @cases)
BEGIN
    SELECT @expected=ExpectedError,@statement=Statement FROM @cases WHERE Id=@step;
    BEGIN TRY
        BEGIN TRAN;
        INSERT dbo.Users(Username,PasswordHash,RoleId) VALUES (@name,@hash,@role);
        EXEC sys.sp_executesql @statement,N'@name nvarchar(64),@hash nvarchar(512),@role int',@name,@hash,@role;
        ROLLBACK;
        THROW 51105,N'Неприпустиму зміну прийнято.',1;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        IF ERROR_NUMBER()<>@expected THROW;
        SELECT @step AS TestCase,@expected AS ExpectedSqlError,N'PASS' AS Result;
    END CATCH;
    SET @step+=1;
END;
SELECT N'PASS 10: 15 таблиць, дві ролі, активність та 11 обмежень' AS Result;
GO
