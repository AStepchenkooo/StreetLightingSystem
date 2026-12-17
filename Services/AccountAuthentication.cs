using System.Security.Cryptography;
using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;
using StreetLightingSystem.Data;
using StreetLightingSystem.Models;

namespace StreetLightingSystem.Services;

public sealed class AccountAuthentication(StreetLightingDbContext db, IPasswordHasher<UserAccount> hasher)
{
    private static readonly UserAccount Placeholder = new();
    private static readonly string PlaceholderHash = new PasswordHasher<UserAccount>()
        .HashPassword(Placeholder, Convert.ToHexString(RandomNumberGenerator.GetBytes(32)));

    public async Task<UserAccount?> VerifyAsync(string username, string password, CancellationToken ct)
    {
        var account = await db.Users.AsNoTracking().Include(x => x.Role)
            .SingleOrDefaultAsync(x => x.Username == username.Trim(), ct);
        try
        {
            var result = hasher.VerifyHashedPassword(account ?? Placeholder, account?.PasswordHash ?? PlaceholderHash, password);
            return account is { IsActive: true } && result != PasswordVerificationResult.Failed ? account : null;
        }
        catch (FormatException)
        {
            return null;
        }
    }
}
