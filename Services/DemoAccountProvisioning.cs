using System.Text;
using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;
using StreetLightingSystem.Data;
using StreetLightingSystem.Models;

namespace StreetLightingSystem.Services;

public static class DemoAccountProvisioning
{
    public static async Task<int> CreateAsync(IServiceProvider services)
    {
        await using var scope = services.CreateAsyncScope();
        var db = scope.ServiceProvider.GetRequiredService<StreetLightingDbContext>();
        var hasher = scope.ServiceProvider.GetRequiredService<IPasswordHasher<UserAccount>>();
        var missing = new List<UserAccount>();

        try
        {
            foreach (var (username, code) in new[] { ("operator", UserRoles.Operator), ("viewer", UserRoles.Viewer) })
            {
                var role = await db.Roles.SingleOrDefaultAsync(x => x.Code == code);
                if (role is null)
                {
                    Console.Error.WriteLine("Спочатку оновіть схему або виконайте початкове наповнення чистої БД.");
                    return 1;
                }

                var existing = await db.Users.AsNoTracking().SingleOrDefaultAsync(x => x.Username == username);
                if (existing is null)
                    missing.Add(new UserAccount { Username = username, RoleId = role.RoleId });
                else if (existing.RoleId != role.RoleId)
                {
                    Console.Error.WriteLine($"Ім’я {username} вже зайняте обліковим записом з іншою роллю.");
                    return 1;
                }
                else
                    Console.WriteLine($"Обліковий запис {username} вже існує.");
            }

            foreach (var account in missing)
            {
                Console.Write($"Пароль для {account.Username} (12–128 символів): ");
                string? password = ReadPassword();
                Console.Write("Повторіть пароль: ");
                string? confirmation = ReadPassword();
                if (password is null || password.Length is < 12 or > 128 ||
                    string.IsNullOrWhiteSpace(password) || password != confirmation)
                {
                    Console.Error.WriteLine("Паролі мають збігатися і містити від 12 до 128 символів.");
                    return 1;
                }

                account.PasswordHash = hasher.HashPassword(account, password);
            }

            if (missing.Count == 0) return 0;
            db.Users.AddRange(missing);
            await db.SaveChangesAsync();
            Console.WriteLine($"Створено облікових записів: {missing.Count}.");
            return 0;
        }
        catch (Exception ex) when (ex is DbUpdateException or Microsoft.Data.SqlClient.SqlException)
        {
            Console.Error.WriteLine("Не вдалося створити облікові записи. Перевірте конфігурацію БД та міграцію 10.");
            return 1;
        }
    }

    private static string? ReadPassword()
    {
        if (Console.IsInputRedirected) return Console.ReadLine();

        var value = new StringBuilder();
        while (true)
        {
            var key = Console.ReadKey(intercept: true);
            if (key.Key == ConsoleKey.Enter)
            {
                Console.WriteLine();
                return value.ToString();
            }

            if (key.Key == ConsoleKey.Backspace && value.Length > 0)
                value.Length--;
            else if (!char.IsControl(key.KeyChar))
                value.Append(key.KeyChar);
        }
    }
}
