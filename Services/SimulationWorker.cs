namespace StreetLightingSystem.Services;
public sealed class SimulationWorker(SimulationService simulation,ILogger<SimulationWorker> logger) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        await Task.Yield();
        try {await simulation.RecoverAsync(stoppingToken);}
        catch(OperationCanceledException) when(stoppingToken.IsCancellationRequested) {return;}
        catch(Exception ex) {logger.LogWarning(ex,"Не вдалося закрити старі сеанси; повторна спроба при запуску симуляції.");}
        using var timer=new PeriodicTimer(TimeSpan.FromMilliseconds(100));
        try {while(await timer.WaitForNextTickAsync(stoppingToken)) await simulation.TickAsync(stoppingToken);}
        catch(OperationCanceledException) when(stoppingToken.IsCancellationRequested) {}
    }
    public override async Task StopAsync(CancellationToken cancellationToken)
    {
        await base.StopAsync(cancellationToken);
        try {await simulation.StopAsync(cancellationToken);} catch(Exception ex) {logger.LogWarning(ex,"Не вдалося закрити сеанс при зупинці.");}
    }
}
