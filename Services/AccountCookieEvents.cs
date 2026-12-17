using System.Globalization;
using System.Security.Claims;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.EntityFrameworkCore;
using StreetLightingSystem.Data;

namespace StreetLightingSystem.Services;

public sealed class AccountCookieEvents(StreetLightingDbContext db) : CookieAuthenticationEvents
{
    public override async Task ValidatePrincipal(CookieValidatePrincipalContext context)
    {
        var principal = context.Principal;
        if (int.TryParse(principal?.FindFirstValue(ClaimTypes.NameIdentifier), NumberStyles.None,
            CultureInfo.InvariantCulture, out int id))
        {
            var current = await db.Users.AsNoTracking().Where(x => x.UserId == id && x.IsActive)
                .Select(x => new { x.Username, x.Role.Code }).SingleOrDefaultAsync(context.HttpContext.RequestAborted);
            if (current is not null && current.Username == principal?.Identity?.Name &&
                current.Code == principal.FindFirstValue(ClaimTypes.Role))
                return;
        }

        context.RejectPrincipal();
        await context.HttpContext.SignOutAsync();
    }

    public override Task RedirectToLogin(RedirectContext<CookieAuthenticationOptions> context) =>
        RedirectOrRespond(context, StatusCodes.Status401Unauthorized, "Увійдіть у систему.");

    public override Task RedirectToAccessDenied(RedirectContext<CookieAuthenticationOptions> context) =>
        RedirectOrRespond(context, StatusCodes.Status403Forbidden, "Для цієї дії потрібна роль оператора.");

    private static Task RedirectOrRespond(RedirectContext<CookieAuthenticationOptions> context, int status, string message)
    {
        if (!context.Request.Path.StartsWithSegments("/api") && HttpMethods.IsGet(context.Request.Method))
        {
            context.Response.Redirect(context.RedirectUri);
            return Task.CompletedTask;
        }

        context.Response.StatusCode = status;
        context.Response.ContentType = "text/plain; charset=utf-8";
        return context.Response.WriteAsync(message, context.HttpContext.RequestAborted);
    }
}
