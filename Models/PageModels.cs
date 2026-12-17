using System.ComponentModel.DataAnnotations;
namespace StreetLightingSystem.Models;

public sealed class EquipmentPage
{
    public List<StreetlightDetails> Lights { get; set; } = [];
    public List<Street> Streets { get; set; } = [];
    public List<StreetlightModel> Models { get; set; } = [];
    public List<LightingProfile> Profiles { get; set; } = [];
    public List<SensorItem> Sensors { get; set; } = [];
}
public sealed record SensorItem(int SensorId, int StreetlightId, string InventoryNumber, string SerialNumber, string TypeName);
public sealed class NewLight
{
    [Required, StringLength(24)] public string InventoryNumber { get; set; } = "";
    public int StreetId { get; set; }
    public int ModelId { get; set; }
    public int ProfileId { get; set; }
    public DateOnly InstallationDate { get; set; } = DateOnly.FromDateTime(DateTime.Today);
}
public sealed class SimulationPage
{
    public DateTime? CompletedThrough { get; set; }
    public Dictionary<int,(int LastStep,int CompletedSteps)> Progress { get; set; } = [];
    public List<Street> Streets { get; set; } = [];
    public List<LightingProfile> Profiles { get; set; } = [];
    public List<SimulationSession> Sessions { get; set; } = [];
    public List<Streetlight> Lights { get; set; } = [];
    public List<SensorItem> Sensors { get; set; } = [];
    public WorkerStatus Status { get; set; } = new(null, false, 0, null, null);
}
public sealed class ReportPage
{
    public List<SimulationSession> Sessions { get; set; } = [];
    public List<DailyReportDetails> Reports { get; set; } = [];
    public List<EnergyStat>? Stats { get; set; }
    public bool PeriodValid { get; set; } = true;
    public List<Street> Streets { get; set; } = [];
    public List<Streetlight> Lights { get; set; } = [];
    public List<LightingProfile> Profiles { get; set; } = [];
    public List<StreetlightModel> Models { get; set; } = [];
    public int? SessionId { get; set; }
    public int? StreetId { get; set; }
    public int? LightId { get; set; }
    public int? ProfileId { get; set; }
    public int? ModelId { get; set; }
    public DateTime? From { get; set; }
    public DateTime? To { get; set; }
}
public sealed class IncidentPage
{
    public bool? Legacy { get; set; }
    public List<IncidentDetails> Items { get; set; } = [];
    public List<SimulationSession> Sessions { get; set; } = [];
    public List<IncidentType> Types { get; set; } = [];
    public int? SessionId { get; set; }
    public string? Code { get; set; }
    public string? Device { get; set; }
    public bool? Resolved { get; set; }
}
public sealed class HistoryPage
{
    public List<SimulationSession> Sessions { get; set; } = [];
    public List<Streetlight> Lights { get; set; } = [];
    public List<SensorHistory> Readings { get; set; } = [];
    public List<TelemetryDetails> Telemetry { get; set; } = [];
    public int? SessionId { get; set; }
    public int? LightId { get; set; }
    public bool InvalidOnly { get; set; }
    public int Page { get; set; } = 1;
    public bool HasNextPage { get; set; }
}
