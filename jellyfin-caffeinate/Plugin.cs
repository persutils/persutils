// SPDX-License-Identifier: GPL-3.0-only

using System.Diagnostics;
using MediaBrowser.Common.Configuration;
using MediaBrowser.Common.Plugins;
using MediaBrowser.Controller;
using MediaBrowser.Controller.Library;
using MediaBrowser.Controller.Plugins;
using MediaBrowser.Controller.Session;
using MediaBrowser.Model.Plugins;
using MediaBrowser.Model.Serialization;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

namespace Persutils.Caffeinate;

public class Configuration : BasePluginConfiguration
{
    public int MinutesAwakeAfterPlayback { get; set; } = 10;
}

public class Plugin : BasePlugin<Configuration>
{
    public Plugin(IApplicationPaths paths, IXmlSerializer serializer) : base(paths, serializer) => Instance = this;

    public static Plugin? Instance { get; private set; }

    public override string Name => "Caffeinate";

    public override Guid Id => Guid.Parse("6f0a4c0e-1f0b-4a52-9d6e-0d1b8f6f2c11");
}

public class ServiceRegistrator : IPluginServiceRegistrator
{
    public void RegisterServices(IServiceCollection services, IServerApplicationHost host) =>
        services.AddHostedService<SleepBlocker>();
}

public sealed class SleepBlocker : IHostedService, IDisposable
{
    private readonly ISessionManager _sessions;
    private readonly ILogger<SleepBlocker> _logger;
    private readonly Timer _release;
    private readonly Lock _gate = new();
    private Process? _caffeinate;

    public SleepBlocker(ISessionManager sessions, ILogger<SleepBlocker> logger)
    {
        _sessions = sessions;
        _logger = logger;
        _release = new Timer(_ => AllowSleep());
    }

    public Task StartAsync(CancellationToken cancellationToken)
    {
        _sessions.PlaybackProgress += OnProgress;
        return Task.CompletedTask;
    }

    public Task StopAsync(CancellationToken cancellationToken)
    {
        _sessions.PlaybackProgress -= OnProgress;
        AllowSleep();
        return Task.CompletedTask;
    }

    public void Dispose() => _release.Dispose();

    private void OnProgress(object? sender, PlaybackProgressEventArgs progress)
    {
        if (!progress.IsPaused)
        {
            PreventSleep();
        }
    }

    private void PreventSleep()
    {
        lock (_gate)
        {
            _release.Change(TimeSpan.FromMinutes(Plugin.Instance!.Configuration.MinutesAwakeAfterPlayback), Timeout.InfiniteTimeSpan);
            if (_caffeinate is { HasExited: false })
            {
                return;
            }

            try
            {
                _caffeinate?.Dispose();
                _caffeinate = Process.Start("/usr/bin/caffeinate", $"-i -w {Environment.ProcessId}");
            }
            catch (Exception error)
            {
                _caffeinate = null;
                _logger.LogError(error, "Could not start caffeinate");
            }
        }
    }

    private void AllowSleep()
    {
        lock (_gate)
        {
            _release.Change(Timeout.Infinite, Timeout.Infinite);
            if (_caffeinate is { HasExited: false })
            {
                _caffeinate.Kill();
            }

            _caffeinate?.Dispose();
            _caffeinate = null;
        }
    }
}
