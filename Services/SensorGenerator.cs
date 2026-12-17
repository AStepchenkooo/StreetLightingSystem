namespace StreetLightingSystem.Services;
public sealed class SensorGenerator
{
    public decimal Lux(DateTime time,Random rng)
    {
        // Smooth daily curve; conditional, not a real weather or sunrise forecast.
        double daylight=Math.Max(0, Math.Sin(Math.PI*(time.TimeOfDay.TotalHours-6)/12));
        return Math.Round((decimal)((2+35000*Math.Pow(daylight,3))*(0.85+rng.NextDouble()*0.3)),2);
    }
    public decimal Motion(DateTime time,Random rng)
    {
        int h=time.Hour;
        double probability=h<6?.05:h<9?.75:h<15?.45:h<18?.85:h<21?.55:.18;
        return rng.NextDouble()<probability?1m:0m;
    }
    public decimal? ApplySensorFault(decimal value,string? fault) => fault switch {"offline"=>null,"invalid"=>-25m,_=>value};
    public byte? ApplyLightFault(byte target,string? fault) => fault switch {"offline"=>null,"failure"=>0,"mismatch"=>target switch {0=>(byte)25,1=>(byte)2,_=>(byte)(target/2)},_=>target};
}
