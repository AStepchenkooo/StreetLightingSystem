using System.Data;
using Microsoft.Data.SqlClient;
using StreetLightingSystem.Models;

namespace StreetLightingSystem.Data;

public sealed class AnalyticsQueries(IConfiguration configuration)
{
    public Task<List<HeatCell>> HeatAsync(AnalyticsPage p,CancellationToken ct) =>
        Read("dbo.usp_GetLightingHeatmap",p,
            [Parameter("@BucketMinutes",SqlDbType.Int,p.Minutes),Parameter("@SessionId",SqlDbType.Int,p.SessionId)],
            r=>new HeatCell(r.GetInt32(0),r.GetString(1),r.GetString(2),r.GetDateTime(3),r.GetDateTime(4),Decimal(r,5),
                Decimal(r,6),r.GetInt32(7),r.GetInt32(8),r.GetInt32(9),r.GetInt32(10),r.GetInt32(11),r.GetInt32(12)),ct);

    public Task<List<ReliabilityRow>> ReliabilityAsync(AnalyticsPage p,CancellationToken ct) =>
        Read("dbo.usp_GetEquipmentReliability",p,
            [Parameter("@ModelId",SqlDbType.Int,p.ModelId),Parameter("@Kind",SqlDbType.VarChar,p.Kind,6)],
            r=>new ReliabilityRow(r.GetInt32(0),r.GetString(1),r.GetString(2),r.GetString(3),r.GetString(4),r.GetInt64(5),
                r.GetInt32(6),r.GetInt32(7),r.GetInt32(8),r.GetInt64(9),Decimal(r,10),r.GetInt64(11),Decimal(r,12),
                Decimal(r,13),Decimal(r,14),r.IsDBNull(15)?null:r.GetInt64(15)),ct);

    private static decimal? Decimal(SqlDataReader r,int index) => r.IsDBNull(index)?null:r.GetDecimal(index);
    private static SqlParameter Parameter(string name,SqlDbType type,object? value,int length=0) =>
        new(name,type,length){Value=value??DBNull.Value};

    private async Task<List<T>> Read<T>(string procedure,AnalyticsPage p,SqlParameter[] extra,
        Func<SqlDataReader,T> map,CancellationToken ct)
    {
        await using var connection=new SqlConnection(configuration.GetConnectionString("StreetLightingDB"));
        await connection.OpenAsync(ct);
        await using var command=new SqlCommand(procedure,connection){CommandType=CommandType.StoredProcedure,CommandTimeout=60};
        command.Parameters.AddRange(new[]{Parameter("@From",SqlDbType.DateTime2,p.From),
            Parameter("@Until",SqlDbType.DateTime2,p.Until),Parameter("@StreetId",SqlDbType.Int,p.StreetId)});
        command.Parameters.AddRange(extra);
        await using var reader=await command.ExecuteReaderAsync(ct);
        var rows=new List<T>();
        while(await reader.ReadAsync(ct)) rows.Add(map(reader));
        return rows;
    }
}
