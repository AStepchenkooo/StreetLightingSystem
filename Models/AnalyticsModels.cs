namespace StreetLightingSystem.Models;

public sealed record HeatCell(int LightId,string Inventory,string Street,DateTime Start,DateTime End,decimal? Brightness,
    decimal? Energy,int Received,int Normal,int Fallback,int Fault,int UnknownMode,int Missing)
{
    public int Length => (int)(End-Start).TotalSeconds;
    public string State => new[]{("fault",Fault),("fallback",Fallback),("normal",Normal),("unknown",UnknownMode),("missing",Missing)}
        .OrderByDescending(x=>x.Item2).First().Item1;
    public string Summary => $"{Start:dd.MM HH:mm} — {End:dd.MM HH:mm} · яскравість {Brightness?.ToString("0.###")??"—"}% · енергія {Energy?.ToString("0.#########")??"—"} кВт·год · відгук {Received}/{Length} с · штатно {Normal} с · резерв {Fallback} с · аварія {Fault} с · режим невідомий {UnknownMode} с · без спостереження стану {Missing} с.";
}
public sealed record ReliabilityRow(int DeviceId,string Device,string Kind,string Street,string Model,long Observed,int New,int Resolved,int Open,
    long Healthy,decimal? HealthyPercent,long Available,decimal? Availability,decimal? Mttr,decimal? Mtbf,long? Fallback);
public sealed class AnalyticsPage
{
    public DateTime From {get;set;}
    public DateTime Until {get;set;}
    public int? StreetId {get;set;}
    public int? SessionId {get;set;}
    public int? ModelId {get;set;}
    public int Minutes {get;set;}=30;
    public string Mode {get;set;}="brightness";
    public string? Kind {get;set;}
    public string Sort {get;set;}="healthy";
    public string? Error {get;set;}
    public List<Street> Streets {get;set;}=[];
    public List<SimulationSession> Sessions {get;set;}=[];
    public List<StreetlightModel> Models {get;set;}=[];
    public List<HeatCell> Heat {get;set;}=[];
    public List<ReliabilityRow> Reliability {get;set;}=[];
}
