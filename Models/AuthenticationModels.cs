using System.ComponentModel.DataAnnotations;

namespace StreetLightingSystem.Models;

public static class UserRoles
{
    public const string Operator = "Operator";
    public const string Viewer = "Viewer";

    public static string Label(string role) => role switch
    {
        Operator => "Оператор",
        Viewer => "Спостерігач",
        _ => string.Empty
    };
}

public sealed class UserRole
{
    public int RoleId { get; set; }
    public string Code { get; set; } = string.Empty;
    public string Name { get; set; } = string.Empty;
}

public sealed class UserAccount
{
    public int UserId { get; set; }
    public string Username { get; set; } = string.Empty;
    public string PasswordHash { get; set; } = string.Empty;
    public int RoleId { get; set; }
    public UserRole Role { get; set; } = null!;
    public bool IsActive { get; set; } = true;
}

public sealed class LoginInput
{
    [Required(ErrorMessage = "Введіть ім’я користувача.")]
    [StringLength(64, ErrorMessage = "Ім’я користувача має містити до 64 символів.")]
    [Display(Name = "Ім’я користувача")]
    public string Username { get; set; } = string.Empty;

    [Required(ErrorMessage = "Введіть пароль.")]
    [StringLength(128, ErrorMessage = "Пароль має містити до 128 символів.")]
    [DataType(DataType.Password)]
    [Display(Name = "Пароль")]
    public string Password { get; set; } = string.Empty;

    public string? ReturnUrl { get; set; }
}
