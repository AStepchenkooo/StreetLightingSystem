using Microsoft.EntityFrameworkCore;
using StreetLightingSystem.Models;
namespace StreetLightingSystem.Data;
public sealed class StreetLightingDbContext(DbContextOptions<StreetLightingDbContext> options) : DbContext(options)
{
    public DbSet<UserRole> Roles => Set<UserRole>();
    public DbSet<UserAccount> Users => Set<UserAccount>();
    public DbSet<Street> Streets => Set<Street>();
    public DbSet<StreetlightModel> StreetlightModels => Set<StreetlightModel>();
    public DbSet<LightingProfile> LightingProfiles => Set<LightingProfile>();
    public DbSet<Streetlight> Streetlights => Set<Streetlight>();
    public DbSet<SensorType> SensorTypes => Set<SensorType>();
    public DbSet<Sensor> Sensors => Set<Sensor>();
    public DbSet<SimulationSession> SimulationSessions => Set<SimulationSession>();
    public DbSet<SimulationStreetlight> SimulationStreetlights => Set<SimulationStreetlight>();
    public DbSet<SensorReading> SensorReadings => Set<SensorReading>();
    public DbSet<TelemetryRow> Telemetry => Set<TelemetryRow>();
    public DbSet<IncidentType> IncidentTypes => Set<IncidentType>();
    public DbSet<Incident> Incidents => Set<Incident>();
    public DbSet<DailyReport> DailyReports => Set<DailyReport>();
    public DbSet<StreetlightDetails> StreetlightDetailsRows => Set<StreetlightDetails>();
    public DbSet<CurrentState> CurrentStateRows => Set<CurrentState>();
    public DbSet<SensorHistory> SensorHistoryRows => Set<SensorHistory>();
    public DbSet<TelemetryDetails> TelemetryDetailsRows => Set<TelemetryDetails>();
    public DbSet<IncidentDetails> IncidentDetailsRows => Set<IncidentDetails>();
    public DbSet<DailyEnergy> DailyEnergyRows => Set<DailyEnergy>();
    public DbSet<DailyReportDetails> DailyReportDetailsRows => Set<DailyReportDetails>();
    protected override void OnModelCreating(ModelBuilder b)
    {
        b.Entity<UserRole>(entity =>
        {
            entity.ToTable("Roles", "dbo", table =>
            {
                table.HasCheckConstraint("CK_Roles_Code", "Code COLLATE Latin1_General_100_BIN2 IN ('Operator','Viewer') AND DATALENGTH(Code)=LEN(Code)");
                table.HasCheckConstraint("CK_Roles_Name", "LEN(LTRIM(RTRIM(Name)))>0");
            });
            entity.HasKey(x => x.RoleId);
            entity.Property(x => x.Code).IsUnicode(false).HasMaxLength(16);
            entity.Property(x => x.Name).HasMaxLength(50);
            entity.HasAlternateKey(x => x.Code).HasName("UQ_Roles_Code");
        });
        b.Entity<UserAccount>(entity =>
        {
            entity.ToTable("Users", "dbo", table =>
            {
                table.HasCheckConstraint("CK_Users_Username", "LEN(Username)>0 AND DATALENGTH(Username)=DATALENGTH(LTRIM(RTRIM(Username)))");
                table.HasCheckConstraint("CK_Users_PasswordHash", "LEN(LTRIM(RTRIM(PasswordHash)))>0");
            });
            entity.HasKey(x => x.UserId);
            entity.Property(x => x.Username).HasMaxLength(64);
            entity.Property(x => x.PasswordHash).HasMaxLength(512);
            entity.Property(x => x.IsActive).HasDefaultValue(true);
            entity.HasAlternateKey(x => x.Username).HasName("UQ_Users_Username");
            entity.HasIndex(x => x.RoleId);
            entity.HasOne(x => x.Role).WithMany().HasForeignKey(x => x.RoleId)
                .HasConstraintName("FK_Users_Roles").OnDelete(DeleteBehavior.NoAction);
        });
        b.Entity<Street>().ToTable("Streets", "dbo", t => t.UseSqlOutputClause(false)).HasKey(x => x.StreetId);
        b.Entity<StreetlightModel>().ToTable("StreetlightModels", "dbo", t => t.UseSqlOutputClause(false)).HasKey(x => x.ModelId);
        b.Entity<LightingProfile>().ToTable("LightingProfiles", "dbo", t => t.UseSqlOutputClause(false)).HasKey(x => x.ProfileId);
        b.Entity<Streetlight>().ToTable("Streetlights", "dbo", t => t.UseSqlOutputClause(false)).HasKey(x => x.StreetlightId);
        b.Entity<SensorType>().ToTable("SensorTypes", "dbo", t => t.UseSqlOutputClause(false)).HasKey(x => x.SensorTypeId);
        b.Entity<Sensor>().ToTable("Sensors", "dbo", t => t.UseSqlOutputClause(false)).HasKey(x => x.SensorId);
        b.Entity<SimulationSession>().ToTable("SimulationSessions", "dbo", t => t.UseSqlOutputClause(false)).HasKey(x => x.SessionId);
        b.Entity<SimulationStreetlight>().ToTable("SimulationStreetlights", "dbo", t => t.UseSqlOutputClause(false)).HasKey(x => new { x.SessionId, x.StreetlightId });
        b.Entity<SensorReading>().ToTable("SensorReadings", "dbo", t => t.UseSqlOutputClause(false)).HasKey(x => new { x.SessionId, x.SensorId, x.StepNumber });
        b.Entity<TelemetryRow>().ToTable("Telemetry", "dbo", t => t.UseSqlOutputClause(false)).HasKey(x => new { x.SessionId, x.StreetlightId, x.StepNumber });
        b.Entity<IncidentType>().ToTable("IncidentTypes", "dbo", t => t.UseSqlOutputClause(false)).HasKey(x => x.IncidentTypeId);
        b.Entity<Incident>().ToTable("Incidents", "dbo", t => t.UseSqlOutputClause(false)).HasKey(x => x.IncidentId);
        b.Entity<DailyReport>().ToTable("DailyReports", "dbo", t => t.UseSqlOutputClause(false)).HasKey(x => x.ReportId);
        b.Entity<StreetlightDetails>().HasNoKey().ToView("vw_StreetlightDetails", "dbo");
        b.Entity<CurrentState>().HasNoKey().ToView("vw_StreetlightCurrentState", "dbo");
        b.Entity<SensorHistory>().HasNoKey().ToView("vw_SensorHistory", "dbo");
        b.Entity<TelemetryDetails>().HasNoKey().ToView("vw_TelemetryDetails", "dbo");
        b.Entity<IncidentDetails>().HasNoKey().ToView("vw_IncidentDetails", "dbo");
        b.Entity<DailyEnergy>().HasNoKey().ToView("vw_DailyEnergyConsumption", "dbo");
        b.Entity<DailyReportDetails>().HasNoKey().ToView("vw_DailyReportDetails", "dbo");
        b.Entity<Streetlight>().HasOne<Street>().WithMany().HasForeignKey(x => x.StreetId).OnDelete(DeleteBehavior.NoAction);
        b.Entity<Streetlight>().HasOne<StreetlightModel>().WithMany().HasForeignKey(x => x.ModelId).OnDelete(DeleteBehavior.NoAction);
        b.Entity<Streetlight>().HasOne<LightingProfile>().WithMany().HasForeignKey(x => x.ProfileId).OnDelete(DeleteBehavior.NoAction);
        b.Entity<Sensor>().HasOne<Streetlight>().WithMany().HasForeignKey(x => x.StreetlightId).OnDelete(DeleteBehavior.NoAction);
        b.Entity<Sensor>().HasOne<SensorType>().WithMany().HasForeignKey(x => x.SensorTypeId).OnDelete(DeleteBehavior.NoAction);
        b.Entity<SimulationStreetlight>().HasOne<SimulationSession>().WithMany().HasForeignKey(x => x.SessionId).OnDelete(DeleteBehavior.NoAction);
        b.Entity<SimulationStreetlight>().HasOne<Streetlight>().WithMany().HasForeignKey(x => x.StreetlightId).OnDelete(DeleteBehavior.NoAction);
        b.Entity<SimulationStreetlight>().HasOne<LightingProfile>().WithMany().HasForeignKey(x => x.ProfileId).OnDelete(DeleteBehavior.NoAction);
        b.Entity<SensorReading>().HasOne<SimulationSession>().WithMany().HasForeignKey(x => x.SessionId).OnDelete(DeleteBehavior.NoAction);
        b.Entity<SensorReading>().HasOne<Sensor>().WithMany().HasForeignKey(x => x.SensorId).OnDelete(DeleteBehavior.NoAction);
        b.Entity<TelemetryRow>().HasOne<SimulationStreetlight>().WithMany().HasForeignKey(x => new { x.SessionId, x.StreetlightId }).OnDelete(DeleteBehavior.NoAction);
        b.Entity<Incident>().HasOne<SimulationSession>().WithMany().HasForeignKey(x => x.SessionId).OnDelete(DeleteBehavior.NoAction);
        b.Entity<Incident>().HasOne<SimulationStreetlight>().WithMany().HasForeignKey(x => new { x.SessionId, x.StreetlightId }).OnDelete(DeleteBehavior.NoAction);
        b.Entity<Incident>().HasOne<SimulationSession>().WithMany().HasForeignKey(x => x.ResolvedSessionId).OnDelete(DeleteBehavior.NoAction);
        b.Entity<Incident>().HasOne<Sensor>().WithMany().HasForeignKey(x => x.SensorId).OnDelete(DeleteBehavior.NoAction);
        b.Entity<Incident>().HasOne<IncidentType>().WithMany().HasForeignKey(x => x.IncidentTypeId).OnDelete(DeleteBehavior.NoAction);
        b.Entity<DailyReport>().HasOne<SimulationSession>().WithMany().HasForeignKey(x => x.SessionId).OnDelete(DeleteBehavior.NoAction);
    }
}
