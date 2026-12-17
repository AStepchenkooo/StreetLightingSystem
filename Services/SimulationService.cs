using Microsoft.EntityFrameworkCore;
using StreetLightingSystem.Data;
using StreetLightingSystem.Models;
namespace StreetLightingSystem.Services;

public sealed class SimulationService(IServiceScopeFactory scopes,SensorGenerator generator,LightingControlService control,DiagnosticsService diagnostics,ILogger<SimulationService> logger)
{
    private readonly SemaphoreSlim _gate=new(1,1);
    private WorkerStatus _status=new(null,false,0,null,null);
    public WorkerStatus Status=>Volatile.Read(ref _status);
    private void Publish(WorkerStatus status)=>Volatile.Write(ref _status,status);
    private StartRequest? _request;
    private List<Participant> _participants=[];
    private Dictionary<int,DateTime?> _lastMotion=[];
    private readonly HashSet<(DeviceKey Device,string Code)> _injected=[];
    private Random _random=new(42);
    private DateTime _due=DateTime.MinValue;
    private bool _initialized;
    private async Task InitializeAsync(StoredProcedureService sql,CancellationToken ct)
    {
        if(_initialized) return;
        // Single local server process; a process restart closes abandoned sessions rather than resuming them.
        await sql.CloseAsync(null,ct); _initialized=true;
    }
    public async Task RecoverAsync(CancellationToken ct)
    {
        await _gate.WaitAsync(ct);
        try {await using var scope=scopes.CreateAsyncScope();await InitializeAsync(scope.ServiceProvider.GetRequiredService<StoredProcedureService>(),ct);}
        finally {_gate.Release();}
    }
    public async Task<int> StartAsync(StartRequest request,CancellationToken ct)
    {
        if(string.IsNullOrWhiteSpace(request.Name) || request.Name.Length>100 || request.StepSeconds is <1 or >3600 || 86400%request.StepSeconds!=0 || (request.VirtualStartedAt is DateTime start && (start.TimeOfDay.Ticks % (TimeSpan.TicksPerSecond*request.StepSeconds)!=0 || start.Year is <2000 or >2099)) || request.IntervalMs is <100 or >10000) throw new ArgumentException("Перевірте назву, дату (2000–2099), інтервал та крок: він має ділити добу й початковий час без остачі.");
        await _gate.WaitAsync(ct);
        try
        {
            if(Status.Running) throw new InvalidOperationException("Спочатку завершіть активну симуляцію.");
            await using var scope=scopes.CreateAsyncScope(); var sql=scope.ServiceProvider.GetRequiredService<StoredProcedureService>();
            await InitializeAsync(sql,ct);
            if(Status.SessionId is int previous) await sql.CloseAsync(previous,ct);
            int id=await sql.StartAsync(request,ct);
            try
            {
                var db=scope.ServiceProvider.GetRequiredService<StreetLightingDbContext>();
                var virtualStart=await db.SimulationSessions.Where(s=>s.SessionId==id).Select(s=>s.VirtualStartedAt).SingleAsync(ct);
                var rows=await (from p in db.SimulationStreetlights.AsNoTracking() join l in db.Streetlights.AsNoTracking() on p.StreetlightId equals l.StreetlightId join f in db.LightingProfiles.AsNoTracking() on p.ProfileId equals f.ProfileId where p.SessionId==id orderby l.StreetlightId select new {l.StreetlightId,l.InventoryNumber,Profile=f}).ToListAsync(ct);
                var sensors=await (from d in db.Sensors.AsNoTracking() join k in db.SensorTypes.AsNoTracking() on d.SensorTypeId equals k.SensorTypeId join p in db.SimulationStreetlights.AsNoTracking() on d.StreetlightId equals p.StreetlightId where p.SessionId==id select new {d.SensorId,d.StreetlightId,k.Code}).ToListAsync(ct);
                _participants=rows.Select(r=>new Participant(r.StreetlightId,r.InventoryNumber,r.Profile,sensors.Single(d=>d.StreetlightId==r.StreetlightId && d.Code=="ILLUMINANCE").SensorId,sensors.Single(d=>d.StreetlightId==r.StreetlightId && d.Code=="MOTION").SensorId)).ToList();
                _request=request; _lastMotion=[]; _injected.Clear(); _random=new(request.Seed); _due=DateTime.UtcNow;
                Publish(new(id,true,0,virtualStart,null)); return id;
            }
            catch { try { await sql.CloseAsync(id,CancellationToken.None); } catch(Exception ex) {logger.LogError(ex,"Не вдалося закрити сеанс {Id}",id); Publish(new(id,false,0,null,"Не вдалося ініціалізувати сеанс."));} throw; }
        }
        finally {_gate.Release();}
    }
    public async Task StopAsync(CancellationToken ct)
    {
        await _gate.WaitAsync(ct);
        try
        {
            var s=Status; if(s.SessionId is not int id) return;
            await using var scope=scopes.CreateAsyncScope(); await scope.ServiceProvider.GetRequiredService<StoredProcedureService>().CloseAsync(id,ct);
            Publish(s with {Running=false});
        }
        finally {_gate.Release();}
    }
    public async Task<bool> RepairAsync(long id,string? comment,CancellationToken ct)
    {
        if(id<=0 || comment?.Length>500) throw new ArgumentException("Перевірте номер аварії та довжину коментаря.");
        await _gate.WaitAsync(ct);
        try
        {
            await using var scope=scopes.CreateAsyncScope();
            var sql=scope.ServiceProvider.GetRequiredService<StoredProcedureService>();
            await InitializeAsync(sql,ct);
            return await sql.RequestRepairAsync(id,string.IsNullOrWhiteSpace(comment)?null:comment.Trim(),ct);
        }
        finally {_gate.Release();}
    }

