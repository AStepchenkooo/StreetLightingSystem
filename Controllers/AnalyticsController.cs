using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using StreetLightingSystem.Data;
using StreetLightingSystem.Models;

namespace StreetLightingSystem.Controllers;

public sealed class AnalyticsController(StreetLightingDbContext db,AnalyticsQueries queries,StoredProcedureService sql) : Controller
{
    public async Task<IActionResult> Heatmap(DateTime? from,DateTime? until,int? streetId,int? sessionId,int minutes=30,
        string mode="brightness",CancellationToken ct=default)
    {
        var p=await Page(from,until,streetId,ct);
        p.Sessions=await db.SimulationSessions.AsNoTracking().OrderByDescending(x=>x.SessionId).ToListAsync(ct);
        p.SessionId=sessionId; p.Minutes=minutes; p.Mode=mode;
        p.Error=HeatError(p);
        if(p.Error is null) p.Heat=await queries.HeatAsync(p,ct);
        return View(p);
    }

    public async Task<IActionResult> Reliability(DateTime? from,DateTime? until,int? streetId,int? modelId,
        string? kind,string sort="healthy",CancellationToken ct=default)
    {
        var p=await Page(from,until,streetId,ct);
        p.Models=await db.StreetlightModels.AsNoTracking().OrderBy(x=>x.ModelName).ToListAsync(ct);
        p.ModelId=modelId; p.Kind=kind; p.Sort=sort;
        p.Error=ReliabilityError(p);
        if(p.Error is null) p.Reliability=await Ranked(p,ct);
        return View(p);
    }

    [HttpGet("/api/analytics/heatmap")]
    public async Task<IActionResult> HeatmapData(DateTime from,DateTime until,int? streetId,int? sessionId,int minutes=30,CancellationToken ct=default)
    {
        var p=new AnalyticsPage {From=from,Until=until,StreetId=streetId,SessionId=sessionId,Minutes=minutes};
        return HeatError(p) is string error?BadRequest(error):Ok(await queries.HeatAsync(p,ct));
    }

    [HttpGet("/api/analytics/reliability")]
    public async Task<IActionResult> ReliabilityData(DateTime from,DateTime until,int? streetId,int? modelId,
        string? kind,string sort="healthy",CancellationToken ct=default)
    {
        var p=new AnalyticsPage {From=from,Until=until,StreetId=streetId,ModelId=modelId,Kind=kind,Sort=sort};
        return ReliabilityError(p) is string error?BadRequest(error):Ok(await Ranked(p,ct));
    }

    private async Task<AnalyticsPage> Page(DateTime? from,DateTime? until,int? streetId,CancellationToken ct)
    {
        var date=(await sql.CompletedThroughAsync(ct)??DateTime.Today).Date;
        return new AnalyticsPage {From=from??date,Until=until??date.AddDays(1),StreetId=streetId,
            Streets=await db.Streets.AsNoTracking().OrderBy(x=>x.Name).ToListAsync(ct)};
    }
    private bool ValidPeriod(AnalyticsPage p) => ModelState.IsValid && p.From.Year>=2000 && p.Until.Year<=2100 && p.From<p.Until;
    private string? HeatError(AnalyticsPage p) => !ValidPeriod(p) || p.Minutes is not (5 or 15 or 30 or 60 or 120 or 240 or 720 or 1440)
        || (p.Until-p.From).TotalMinutes>96*p.Minutes || p.Mode is not ("brightness" or "energy" or "state")
        ?"Оберіть коректний період і розмір комірки. Максимум 96 інтервалів.":null;
    private string? ReliabilityError(AnalyticsPage p) => !ValidPeriod(p) || (p.Until-p.From).TotalDays>366
        || p.Kind is not (null or "LIGHT" or "SENSOR" or "LUX" or "MOTION") || p.Sort is not ("healthy" or "available" or "observed" or "faults")
        ?"Оберіть коректний період до 366 днів, тип і порядок сортування.":null;
    private async Task<List<ReliabilityRow>> Ranked(AnalyticsPage p,CancellationToken ct)
    {
        var items=await queries.ReliabilityAsync(p,ct);
        return p.Sort switch {
            "available"=>items.OrderByDescending(x=>x.Availability).ToList(),
            "observed"=>items.OrderByDescending(x=>x.Observed).ToList(),
            "faults"=>items.OrderByDescending(x=>x.New).ToList(),
            _=>items
        };
    }
}
