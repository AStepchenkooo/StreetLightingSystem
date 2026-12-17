using StreetLightingSystem.Models;
namespace StreetLightingSystem.Services;
public sealed class LightingControlService
{
    public (bool Required,byte Brightness,DateTime? LastMotion,byte Mode) Calculate(LightingProfile p,DateTime time,decimal? lux,decimal? motion,DateTime? lastMotion)
    {
        // Fallback by virtual time; fail-safe active light when motion cannot be trusted.
        bool required=lux.HasValue?lux.Value<p.LuxThreshold:time.Hour<7 || time.Hour>=17;
        if(motion==1) lastMotion=time;
        byte mode=(byte)((lux is null?1:0)+(required && motion is null?2:0));
        if(!required) return (false,0,lastMotion,mode);
        bool hold=lastMotion.HasValue && (time-lastMotion.Value).TotalSeconds<p.MotionTimeout;
        return (true,motion is null || motion==1 || hold?p.ActiveBrightness:p.IdleBrightness,lastMotion,mode);
    }
}
