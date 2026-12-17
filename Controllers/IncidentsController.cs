using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using StreetLightingSystem.Data;
using StreetLightingSystem.Models;
using StreetLightingSystem.Services;
namespace StreetLightingSystem.Controllers;

public sealed class IncidentsController(StreetLightingDbContext db,SimulationService simulation):BaseController
{
    public async Task<IActionResult> Index(int? sessionId,string? code,string? device,bool? resolved,bool? legacy,CancellationToken ct)
    {
        var rows=db.IncidentDetailsRows.Where(x=>(!sessionId.HasValue || x.SessionId==sessionId)
            && (code==null || x.IncidentCode==code) && (device==null || x.DeviceType==device)
            && (!resolved.HasValue || x.IsResolved==resolved) && (!legacy.HasValue || x.IsLegacy==legacy));
        return View(new IncidentPage
        {
            SessionId=sessionId,Code=code,Device=device,Resolved=resolved,Legacy=legacy,
            Items=await rows.OrderBy(x=>x.IsLegacy).ThenBy(x=>x.IsResolved).ThenByDescending(x=>x.IncidentId).Take(500).ToListAsync(ct),
            Sessions=await db.SimulationSessions.AsNoTracking().OrderByDescending(x=>x.SessionId).ToListAsync(ct),
            Types=await db.IncidentTypes.AsNoTracking().OrderBy(x=>x.Name).ToListAsync(ct)
        });
    }

    public async Task<IActionResult> Details(long id,CancellationToken ct)
    {
        var details=db.IncidentDetailsRows.Where(x=>x.IncidentId==id);
        IncidentDetails? incident;
        try
        {
            incident=await details.SingleOrDefaultAsync(ct);
        }
        catch(SqlException ex) when(ex.Number==1205)
        {
            // A completed simulation step can contend with the incident view.
            await Task.Delay(75,ct);
            incident=await details.SingleOrDefaultAsync(ct);
        }
        return incident is null?NotFound():View(incident);
    }

    [Authorize(Roles = UserRoles.Operator)]
    [HttpPost]
    public async Task<IActionResult> Repair(long id,string? comment,CancellationToken ct)
    {
        try
        {
            if(!ModelState.IsValid) throw new ArgumentException("Перевірте введені дані.");
            var resolved=await simulation.RepairAsync(id,comment,ct);
            TempData["Success"]=resolved?"Ручне усунення зафіксовано.":"Запит збережено. Очікується діагностичне підтвердження.";
        }
        catch(Exception ex) when(ex is ArgumentException or InvalidOperationException or SqlException)
        {
            ShowChangeError(ex);
        }
        return RedirectToAction(nameof(Details),new {id});
    }
}
