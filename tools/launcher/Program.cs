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

        // Another launcher was started while this one runs; true when it was started
        // with --server (the desktop icon), to start the server.
        public static event Action<bool> LaunchRequested;

        const string StartServerRequest = "server";

        // Started at Windows sign-in to run the server (ServerMode.cs): stay in the tray.
        public static bool StartedForServer { get; private set; }

        [STAThread]
        static int Main(string[] args)
        {
            if (Array.IndexOf(args, "--coop-agent") >= 0)
                return RunCoopAgent();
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
            StartedForServer = Array.IndexOf(args, "--server") >= 0;
            s_single = new Mutex(true, InstanceName, out bool first);
            if (!first && !OwnAfterRestart())
            {
                AskRunningLauncher(StartedForServer ? StartServerRequest : "show");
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

        static int RunCoopAgent()
        {
            using CoopAgent agent = new CoopAgent(GameFolder.Find());
            agent.Start();
            Console.WriteLine("Co-op agent running.");
            Thread.Sleep(Timeout.Infinite);
            return 0;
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

        // One line, "show" or "server". Older launchers connect and write nothing, which
        // means show.
        static void AskRunningLauncher(string request)
        {
            try
            {
                using (NamedPipeClientStream pipe = new NamedPipeClientStream(".", ShowPipe, PipeDirection.Out))
                {
                    pipe.Connect(ShowConnectMs);
                    using (StreamWriter writer = new StreamWriter(pipe))
                        writer.WriteLine(request);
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
                            string request = null;
                            using (StreamReader reader = new StreamReader(pipe))
                            using (CancellationTokenSource timeout = new CancellationTokenSource(ShowConnectMs))
                            {
                                try
                                {
                                    request = await reader.ReadLineAsync(timeout.Token);
                                }
                                catch (OperationCanceledException)
                                {
                                }
                            }
                            LaunchRequested?.Invoke(request?.Trim() == StartServerRequest);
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
