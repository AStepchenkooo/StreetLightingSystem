using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using StreetLightingSystem.Data;
using StreetLightingSystem.Models;
namespace StreetLightingSystem.Controllers;
public sealed class HomeController(StreetLightingDbContext db) : Controller
{
    public async Task<IActionResult> Index(CancellationToken ct) => View(await db.SimulationSessions.AsNoTracking().OrderByDescending(s=>s.SessionId).ToListAsync(ct));
    [ResponseCache(Duration=0,Location=ResponseCacheLocation.None,NoStore=true)]
    public IActionResult Error()=>View();
    public IActionResult Help()=>View();
    public async Task<IActionResult> History(int? sessionId,int? lightId,bool invalidOnly=false,int pageNumber=1,CancellationToken ct=default)
    {
        int page=Math.Clamp(pageNumber,1,10000);
        var sessions=await db.SimulationSessions.AsNoTracking().OrderByDescending(s=>s.SessionId).ToListAsync(ct); sessionId??=sessions.FirstOrDefault()?.SessionId;
        var readings=db.SensorHistoryRows.Where(x=>x.SessionId==sessionId && (!lightId.HasValue || x.StreetlightId==lightId));
        if(invalidOnly) readings=readings.Where(x=>!x.IsValid);
        var telemetry=db.TelemetryDetailsRows.Where(x=>x.SessionId==sessionId && (!lightId.HasValue || x.StreetlightId==lightId));
        const int pageSize=100;
        int offset=(page-1)*pageSize;
        var readingPage=await readings.OrderByDescending(x=>x.StepNumber).ThenBy(x=>x.SensorId)
            .Skip(offset).Take(pageSize+1).ToListAsync(ct);
        var telemetryPage=await telemetry.OrderByDescending(x=>x.StepNumber).ThenBy(x=>x.StreetlightId)
            .Skip(offset).Take(pageSize+1).ToListAsync(ct);
        return View(new HistoryPage
        {
            Sessions=sessions,Lights=await db.Streetlights.AsNoTracking().OrderBy(x=>x.InventoryNumber).ToListAsync(ct),
            SessionId=sessionId,LightId=lightId,InvalidOnly=invalidOnly,Page=page,
            HasNextPage=page<10000 && (readingPage.Count>pageSize || telemetryPage.Count>pageSize),
            Readings=readingPage.Take(pageSize).ToList(),Telemetry=telemetryPage.Take(pageSize).ToList()
        });
    }
}
