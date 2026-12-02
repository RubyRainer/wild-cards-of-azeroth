using System;
using System.IO;
using System.IO.Pipes;
using System.Threading;
using System.Threading.Tasks;
using Avalonia;

namespace HordesOfAzeroth.Launcher
{
    static class Program
    {
        const string InstanceName = "WildCardsOfAzerothLauncher";
        const string ShowPipe = InstanceName + ".Show";
        const int RestartWaitMs = 3000;
        const int ShowConnectMs = 1000;

        static Mutex s_single;

        // Another launcher was started while this one runs: show this one.
        public static event Action LaunchRequested;

        [STAThread]
        static int Main(string[] args)
        {
            // Wild Cards 0.5's server mode started the launcher at Windows sign-in with
            // --server. Players don't run servers any more: forget that and stay closed.
            if (Array.IndexOf(args, "--server") >= 0)
            {
                OldWorld.ForgetServerAtSignIn();
                return 0;
            }
            int source = Array.IndexOf(args, "--source");
            if (source >= 0 && source + 1 < args.Length)
                UpdateCheck.LocalSource = args[source + 1];
            else
            {
                // Wild Cards: the friend download puts its release files in a
                // WildCards-files folder next to the launcher; install from it.
                string files = Path.Combine(AppContext.BaseDirectory, "WildCards-files");
                if (File.Exists(Path.Combine(files, Platform.ManifestName)))
                    UpdateCheck.LocalSource = files;
            }
            s_single = new Mutex(true, InstanceName, out bool first);
            if (!first && !OwnAfterRestart())
            {
                AskRunningLauncher();
                return 0;
            }
            AppDomain.CurrentDomain.UnhandledException += (_, e) => CrashReports.RecordLauncherCrash(e.ExceptionObject as Exception ?? new Exception(e.ExceptionObject?.ToString()));
            ListenForShowRequests();
            try
            {
                return BuildAvaloniaApp().StartWithClassicDesktopLifetime(args, Avalonia.Controls.ShutdownMode.OnExplicitShutdown);
            }
            finally
            {
                s_single.Dispose();
            }
        }

        public static AppBuilder BuildAvaloniaApp() =>
            AppBuilder.Configure<App>().UsePlatformDetect().WithInterFont();

        static bool OwnAfterRestart()
        {
            try
            {
                return s_single.WaitOne(RestartWaitMs);
            }
            catch (AbandonedMutexException)
            {
                return true;
            }
        }

        static void AskRunningLauncher()
        {
            try
            {
                using (NamedPipeClientStream pipe = new NamedPipeClientStream(".", ShowPipe, PipeDirection.Out))
                {
                    pipe.Connect(ShowConnectMs);
                    using (StreamWriter writer = new StreamWriter(pipe))
                        writer.WriteLine("show");
                }
            }
            catch (Exception e) when (e is TimeoutException || e is IOException || e is ObjectDisposedException)
            {
            }
        }

        static void ListenForShowRequests()
        {
            Task.Run(async () =>
            {
                while (true)
                {
                    try
                    {
                        using (NamedPipeServerStream pipe = new NamedPipeServerStream(ShowPipe, PipeDirection.In, 1, PipeTransmissionMode.Byte, PipeOptions.Asynchronous))
                        {
                            await pipe.WaitForConnectionAsync();
                            LaunchRequested?.Invoke();
                        }
                    }
                    catch (IOException)
                    {
                        await Task.Delay(1000);
                    }
                }
            });
        }
    }
}
