using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using StreetLightingSystem.Data;
using StreetLightingSystem.Models;
using StreetLightingSystem.Services;
namespace StreetLightingSystem.Controllers;

[ApiController,Route("api/monitoring")]
public sealed class MonitoringApiController(StreetLightingDbContext db,SimulationService simulation):ControllerBase
{
    [HttpGet("status")] public IActionResult Status()=>Ok(simulation.Status);
    [HttpGet("sessions")] public async Task<IActionResult> Sessions(CancellationToken ct)=>
        Ok(await db.SimulationSessions.AsNoTracking().OrderByDescending(x=>x.SessionId).Take(100).ToListAsync(ct));

    [HttpGet("dashboard")]
    public async Task<IActionResult> Dashboard(int? sessionId,CancellationToken ct)
    {
        await using var tx=await db.Database.BeginTransactionAsync(System.Data.IsolationLevel.Serializable,ct);
        var status=simulation.Status;
        var activeSession=await db.SimulationSessions.AsNoTracking().SingleOrDefaultAsync(x=>x.EndedAtUtc==null,ct);
        var session=sessionId.HasValue
            ?await db.SimulationSessions.AsNoTracking().SingleOrDefaultAsync(x=>x.SessionId==sessionId,ct)
            :activeSession;
        if(sessionId.HasValue && session is null) return NotFound();

        var live=session is not null && activeSession?.SessionId==session.SessionId
            && status.Running && status.SessionId==session.SessionId;
        var states=db.CurrentStateRows.AsQueryable();
        var measurements=session is not null
            ?await states.Where(x=>x.SessionId==session.SessionId).ToListAsync(ct)
            :await states.Where(x=>x.StepNumber!=null && !db.CurrentStateRows.Any(y=>
                y.StreetlightId==x.StreetlightId && y.StepNumber!=null && y.SessionId>x.SessionId)).ToListAsync(ct);
        var measurementByLight=measurements.ToDictionary(x=>x.StreetlightId);
        var measurementSessions=measurements.Select(x=>x.SessionId).Distinct().ToList();
        var lastReadings=await (from r in db.SensorHistoryRows
            join x in db.CurrentStateRows on new {r.SessionId,r.StreetlightId,StepNumber=(int?)r.StepNumber}
                equals new {x.SessionId,x.StreetlightId,x.StepNumber}
            where measurementSessions.Contains(r.SessionId)
            select r).ToListAsync(ct);
        var readings=lastReadings.ToLookup(x=>(x.SessionId,x.StreetlightId,x.SensorTypeCode));
        var active=await db.IncidentDetailsRows.Where(x=>!x.IsLegacy && !x.IsResolved).ToListAsync(ct);
        var byLight=active.ToLookup(x=>x.RelatedStreetlightId);
        var equipment=db.StreetlightDetailsRows.AsQueryable();
        if(sessionId.HasValue) equipment=equipment.Where(x=>db.SimulationStreetlights.Any(p=>
            p.SessionId==sessionId && p.StreetlightId==x.StreetlightId));
        var lights=await equipment.OrderBy(x=>x.InventoryNumber).ToListAsync(ct);
        var sensors=await (from d in db.Sensors.AsNoTracking()
            join t in db.SensorTypes.AsNoTracking() on d.SensorTypeId equals t.SensorTypeId
            select new {d.SensorId,d.StreetlightId,d.SerialNumber,t.Code,t.Name}).ToListAsync(ct);
        var rows=lights.Select(x=>
        {
            var measurement=measurementByLight.GetValueOrDefault(x.StreetlightId);
            var issues=byLight[x.StreetlightId];
            return new DashboardRow(x.StreetlightId,x.InventoryNumber,x.StreetName,x.IsEnabled,
                session is not null && measurement is not null,issues.Count(a=>a.SensorId is null),
                issues.Count(a=>a.SensorId is not null),measurement,
                measurement is null?null:readings[(measurement.SessionId,x.StreetlightId,"ILLUMINANCE")].SingleOrDefault(),
                measurement is null?null:readings[(measurement.SessionId,x.StreetlightId,"MOTION")].SingleOrDefault());
        }).ToList();
        List<SensorHistory> sensorHistory=[];
        if(!live)
        {
            var scope=db.SensorHistoryRows.AsQueryable();
            if(session is not null) scope=scope.Where(r=>r.SessionId==session.SessionId);
            sensorHistory=await scope.Where(r=>!scope.Any(next=>next.SensorId==r.SensorId &&
                (next.SessionId>r.SessionId || (next.SessionId==r.SessionId && next.StepNumber>r.StepNumber)))).ToListAsync(ct);
        }
        await tx.CommitAsync(ct);
        return Ok(new{sessionId=session?.SessionId,sessionName=session?.Name,legacy=session?.IsLegacy??false,
            status,rows,sensorHistory,
            sensors=sensors.Where(s=>measurementByLight.ContainsKey(s.StreetlightId) || !sessionId.HasValue),
            incidents=active.Select(a=>new {a.IncidentId,a.RelatedStreetlightId,a.SensorId,a.IncidentTypeName,a.RepairRequestedAtUtc}),
            activeIncidents=active.Count,live});
    }

    [HttpGet("incidents/{sessionId:int}")] public async Task<IActionResult> Incidents(int sessionId,CancellationToken ct)=>
        Ok(await db.IncidentDetailsRows.Where(x=>x.SessionId==sessionId).OrderByDescending(x=>x.IncidentId).Take(200).ToListAsync(ct));
    [HttpGet("reports/{sessionId:int}")] public async Task<IActionResult> Reports(int sessionId,CancellationToken ct)=>
        Ok(await db.DailyReportDetailsRows.Where(x=>x.SessionId==sessionId).OrderByDescending(x=>x.ReportDate).ToListAsync(ct));
}