    public async Task SetFaultAsync(FaultRequest request,CancellationToken ct)
    {
        await _gate.WaitAsync(ct);
        try
        {
            if(!Status.Running) throw new InvalidOperationException("Запустіть симуляцію.");
            if(request.SensorId.HasValue==request.StreetlightId.HasValue) throw new ArgumentException("Виберіть один пристрій.");
            var device=request.SensorId is int sensor?new DeviceKey(true,sensor):new DeviceKey(false,request.StreetlightId!.Value);
            if(!_participants.Any(x=>device.IsSensor?x.LuxSensorId==device.Id || x.MotionSensorId==device.Id:x.StreetlightId==device.Id))
                throw new ArgumentException("Пристрій не бере участі у сеансі.");
            var code=request.Kind switch
            {
                "offline"=>"CONNECTION_LOST",
                "invalid" when device.IsSensor=>"INVALID_READING",
                "failure" when !device.IsSensor=>"HARDWARE_FAILURE",
                "mismatch" when !device.IsSensor=>"STATE_MISMATCH",
                _=>throw new ArgumentException("Недопустима несправність для цього пристрою.")
            };
            _injected.Add((device,code));
        }
        finally {_gate.Release();}
    }

    private StepFrame BuildFrame(DateTime time,IReadOnlyList<ActiveFault> faults,Dictionary<int,DateTime?> motionState)
    {
        var registered=faults.ToLookup(x=>x.Device);
        var readings=new List<ReadingPacket>();
        var telemetry=new List<TelemetryPacket>();
        var observations=new List<FaultObservation>();

        string? Effect(DeviceKey device)
        {
            var active=registered[device];
            bool Simulate(string code)
            {
                var saved=active.FirstOrDefault(x=>x.Code==code);
                return saved is null?_injected.Contains((device,code)):!saved.RepairRequested;
            }

            // A missing response hides all other effects until communication returns.
            if(Simulate("CONNECTION_LOST")) return "offline";
            if(device.IsSensor && Simulate("INVALID_READING")) return "invalid";
            if(!device.IsSensor && Simulate("HARDWARE_FAILURE")) return "failure";
            if(!device.IsSensor && Simulate("STATE_MISMATCH")) return "mismatch";
            if(!active.Any() && _request!.RandomFaults && _random.NextDouble()<0.003)
                return _random.Next(2)==0?"offline":device.IsSensor?"invalid":"failure";
            return null;
        }

        decimal? Read(int sensor,bool motion)
        {
            var device=new DeviceKey(true,sensor);
            var raw=generator.ApplySensorFault(motion?generator.Motion(time,_random):generator.Lux(time,_random),Effect(device));
            var issue=diagnostics.SensorFault(sensor,raw,motion);
            if(issue is not null) observations.Add(issue);
            if(raw is decimal value) readings.Add(new(sensor,value,issue is null));
            return issue is null?raw:null;
        }

        foreach(var p in _participants)
        {
            var lux=Read(p.LuxSensorId,false);
            var motion=Read(p.MotionSensorId,true);
            var result=control.Calculate(p.Profile,time,lux,motion,motionState.GetValueOrDefault(p.StreetlightId));
            motionState[p.StreetlightId]=result.LastMotion;
            var actual=generator.ApplyLightFault(result.Brightness,Effect(new(false,p.StreetlightId)));
            telemetry.Add(new(p.StreetlightId,result.Required,result.Brightness,actual,result.Mode));
            var issue=diagnostics.LightFault(p.StreetlightId,result.Brightness,actual);
            if(issue is not null) observations.Add(issue);
        }

        var bySensor=readings.ToDictionary(x=>x.SensorId);
        var byLight=telemetry.ToDictionary(x=>x.StreetlightId);
        var repairs=faults.Where(x=>x.RepairRequested &&
            diagnostics.ConfirmsRepair(x,bySensor.GetValueOrDefault(x.Device.Id),byLight.GetValueOrDefault(x.Device.Id),
                registered[x.Device].Any(a=>a.Code=="HARDWARE_FAILURE")))
            .Select(x=>x.Id).ToList();
        return new(readings,telemetry,observations,repairs);
    }

