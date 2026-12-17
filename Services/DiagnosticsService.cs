using StreetLightingSystem.Models;
namespace StreetLightingSystem.Services;
public sealed class DiagnosticsService
{
    public bool IsValid(decimal value,bool motion) => motion ? value is 0 or 1 : value>=0;
    public FaultObservation? SensorFault(int id, decimal? value,bool motion)
    {
        if(value is null) return new(new(true,id),"CONNECTION_LOST","Відсутній показник датчика на кроці симуляції.");
        if(!IsValid(value.Value,motion)) return new(new(true,id),"INVALID_READING",$"Некоректний показник: {value.Value}.");
        return null;
    }
    public FaultObservation? LightFault(int id,byte target,byte? actual)
    {
        if(actual is null) return new(new(false,id),"CONNECTION_LOST","Світильник не надав зворотного зв'язку.");
        if(target>0 && actual==0) return new(new(false,id),"HARDWARE_FAILURE","Ненульова команда, фактична яскравість 0% (ознака несправності).");
        if(target!=actual) return new(new(false,id),"STATE_MISMATCH",$"Задано {target}%, отримано {actual}%.");
        return null;
    }
    public bool ConfirmsRepair(ActiveFault fault,ReadingPacket? reading,TelemetryPacket? telemetry,
        bool hasOpenHardwareFailure)
    {
        if(fault.Device.IsSensor) return fault.Code switch
        {
            "CONNECTION_LOST"=>reading is not null,
            "INVALID_READING"=>reading?.IsValid==true,
            _=>false
        };
        if(telemetry?.ActualBrightness is not byte actual) return false;
        bool detectedWhileOff=fault.DetectedTargetBrightness==0 && fault.DetectedActualBrightness>0;
        return fault.Code switch
        {
            "CONNECTION_LOST"=>true,
            "HARDWARE_FAILURE"=>telemetry.TargetBrightness>0 && actual>0,
            "STATE_MISMATCH"=>actual==telemetry.TargetBrightness &&
                (detectedWhileOff?telemetry.TargetBrightness==0 && !hasOpenHardwareFailure:telemetry.TargetBrightness>0),
            _=>false
        };
    }
}
