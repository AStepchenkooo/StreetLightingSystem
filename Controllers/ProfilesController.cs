using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using StreetLightingSystem.Data;
using StreetLightingSystem.Models;
namespace StreetLightingSystem.Controllers;
public sealed class ProfilesController(StreetLightingDbContext db):BaseController
{
    public async Task<IActionResult> Index(CancellationToken ct)=>View(await db.LightingProfiles.AsNoTracking().OrderBy(x=>x.Name).ToListAsync(ct));
    [Authorize(Roles = UserRoles.Operator)]
    [HttpPost] public Task<IActionResult> Create([Bind("Name,LuxThreshold,IdleBrightness,ActiveBrightness,MotionTimeout")] LightingProfile profile)=>Change(async()=>{if(string.IsNullOrWhiteSpace(profile.Name)||profile.LuxThreshold<0||profile.IdleBrightness>100||profile.ActiveBrightness>100||profile.ActiveBrightness<profile.IdleBrightness||profile.MotionTimeout<0) throw new ArgumentException("Перевірте параметри профілю.");db.LightingProfiles.Add(profile);await db.SaveChangesAsync();},"Профіль створено. Призначте його в розділі «Обладнання».");
}