    public async Task TickAsync(CancellationToken ct)
    {
        await _gate.WaitAsync(ct);
        try
        {
            var s=Status;
            if(!s.Running || s.SessionId is not int id || DateTime.UtcNow<_due) return;
            var req=_request!;
            var time=s.VirtualTime!.Value;
            var next=time.AddSeconds(req.StepSeconds);
            var motionState=new Dictionary<int,DateTime?>(_lastMotion);
            await using var scope=scopes.CreateAsyncScope();
            var sql=scope.ServiceProvider.GetRequiredService<StoredProcedureService>();
            StepFrame? frame=null;
            IReadOnlyList<ActiveFault> active=[];
            await sql.RecordStepAsync(id,s.NextStep,time,next.Date!=time.Date,faults=>
            {
                active=faults;
                return frame=BuildFrame(time,faults,motionState);
            },ct);
            foreach(var fault in active) _injected.Remove((fault.Device,fault.Code));
            foreach(var observation in frame!.Observations) _injected.Remove((observation.Device,observation.Code));
            _lastMotion=motionState;
            _due=DateTime.UtcNow.AddMilliseconds(req.IntervalMs);
            Publish(new(id,true,s.NextStep+1,next,null));
        }
        catch(OperationCanceledException) when(ct.IsCancellationRequested) {throw;}
        catch(Exception ex)
        {
            logger.LogError(ex,"Помилка симуляції"); var s=Status; Publish(s with {Running=false,Error=ex.Message});
            if(s.SessionId is int id) try {await using var scope=scopes.CreateAsyncScope(); await scope.ServiceProvider.GetRequiredService<StoredProcedureService>().CloseAsync(id,CancellationToken.None);} catch(Exception closeEx) {logger.LogError(closeEx,"Не вдалося закрити сеанс");}
        }
        finally {_gate.Release();}
    }
}
