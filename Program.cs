using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using StreetLightingSystem.Data;
using StreetLightingSystem.Models;
using StreetLightingSystem.Services;

System.Globalization.CultureInfo.DefaultThreadCurrentCulture = System.Globalization.CultureInfo.InvariantCulture;
const string provisionOption = "--provision-demo-users";
bool provision = args.Contains(provisionOption, StringComparer.Ordinal);
if (provision && args.Length != 1)
{
    Console.Error.WriteLine("Для створення облікових записів передайте лише --provision-demo-users.");
    Environment.ExitCode = 2;
    return;
}

var builder = WebApplication.CreateBuilder(provision ? [] : args);
builder.Services.AddControllersWithViews(options =>
{
    options.Filters.Add(new AutoValidateAntiforgeryTokenAttribute());
    options.Filters.Add(new ResponseCacheAttribute { NoStore = true, Location = ResponseCacheLocation.None });
});
builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSwaggerGen();
builder.Services.AddAuthentication(CookieAuthenticationDefaults.AuthenticationScheme).AddCookie(options =>
{
    options.Cookie.Name = "StreetLighting.Session";
    options.Cookie.HttpOnly = true;
    options.Cookie.SameSite = SameSiteMode.Lax;
    options.Cookie.SecurePolicy = CookieSecurePolicy.SameAsRequest;
    options.LoginPath = "/Account/Login";
    options.AccessDeniedPath = "/Account/AccessDenied";
    options.ExpireTimeSpan = TimeSpan.FromHours(8);
    options.SlidingExpiration = false;
    options.EventsType = typeof(AccountCookieEvents);
});
builder.Services.AddAuthorization(options =>
{
    options.FallbackPolicy = new AuthorizationPolicyBuilder().RequireAuthenticatedUser()
        .RequireRole(UserRoles.Operator, UserRoles.Viewer).Build();
});
var connection = builder.Configuration.GetConnectionString("StreetLightingDB") ?? throw new InvalidOperationException("Не задано рядок підключення.");
builder.Services.AddDbContext<StreetLightingDbContext>(o => o.UseSqlServer(connection));
builder.Services.AddScoped<IPasswordHasher<UserAccount>, PasswordHasher<UserAccount>>();
builder.Services.AddScoped<AccountAuthentication>();
builder.Services.AddScoped<AccountCookieEvents>();
builder.Services.AddScoped<StoredProcedureService>();
builder.Services.AddScoped<AnalyticsQueries>();
builder.Services.AddSingleton<SensorGenerator>();
builder.Services.AddSingleton<LightingControlService>();
builder.Services.AddSingleton<DiagnosticsService>();
builder.Services.AddSingleton<SimulationService>();
builder.Services.AddHostedService<SimulationWorker>();
await using var app = builder.Build();
if (provision)
{
    Environment.ExitCode = await DemoAccountProvisioning.CreateAsync(app.Services);
    return;
}
app.UseExceptionHandler("/Home/Error");
app.UseStaticFiles();
app.UseRouting();
app.UseAuthentication();
app.UseAuthorization();
app.UseSwagger();
app.UseSwaggerUI();
app.MapControllers();
app.MapControllerRoute("default", "{controller=Home}/{action=Index}/{id?}");
await app.RunAsync();
