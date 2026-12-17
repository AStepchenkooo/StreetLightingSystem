/* Run in the target database after lifecycle migration 05. */
SET XACT_ABORT ON;
BEGIN TRY
    BEGIN TRAN;
    IF COL_LENGTH(N'dbo.Telemetry',N'ControlMode') IS NULL OR OBJECT_ID(N'dbo.vw_VirtualClock',N'V') IS NULL
        THROW 50700,N'Спочатку оновіть схему до версії 05.',1;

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
