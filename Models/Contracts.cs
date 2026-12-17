using System.ComponentModel.DataAnnotations;
namespace StreetLightingSystem.Models;

public sealed class StartRequest
{
    [Required, StringLength(100)] public string Name { get; set; } = "Новий сеанс";
    public DateTime? VirtualStartedAt { get; set; }
    [Range(1, 3600)] public int StepSeconds { get; set; } = 60;
    [Range(100, 10000)] public int IntervalMs { get; set; } = 500;
    public int? StreetId { get; set; }
    public int? ProfileId { get; set; }
    public bool RandomFaults { get; set; }
    public int Seed { get; set; } = 42;
}
public sealed record ReadingPacket(int SensorId, decimal Value, bool IsValid);
public sealed record TelemetryPacket(int StreetlightId, bool IsLightingRequired, byte TargetBrightness, byte? ActualBrightness, byte ControlMode);
public sealed record Participant(int StreetlightId, string InventoryNumber, LightingProfile Profile, int LuxSensorId, int MotionSensorId);
public sealed record FaultRequest(int? StreetlightId, int? SensorId, string Kind);
public sealed record DeviceKey(bool IsSensor, int Id);
public sealed record FaultObservation(DeviceKey Device, string Code, string Description);
public sealed record WorkerStatus(int? SessionId, bool Running, int NextStep, DateTime? VirtualTime, string? Error);
public sealed record ActiveFault(long Id, DeviceKey Device, string Code, bool RepairRequested,
    byte? DetectedTargetBrightness, byte? DetectedActualBrightness);
public sealed record StepFrame(IReadOnlyList<ReadingPacket> Readings, IReadOnlyList<TelemetryPacket> Telemetry,
    IReadOnlyList<FaultObservation> Observations, IReadOnlyList<long> ConfirmedRepairs);
public sealed record EnergyStat(int StreetId, string StreetName, long ExpectedTelemetrySeconds, long ReceivedTelemetrySeconds,
    decimal? AverageBrightness, decimal? TotalEnergyKWh, decimal? ComparableEnergyKWh, decimal? BaselineEnergyKWh,
    decimal? SavingsPercent, decimal TelemetryCoveragePercent, decimal? NormalCoveragePercent, long? FallbackDurationSeconds);
public sealed record DashboardRow(int StreetlightId, string InventoryNumber, string StreetName, bool IsEnabled,
    bool IsParticipant, int LightIncidents, int SensorIncidents, CurrentState? Measurement, SensorHistory? Lux, SensorHistory? Motion);
