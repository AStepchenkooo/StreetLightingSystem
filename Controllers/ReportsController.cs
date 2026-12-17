using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using StreetLightingSystem.Data;
using StreetLightingSystem.Models;
namespace StreetLightingSystem.Controllers;
public sealed class ReportsController(StreetLightingDbContext db,StoredProcedureService sql):Controller
{
    public async Task<IActionResult> Index(int? sessionId,DateTime? from,DateTime? to,int? streetId,int? lightId,int? profileId,int? modelId,CancellationToken ct)
    {
        var sessions=await db.SimulationSessions.AsNoTracking().OrderByDescending(x=>x.SessionId).ToListAsync(ct);
        var reports=db.DailyReportDetailsRows.Where(x=>!sessionId.HasValue||x.SessionId==sessionId);
        bool hasPeriod=from.HasValue||to.HasValue;
        bool periodValid=ModelState.IsValid && (!hasPeriod ||
            (from.HasValue && to.HasValue && from.Value.Date<=to.Value.Date && to.Value.Date<DateTime.MaxValue.Date));
        List<EnergyStat>? stats=null;
        if(!periodValid)
        {
            ViewData["PeriodError"]="Вкажіть коректний період із двома датами у правильному порядку.";
        }
        else if(from is DateTime start && to is DateTime end)
        {
            var firstDate=DateOnly.FromDateTime(start);
            var lastDate=DateOnly.FromDateTime(end);
            reports=reports.Where(x=>x.ReportDate>=firstDate && x.ReportDate<=lastDate);
            stats=await sql.StatisticsAsync(sessionId,start.Date,end.Date.AddDays(1),streetId,lightId,profileId,modelId,ct);
        }

        return View(new ReportPage
        {
            Sessions=sessions,
            Reports=periodValid?await reports.OrderByDescending(x=>x.ReportDate).ThenByDescending(x=>x.ReportId)
                .Take(200).ToListAsync(ct):[],
            Stats=stats,PeriodValid=periodValid,SessionId=sessionId,From=from,To=to,StreetId=streetId,
            LightId=lightId,ProfileId=profileId,ModelId=modelId,
            Streets=await db.Streets.AsNoTracking().ToListAsync(ct),
            Lights=await db.Streetlights.AsNoTracking().ToListAsync(ct),
            Profiles=await db.LightingProfiles.AsNoTracking().ToListAsync(ct),
            Models=await db.StreetlightModels.AsNoTracking().ToListAsync(ct)
        });
    }
}
