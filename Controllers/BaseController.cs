using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
namespace StreetLightingSystem.Controllers;
public abstract class BaseController:Controller
{
    protected async Task<IActionResult> Change(Func<Task> action,string message,string redirect="Index")
    {
        try {if(!ModelState.IsValid) throw new ArgumentException("Перевірте введені дані."); await action(); TempData["Success"]=message;}
        catch(Exception ex) when(ex is ArgumentException or InvalidOperationException or SqlException or DbUpdateException)
        { ShowChangeError(ex); }
        return RedirectToAction(redirect);
    }

    protected void ShowChangeError(Exception exception)
    {
        if(exception.GetBaseException() is SqlException sqlError)
        {
            TempData["Error"]=sqlError.Number switch
            {
                2601 or 2627 => "Запис із такими унікальними даними вже існує.",
                547 => "Дані суперечать обмеженням або посилаються на відсутній запис.",
                >=50000 => sqlError.Message,
                _ => "Не вдалося зберегти зміни в базі даних."
            };
            HttpContext.RequestServices.GetRequiredService<ILogger<BaseController>>()
                .LogWarning(sqlError,"Помилка SQL під час виконання дії {Action}",RouteData.Values["action"]);
            return;
        }

        TempData["Error"]=exception is DbUpdateException
            ?"Не вдалося зберегти зміни в базі даних."
            :exception.Message;
    }
}
