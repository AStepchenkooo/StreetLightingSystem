using Microsoft.EntityFrameworkCore;
using System.ComponentModel.DataAnnotations;
namespace StreetLightingSystem.Models;

public sealed class Street
{
    public int StreetId { get; set; }
    [MaxLength(100)]
    public string Name { get; set; } = string.Empty;
}
public sealed class StreetlightModel
{
    public int ModelId { get; set; }
    [MaxLength(100)]
    public string Manufacturer { get; set; } = string.Empty;
    [MaxLength(100)]
    public string ModelName { get; set; } = string.Empty;
    [Precision(8, 2)]
    public decimal RatedPower { get; set; }
    public int LuminousFlux { get; set; }
    public int LifetimeHours { get; set; }
}
public sealed class LightingProfile
{
    public int ProfileId { get; set; }
    [MaxLength(100)]
    public string Name { get; set; } = string.Empty;
    [Precision(10, 2)]
    public decimal LuxThreshold { get; set; }
    public byte IdleBrightness { get; set; }
    public byte ActiveBrightness { get; set; }
    public int MotionTimeout { get; set; }
}
public sealed class Streetlight
{
    public int StreetlightId { get; set; }
    public int StreetId { get; set; }
    public int ModelId { get; set; }
    public int ProfileId { get; set; }
    [MaxLength(30)]
    public string InventoryNumber { get; set; } = string.Empty;
    public DateOnly InstallationDate { get; set; }
    public bool IsEnabled { get; set; }
}
public sealed class SensorType
{
    public int SensorTypeId { get; set; }
    [MaxLength(30)]
    public string Code { get; set; } = string.Empty;
    [MaxLength(100)]
    public string Name { get; set; } = string.Empty;
    [MaxLength(20)]
    public string Unit { get; set; } = string.Empty;
}
public sealed class Sensor
{
    public int SensorId { get; set; }
    public int StreetlightId { get; set; }
    public int SensorTypeId { get; set; }
    [MaxLength(30)]
    public string SerialNumber { get; set; } = string.Empty;
}
public sealed class SimulationSession
{
    public int SessionId { get; set; }
    [MaxLength(100)]
    public string Name { get; set; } = string.Empty;
    public DateTime StartedAtUtc { get; set; }
    public DateTime? EndedAtUtc { get; set; }
    public DateTime VirtualStartedAt { get; set; }
    public int StepSeconds { get; set; }
    public bool IsLegacy { get; set; }
}
public sealed class SimulationStreetlight
{
    public int SessionId { get; set; }
    public int StreetlightId { get; set; }
    public int ProfileId { get; set; }
}
public sealed class SensorReading
{
    public int SessionId { get; set; }
    public int SensorId { get; set; }
    public int StepNumber { get; set; }
    [Precision(10, 2)]
    public decimal Value { get; set; }
    public bool IsValid { get; set; }
}
public sealed class TelemetryRow
{
    public int SessionId { get; set; }
    public int StreetlightId { get; set; }
    public int StepNumber { get; set; }
    public bool IsLightingRequired { get; set; }
    public byte TargetBrightness { get; set; }
    public byte? ActualBrightness { get; set; }
    public byte? ControlMode { get; set; }
}
public sealed class IncidentType
{
    public int IncidentTypeId { get; set; }
    [MaxLength(30)]
    public string Code { get; set; } = string.Empty;
    [MaxLength(100)]
    public string Name { get; set; } = string.Empty;
    [MaxLength(500)]
    public string Description { get; set; } = string.Empty;
}
public sealed class Incident
{
    public long IncidentId { get; set; }
    public int SessionId { get; set; }
    public int? StreetlightId { get; set; }
    public int? SensorId { get; set; }
    public int IncidentTypeId { get; set; }
    public DateTime DetectedAt { get; set; }
    public DateTime? ResolvedAt { get; set; }
    [MaxLength(500)]
    public string Description { get; set; } = string.Empty;
    public bool IsLegacy { get; set; }
    public int? ResolvedSessionId { get; set; }
    public DateTime? ResolvedAtUtc { get; set; }
    public DateTime? RepairRequestedAtUtc { get; set; }
    [MaxLength(500)]
    public string? ResolutionComment { get; set; }
}
public sealed class DailyReport
{
    public long ReportId { get; set; }
    public int SessionId { get; set; }
    public DateOnly ReportDate { get; set; }
    public DateTime GeneratedAtUtc { get; set; }
    [Precision(14, 4)]
    public decimal TotalEnergyKWh { get; set; }
    [Precision(14, 4)]
    public decimal BaselineEnergyKWh { get; set; }
    [Precision(5, 2)]
    public decimal? AverageBrightness { get; set; }
    public int IncidentCount { get; set; }
    public int ReportingStreetlightCount { get; set; }
    public long ExpectedTelemetryCount { get; set; }
    public long ReceivedTelemetryCount { get; set; }
    [Precision(14, 4)]
    public decimal? ComparableEnergyKWh { get; set; }
    public int? ResolvedIncidentCount { get; set; }
    public int? UnresolvedIncidentCount { get; set; }
    public int? FaultyStreetlightCount { get; set; }
    public int? FaultySensorCount { get; set; }
    public long? FallbackDurationSeconds { get; set; }
    public long? ExpectedSensorReadingCount { get; set; }
    public long? ReceivedSensorReadingCount { get; set; }
    public long? ValidSensorReadingCount { get; set; }
    public long? NormalTelemetryCount { get; set; }
    [Precision(28, 4)]
    public decimal? PreciseSavingsPercent { get; set; }
}
public sealed class StreetlightDetails
{
    public int StreetlightId { get; set; }
    public string InventoryNumber { get; set; } = string.Empty;
    public int StreetId { get; set; }
    public string StreetName { get; set; } = string.Empty;
    public int ModelId { get; set; }
    public string Manufacturer { get; set; } = string.Empty;
    public string ModelName { get; set; } = string.Empty;
    public decimal RatedPower { get; set; }
    public int ProfileId { get; set; }
    public string ProfileName { get; set; } = string.Empty;
    public DateOnly InstallationDate { get; set; }
    public bool IsEnabled { get; set; }
}
public sealed class CurrentState
{
    public int SessionId { get; set; }
    public int StreetlightId { get; set; }
    public string InventoryNumber { get; set; } = string.Empty;
    public int StreetId { get; set; }
    public string StreetName { get; set; } = string.Empty;
    public string ProfileName { get; set; } = string.Empty;
    public int? StepNumber { get; set; }
    public DateTime? VirtualTimestamp { get; set; }
    public bool? IsLightingRequired { get; set; }
    public byte? TargetBrightness { get; set; }
    public byte? ActualBrightness { get; set; }
    public decimal? PowerWatts { get; set; }
    public string StateCode { get; set; } = string.Empty;
    public bool IsLegacy { get; set; }
    public byte? ControlMode { get; set; }
}
public sealed class SensorHistory
{
    public int SessionId { get; set; }
    public int SensorId { get; set; }
    public int StreetlightId { get; set; }
    public string InventoryNumber { get; set; } = string.Empty;
    public string SerialNumber { get; set; } = string.Empty;
    public string SensorTypeCode { get; set; } = string.Empty;
    public string SensorTypeName { get; set; } = string.Empty;
    public string Unit { get; set; } = string.Empty;
    public int StepNumber { get; set; }
    public DateTime VirtualTimestamp { get; set; }
    public decimal Value { get; set; }
    public bool IsValid { get; set; }
}
public sealed class TelemetryDetails
{
    public int SessionId { get; set; }
    public int StreetlightId { get; set; }
    public string InventoryNumber { get; set; } = string.Empty;
    public int StreetId { get; set; }
    public string StreetName { get; set; } = string.Empty;
    public int ModelId { get; set; }
    public int ProfileId { get; set; }
    public string ProfileName { get; set; } = string.Empty;
    public int StepNumber { get; set; }
    public DateTime VirtualTimestamp { get; set; }
    public int StepSeconds { get; set; }
    public bool IsLightingRequired { get; set; }
    public byte TargetBrightness { get; set; }
    public byte? ActualBrightness { get; set; }
    public decimal? PowerWatts { get; set; }
    public decimal? EnergyKWh { get; set; }
    public decimal? BaselineEnergyKWh { get; set; }
    public bool IsLegacy { get; set; }
    public byte? ControlMode { get; set; }
    public bool HasLightFault { get; set; }
    public decimal? ComparableEnergyKWh { get; set; }
}
public sealed class IncidentDetails
{
    public long IncidentId { get; set; }
    public int SessionId { get; set; }
    public int? StreetlightId { get; set; }
    public int? SensorId { get; set; }
    public int RelatedStreetlightId { get; set; }
    public string InventoryNumber { get; set; } = string.Empty;
    public int StreetId { get; set; }
    public string StreetName { get; set; } = string.Empty;
    public string? SerialNumber { get; set; }
    public string? SensorTypeName { get; set; }
    public string DeviceType { get; set; } = string.Empty;
    public string IncidentCode { get; set; } = string.Empty;
    public string IncidentTypeName { get; set; } = string.Empty;
    public DateTime DetectedAt { get; set; }
    public DateTime? ResolvedAt { get; set; }
    public string Description { get; set; } = string.Empty;
    public bool IsResolved { get; set; }
    public long? DurationSeconds { get; set; }
    public bool IsLegacy { get; set; }
    public int? ResolvedSessionId { get; set; }
    public DateTime? ResolvedAtUtc { get; set; }
    public DateTime? RepairRequestedAtUtc { get; set; }
    [MaxLength(500)]
    public string? ResolutionComment { get; set; }
    public string OriginSessionName { get; set; } = string.Empty;
    public byte? DetectedTargetBrightness { get; set; }
    public byte? DetectedActualBrightness { get; set; }
    public decimal? DetectedSensorValue { get; set; }
    public bool? DetectedSensorValueValid { get; set; }
    public bool HasDetectionStep { get; set; }
    public byte? DetectedControlMode { get; set; }
}
public sealed class DailyEnergy
{
    public int SessionId { get; set; }
    public DateOnly ReportDate { get; set; }
    public int StreetlightId { get; set; }
    public int StreetId { get; set; }
    public int ModelId { get; set; }
    public int ProfileId { get; set; }
    public long ExpectedTelemetryCount { get; set; }
    public long ReceivedTelemetryCount { get; set; }
    public decimal? AverageBrightness { get; set; }
    public decimal TotalEnergyKWh { get; set; }
    public decimal BaselineEnergyKWh { get; set; }
    public bool IsLegacy { get; set; }
    public decimal ComparableEnergyKWh { get; set; }
    public long ExpectedTelemetrySeconds { get; set; }
    public long ReceivedTelemetrySeconds { get; set; }
    public long? NormalTelemetrySeconds { get; set; }
    public long? FallbackDurationSeconds { get; set; }
}
public sealed class DailyReportDetails
{
    public long ReportId { get; set; }
    public int SessionId { get; set; }
    public string SessionName { get; set; } = string.Empty;
    public DateOnly ReportDate { get; set; }
    public DateTime GeneratedAtUtc { get; set; }
    public decimal TotalEnergyKWh { get; set; }
    public decimal BaselineEnergyKWh { get; set; }
    public decimal? AverageBrightness { get; set; }
    public int IncidentCount { get; set; }
    public int ReportingStreetlightCount { get; set; }
    public long ExpectedTelemetryCount { get; set; }
    public long ReceivedTelemetryCount { get; set; }
    public decimal? SavedEnergyKWh { get; set; }
    public decimal? SavingsPercent { get; set; }
    public decimal TelemetryCoveragePercent { get; set; }
    public DateTime PeriodStart { get; set; }
    public DateTime PeriodEndExclusive { get; set; }
    public bool IsPartialDay { get; set; }
    public bool IsLegacy { get; set; }
    [Precision(14, 4)]
    public decimal? ComparableEnergyKWh { get; set; }
    public int? ResolvedIncidentCount { get; set; }
    public int? UnresolvedIncidentCount { get; set; }
    public int? FaultyStreetlightCount { get; set; }
    public int? FaultySensorCount { get; set; }
    public long? FallbackDurationSeconds { get; set; }
    public long? ExpectedSensorReadingCount { get; set; }
    public long? ReceivedSensorReadingCount { get; set; }
    public long? ValidSensorReadingCount { get; set; }
    public decimal? NormalCoveragePercent { get; set; }
    public long UnavailableDurationSeconds { get; set; }
    public long? UnavailableSensorDurationSeconds { get; set; }
}
