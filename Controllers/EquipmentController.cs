using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using StreetLightingSystem.Data;
using StreetLightingSystem.Models;
namespace StreetLightingSystem.Controllers;
public sealed class EquipmentController(StreetLightingDbContext db):BaseController
{
    public async Task<IActionResult> Index(CancellationToken ct)=>View(new EquipmentPage{
        Lights=await db.StreetlightDetailsRows.OrderBy(x=>x.InventoryNumber).ToListAsync(ct), Streets=await db.Streets.AsNoTracking().OrderBy(x=>x.Name).ToListAsync(ct), Models=await db.StreetlightModels.AsNoTracking().OrderBy(x=>x.ModelName).ToListAsync(ct), Profiles=await db.LightingProfiles.AsNoTracking().OrderBy(x=>x.Name).ToListAsync(ct), Sensors=await (from s in db.Sensors join l in db.Streetlights on s.StreetlightId equals l.StreetlightId join k in db.SensorTypes on s.SensorTypeId equals k.SensorTypeId orderby l.InventoryNumber,k.Code select new SensorItem(s.SensorId,s.StreetlightId,l.InventoryNumber,s.SerialNumber,k.Name)).ToListAsync(ct)});
    [Authorize(Roles = UserRoles.Operator)]
    [HttpPost] public Task<IActionResult> AddStreet(string name)=>Change(async()=>{if(string.IsNullOrWhiteSpace(name)||name.Length>100) throw new ArgumentException("Вкажіть назву вулиці до 100 символів.");db.Streets.Add(new Street{Name=name.Trim()});await db.SaveChangesAsync();},"Вулицю додано.");
    [Authorize(Roles = UserRoles.Operator)]
    [HttpPost] public Task<IActionResult> AddModel([Bind("Manufacturer,ModelName,RatedPower,LuminousFlux,LifetimeHours")] StreetlightModel model)=>Change(async()=>{if(string.IsNullOrWhiteSpace(model.Manufacturer)||string.IsNullOrWhiteSpace(model.ModelName)||model.RatedPower<=0||model.LuminousFlux<=0||model.LifetimeHours<=0) throw new ArgumentException("Перевірте характеристики моделі."); db.StreetlightModels.Add(model);await db.SaveChangesAsync();},"Модель додано.");
    [Authorize(Roles = UserRoles.Operator)]
    [HttpPost] public Task<IActionResult> AddLight(NewLight input)=>Change(async()=>{
        if(string.IsNullOrWhiteSpace(input.InventoryNumber)||input.InventoryNumber.Length>24) throw new ArgumentException("Інвентарний номер має містити 1–24 символи.");
        await using var tx=await db.Database.BeginTransactionAsync();
        var light=new Streetlight{InventoryNumber=input.InventoryNumber.Trim(),StreetId=input.StreetId,ModelId=input.ModelId,ProfileId=input.ProfileId,InstallationDate=input.InstallationDate,IsEnabled=true};
        db.Streetlights.Add(light);await db.SaveChangesAsync();
        var types=await db.SensorTypes.Where(x=>x.Code=="ILLUMINANCE"||x.Code=="MOTION").ToListAsync();
        if(types.Count!=2)throw new InvalidOperationException("Не знайдено необхідних типів датчиків.");
        foreach(var k in types) db.Sensors.Add(new Sensor{StreetlightId=light.StreetlightId,SensorTypeId=k.SensorTypeId,SerialNumber=light.InventoryNumber+(k.Code=="MOTION"?"-M":"-L")});
        await db.SaveChangesAsync();await tx.CommitAsync();},"Світильник і два датчики додано.");
    [Authorize(Roles = UserRoles.Operator)]
    [HttpPost] public Task<IActionResult> Configure(int id,int profileId,bool isEnabled)=>Change(async()=>{var light=await db.Streetlights.FindAsync(id)??throw new ArgumentException("Світильник не знайдено.");light.ProfileId=profileId;light.IsEnabled=isEnabled;await db.SaveChangesAsync();},"Налаштування для наступних сеансів збережено.");
}
