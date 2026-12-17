using System.Data;
using System.Text.Json;
using Microsoft.Data.SqlClient;
using StreetLightingSystem.Models;
namespace StreetLightingSystem.Data;

public sealed class StoredProcedureService(IConfiguration configuration)
{
    private readonly string _connection = configuration.GetConnectionString("StreetLightingDB")!;
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web) { DefaultIgnoreCondition = System.Text.Json.Serialization.JsonIgnoreCondition.Never };
    private static SqlParameter P(string name, SqlDbType type, object? value, int size = 0)
    {
        var p = new SqlParameter(name,type) { Value = value ?? DBNull.Value };
        if(size != 0) p.Size=size;
        return p;
    }
    private static SqlParameter Out(string name, SqlDbType type) => new(name,type) {Direction=ParameterDirection.Output};
    private static SqlCommand Cmd(SqlConnection c, SqlTransaction? tx, string name, params SqlParameter[] parameters)
    {
        var cmd = new SqlCommand(name,c,tx) { CommandType=CommandType.StoredProcedure, CommandTimeout=60 };
        cmd.Parameters.AddRange(parameters); return cmd;
    }
    public async Task<int> StartAsync(StartRequest request,CancellationToken ct)
    {
        await using var c=new SqlConnection(_connection); await c.OpenAsync(ct);
        var output=Out("@SessionId",SqlDbType.Int);
        await using var cmd=Cmd(c,null,"dbo.usp_CreateSimulationSession",
            P("@Name",SqlDbType.NVarChar,request.Name,100),P("@VirtualStartedAt",SqlDbType.DateTime2,request.VirtualStartedAt),
            P("@StepSeconds",SqlDbType.Int,request.StepSeconds),output,P("@StreetId",SqlDbType.Int,request.StreetId),
            P("@OverrideProfileId",SqlDbType.Int,request.ProfileId));
        await cmd.ExecuteNonQueryAsync(ct);
        return (int)output.Value;
    }

    public async Task<DateTime?> CompletedThroughAsync(CancellationToken ct)
    {
        await using var c=new SqlConnection(_connection); await c.OpenAsync(ct);
        await using var cmd=new SqlCommand("SELECT CompletedThrough FROM dbo.vw_VirtualClock",c);
        return await cmd.ExecuteScalarAsync(ct) is DateTime boundary?boundary:null;
    }

    public async Task CloseAsync(int? id,CancellationToken ct)
    {
        await using var c=new SqlConnection(_connection); await c.OpenAsync(ct);
        await using var cmd=Cmd(c,null,"dbo.usp_CloseSimulationSession",P("@SessionId",SqlDbType.Int,id));
        await cmd.ExecuteNonQueryAsync(ct);
    }

    public async Task<bool> RequestRepairAsync(long incidentId,string? comment,CancellationToken ct)
    {
        await using var c=new SqlConnection(_connection); await c.OpenAsync(ct);
        var resolved=Out("@Resolved",SqlDbType.Bit);
        await using var cmd=Cmd(c,null,"dbo.usp_RequestIncidentRepair",
            P("@IncidentId",SqlDbType.BigInt,incidentId),P("@Comment",SqlDbType.NVarChar,comment,500),resolved);
        await cmd.ExecuteNonQueryAsync(ct);
        return (bool)resolved.Value;
    }

    public async Task RecordStepAsync(int sessionId,int step,DateTime time,bool dayEnded,
        Func<IReadOnlyList<ActiveFault>,StepFrame> buildFrame,CancellationToken ct)
    {
        await using var c=new SqlConnection(_connection); await c.OpenAsync(ct);
        await using var tx=(SqlTransaction)await c.BeginTransactionAsync(ct);
        try
        {
            await using (var cmd=Cmd(c,tx,"dbo.usp_LockSimulation"))
                await cmd.ExecuteNonQueryAsync(ct);
            var faults=new List<ActiveFault>();
            await using(var cmd=new SqlCommand("""
                SELECT IncidentId,StreetlightId,SensorId,IncidentCode,RepairRequestedAtUtc,
                       DetectedTargetBrightness,DetectedActualBrightness
                FROM dbo.vw_IncidentDetails
                WHERE IsLegacy=0 AND IsResolved=0
                """,c,tx))
            {
                await using var r=await cmd.ExecuteReaderAsync(ct);
                while(await r.ReadAsync(ct))
                {
                    var device=r.IsDBNull(2)?new DeviceKey(false,r.GetInt32(1)):new DeviceKey(true,r.GetInt32(2));
                    faults.Add(new(r.GetInt64(0),device,r.GetString(3),!r.IsDBNull(4),
                        r.IsDBNull(5)?null:r.GetByte(5),r.IsDBNull(6)?null:r.GetByte(6)));
                }
            }
            var frame=buildFrame(faults);
            await using(var cmd=Cmd(c,tx,"dbo.usp_RecordSimulationStep",
                P("@SessionId",SqlDbType.Int,sessionId),P("@StepNumber",SqlDbType.Int,step),
                P("@SensorReadingsJson",SqlDbType.NVarChar,JsonSerializer.Serialize(frame.Readings,Json),-1),
                P("@TelemetryJson",SqlDbType.NVarChar,JsonSerializer.Serialize(frame.Telemetry,Json),-1)))
                await cmd.ExecuteNonQueryAsync(ct);
            foreach(var incidentId in frame.ConfirmedRepairs)
            {
                await using var cmd=Cmd(c,tx,"dbo.usp_ResolveIncident",P("@IncidentId",SqlDbType.BigInt,incidentId),
                    P("@ResolvedSessionId",SqlDbType.Int,sessionId),P("@ResolvedAt",SqlDbType.DateTime2,time));
                await cmd.ExecuteNonQueryAsync(ct);
            }
            foreach(var observation in frame.Observations)
            {
                if(faults.Any(a=>a.Device==observation.Device && a.Code==observation.Code)) continue;
                await using var cmd=Cmd(c,tx,"dbo.usp_RegisterIncident",
                    P("@SessionId",SqlDbType.Int,sessionId),P("@IncidentCode",SqlDbType.NVarChar,observation.Code,30),
                    P("@DetectedAt",SqlDbType.DateTime2,time),P("@Description",SqlDbType.NVarChar,observation.Description,500),
                    Out("@IncidentId",SqlDbType.BigInt),P("@StreetlightId",SqlDbType.Int,observation.Device.IsSensor?null:observation.Device.Id),
                    P("@SensorId",SqlDbType.Int,observation.Device.IsSensor?observation.Device.Id:null));
                await cmd.ExecuteNonQueryAsync(ct);
            }
            if(dayEnded)
            {
                await using var cmd=Cmd(c,tx,"dbo.usp_GenerateDailyReport",P("@SessionId",SqlDbType.Int,sessionId),
                    P("@ReportDate",SqlDbType.Date,time.Date),Out("@ReportId",SqlDbType.BigInt));
                await cmd.ExecuteNonQueryAsync(ct);
            }
            await tx.CommitAsync(ct);
        }
        catch
        {
            if(tx.Connection is not null)
            {
                try { await tx.RollbackAsync(CancellationToken.None); }
                catch(SqlException) {}
                catch(InvalidOperationException) {}
            }
            throw;
        }
    }

    public async Task<List<EnergyStat>> StatisticsAsync(int? id,DateTime from,DateTime to,int? street,int? light,
        int? profile,int? model,CancellationToken ct)
    {
        await using var c=new SqlConnection(_connection); await c.OpenAsync(ct);
        await using var cmd=Cmd(c,null,"dbo.usp_GetEnergyStatistics",P("@SessionId",SqlDbType.Int,id),
            P("@FromDate",SqlDbType.Date,from.Date),P("@ToDateExclusive",SqlDbType.Date,to.Date),
            P("@StreetId",SqlDbType.Int,street),P("@StreetlightId",SqlDbType.Int,light),
            P("@ProfileId",SqlDbType.Int,profile),P("@ModelId",SqlDbType.Int,model));
        await using var r=await cmd.ExecuteReaderAsync(ct);
        var rows=new List<EnergyStat>();
        decimal? Number(int column)=>r.IsDBNull(column)?null:r.GetDecimal(column);
        while(await r.ReadAsync(ct))
            rows.Add(new(r.GetInt32(0),r.GetString(1),r.GetInt64(2),r.GetInt64(3),Number(4),Number(5),Number(6),
                Number(7),Number(8),r.GetDecimal(9),Number(10),r.IsDBNull(11)?null:r.GetInt64(11)));
        return rows;
    }
}
