using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using StreetLightingSystem.Data;
using StreetLightingSystem.Models;
using StreetLightingSystem.Services;
namespace StreetLightingSystem.Controllers;
public sealed class SimulationController(StreetLightingDbContext db,SimulationService simulation,StoredProcedureService sql):BaseController
{
    public async Task<IActionResult> Index(CancellationToken ct)
    {
        var status=simulation.Status; var participants=db.SimulationStreetlights.Where(x=>x.SessionId==status.SessionId);
        var sessions=await db.SimulationSessions.AsNoTracking().OrderByDescending(x=>x.SessionId).Take(100).ToListAsync(ct);
        var ids=sessions.Select(x=>x.SessionId).ToArray();
        var progress=await db.Telemetry.Where(x=>ids.Contains(x.SessionId)).GroupBy(x=>x.SessionId)
            .Select(g=>new {Id=g.Key,LastStep=g.Max(x=>x.StepNumber),CompletedSteps=g.Select(x=>x.StepNumber).Distinct().Count()})
            .ToDictionaryAsync(x=>x.Id,x=>(x.LastStep,x.CompletedSteps),ct);
        return View(new SimulationPage{CompletedThrough=await sql.CompletedThroughAsync(ct),Status=status,Streets=await db.Streets.AsNoTracking().OrderBy(x=>x.Name).ToListAsync(ct),Profiles=await db.LightingProfiles.AsNoTracking().OrderBy(x=>x.Name).ToListAsync(ct),Sessions=sessions,Progress=progress,Lights=await (from p in participants join l in db.Streetlights on p.StreetlightId equals l.StreetlightId orderby l.InventoryNumber select l).AsNoTracking().ToListAsync(ct),Sensors=await (from p in participants join d in db.Sensors on p.StreetlightId equals d.StreetlightId join l in db.Streetlights on d.StreetlightId equals l.StreetlightId join k in db.SensorTypes on d.SensorTypeId equals k.SensorTypeId orderby l.InventoryNumber,k.Code select new SensorItem(d.SensorId,d.StreetlightId,l.InventoryNumber,d.SerialNumber,k.Name)).ToListAsync(ct)});
    }
    [Authorize(Roles = UserRoles.Operator)]
    [HttpPost] public Task<IActionResult> Start(StartRequest input,CancellationToken ct)=>Change(async()=>{await simulation.StartAsync(input,ct);},"Симуляцію розпочато.");
    [Authorize(Roles = UserRoles.Operator)]
    [HttpPost] public Task<IActionResult> Stop(CancellationToken ct)=>Change(()=>simulation.StopAsync(ct),"Симуляцію зупинено.");
    [Authorize(Roles = UserRoles.Operator)]
    [HttpPost] public Task<IActionResult> Fault(int? streetlightId,int? sensorId,string kind,CancellationToken ct)=>Change(()=>simulation.SetFaultAsync(new(streetlightId,sensorId,kind),ct),"Стан віртуального пристрою змінено. Діагностика відбудеться на наступному кроці.");
}
